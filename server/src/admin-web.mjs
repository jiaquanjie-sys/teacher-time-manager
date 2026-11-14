import { randomBytes, randomUUID, createHash, scrypt, timingSafeEqual } from 'node:crypto';
import { promisify } from 'node:util';
import { readFileSync } from 'node:fs';
import { DatabaseSync } from 'node:sqlite';
import { issueCodes, setSuspended, revokeCode } from './membership.mjs';
import { staffQueue,moderateStaff,reviewQueue,moderateReview,adminDeleteReviewData,adminReviewComments,getReviewImage } from './reviews.mjs';

import { installProfiles, accountProfile } from './account-profiles.mjs';
import { approveTransfer } from './data-transfers.mjs';
import { deleteAccount } from './delete-account.mjs';

import {installWallpapers,wallpaperCatalog,wallpaperImage,wallpaperThumbnail,validateWallpaper,makeWallpaperThumbnail,addWallpaper} from './wallpapers.mjs';
import { createRuleAdminRoutes } from './admin-rules.mjs';
import { createRuleSubmissionAdminRoutes } from './rule-submissions.mjs';
import { installRuleMigration, listMigrationReports, migrationReport, legacyAccounts, frameworkSettings, setFrameworkSettings, frameworkLaunch, compatibilityState } from './rule-migration.mjs';
const derive = promisify(scrypt);
const digest = value => createHash('sha256').update(value).digest('hex');
const fail = (message, status = 400) => Object.assign(new Error(message), { status });
export function installAdmin(db) {
  db.exec(`CREATE TABLE IF NOT EXISTS administrators(id TEXT PRIMARY KEY,username TEXT UNIQUE NOT NULL,salt TEXT NOT NULL,password_hash TEXT NOT NULL);
    CREATE TABLE IF NOT EXISTS admin_sessions(token_hash TEXT PRIMARY KEY,admin_id TEXT NOT NULL REFERENCES administrators(id),csrf TEXT NOT NULL,expires INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS admin_audit(id TEXT PRIMARY KEY,actor TEXT NOT NULL,action TEXT NOT NULL,target TEXT NOT NULL,note TEXT NOT NULL,created INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS user_activity(user_id TEXT PRIMARY KEY REFERENCES users(id),registered INTEGER,last_login INTEGER,snapshot_updated INTEGER);`);
}
export async function createAdministrator(db, username, password) {
  installAdmin(db);
  if (!/^[a-zA-Z0-9_.-]{3,40}$/.test(username) || typeof password !== 'string' || password.length < 12 || password.length > 128) throw fail('管理员名需3至40位字母、数字或_.-，密码需12至128位');
  const salt = randomBytes(16).toString('hex');
  const encoded = (await derive(password, salt, 64)).toString('hex');
  db.prepare('INSERT INTO administrators VALUES(?,?,?,?)').run(randomUUID(), username, salt, encoded);
}
export function createAdminHandler(db, clock, updates, { ruleCatalog = null, ruleSharing = null, ruleSubmissions = null } = {}) {
  installAdmin(db);
  installProfiles(db);
  installWallpapers(db);
  installRuleMigration(db);
  const ruleRoutes = createRuleAdminRoutes(ruleCatalog, ruleSharing);
  const submissionRoutes = createRuleSubmissionAdminRoutes(ruleSubmissions);
  const limits = new Map();
  let inFlight = 0;
  const audit = (actor, action, target = '', note = '') => db.prepare('INSERT INTO admin_audit VALUES(?,?,?,?,?,?)').run(randomUUID(), actor, action, target, note, clock());
  return async (req, res) => {
    const send = (status, data) => { res.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8' }); res.end(JSON.stringify(data)); };
    res.setHeader('Cache-Control', 'no-store');
    res.setHeader('X-Frame-Options', 'DENY');
    res.setHeader('Referrer-Policy', 'no-referrer');
    res.setHeader('Content-Security-Policy', "default-src 'self'; script-src 'self'; style-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'self'");
    try {
      const url = new URL(req.url, 'http://localhost');
      const path = url.pathname;
      const assets = { '/admin/update-package.mjs': ['update-package.mjs','text/javascript'], '/admin/updates.js': ['admin-updates.js','text/javascript'], '/admin': ['admin.html','text/html'], '/admin/': ['admin.html','text/html'], '/admin/app.js': ['admin-app.js','text/javascript'], '/admin/rules.js': ['admin-rules.js','text/javascript'], '/admin/rule-shares.js': ['admin-rule-shares.js','text/javascript'], '/admin/rule-submissions.js': ['admin-rule-submissions.js','text/javascript'], '/admin/style.css': ['admin-style.css','text/css'] };
      if (assets[path] && req.method === 'GET') {
        const [file, type] = assets[path];
        res.writeHead(200, { 'Content-Type': `${type}; charset=utf-8` });
        res.end(readFileSync(new URL(`./${file}`, import.meta.url))); return;
      }
      const mutation = req.method !== 'GET';
      if (mutation) {
        if (req.headers['sec-fetch-site'] === 'cross-site') throw fail('请求来源无效',403);
        if (req.headers.origin) {
          const origin = new URL(req.headers.origin);
          if (origin.host !== req.headers.host) throw fail('请求来源无效',403);
        }
        if (!req.headers['content-type']?.startsWith('application/json')) throw fail('需要JSON请求',415);
      }
      async function body() {
        let size = 0; const chunks = [];
        for await (const chunk of req) { size += chunk.length; if (size > (path.startsWith('/admin/api/updates') ? 3*1024*1024 : path === '/admin/api/data-requests' ? 20*1024*1024 : path === '/admin/api/wallpapers' ? 8*1024*1024 : path.startsWith('/admin/api/rules/') ? 1024*1024 : 8192)) throw fail('请求过大',413); chunks.push(chunk); }
        let value;
        try { value = JSON.parse(Buffer.concat(chunks).toString()); if (!value || typeof value !== 'object' || Array.isArray(value)) throw 0; } catch { throw fail('请求格式无效'); }
        if (path !== '/admin/api/login' && !db.prepare('SELECT 1 FROM admin_sessions WHERE token_hash=? AND admin_id=? AND expires>?').get(digest(token),session.admin_id,clock())) throw fail('登录已失效，请重新登录',401);
        return value;
      }
      const secure = !!req.socket.encrypted || (process.env.TRUST_PROXY === '1' && req.headers['x-forwarded-proto'] === 'https');
      const cookie = (value, age) => res.setHeader('Set-Cookie', `ttm_admin=${value}; Path=/admin; HttpOnly; SameSite=Strict; Max-Age=${age}${secure ? '; Secure' : ''}`);
      if (path === '/admin/api/login' && req.method === 'POST') {
        const peer = process.env.TRUST_PROXY === '1' ? req.headers['x-real-ip'] : req.socket.remoteAddress;
        const now = clock();
        for (const [key, value] of limits) if (value.until <= now) limits.delete(key);
        const limit = limits.get(peer) ?? { count:0, until:now + 900000 };
        limits.set(peer, limit);
        if (++limit.count > 10) throw fail('登录过于频繁，请15分钟后重试',429);
        const input = await body();
        if (typeof input.username !== 'string' || input.username.length > 40 || typeof input.password !== 'string' || input.password.length > 128) throw fail('账号或密码错误',401);
        if (inFlight >= 2) throw fail('登录繁忙，请稍后重试',503);
        const row = db.prepare('SELECT * FROM administrators WHERE username=?').get(input.username);
        inFlight++;
        let actual;
        try { actual = await derive(input.password,row?.salt ?? 'missing-admin-salt',64); } finally { inFlight--; }
        if (!row || !timingSafeEqual(actual,Buffer.from(row.password_hash,'hex'))) { audit(input.username,'login-failed'); throw fail('账号或密码错误',401); }
        if (db.prepare('SELECT password_hash FROM administrators WHERE id=?').get(row.id)?.password_hash !== row.password_hash) throw fail('密码已变更，请重新登录',401);
        const token = randomBytes(32).toString('hex'), csrf = randomBytes(32).toString('hex');
        db.prepare('DELETE FROM admin_sessions WHERE expires<=?').run(now);
        db.prepare('INSERT INTO admin_sessions VALUES(?,?,?,?)').run(digest(token),row.id,csrf,now+8*3600000);
        cookie(token,8*3600); audit(row.username,'login'); return send(200,{username:row.username,csrf});
      }
      const token = /(?:^|;\s*)ttm_admin=([a-f0-9]{64})(?:;|$)/.exec(req.headers.cookie ?? '')?.[1];
      const session = token && db.prepare('SELECT s.*,a.username FROM admin_sessions s JOIN administrators a ON a.id=s.admin_id WHERE token_hash=? AND expires>?').get(digest(token),clock());
      if (!session) throw fail('请登录管理员账号',401);
      if (mutation && req.headers['x-csrf-token'] !== session.csrf) throw fail('安全验证失败，请刷新页面',403);
      if(path==='/admin/api/delete-user' && req.method==='POST') {
        const input=await body();
        db.exec('BEGIN IMMEDIATE');
        try {
          const deleted=deleteAccount(db,input);
          audit(session.username,'delete-user',deleted.id,`删除账号 ${deleted.name} ${deleted.phone}`);
          db.exec('COMMIT');return send(200,{ok:true});
        }catch(e){db.exec('ROLLBACK');throw e;}
      }
      if (path === '/admin/api/updates' && req.method === 'GET') return send(200,{rows:updates.list()});
      if (path.startsWith('/admin/api/updates') && req.method === 'POST') {
        const input = await body();
        if (path === '/admin/api/updates/chunk') return send(200,updates.chunk(input));
        db.exec('BEGIN IMMEDIATE');
        try {
          let result;
          if (path === '/admin/api/updates/draft') result=updates.draft(input,clock());
          else if (path === '/admin/api/updates/publish') result=updates.publish(input.build,clock());
          else if (path === '/admin/api/updates/withdraw') result=updates.withdraw(input.build);
          else if (path === '/admin/api/updates/policy') result=updates.setPolicy(input.build,{forceInstall:input.forceInstall,minimumSyncVersion:input.minimumSyncVersion});
          else throw fail('更新操作不存在',404);
          audit(session.username,path,String(result.build??input.build??''),path === '/admin/api/updates/policy' ? `强制安装=${result.forceInstall?'是':'否'}；最低可同步版本=${result.minimumSyncVersion ?? '未设置'}` : '');
          db.exec('COMMIT'); return send(200,result);
        } catch(e) {db.exec('ROLLBACK');throw e;}
      }
      if(path==='/admin/api/data-requests' && req.method==='GET') {
        const page=Math.max(1,Math.floor(Number(url.searchParams.get('page'))||1));
        return send(200,{rows:db.prepare('SELECT r.id,r.user_id,u.email,(SELECT real_name FROM account_profiles WHERE user_id=u.id) realName,(SELECT phone FROM account_profiles WHERE user_id=u.id) phone,r.kind,r.status,r.reason,r.note,r.created,r.reviewed,r.revision,s.revision currentRevision FROM data_requests r JOIN users u ON u.id=r.user_id LEFT JOIN snapshots s ON s.user_id=r.user_id ORDER BY r.created DESC LIMIT 50 OFFSET ?').all((page-1)*50),total:db.prepare('SELECT count(*) n FROM data_requests').get().n});
      }
      if(path==='/admin/api/data-requests' && req.method==='POST') {
        const input=await body();
        return send(200,approveTransfer(db,input,clock(),()=>audit(session.username,input.approve?'approve-data-request':'reject-data-request',input.id,input.note)));
      }
      if(path==='/admin/api/download-user' && req.method==='GET') {
        const row=db.prepare('SELECT s.payload FROM snapshots s JOIN users u ON u.id=s.user_id WHERE u.id=?').get(url.searchParams.get('id'));
        if(!row) throw fail('该用户尚无资料',404);
        audit(session.username,'download-user-data',url.searchParams.get('id'));
        const profile=accountProfile(db,url.searchParams.get('id'));
        res.setHeader('Content-Disposition',`attachment; filename="teacher-time-user.json"; filename*=UTF-8''${encodeURIComponent(`${profile.realName||'账号'}-${profile.phone||profile.userId}.json`)}`);
        res.writeHead(200,{'Content-Type':'application/json; charset=utf-8'});res.end(row.payload);return;
      }
      if(path==='/admin/api/download-all' && req.method==='GET') {
        audit(session.username,'download-all-data');
        res.writeHead(200,{'Content-Type':'application/json; charset=utf-8','Content-Disposition':'attachment; filename="teacher-time-all-users.json"'});
        res.write('{"format":"teacher-time-manager-all-users","version":1,"users":[');
        const reader=new DatabaseSync(db.prepare('PRAGMA database_list').get().file,{readOnly:true});
        try {
        reader.exec('BEGIN');
        let first=true;
        for(const row of reader.prepare('SELECT u.id,u.email,(SELECT phone FROM account_profiles WHERE user_id=u.id) phone,(SELECT real_name FROM account_profiles WHERE user_id=u.id) realName,s.revision,s.payload FROM users u LEFT JOIN snapshots s ON s.user_id=u.id ORDER BY u.id').iterate()) {
          const chunk=(first?'':',')+JSON.stringify({userId:row.id,realName:row.realName,phone:row.phone,email:row.email.endsWith('@phone.invalid')?null:row.email,revision:row.revision??0,pack:row.payload?JSON.parse(row.payload):null,legacySources:reader.prepare('SELECT source,original_payload FROM legacy_migrations WHERE user_id=?').all(row.id).map(r=>({source:r.source,pack:JSON.parse(r.original_payload)}))});
          first=false;
          if(!res.write(chunk)) await new Promise((resolve,reject)=>{const drain=()=>{cleanup();resolve();};const close=()=>{cleanup();reject(fail('下载连接已关闭',499));};const cleanup=()=>{res.off('drain',drain);res.off('close',close);};res.once('drain',drain);res.once('close',close);});
        }
        res.end(']}');
        } finally {reader.close();}
        return;
      }
      if(path==='/admin/api/migration-reports'&&req.method==='GET')return send(200,listMigrationReports(db,{page:Math.max(1,Math.min(100000,Math.floor(Number(url.searchParams.get('page'))||1))),result:url.searchParams.get('result')??''}));
      if(path==='/admin/api/migration-report'&&req.method==='GET')return send(200,migrationReport(db,url.searchParams.get('id')));
      if(path==='/admin/api/legacy-accounts'&&req.method==='GET')return send(200,{rows:legacyAccounts(db),settings:frameworkSettings(db),launch:frameworkLaunch(db),compatibility:compatibilityState(db,null,clock())});
      if(path==='/admin/api/rule-framework-settings'&&req.method==='GET')return send(200,frameworkSettings(db));
      if(path==='/admin/api/rule-framework-settings'&&req.method==='POST'){
        const input=await body();
        db.exec('BEGIN IMMEDIATE');
        try{const result=setFrameworkSettings(db,input,session.username,clock());audit(session.username,'set-compatibility-end',result.compatibilityEndsOn??'',result.compatibilityEndsOn?`旧算法兼容期结束日期：${result.compatibilityEndsOn}`:'清除兼容期结束日期');db.exec('COMMIT');return send(200,result);}
        catch(e){db.exec('ROLLBACK');throw e;}
      }
      if(path==='/admin/api/data-cleanups'&&req.method==='GET')return send(200,{rows:db.prepare('SELECT e.user_id,e.revision,e.report,e.created,p.real_name FROM data_cleanup_events e LEFT JOIN account_profiles p ON p.user_id=e.user_id ORDER BY e.created DESC,e.rowid DESC LIMIT 100').all().map(r=>({...r,report:JSON.parse(r.report)}))});
      if(path==='/admin/api/wallpapers'&&req.method==='GET')return send(200,{rows:wallpaperCatalog(db)});
      if(path==='/admin/api/wallpaper-image'&&req.method==='GET'){const image=await wallpaperThumbnail(db,url.searchParams.get('id'));res.writeHead(200,{'Content-Type':image.mime});res.end(Buffer.from(image.data,'base64'));return;}
      if(path==='/admin/api/wallpapers'&&req.method==='POST'){const input=await body();const thumbnail=await makeWallpaperThumbnail(validateWallpaper(input).bytes);if(!db.prepare('SELECT 1 FROM admin_sessions WHERE token_hash=? AND expires>?').get(digest(token),clock()))throw fail('登录已失效，请重新登录',401);db.exec('BEGIN IMMEDIATE');try{const result=addWallpaper(db,input,clock(),thumbnail);audit(session.username,'upload-wallpaper',result.id,input.name);db.exec('COMMIT');return send(201,result);}catch(e){db.exec('ROLLBACK');throw e;}}
      if(path==='/admin/api/delete-wallpaper'&&req.method==='POST'){const input=await body();db.exec('BEGIN IMMEDIATE');try{db.prepare('DELETE FROM wallpaper_thumbnails WHERE id=?').run(input.id);db.prepare('DELETE FROM managed_wallpapers WHERE id=?').run(input.id);audit(session.username,'delete-wallpaper',input.id);db.exec('COMMIT');return send(200,{ok:true});}catch(e){db.exec('ROLLBACK');throw e;}}
      if (path === '/admin/api/me' && req.method === 'GET') return send(200,{username:session.username,csrf:session.csrf});
      const alive = () => { if (!db.prepare('SELECT 1 FROM admin_sessions WHERE token_hash=? AND expires>?').get(digest(token),clock())) throw fail('登录已失效，请重新登录',401); };
      const routeInput = { path, method: req.method, url, body, ctx: { actor: session.username, audit: (action,target,note) => audit(session.username,action,target,note), alive } };
      // Submission routes go first: ruleRoutes answers unknown /admin/api/rules/* with 404.
      const submissionResult = await submissionRoutes(routeInput);
      if (submissionResult !== undefined) return send(200,submissionResult);
      const ruleResult = await ruleRoutes(routeInput);
      if (ruleResult !== undefined) return send(200,ruleResult);
      if(path==='/admin/api/review-comments'&&req.method==='GET')return send(200,{rows:adminReviewComments(db,Math.max(1,Math.min(100000,Math.floor(Number(url.searchParams.get('page'))||1)))),total:db.prepare('SELECT count(*) n FROM review_comments').get().n});
      if(path==='/admin/api/review-image'&&req.method==='GET'){const i=getReviewImage(db,null,url.searchParams.get('id'),{admin:true});res.writeHead(200,{'Content-Type':i.mime,'X-Content-Type-Options':'nosniff'});res.end(Buffer.from(i.data,'base64'));return;}
      const deletion={'/admin/api/delete-review':'review','/admin/api/delete-staff':'staff','/admin/api/delete-comment':'comment'}[path];
      if(deletion&&req.method==='POST')return send(200,adminDeleteReviewData(db,await body(),session.username,clock(),deletion));
      if(path==='/admin/api/reviews'&&req.method==='GET')return send(200,{rows:reviewQueue(db,url.searchParams.get('status')??'pending',Math.max(1,Math.min(100000,Math.floor(Number(url.searchParams.get('page'))||1)))),total:db.prepare("SELECT count(*) n FROM review_moderation WHERE (?='all' OR status=?)").get(url.searchParams.get('status')??'pending',url.searchParams.get('status')??'pending').n});
      if(path==='/admin/api/reviews'&&req.method==='POST')return send(200,moderateReview(db,await body(),session.username,clock()));
      if(path==='/admin/api/review-staff'&&req.method==='GET')return send(200,{rows:staffQueue(db,url.searchParams.get('status')??'pending',Math.max(1,Math.min(100000,Math.floor(Number(url.searchParams.get('page'))||1)))),total:db.prepare("SELECT count(*) n FROM review_staff WHERE (?='all' OR status=?)").get(url.searchParams.get('status')??'pending',url.searchParams.get('status')??'pending').n});
      if(path==='/admin/api/review-staff'&&req.method==='POST')return send(200,moderateStaff(db,await body(),session.username,clock()));
      if (path === '/admin/api/logout' && req.method === 'POST') {
        db.prepare('DELETE FROM admin_sessions WHERE token_hash=?').run(digest(token)); cookie('',0); audit(session.username,'logout'); return send(200,{ok:true});
      }
      if (path === '/admin/api/password' && req.method === 'POST') {
        const {current,password} = await body();
        if (typeof current !== 'string' || current.length > 128 || typeof password !== 'string' || password.length < 12 || password.length > 128) throw fail('新密码需12至128位');
        if (inFlight >= 2) throw fail('服务繁忙',503);
        const row = db.prepare('SELECT * FROM administrators WHERE id=?').get(session.admin_id);
        inFlight++;
        try {
          if (!timingSafeEqual(await derive(current,row.salt,64),Buffer.from(row.password_hash,'hex'))) throw fail('当前密码错误',403);
          const salt = randomBytes(16).toString('hex'), encoded = (await derive(password,salt,64)).toString('hex');
          db.exec('BEGIN IMMEDIATE');
          try {
            if (!db.prepare('SELECT 1 FROM admin_sessions WHERE token_hash=? AND expires>?').get(digest(token),clock())) throw fail('登录已失效，请重新登录',401);
            const changed = db.prepare('UPDATE administrators SET salt=?,password_hash=? WHERE id=? AND password_hash=?').run(salt,encoded,row.id,row.password_hash);
            if (!changed.changes) throw fail('密码已变更，请重新登录',401);
            db.prepare('DELETE FROM admin_sessions WHERE admin_id=?').run(row.id); audit(session.username,'password-change'); db.exec('COMMIT');
          } catch(e) { db.exec('ROLLBACK'); throw e; }
        } finally { inFlight--; }
        cookie('',0); return send(200,{ok:true});
      }
      if (path === '/admin/api/reset-user-password' && req.method === 'POST') {
        const input = await body();
        if (typeof input.password !== 'string' || input.password.length < 10 || input.password.length > 128) throw fail('新密码需10至128位');
        if (typeof input.note !== 'string' || !input.note.trim() || input.note.length > 200) throw fail('请填写1至200字操作原因');
        if (typeof input.email !== 'string') throw fail('用户不存在',404);
        const target = db.prepare('SELECT id FROM users WHERE email=?').get(input.email);
        if (!target) throw fail('用户不存在',404);
        if (inFlight >= 2) throw fail('服务繁忙，请稍后重试',503);
        inFlight++;
        try {
          const salt = randomBytes(16).toString('hex');
          const encoded = (await derive(input.password,salt,64)).toString('hex');
          db.exec('BEGIN IMMEDIATE');
          try {
            if (!db.prepare('SELECT 1 FROM admin_sessions WHERE token_hash=? AND expires>?').get(digest(token),clock())) throw fail('登录已失效，请重新登录',401);
            db.prepare('UPDATE users SET salt=?,password_hash=? WHERE id=?').run(salt,encoded,target.id);
            db.prepare('DELETE FROM sessions WHERE user_id=?').run(target.id);
            audit(session.username,'reset-user-password',input.email,input.note);
            db.exec('COMMIT');
          } catch(e) { db.exec('ROLLBACK'); throw e; }
        } finally { inFlight--; }
        return send(200,{ok:true});
      }
      if (path === '/admin/api/overview' && req.method === 'GET') {
        const count = (sql,...args) => db.prepare(sql).get(...args).n;
        return send(200,{users:count('SELECT count(*) n FROM users'),active:count('SELECT count(*) n FROM memberships WHERE suspended=0 AND expires>?',clock()),expiring:count('SELECT count(*) n FROM memberships WHERE suspended=0 AND expires>? AND expires<=?',clock(),clock()+7*86400000),codes:count('SELECT count(*) n FROM activation_codes WHERE revoked=0 AND redeemed_by IS NULL'),bytes:count('SELECT coalesce(sum(length(CAST(payload AS BLOB))),0) n FROM (SELECT payload FROM snapshots UNION ALL SELECT payload FROM snapshot_history)')});
      }
      const page = Math.max(1,Math.min(100000,Number(url.searchParams.get('page'))||1));
      const offset = (Math.floor(page)-1)*50;
      if (path === '/admin/api/users' && req.method === 'GET') {
        const q = (url.searchParams.get('q') ?? '').slice(0,254);
        const filter = url.searchParams.get('status') ?? '';
        const sort = url.searchParams.get('sort') ?? 'registered_asc';
        const orders = {
          registered_asc: 'a.registered IS NULL, a.registered ASC, u.rowid ASC',
          registered_desc: 'a.registered IS NULL, a.registered DESC, u.rowid DESC',
          activity: 'last_active IS NULL, last_active DESC, a.registered IS NULL, a.registered ASC, u.rowid ASC',
        };
        if (!Object.hasOwn(orders, sort)) throw fail('排序方式无效');
        const where = `WHERE instr(u.email || coalesce((SELECT phone||real_name FROM account_profiles WHERE user_id=u.id),''),?)>0 AND (?='' OR (?='active' AND m.suspended=0 AND m.expires>?) OR (?='expired' AND coalesce(m.expires,0)<=? AND coalesce(m.suspended,0)=0) OR (?='suspended' AND m.suspended=1))`;
        const args = [q,filter,filter,clock(),filter,clock(),filter];
        return send(200,{serverTime:clock(),sort,rows:db.prepare(`SELECT u.id,u.email,(SELECT phone FROM account_profiles WHERE user_id=u.id) phone,(SELECT real_name FROM account_profiles WHERE user_id=u.id) realName,m.expires,coalesce(m.suspended,0) suspended,a.registered,a.last_login,s.revision,length(CAST(s.payload AS BLOB)) bytes,a.snapshot_updated,NULLIF(max(coalesce(a.last_login,0),coalesce(a.snapshot_updated,0)),0) last_active FROM users u LEFT JOIN memberships m ON m.user_id=u.id LEFT JOIN user_activity a ON a.user_id=u.id LEFT JOIN snapshots s ON s.user_id=u.id ${where} ORDER BY ${orders[sort]} LIMIT 50 OFFSET ?`).all(...args,offset),total:db.prepare(`SELECT count(*) n FROM users u LEFT JOIN memberships m ON m.user_id=u.id ${where}`).get(...args).n});
      }
      if (path === '/admin/api/history' && req.method === 'GET') return send(200,{rows:db.prepare('SELECT kind,code_id,created,old_expires,new_expires,note FROM membership_events WHERE user_id=? ORDER BY created DESC LIMIT 50 OFFSET ?').all(url.searchParams.get('id')??'',offset)});
      if (path === '/admin/api/codes' && req.method === 'GET') return send(200,{rows:db.prepare('SELECT c.id,c.days,c.note,c.created,c.revoked,c.redeemed_at,coalesce((SELECT real_name||char(32,47,32)||phone FROM account_profiles WHERE user_id=u.id),u.email) redeemed_by FROM activation_codes c LEFT JOIN users u ON u.id=c.redeemed_by ORDER BY c.created DESC,c.id LIMIT 50 OFFSET ?').all(offset),total:db.prepare('SELECT count(*) n FROM activation_codes').get().n});
      if (path === '/admin/api/audit' && req.method === 'GET') return send(200,{rows:db.prepare('SELECT actor,action,target,note,created FROM admin_audit ORDER BY created DESC,rowid DESC LIMIT 50 OFFSET ?').all(offset),total:db.prepare('SELECT count(*) n FROM admin_audit').get().n});
      if (['/admin/api/suspend','/admin/api/resume','/admin/api/revoke-sessions','/admin/api/revoke-code','/admin/api/issue'].includes(path) && req.method === 'POST') {
        const input = await body();
        if (typeof input.note !== 'string' || !input.note.trim() || input.note.length > 200) throw fail('请填写1至200字操作原因或批次备注');
        const action = path.split('/').at(-1);
        // Map helper transactions to savepoints so changes and audit commit together.
        const facade = { prepare: sql => db.prepare(sql), exec: sql => db.exec(sql === 'BEGIN IMMEDIATE' ? 'SAVEPOINT admin_operation' : sql === 'COMMIT' ? 'RELEASE admin_operation' : sql === 'ROLLBACK' ? 'ROLLBACK TO admin_operation; RELEASE admin_operation' : sql) };
        db.exec('BEGIN IMMEDIATE');
        try {
          let result = {ok:true};
          if (action === 'issue') result = {codes:issueCodes(facade,{days:input.days,count:input.count,note:input.note,now:clock()})};
          else if (action === 'revoke-code') { if (typeof input.id !== 'string') throw fail('授权码ID无效'); revokeCode(facade,input.id,clock()); }
          else {
            if (typeof input.email !== 'string' || !db.prepare('SELECT id FROM users WHERE email=?').get(input.email)) throw fail('用户不存在');
            if (action === 'revoke-sessions') db.prepare('DELETE FROM sessions WHERE user_id=(SELECT id FROM users WHERE email=?)').run(input.email);
            else setSuspended(facade,input.email,action==='suspend',input.note,clock());
          }
          audit(session.username,action,input.email??input.id??`${input.days}天 × ${input.count}`,input.note);
          db.exec('COMMIT'); return send(200,result);
        } catch(e) { db.exec('ROLLBACK'); throw e; }
      }
      throw fail('接口不存在',404);
    } catch(e) { send(e.status ?? 500,{message:e.status ? e.message : '后台服务暂时不可用'}); }
  };
}
