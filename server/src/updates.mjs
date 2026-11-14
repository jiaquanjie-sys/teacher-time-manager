import { verify, createHash } from 'node:crypto';
import { mkdirSync, existsSync, readFileSync, writeFileSync, appendFileSync, statSync, renameSync, unlinkSync, createReadStream } from 'node:fs';
import { join } from 'node:path';

const fail = message => Object.assign(new Error(message), {status:400});
const hash = bytes => createHash('sha256').update(bytes).digest('hex');
const shaPattern = /^[a-f0-9]{64}$/;
export function safeUpdatePath(path) {
  if (typeof path !== 'string' || path.length > 200 || !/^[a-zA-Z0-9_./-]+$/.test(path)) return false;
  return path.split('/').every(p => p && p !== '.' && p !== '..' && !p.endsWith('.') && !/^(con|prn|aux|nul|com[0-9]|lpt[0-9])(\.|$)/i.test(p)) &&
    (path === 'teacher_time_manager.exe' || path === 'ttm_updater.exe' || /^[\w-]+\.dll$/i.test(path) || path.startsWith('data/'));
}
export function verifyRelease(envelope, key) {
  if (!key) throw fail('更新签名公钥尚未配置');
  if (typeof envelope?.payload !== 'string' || envelope.payload.length > 2*1024*1024 || typeof envelope.signature !== 'string') throw fail('更新清单无效');
  const payload = Buffer.from(envelope.payload,'base64');
  if (!verify(null,payload,key,Buffer.from(envelope.signature,'base64'))) throw fail('更新签名无效');
  const m = JSON.parse(payload.toString('utf8'));
  if (m.format !== 'ttm-update-v1' || m.platform !== 'windows-x64' || !Number.isSafeInteger(m.build) || m.build < 1 ||
      !/^\d+\.\d+\.\d+$/.test(m.version) || typeof m.notes !== 'string' || m.notes.length > 10000 ||
      !Array.isArray(m.files) || !m.files.length || m.files.length > 10000) throw fail('更新版本或平台无效');
  const paths = new Set(); let total = 0;
  for (const f of m.files) {
    if (!safeUpdatePath(f.path) || paths.has(f.path.toLowerCase()) || !shaPattern.test(f.sha256) || !Number.isSafeInteger(f.size) || f.size < 0 || f.size > 256*1024*1024) throw fail('更新文件清单无效');
    paths.add(f.path.toLowerCase()); total += f.size;
  }
  if (total > 1024*1024*1024 || !paths.has('teacher_time_manager.exe') || !paths.has('data/app.so') || !paths.has('ttm_updater.exe')) throw fail('更新包不完整或过大');
  return m;
}

export function installUpdates(db, directory, key) {
  const root = join(directory,'update-blobs'); mkdirSync(root,{recursive:true});
  db.exec(`CREATE TABLE IF NOT EXISTS app_releases(build INTEGER PRIMARY KEY,version TEXT NOT NULL,envelope TEXT NOT NULL,status TEXT NOT NULL,created INTEGER NOT NULL,published INTEGER);`);
  // Release policy lives beside the signed envelope; clients that do not know it ignore the extra fields.
  const releaseColumns = new Set(db.prepare('PRAGMA table_info(app_releases)').all().map(c => c.name));
  if (!releaseColumns.has('force_install')) db.exec('ALTER TABLE app_releases ADD COLUMN force_install INTEGER NOT NULL DEFAULT 0 CHECK(force_install IN (0,1))');
  if (!releaseColumns.has('minimum_sync_version')) db.exec('ALTER TABLE app_releases ADD COLUMN minimum_sync_version TEXT');
  function manifest(row) { return verifyRelease(JSON.parse(row.envelope),key); }
  const policy = row => ({forceInstall:row.force_install === 1,minimumSyncVersion:row.minimum_sync_version ?? null});
  function authorizedBlob(sha) {
    return db.prepare('SELECT * FROM app_releases').all().some(r => manifest(r).files.some(f => f.sha256 === sha));
  }
  return {
    list() { return db.prepare('SELECT * FROM app_releases ORDER BY build DESC').all().map(r=>({build:r.build,version:r.version,status:r.status,created:r.created,published:r.published,notes:manifest(r).notes,...policy(r)})); },
    setPolicy(build, input) {
      const row = db.prepare('SELECT * FROM app_releases WHERE build=?').get(build);
      if (!row) throw fail('版本不存在');
      const force = input?.forceInstall ?? row.force_install === 1;
      const minimum = input?.minimumSyncVersion === undefined ? row.minimum_sync_version : input.minimumSyncVersion;
      if (typeof force !== 'boolean' || (minimum != null && (typeof minimum !== 'string' || !/^\d{1,6}\.\d{1,6}\.\d{1,6}$/.test(minimum)))) throw fail('强制安装或最低可同步版本格式无效');
      db.prepare('UPDATE app_releases SET force_install=?,minimum_sync_version=? WHERE build=?').run(force?1:0,minimum,build);
      return {build,forceInstall:force,minimumSyncVersion:minimum};
    },
    draft(envelope, now) {
      const m = verifyRelease(envelope,key);
      const existing = db.prepare('SELECT * FROM app_releases WHERE build=?').get(m.build);
      if (existing && (existing.status !== 'draft' || existing.envelope !== JSON.stringify(envelope))) throw fail('版本构建号已经存在，请使用新的构建号');
      if (!existing) db.prepare('INSERT INTO app_releases(build,version,envelope,status,created,published) VALUES(?,?,?,?,?,NULL)').run(m.build,m.version,JSON.stringify(envelope),'draft',now);
      return {build:m.build,missing:m.files.filter(f=>!existsSync(join(root,f.sha256)))};
    },
    chunk(input) {
      const {sha256:sha,offset,size,data} = input;
      if (!shaPattern.test(sha) || !Number.isSafeInteger(offset) || offset < 0 || !Number.isSafeInteger(size) || size < 0 || size > 256*1024*1024 || typeof data !== 'string' || data.length > 750000 || !authorizedBlob(sha)) throw fail('文件分块无效');
      const allowed = db.prepare('SELECT * FROM app_releases').all().some(r=>manifest(r).files.some(f=>f.sha256===sha&&f.size===size));
      if (!allowed) throw fail('文件长度与签名清单不一致');
      const file = join(root,sha), part = `${file}.part`;
      if (existsSync(file)) return {offset:size,complete:true};
      const current = existsSync(part) ? statSync(part).size : 0;
      if (offset !== current) return {offset:current,complete:false};
      const bytes = Buffer.from(data,'base64');
      if (current + bytes.length > size) throw fail('文件长度超限');
      appendFileSync(part,bytes);
      if (current + bytes.length === size) {
        if (hash(readFileSync(part)) !== sha) { unlinkSync(part); throw fail('文件哈希错误，请重新上传'); }
        renameSync(part,file); return {offset:size,complete:true};
      }
      return {offset:current+bytes.length,complete:false};
    },
    publish(build, now) {
      const row = db.prepare('SELECT * FROM app_releases WHERE build=?').get(build);
      if (!row || row.status !== 'draft') throw fail('仅可发布草稿');
      const newest = db.prepare("SELECT max(build) n FROM app_releases WHERE published IS NOT NULL").get().n ?? 0;
      if (build <= newest) throw fail('发布构建号必须递增；回退需重新发布更高构建号');
      for (const f of manifest(row).files) {
        const file = join(root,f.sha256);
        if (!existsSync(file) || statSync(file).size !== f.size || hash(readFileSync(file)) !== f.sha256) throw fail('更新文件未完整上传');
      }
      db.prepare("UPDATE app_releases SET status='published',published=? WHERE build=?").run(now,build);
      return {ok:true};
    },
    withdraw(build) { db.prepare("UPDATE app_releases SET status='withdrawn' WHERE build=?").run(build); return {ok:true}; },
    // 已发布版本中最高的「最低可同步版本」；没有设置时为 null（服务端兜底默认关闭）。
    minimumSyncVersion() {
      const parse = v => v.split('.').map(Number);
      let best = null;
      for (const {minimum_sync_version: v} of db.prepare("SELECT minimum_sync_version FROM app_releases WHERE status='published' AND minimum_sync_version IS NOT NULL").all()) {
        if (!best) { best = v; continue; }
        const [a, b] = [parse(v), parse(best)];
        if ((a[0] - b[0] || a[1] - b[1] || a[2] - b[2]) > 0) best = v;
      }
      return best;
    },
    latest() { const r = db.prepare("SELECT envelope,force_install,minimum_sync_version FROM app_releases WHERE status='published' ORDER BY build DESC LIMIT 1").get(); return r ? {release:JSON.parse(r.envelope),...policy(r)} : {release:null}; },
    serve(req,res,sha) {
      if (!shaPattern.test(sha) || !db.prepare("SELECT * FROM app_releases WHERE status='published'").all().some(r=>manifest(r).files.some(f=>f.sha256===sha))) { res.writeHead(404);res.end();return; }
      const file = join(root,sha);
      if (!existsSync(file)) {res.writeHead(404);res.end();return;}
      const size = statSync(file).size;
      let start = 0;
      if (req.headers.range) {
        const m = /^bytes=(\d+)-$/.exec(req.headers.range);
        if (!m || !Number.isSafeInteger(Number(m[1])) || Number(m[1]) >= size) {res.writeHead(416,{'Content-Range':`bytes */${size}`});res.end();return;}
        start = Number(m[1]);
      }
      res.writeHead(req.headers.range ? 206 : 200,{'Content-Type':'application/octet-stream','Content-Length':size-start,'Accept-Ranges':'bytes','ETag':`"${sha}"`, ...(req.headers.range ? {'Content-Range':`bytes ${start}-${size-1}/${size}`} : {})});
      const stream = createReadStream(file,{start});
      stream.on('error',()=>res.destroy()); res.on('close',()=>stream.destroy()); stream.pipe(res);
    }
  };
}
