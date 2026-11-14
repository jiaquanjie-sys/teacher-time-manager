import { createHash, randomUUID } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { DatabaseSync } from 'node:sqlite';
import { validatePack } from './data-transfers.mjs';
import { syncSchema } from './sync-schema.mjs';
import { installSalaryLedger, recomputeSalary, salaryDue, serverOwnedTables, diagnose, settleSalary, confirmSalaryCorrection,
  salaryLedgerState, openSuggestions } from './salary-ledger.mjs';

const contract = JSON.parse(readFileSync(new URL('./data-pack-tables.json', import.meta.url)));
const localPreferences = new Set(['llm_settings_json','network_clock_offset_ms','network_clock_synced_at','holiday_calendar_checked_date','holiday_calendar_synced_at','home_sidebar_collapsed']);
const probe = new DatabaseSync(':memory:');
probe.exec(readFileSync(new URL('./data-pack-schema.sql', import.meta.url), 'utf8'));
// Delivery jobs and public holiday caches belong to the device, not the account.
export const syncTables = contract.tables.filter(t => !['notification_jobs', 'public_calendar_holidays'].includes(t));
export const syncKeys = Object.fromEntries(syncTables.map(t => [t,
  probe.prepare(`PRAGMA table_info("${t}")`).all().filter(c => c.pk).sort((a,b) => a.pk-b.pk).map(c => c.name)]));
const syncColumns = Object.fromEntries(syncTables.map(t => [t, probe.prepare(`PRAGMA table_info("${t}")`).all().map(c => c.name)
  .filter(c => t !== 'user_preferences' || !localPreferences.has(c))]));
probe.close();
syncTables.push('sync_resources');
syncKeys.sync_resources=['name'];
syncColumns.sync_resources=['name','content'];
const failure = (message, status=400) => Object.assign(new Error(message), {status});
const canonical = v => Array.isArray(v) ? v.map(canonical) : v && typeof v === 'object'
  ? Object.fromEntries(Object.keys(v).sort().map(k => [k, canonical(v[k])])) : v;
export const encode = v => JSON.stringify(canonical(v));
const hash = v => createHash('sha256').update(encode(v)).digest('hex');
function sharedRow(table,row) {
  return table==='user_preferences' ? Object.fromEntries(Object.entries(row).filter(([k])=>!localPreferences.has(k))) : row;
}
export function recordKey(table, row) {
  const keys = syncKeys[table];
  if (!keys?.length || !row || keys.some(k => row[k] == null)) throw failure('同步记录标识无效');
  return JSON.stringify(keys.map(k => row[k]));
}

export function installRecordSync(db) {
  db.exec(`
    CREATE TABLE IF NOT EXISTS sync_accounts(user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,generation TEXT NOT NULL,cursor INTEGER NOT NULL DEFAULT 0);
    CREATE TABLE IF NOT EXISTS sync_records(user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,table_name TEXT NOT NULL,record_key TEXT NOT NULL,version INTEGER NOT NULL,payload TEXT,PRIMARY KEY(user_id,table_name,record_key));
    CREATE TABLE IF NOT EXISTS sync_receipts(user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,operation_id TEXT NOT NULL,digest TEXT NOT NULL,result TEXT NOT NULL,PRIMARY KEY(user_id,operation_id));
    CREATE TABLE IF NOT EXISTS sync_changes(user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,cursor INTEGER NOT NULL,payload TEXT NOT NULL,PRIMARY KEY(user_id,cursor));
  `);
  installSalaryLedger(db);
}
// Salary recomputation options per database: tests inject a clock or limiter, or turn it off.
const salaryOptions = new WeakMap();
export function configureSalaryLedger(db, options) { salaryOptions.set(db, {...(salaryOptions.get(db) ?? {}), ...options}); }
const salaryConfig = db => ({enabled: true, clock: Date.now, ...(salaryOptions.get(db) ?? {})});
const transaction = (db, action) => {
  db.exec('BEGIN IMMEDIATE');
  try { const result = action(); db.exec('COMMIT'); return result; }
  catch (e) { db.exec('ROLLBACK'); throw e; }
};
function account(db, id, generation) {
  const state = db.prepare('SELECT * FROM sync_accounts WHERE user_id=?').get(id);
  if (!state || state.generation !== generation) throw failure('同步基准已变化，请重新连接并保留待提交资料', 409);
  return state;
}
function records(db, id) {
  return db.prepare('SELECT table_name,record_key,version,payload FROM sync_records WHERE user_id=? ORDER BY table_name,record_key').all(id)
    .map(r => ({table:r.table_name,key:r.record_key,version:r.version,row:r.payload == null ? null : JSON.parse(r.payload)}));
}
const current = syncSchema.view(syncSchema.current);
const visible = (view, items) => items.filter(i => view.knows(i.table)).map(i => ({...i,row:view.row(i.table,i.row)}));
const reply = (view, result) => result.conflicts ? {...result,conflicts:visible(view,result.conflicts)} : {...result,records:visible(view,result.records)};
export function bootstrapSync(db, id, input, view=current) {
  return transaction(db, () => {
    let state = db.prepare('SELECT * FROM sync_accounts WHERE user_id=?').get(id);
    const snapshot = db.prepare('SELECT * FROM snapshots WHERE user_id=?').get(id);
    if (!state) {
      if (input.revision !== (snapshot?.revision ?? 0)) throw failure('首次同步基准已变化，请重新核对资料', 409);
      const generation = randomUUID();
      db.prepare('INSERT INTO sync_accounts VALUES(?,?,0)').run(id,generation);
      const pack = snapshot ? JSON.parse(snapshot.payload) : null;
      for (const table of syncTables) for (const row of pack?.tables?.[table] ?? []) {
        db.prepare('INSERT INTO sync_records VALUES(?,?,?,?,?)').run(id,table,recordKey(table,row),1,encode(sharedRow(table,row)));
      }
      const curriculum=pack?.files?.['lesson-feedback-curriculum.json'];
      if(curriculum) db.prepare('INSERT INTO sync_records VALUES(?,?,?,?,?)').run(id,'sync_resources','["lesson-feedback-curriculum.json"]',1,encode({name:'lesson-feedback-curriculum.json',content:JSON.stringify(curriculum)}));
      state = {generation,cursor:0};
    }
    const baseRevision=input.baseRevision ?? input.revision;
    const historical = baseRevision === (snapshot?.revision ?? 0) ? snapshot?.payload
      : db.prepare('SELECT payload FROM snapshot_history WHERE user_id=? AND revision=?').get(id,baseRevision ?? -1)?.payload;
    return {generation:state.generation,cursor:state.cursor,revision:snapshot?.revision ?? 0,basePack:historical?view.pack(JSON.parse(historical)):(!snapshot?{tables:{}}:null),
      records:visible(view,records(db,id)),pack:snapshot ? view.pack(JSON.parse(snapshot.payload)) : null,
      keys:Object.fromEntries(Object.entries(syncKeys).filter(([t]) => view.knows(t))),
      // Clients capture only these columns, so they never push what this view rejects.
      schema:view.schema,
      columns:Object.fromEntries(Object.entries(syncColumns).filter(([t]) => view.knows(t)).map(([t,cs]) => [t, view.visibleColumns(t,cs)]))};
  });
}
export function pullSync(db,id,input,view=current) {
  let state = account(db,id,input.generation);
  if (!Number.isSafeInteger(input.cursor) || input.cursor < 0 || input.cursor > state.cursor) throw failure('同步游标无效，需要恢复基准',409);
  // Deferred recomputation and due period locks run lazily when a device next syncs.
  const config = salaryConfig(db);
  if (config.enabled) {
    const now = config.clock();
    try {
      if (salaryDue(db,id,now)) {
        transaction(db, () => recomputeSalary(db,id,{now,commit:serverCommit(db,id,now),limiter:config.limiter}));
        state = account(db,id,input.generation);
      }
    } catch (error) { diagnose(db,id,'recompute_failed',{stage:'pull',message:String(error?.message ?? error)},now); }
  }
  // A change entry is an entire atomic group: pagination never splits it.
  const rows = db.prepare('SELECT cursor,payload FROM sync_changes WHERE user_id=? AND cursor>? ORDER BY cursor LIMIT 30').all(id,input.cursor);
  return {generation:state.generation,cursor:rows.at(-1)?.cursor ?? input.cursor,
    hasMore:(rows.at(-1)?.cursor ?? input.cursor)<state.cursor,
    changes:rows.map(r=>{const change=JSON.parse(r.payload);return {cursor:r.cursor,...change,records:visible(view,change.records)};})};
}
export function pushSync(db,id,input,now,view=current) {
  if (typeof input.operationId !== 'string' || !/^[a-zA-Z0-9_-]{16,100}$/.test(input.operationId)
      || !Array.isArray(input.records) || !input.records.length || input.records.length > 10000) throw failure('同步操作格式无效');
  return transaction(db, () => {
    const state = account(db,id,input.generation);
    const digest = hash(input);
    const receipt = db.prepare('SELECT * FROM sync_receipts WHERE user_id=? AND operation_id=?').get(id,input.operationId);
    if (receipt) {
      if (receipt.digest !== digest) throw failure('重复操作内容不一致',409);
      return reply(view,JSON.parse(receipt.result));
    }
    const {conflicts, accepted, derived} = acceptRecords(db,id,input.records,view);
    if (conflicts.length) return reply(view,{conflicts,generation:state.generation});
    if (derived.length) diagnose(db,id,'client_derived_rows',{operationId:input.operationId,records:derived},now);
    const {cursor,revision} = writeChange(db,id,state,accepted,input.operationId,now,view.schema);
    const result = {generation:state.generation,cursor,revision,records:accepted,operationId:input.operationId};
    const salary = afterAccepted(db,id,now);
    if (salary) result.salary = salary;
    db.prepare('INSERT INTO sync_receipts VALUES(?,?,?,?)').run(id,input.operationId,digest,JSON.stringify(result));
    db.prepare('INSERT INTO user_activity(user_id,snapshot_updated) VALUES(?,?) ON CONFLICT(user_id) DO UPDATE SET snapshot_updated=excluded.snapshot_updated').run(id,now);
    return reply(view,result);
  });
}
/**
 * 规则框架切换（任务 11）：在调用方的服务端事务里按推送规则接收迁移记录（同样做版本冲突检查与字段级保留），
 * 写成一个以迁移操作 ID 标记的变更组，随后复算薪资。[prepare] 在写入前拿到将分配的资料修订号，可改写记录
 * （例如写入服务器确认的修订号）。有冲突时抛 409，不写入任何内容。
 */
export function commitMigrationRecords(db,id,{generation,records,operationId},now,view=current,prepare) {
  const state = account(db,id,generation);
  const {conflicts, accepted, derived} = acceptRecords(db,id,records,view);
  if (derived.length) throw failure('迁移操作不能提交服务器计算的薪资记录');
  if (conflicts.length) throw Object.assign(failure('云端资料已变化，请同步后重新运行迁移助手',409),{code:'E_MIGRATION_CONFLICT',conflicts:visible(view,conflicts)});
  const nextRevision = (db.prepare('SELECT revision FROM snapshots WHERE user_id=?').get(id)?.revision ?? 0)+1;
  prepare?.(accepted,nextRevision);
  const {cursor,revision} = writeChange(db,id,state,accepted,operationId,now,view.schema,{migrationOperationId:operationId});
  const result = {generation:state.generation,cursor,revision,records:accepted,operationId};
  const salary = afterAccepted(db,id,now);
  if (salary) result.salary = salary;
  db.prepare('INSERT INTO user_activity(user_id,snapshot_updated) VALUES(?,?) ON CONFLICT(user_id) DO UPDATE SET snapshot_updated=excluded.snapshot_updated').run(id,now);
  return {result:reply(view,result),raw:result};
}
export const migrationReply = (view,result) => reply(view,result);
export const syncTransaction = transaction;
function acceptRecords(db,id,records,view) {
    if (!Array.isArray(records) || !records.length || records.length > 10000) throw failure('同步操作格式无效');
    const seen = new Set(), conflicts = [], accepted = [], derived = [];
    for (const item of records) {
      if (!syncTables.includes(item.table) || typeof item.key !== 'string' || !Number.isSafeInteger(item.baseVersion) || item.baseVersion < 0
          || (item.row !== null && (typeof item.row !== 'object' || Array.isArray(item.row) || recordKey(item.table,item.row) !== item.key))) throw failure('同步记录格式无效');
      // An older client whose database a newer release migrated may capture tables
      // and columns outside its view; they are dropped, never rejected or stored.
      if (!view.knows(item.table)) continue;
      // Salary amounts are derived on the server (D33); what a client sends is kept for diagnosis only.
      if (serverOwnedTables.has(item.table)) { derived.push({table:item.table,key:item.key}); continue; }
      const sent = view.row(item.table,item.row);
      if(sent && encode(sharedRow(item.table,sent))!==encode(sent)) throw failure('本机设置不能通过资料同步提交');
      if(item.table==='sync_resources' && (item.key!=='["lesson-feedback-curriculum.json"]' || (sent && typeof sent.content!=='string'))) throw failure('附件同步格式无效');
      const identity = `${item.table}:${item.key}`;
      if (seen.has(identity)) throw failure('一次操作不可重复包含同一记录');
      seen.add(identity);
      const old = db.prepare('SELECT * FROM sync_records WHERE user_id=? AND table_name=? AND record_key=?').get(id,item.table,item.key);
      const row = old?.payload == null ? null : JSON.parse(old.payload);
      const version = old?.version ?? 0;
      // A column the client did not send is one it does not know (older schema,
      // stale capture trigger, or dropped above); keep the stored value.
      const incoming = sent && row ? {...row,...sent} : sent;
      if (version !== item.baseVersion && encode(row) !== encode(incoming)) conflicts.push({table:item.table,key:item.key,version,row});
      else accepted.push({table:item.table,key:item.key,version:encode(row)===encode(incoming)?version:version+1,row:incoming});
    }
    return {conflicts, accepted, derived};
}
// Recompute rules-mode salary after accepted source data, inside the push
// transaction. A failure never rejects the source data: it is rolled back to
// the savepoint, recorded, and retried on the next sync.
function afterAccepted(db,id,now) {
  const config = salaryConfig(db);
  if (!config.enabled) return null;
  db.exec('SAVEPOINT salary_recompute');
  try {
    const done = recomputeSalary(db,id,{now,commit:serverCommit(db,id,now),limiter:config.limiter});
    db.exec('RELEASE salary_recompute');
    if (!done) return null;
    return done.deferred ? {status:'deferred'} : {status:'confirmed',revision:done.revision,resultHash:done.resultHash};
  } catch (error) {
    db.exec('ROLLBACK TO salary_recompute');
    db.exec('RELEASE salary_recompute');
    db.prepare('INSERT INTO salary_ledger_state(user_id,pending,updated) VALUES(?,1,?) ON CONFLICT(user_id) DO UPDATE SET pending=1,updated=excluded.updated').run(id,now);
    diagnose(db,id,'recompute_failed',{stage:'push',message:String(error?.message ?? error)},now);
    return {status:'deferred'};
  }
}
// Server-originated records: written as one change group that every device pulls.
function serverCommit(db,id,now) {
  return (writes,extra={},beforeWrite) => {
    const state = db.prepare('SELECT * FROM sync_accounts WHERE user_id=?').get(id);
    if (!state) throw failure('请先启用逐条同步后再确认薪资',409);
    const revision = (db.prepare('SELECT revision FROM snapshots WHERE user_id=?').get(id)?.revision ?? 0)+1;
    beforeWrite?.(revision);
    const byKey = new Map();
    for (const w of writes) byKey.set(`${w.table}:${recordKey(w.table,w.row)}`,w);
    const items = [];
    for (const w of byKey.values()) {
      const key = recordKey(w.table,w.row);
      const old = db.prepare('SELECT version,payload FROM sync_records WHERE user_id=? AND table_name=? AND record_key=?').get(id,w.table,key);
      if (old?.payload != null && old.payload === encode(w.row)) continue;
      items.push({table:w.table,key,version:(old?.version ?? 0)+1,row:w.row});
    }
    if (!items.length) return revision-1;
    return writeChange(db,id,state,items,`server-salary-${randomUUID()}`,now,syncSchema.current,extra).revision;
  };
}
function writeChange(db,id,state,accepted,operationId,now,schema,extra={}) {
    const oldSnapshot = db.prepare('SELECT * FROM snapshots WHERE user_id=?').get(id);
    const pack = oldSnapshot ? JSON.parse(oldSnapshot.payload) : {format:'teacher-time-manager-datapack',version:2,schemaVersion:contract.schemaVersion,tables:{},files:{}};
    for (const item of accepted) {
      if(item.table==='sync_resources') {
        if(item.row===null) delete pack.files['lesson-feedback-curriculum.json'];
        else {
          try {pack.files['lesson-feedback-curriculum.json']=JSON.parse(item.row.content);} catch {throw failure('附件格式无效');}
        }
        continue;
      }
      const rows = pack.tables[item.table] ?? [];
      pack.tables[item.table] = rows.filter(row=>recordKey(item.table,row)!==item.key);
      if (item.row !== null) pack.tables[item.table].push(item.row);
    }
    // The snapshot label follows the newest structure that wrote into it, so a
    // restore never mistakes framework data for a pre-framework pack.
    if (!(pack.schemaVersion >= schema)) pack.schemaVersion = schema;
    // Incremental writes must not silently remove unresolved relationships.
    delete pack.cleanup;
    const normalized = JSON.parse(validatePack(pack));
    if (normalized.cleanup) throw failure('关联资料不完整，操作已保留，请先处理依赖资料',422);
    const revision=(oldSnapshot?.revision ?? 0)+1;
    const cursor = db.prepare('SELECT cursor FROM sync_accounts WHERE user_id=?').get(id).cursor+1;
    for (const item of accepted) db.prepare('INSERT INTO sync_records VALUES(?,?,?,?,?) ON CONFLICT(user_id,table_name,record_key) DO UPDATE SET version=excluded.version,payload=excluded.payload')
      .run(id,item.table,item.key,item.version,item.row===null?null:encode(item.row));
    if(oldSnapshot) db.prepare('INSERT OR REPLACE INTO snapshot_history VALUES(?,?,?)').run(id,oldSnapshot.revision,oldSnapshot.payload);
    db.prepare('INSERT INTO snapshots VALUES(?,?,?) ON CONFLICT(user_id) DO UPDATE SET revision=excluded.revision,payload=excluded.payload').run(id,revision,JSON.stringify(normalized));
    db.prepare('DELETE FROM snapshot_history WHERE user_id=? AND revision<?').run(id,revision-4);
    db.prepare('UPDATE sync_accounts SET cursor=? WHERE user_id=?').run(cursor,id);
    db.prepare('INSERT INTO sync_changes VALUES(?,?,?)').run(id,cursor,JSON.stringify({records:accepted,operationId,...extra}));
    return {cursor,revision};
}

// Salary settlement and correction requests (routes are wired in server.mjs).
// The server recomputes from authoritative data; a client never submits an amount.
export function settleSalaryRecord(db,id,input,now) {
  return transaction(db, () => settleSalary(db,id,input,{now,commit:serverCommit(db,id,now)}));
}
export function confirmSalaryAdjustment(db,id,input,now) {
  return transaction(db, () => confirmSalaryCorrection(db,id,input,{now,commit:serverCommit(db,id,now)}));
}
// Optional periodic sweep: applies due period locks and deferred recomputation for
// every account. Lazy execution on push and pull already guarantees that no device
// sees or edits a period after its lock date before the lock is applied.
export function runDueSalaryWork(db,now) {
  let done = 0;
  for (const {user_id:id} of db.prepare('SELECT user_id FROM salary_ledger_state WHERE pending=1 OR next_lock_due IS NOT NULL').all()) {
    try {
      if (!salaryDue(db,id,now) || !db.prepare('SELECT 1 FROM sync_accounts WHERE user_id=?').get(id)) continue;
      transaction(db, () => recomputeSalary(db,id,{now,commit:serverCommit(db,id,now),limiter:salaryConfig(db).limiter}));
      done++;
    } catch (error) { diagnose(db,id,'recompute_failed',{stage:'sweep',message:String(error?.message ?? error)},now); }
  }
  return done;
}
export function salaryLedgerStatus(db,id) {
  return {state:salaryLedgerState(db,id),suggestions:openSuggestions(db,id)};
}
