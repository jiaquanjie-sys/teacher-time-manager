import { randomUUID, createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { DatabaseSync } from 'node:sqlite';
import {cleanRelations} from './data-integrity.mjs';
const schema=readFileSync(new URL('./data-pack-schema.sql',import.meta.url),'utf8');
const contract=JSON.parse(readFileSync(new URL('./data-pack-tables.json',import.meta.url),'utf8'));
const fail = (message, status=400) => Object.assign(new Error(message), {status});
const blank = value => value == null || String(value).trim() === '';

/** Block half-written trial and reward rows. Never match them by name, time, or amount. */
export function assertTrialRewardLinks(pack) {
  const sessions = pack.tables?.tutoring_sessions ?? [];
  const trials = pack.tables?.trial_lessons ?? [];
  const rewards = pack.tables?.salary_rewards ?? [];
  const sessionIds = new Set(sessions.map(row => row.id));
  const linked = new Set();
  for (const row of trials) {
    if (blank(row.session_id) || !sessionIds.has(row.session_id)) {
      throw fail('试听明细无法按课次来源关联', 422);
    }
    if (linked.has(row.session_id)) throw fail('同一课次存在重复试听明细', 422);
    linked.add(row.session_id);
  }
  const rewardSources = new Set();
  for (const row of rewards) {
    if (blank(row.source_session_id)) continue;
    if (!sessionIds.has(row.source_session_id)) throw fail('奖励明细无法按课次来源关联', 422);
    if (rewardSources.has(row.source_session_id)) throw fail('同一课次存在重复奖励明细', 422);
    rewardSources.add(row.source_session_id);
  }
  if (Number.isInteger(pack.schemaVersion) && pack.schemaVersion >= 53) {
    for (const session of sessions) {
      if (session.lesson_type === 'trial' && blank(session.class_id) && !linked.has(session.id)) {
        throw fail('无班级试听缺少明细，不能只同步课次', 422);
      }
    }
  }
}
export function installTransfers(db) {
  db.exec(`CREATE TABLE IF NOT EXISTS data_requests(id TEXT PRIMARY KEY,user_id TEXT NOT NULL REFERENCES users(id),kind TEXT NOT NULL,status TEXT NOT NULL DEFAULT 'pending',reason TEXT NOT NULL,note TEXT NOT NULL DEFAULT '',created INTEGER NOT NULL,reviewed INTEGER,revision INTEGER,payload TEXT);
    CREATE TABLE IF NOT EXISTS legacy_migrations(source TEXT PRIMARY KEY,user_id TEXT NOT NULL REFERENCES users(id),revision INTEGER NOT NULL,created INTEGER NOT NULL,original_payload TEXT NOT NULL);
    CREATE UNIQUE INDEX IF NOT EXISTS legacy_migration_once_per_account ON legacy_migrations(user_id);
    CREATE TABLE IF NOT EXISTS data_cleanup_events(id TEXT PRIMARY KEY,user_id TEXT NOT NULL REFERENCES users(id),revision INTEGER NOT NULL,report TEXT NOT NULL,created INTEGER NOT NULL);`);
}
export function validatePack(pack) {
  if (pack?.format !== 'teacher-time-manager-datapack' || pack.version !== 2 || !pack.tables || typeof pack.tables !== 'object' || Array.isArray(pack.tables) || !pack.files || typeof pack.files !== 'object' || Array.isArray(pack.files)) throw fail('资料格式不正确');
  for(const rows of Object.values(pack.tables)) if(!Array.isArray(rows)||rows.some(row=>!row||typeof row!=='object'||Array.isArray(row))) throw fail('资料记录格式不正确');
  if(pack.schemaVersion!=null && (!Number.isInteger(pack.schemaVersion)||pack.schemaVersion>contract.schemaVersion)) throw fail('数据包需要更新的软件版本');
  assertTrialRewardLinks(pack);
  const probe=new DatabaseSync(':memory:');
  const normalized=structuredClone(pack);
  const positions=new Map(),removed=new Map();
  try {
    probe.exec(schema);
    probe.exec('PRAGMA foreign_keys=OFF');
    // The probe only validates; orphan cleanup may remove guarded salary history rows.
    probe.exec('UPDATE salary_write_guard SET maintenance=1');
    for(const table of Object.keys(pack.tables)) {
      if(!contract.tables.includes(table)) throw fail('数据包包含不支持的数据表');
    }
    for(const table of contract.tables) probe.exec(`DELETE FROM "${table}"`);
    for(const table of contract.tables) {
      if(!pack.tables[table]) continue;
      const columns=new Set(probe.prepare(`PRAGMA table_info("${table}")`).all().map(c=>c.name));
      positions.set(table,new Map());removed.set(table,new Set());
      for(const [index,row] of pack.tables[table].entries()) {
        const keys=Object.keys(row);
        if(keys.some(key=>!columns.has(key))) throw fail('数据包包含不支持的字段');
        if(!keys.length) throw fail('数据包包含空记录');
        const values=keys.map(key=>{
          const v=row[key];
          if(typeof v==='boolean') return v?1:0;
          if(v&&typeof v==='object') {
            if(v.type==='bytes') {
              if(typeof v.hex!=='string'||!/^(?:[a-f0-9]{2})*$/i.test(v.hex)) throw fail('二进制资料格式错误');
              return Buffer.from(v.hex,'hex');
            }
            return JSON.stringify(v);
          }
          return v;
        });
        const result=probe.prepare(`INSERT INTO "${table}" (${keys.map(key=>`"${key}"`).join(',')}) VALUES (${keys.map(()=>'?').join(',')})`).run(...values);
        positions.get(table).set(Number(result.lastInsertRowid),index);
      }
    }
    const report=cleanRelations(probe,
      (table,rowid)=>{const index=positions.get(table)?.get(rowid);if(index!=null)removed.get(table).add(index);},
      (table,rowid,column)=>{const index=positions.get(table)?.get(rowid);if(index!=null)normalized.tables[table][index][column]=null;});
    for(const [table,indices] of removed)normalized.tables[table]=normalized.tables[table].filter((_,index)=>!indices.has(index));
    for(const kind of ['removed','detached'])for(const [table,count] of Object.entries(pack.cleanup?.[kind]??{})) {
      if(contract.tables.includes(table)&&Number.isSafeInteger(count)&&count>0&&count<10000000)report[kind][table]=(report[kind][table]??0)+count;
    }
    delete normalized.cleanup;
    if(Object.values(report).some(items=>Object.keys(items).length))normalized.cleanup=report;
    for(const [name,item] of Object.entries(pack.files)) {
      if(name!=='lesson-feedback-curriculum.json' && !/^skins\/[A-Za-z0-9_.-]+\.(png|jpg|jpeg|webp)$/i.test(name)) throw fail('附件路径无效');
      if(typeof item?.base64!=='string'||typeof item.sha256!=='string') throw fail('附件格式无效');
      const bytes=Buffer.from(item.base64,'base64');
      if(bytes.toString('base64')!==item.base64 || createHash('sha256').update(bytes).digest('hex')!==item.sha256) throw fail('附件校验失败');
    }
  } catch(error) {if(error.status) throw error;throw fail('数据包约束校验失败，请检查内容和版本');}
  finally {probe.close();}
  return JSON.stringify(normalized);
}
export function replaceSnapshot(db,id,revision,pack,now,view=null) {
  if (db.prepare("SELECT 1 FROM sqlite_master WHERE type='table' AND name='sync_accounts'").get()
      && db.prepare('SELECT 1 FROM sync_accounts WHERE user_id=?').get(id)) {
    throw fail('此账号已启用逐条同步，请更新软件后通过新版导入资料；旧版整库写入已暂停', 409);
  }
  if(!Number.isSafeInteger(revision)||revision<0) throw fail('资料版本无效');
  const old=db.prepare('SELECT * FROM snapshots WHERE user_id=?').get(id);
  if(view) pack=view.restore(view.strip(pack),old?JSON.parse(old.payload):null);
  const payload=validatePack(pack);
  if((old?.revision??0)!==revision) throw fail('云端资料已变化，请刷新后重新处理',409);
  if(old) db.prepare('INSERT OR REPLACE INTO snapshot_history VALUES(?,?,?)').run(id,old.revision,old.payload);
  db.prepare('INSERT INTO snapshots VALUES(?,?,?) ON CONFLICT(user_id) DO UPDATE SET revision=excluded.revision,payload=excluded.payload').run(id,revision+1,payload);
  db.prepare('DELETE FROM snapshot_history WHERE user_id=? AND revision<?').run(id,revision-4);
  db.prepare('INSERT INTO user_activity(user_id,snapshot_updated) VALUES(?,?) ON CONFLICT(user_id) DO UPDATE SET snapshot_updated=excluded.snapshot_updated').run(id,now);
  const cleanup=JSON.parse(payload).cleanup;
  if(cleanup)db.prepare('INSERT INTO data_cleanup_events VALUES(?,?,?,?,?)').run(randomUUID(),id,revision+1,JSON.stringify(cleanup),now);
  return revision+1;
}
export function requestTransfer(db,id,input,now) {
  if(!['import','export'].includes(input.kind)||typeof input.reason!=='string'||!input.reason.trim()||input.reason.length>500) throw fail('请选择导入或导出，并填写申请原因（最多500字）');
  if(db.prepare("SELECT 1 FROM data_requests WHERE user_id=? AND kind=? AND status='pending'").get(id,input.kind)) throw fail('已有同类申请待审核',409);
  const requestId=randomUUID();
  db.prepare('INSERT INTO data_requests(id,user_id,kind,reason,created) VALUES(?,?,?,?,?)').run(requestId,id,input.kind,input.reason.trim(),now);
  return {id:requestId};
}
export function listTransfers(db,id) {
  return db.prepare('SELECT id,kind,status,reason,note,created,reviewed,revision FROM data_requests WHERE user_id=? ORDER BY created DESC LIMIT 100').all(id);
}
export function approveTransfer(db,input,now,audit=()=>{}) {
  if(typeof input.note!=='string'||!input.note.trim()||input.note.length>500||typeof input.approve!=='boolean') throw fail('请填写审核说明');
  db.exec('BEGIN IMMEDIATE');
  try {
    const row=db.prepare('SELECT * FROM data_requests WHERE id=?').get(input.id);
    if(!row||row.status!=='pending') throw fail('申请不存在或已经处理',409);
    let revision=null,payload=null;
    if(input.approve) {
      if(row.kind==='export') {
        const snapshot=db.prepare('SELECT * FROM snapshots WHERE user_id=?').get(row.user_id);
        if(!snapshot) throw fail('用户尚无云端资料',409);
        revision=snapshot.revision;payload=snapshot.payload;
      } else {
        revision=replaceSnapshot(db,row.user_id,input.revision,input.pack,now);
      }
    }
    db.prepare('UPDATE data_requests SET status=?,note=?,reviewed=?,revision=?,payload=? WHERE id=?').run(input.approve?'approved':'rejected',input.note.trim(),now,revision,payload,row.id);
    audit();
    db.exec('COMMIT');return {ok:true,revision};
  } catch(error) { db.exec('ROLLBACK');throw error; }
}
