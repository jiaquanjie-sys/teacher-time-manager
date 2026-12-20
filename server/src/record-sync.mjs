import { createHash, randomUUID } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { DatabaseSync } from 'node:sqlite';
import { assertTrialRewardLinks } from './data-transfers.mjs';
import { installPayrollDevices, isPayrollPrimary } from './payroll-device.mjs';
import { compareField, ProtocolError } from './protocol-session.mjs';
import { groupDecisionDate } from './salary-ledger-core.mjs';
import { assertInstitutionWrite } from './institution-deletion.mjs';
import { syncSchema } from './sync-schema.mjs';
import { installSalaryLedger, recomputeSalary, salaryDue, serverOwnedTables, diagnose, settleSalary, confirmSalaryCorrection,
  salaryLedgerState, openSuggestions } from './salary-ledger.mjs';

const contract = JSON.parse(readFileSync(new URL('./data-pack-tables.json', import.meta.url)));
const packRelations = JSON.parse(readFileSync(new URL('./data-pack-relations.json', import.meta.url)));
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
const failure = (message, status=400, code) => Object.assign(new Error(message), {status, ...(code ? {code} : {})});
const canonical = v => Array.isArray(v) ? v.map(canonical) : v && typeof v === 'object'
  ? Object.fromEntries(Object.keys(v).sort().map(k => [k, canonical(v[k])])) : v;
export const encode = v => JSON.stringify(canonical(v));
const hash = v => createHash('sha256').update(encode(v)).digest('hex');
function alternateOperationInput(input, kind) {
  if (kind === 'complete' && input?.record) {
    return {generation: input.generation, operationId: input.operationId, records: [input.record]};
  }
  if (kind === 'push' && Array.isArray(input?.records) && input.records.length === 1 && input.cleanup == null
      && input.records[0]?.table === 'tutoring_sessions' && input.records[0]?.row?.status === 'completed') {
    return {generation: input.generation, operationId: input.operationId, record: input.records[0]};
  }
  return null;
}
function receiptMatches(receipt, input, kind) {
  if (receipt.digest === hash(input)) return true;
  const alternate = alternateOperationInput(input, kind);
  return alternate != null && receipt.digest === hash(alternate);
}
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
    CREATE TABLE IF NOT EXISTS sync_records(user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,table_name TEXT NOT NULL,record_key TEXT NOT NULL,version INTEGER NOT NULL,payload TEXT,field_stamps TEXT,PRIMARY KEY(user_id,table_name,record_key));
    CREATE TABLE IF NOT EXISTS sync_receipts(user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,operation_id TEXT NOT NULL,digest TEXT NOT NULL,result TEXT NOT NULL,PRIMARY KEY(user_id,operation_id));
    CREATE TABLE IF NOT EXISTS sync_changes(user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,cursor INTEGER NOT NULL,payload TEXT NOT NULL,PRIMARY KEY(user_id,cursor));
    CREATE TABLE IF NOT EXISTS field_change_audit(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      user_id TEXT NOT NULL,
      operation_id TEXT NOT NULL,
      table_name TEXT NOT NULL,
      record_key TEXT NOT NULL,
      field_name TEXT NOT NULL,
      before_value TEXT,
      after_value TEXT,
      device_class TEXT NOT NULL,
      updated_at INTEGER NOT NULL,
      received_at INTEGER NOT NULL,
      reason TEXT NOT NULL
    );
  `);
  const recordColumns = db.prepare('PRAGMA table_info(sync_records)').all().map(column => column.name);
  if (!recordColumns.includes('field_stamps')) db.exec('ALTER TABLE sync_records ADD COLUMN field_stamps TEXT');
  installSalaryLedger(db);
  installPayrollDevices(db);
}
// Salary recomputation options per database: tests inject a clock or limiter, or turn it off.
const salaryOptions = new WeakMap();
export function configureSalaryLedger(db, options) { salaryOptions.set(db, {...(salaryOptions.get(db) ?? {}), ...options}); }
const salaryConfig = db => ({enabled: true, authority: 'client', clock: Date.now, ...(salaryOptions.get(db) ?? {})});
const serverCalculates = db => salaryConfig(db).authority === 'server';
const transaction = (db, action) => {
  db.exec('BEGIN IMMEDIATE');
  try { const result = action(); db.exec('COMMIT'); return result; }
  catch (e) { db.exec('ROLLBACK'); throw e; }
};
function account(db, id, generation) {
  const state = db.prepare('SELECT * FROM sync_accounts WHERE user_id=?').get(id);
  if (!state || state.generation !== generation) throw failure('同步基准已变化，请重新连接并保留待提交资料', 409, 'E_GENERATION');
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
        db.prepare('INSERT INTO sync_records(user_id,table_name,record_key,version,payload) VALUES(?,?,?,?,?)').run(id,table,recordKey(table,row),1,encode(sharedRow(table,row)));
      }
      const curriculum=pack?.files?.['lesson-feedback-curriculum.json'];
      if(curriculum) db.prepare('INSERT INTO sync_records(user_id,table_name,record_key,version,payload) VALUES(?,?,?,?,?)').run(id,'sync_resources','["lesson-feedback-curriculum.json"]',1,encode({name:'lesson-feedback-curriculum.json',content:JSON.stringify(curriculum)}));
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
  if (!Number.isSafeInteger(input.cursor) || input.cursor < 0 || input.cursor > state.cursor) throw failure('同步游标无效，需要恢复基准',409,'E_CURSOR');
  // Deferred recomputation and due period locks run lazily when a device next syncs.
  const config = salaryConfig(db);
  if (config.enabled && serverCalculates(db)) {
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
  const snapshot = db.prepare('SELECT revision FROM snapshots WHERE user_id=?').get(id);
  // keys/columns/schema let incremental clients refresh capture without a full bootstrap.
  // Older clients ignore these fields.
  return {generation:state.generation,cursor:rows.at(-1)?.cursor ?? input.cursor,
    hasMore:(rows.at(-1)?.cursor ?? input.cursor)<state.cursor,
    revision:snapshot?.revision ?? 0,
    keys:Object.fromEntries(Object.entries(syncKeys).filter(([t]) => view.knows(t))),
    schema:view.schema,
    columns:Object.fromEntries(Object.entries(syncColumns).filter(([t]) => view.knows(t)).map(([t,cs]) => [t, view.visibleColumns(t,cs)])),
    changes:rows.map(r=>{const change=JSON.parse(r.payload);return {cursor:r.cursor,...change,records:visible(view,change.records)};})};
}
export function completeLesson(db,id,input,now,deviceClass=null,view=current,writerId=null,deviceId=null) {
  if (typeof input?.operationId !== 'string' || !/^[a-zA-Z0-9_-]{16,100}$/.test(input.operationId)
      || input.record?.table !== 'tutoring_sessions' || input.record?.row?.status !== 'completed') {
    throw failure('记课操作格式无效');
  }
  return transaction(db, () => {
    const state = account(db,id,input.generation);
    const digest = hash(input);
    const receipt = db.prepare('SELECT * FROM sync_receipts WHERE user_id=? AND operation_id=?').get(id,input.operationId);
    if (receipt) {
      if (!receiptMatches(receipt, input, 'complete')) throw failure('重复操作内容不一致',409,'E_OPERATION_REUSED');
      return reply(view,JSON.parse(receipt.result));
    }
    const {conflicts, accepted} = acceptRecords(db,id,[input.record],view,deviceClass,writerId,deviceId);
    if (conflicts.length) throw new ProtocolError(409, '云端资料已变化，本次记课没有保存', 'E_LESSON_CONFLICT');
    const {cursor,revision} = writeChange(db,id,state,accepted,input.operationId,now,view.schema);
    const salary = afterAccepted(db,id,now,accepted,{settleCompleted:true});
    if (salary?.status === 'deferred') throw new ProtocolError(409, '记课金额暂时无法确认，本次记课没有保存', 'E_LESSON_UNPRICED');
    const result = {generation:state.generation,cursor,revision,records:accepted,operationId:input.operationId};
    if (salary) result.salary = salary;
    db.prepare('INSERT INTO sync_receipts VALUES(?,?,?,?)').run(id,input.operationId,digest,JSON.stringify(result));
    db.prepare('INSERT INTO user_activity(user_id,snapshot_updated) VALUES(?,?) ON CONFLICT(user_id) DO UPDATE SET snapshot_updated=excluded.snapshot_updated').run(id,now);
    return reply(view,result);
  });
}
function cleanupReport(cleanup) {
  if (!cleanup || typeof cleanup !== 'object' || Array.isArray(cleanup)) return null;
  const report = {};
  for (const kind of ['removed', 'detached']) {
    const counts = cleanup[kind];
    if (!counts || typeof counts !== 'object' || Array.isArray(counts)) continue;
    const kept = Object.fromEntries(Object.entries(counts).filter(([, n]) => Number.isSafeInteger(n) && n > 0));
    if (Object.keys(kept).length) report[kind] = kept;
  }
  return Object.keys(report).length ? report : null;
}
function cleanupOnly(input) {
  return Array.isArray(input?.records) && input.records.length === 0 && cleanupReport(input.cleanup) != null;
}
export function pushSync(db,id,input,now,view=current,deviceClass=null,writerId=null,deviceId=null) {
  const maintenance = cleanupOnly(input);
  if (typeof input.operationId !== 'string' || !/^[a-zA-Z0-9_-]{16,100}$/.test(input.operationId)
      || !Array.isArray(input.records) || (!maintenance && !input.records.length) || input.records.length > 10000) throw failure('同步操作格式无效');
  return transaction(db, () => {
    const state = account(db,id,input.generation);
    const digest = hash(input);
    const receipt = db.prepare('SELECT * FROM sync_receipts WHERE user_id=? AND operation_id=?').get(id,input.operationId);
    if (receipt) {
      if (!receiptMatches(receipt, input, 'push')) throw failure('重复操作内容不一致',409,'E_OPERATION_REUSED');
      return reply(view,JSON.parse(receipt.result));
    }
    if (maintenance) {
      const report = cleanupReport(input.cleanup);
      const oldSnapshot = db.prepare('SELECT * FROM snapshots WHERE user_id=?').get(id);
      const pack = oldSnapshot ? JSON.parse(oldSnapshot.payload) : {format:'teacher-time-manager-datapack',version:2,schemaVersion:contract.schemaVersion,tables:{},files:{}};
      pack.cleanup = report;
      const revision = (oldSnapshot?.revision ?? 0) + 1;
      if (oldSnapshot) db.prepare('INSERT OR REPLACE INTO snapshot_history VALUES(?,?,?)').run(id, oldSnapshot.revision, oldSnapshot.payload);
      db.prepare('INSERT INTO snapshots VALUES(?,?,?) ON CONFLICT(user_id) DO UPDATE SET revision=excluded.revision,payload=excluded.payload').run(id, revision, JSON.stringify(pack));
      db.prepare('DELETE FROM snapshot_history WHERE user_id=? AND revision<?').run(id, revision - 4);
      try {
        db.prepare('INSERT INTO data_cleanup_events VALUES(?,?,?,?,?)').run(randomUUID(), id, revision, JSON.stringify(report), now);
      } catch {}
      const result = {generation:state.generation,cursor:state.cursor,revision,records:[],operationId:input.operationId,cleanup:report};
      db.prepare('INSERT INTO sync_receipts VALUES(?,?,?,?)').run(id,input.operationId,digest,JSON.stringify(result));
      db.prepare('INSERT INTO user_activity(user_id,snapshot_updated) VALUES(?,?) ON CONFLICT(user_id) DO UPDATE SET snapshot_updated=excluded.snapshot_updated').run(id,now);
      return reply(view, result);
    }
    const {conflicts, accepted, derived, skipped} = acceptRecords(db,id,input.records,view,deviceClass,writerId,deviceId);
    if (conflicts.length) return reply(view,{conflicts,generation:state.generation});
    if (derived.length) diagnose(db,id,'client_derived_rows',{operationId:input.operationId,records:derived},now);
    if (skipped.length) diagnose(db,id,'payroll_skipped',{operationId:input.operationId,records:skipped},now);
    if (!accepted.length) {
      const current = db.prepare('SELECT revision FROM snapshots WHERE user_id=?').get(id)?.revision ?? 0;
      const result = {generation:state.generation,cursor:state.cursor,revision:current,records:[],operationId:input.operationId,salary:{status:'pending_primary'}};
      if (skipped.length) result.payrollSkipped = skipped;
      db.prepare('INSERT INTO sync_receipts VALUES(?,?,?,?)').run(id,input.operationId,digest,JSON.stringify(result));
      return reply(view,result);
    }
    const {cursor,revision} = writeChange(db,id,state,accepted,input.operationId,now,view.schema);
    const result = {generation:state.generation,cursor,revision,records:accepted,operationId:input.operationId};
    if (skipped.length) result.payrollSkipped = skipped;
    const salary = afterAccepted(db,id,now,accepted);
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
const fieldGroups = [
  ['start', 'end'],
  ['scheduled_at', 'actual_start', 'actual_end'],
];

export function mergeStampedFields(storedRow, sent, storedStampsJson, incomingStamps, deviceClass, writerId, confirmedVersion = false) {
  if (deviceClass !== 'pc' && deviceClass !== 'phone') {
    throw new ProtocolError(400, '无法确认设备类别', 'E_DEVICE_CLASS');
  }
  if (typeof writerId !== 'string' || !writerId) {
    throw new ProtocolError(400, '无法确认修改来源', 'E_WRITER');
  }
  const storedStamps = storedStampsJson ? JSON.parse(storedStampsJson) : {};
  const next = storedRow ? { ...storedRow } : { ...sent };
  const stamps = { ...storedStamps };
  const changes = [];
  for (const [field, stamp] of Object.entries(incomingStamps)) {
    if (!stamp || !Number.isSafeInteger(stamp.updatedAt)) {
      throw new ProtocolError(400, '缺少字段修改时间', 'E_FIELD_STAMP');
    }
    const incoming = { value: sent?.[field], updatedAt: stamp.updatedAt, deviceClass, writerId };
    const previous = stamps[field];
    if (!previous) {
      next[field] = incoming.value;
      stamps[field] = { updatedAt: incoming.updatedAt, deviceClass, writerId };
      changes.push({ field, before: null, after: incoming.value, deviceClass, updatedAt: incoming.updatedAt, reason: 'first' });
      continue;
    }
    if (encode(storedRow ? storedRow[field] : undefined) === encode(incoming.value)
        && previous.updatedAt === incoming.updatedAt) {
      next[field] = storedRow ? storedRow[field] : incoming.value;
      continue;
    }
    const winner = compareField(
      { value: storedRow ? storedRow[field] : undefined, updatedAt: previous.updatedAt, deviceClass: previous.deviceClass, writerId: previous.writerId },
      incoming,
    );
    next[field] = winner.value;
    stamps[field] = { updatedAt: winner.updatedAt, deviceClass: winner.deviceClass, writerId: winner.writerId };
    const before = storedRow ? storedRow[field] : null;
    if (before !== winner.value) {
      const reason = winner.updatedAt === previous.updatedAt && winner.deviceClass === 'pc' && previous.deviceClass !== 'pc'
        ? 'pc_tie'
        : winner.updatedAt > previous.updatedAt ? 'newer' : 'kept';
      changes.push({ field, before, after: winner.value, deviceClass: winner.deviceClass, updatedAt: winner.updatedAt, reason });
    }
  }
  if (confirmedVersion && storedRow && sent) {
    for (const group of fieldGroups) {
      if (!group.some(name => Object.prototype.hasOwnProperty.call(incomingStamps, name))) continue;
      const incomingTimes = group
        .filter(name => Object.prototype.hasOwnProperty.call(incomingStamps, name))
        .map(name => incomingStamps[name].updatedAt);
      const groupMax = Math.max(...incomingTimes);
      const untouched = group.filter(name => !Object.prototype.hasOwnProperty.call(incomingStamps, name));
      const confirmed = untouched.every(name => Object.prototype.hasOwnProperty.call(sent, name)
        && encode(sent[name]) === encode(storedRow[name]));
      if (!confirmed) continue;
      for (const name of untouched) {
        const previous = stamps[name];
        stamps[name] = {
          updatedAt: previous ? Math.max(groupMax, previous.updatedAt) : groupMax,
          deviceClass,
          writerId,
        };
      }
    }
  }
  for (const group of fieldGroups) {
    if (!group.some(name => Object.prototype.hasOwnProperty.call(incomingStamps, name))) continue;
    const present = group.map(name => stamps[name]).filter(Boolean);
    if (present.length < 2) continue;
    if (present.some(item => item.writerId !== present[0].writerId)) {
      throw new ProtocolError(409, '开始和结束时间不能拆开合并', 'E_FIELD_GROUP');
    }
  }
  return { row: next, stamps, changes };
}
function closedGroupWrite(table, incoming, old) {
  if (!incoming) return false;
  if (table === 'salary_group_membership_events' && incoming.action === 'join') {
    return typeof incoming.effective_from !== 'string' || incoming.effective_from > groupDecisionDate;
  }
  if (table === 'salary_calculation_groups' && (!old || old.payload == null)) {
    const created = typeof incoming.created_at === 'string' ? incoming.created_at.slice(0, 10) : '';
    return !created || created > groupDecisionDate;
  }
  return false;
}
function acceptRecords(db,id,records,view,deviceClass=null,writerId=null,deviceId=null) {
    if (!Array.isArray(records) || !records.length || records.length > 10000) throw failure('同步操作格式无效');
    const seen = new Set(), conflicts = [], accepted = [], derived = [], skipped = [];
    const batchSessions = new Set(records.filter(item => item?.table === 'tutoring_sessions' && item.row?.id).map(item => item.row.id));
    for (const item of records) {
      if (!syncTables.includes(item.table) || typeof item.key !== 'string' || !Number.isSafeInteger(item.baseVersion) || item.baseVersion < 0
          || (item.row !== null && (typeof item.row !== 'object' || Array.isArray(item.row) || recordKey(item.table,item.row) !== item.key))) throw failure('同步记录格式无效');
      // An older client whose database a newer release migrated may capture tables
      // and columns outside its view; they are dropped, never rejected or stored.
      if (!view.knows(item.table)) continue;
      // Salary amounts are derived on the server (D33); what a client sends is kept for diagnosis only.
      if (serverOwnedTables.has(item.table) && !isPayrollPrimary(db,id,deviceId)) {
        derived.push({table:item.table,key:item.key});
        skipped.push({table:item.table,key:item.key,reason:'not_primary'});
        continue;
      }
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
      let incoming = sent && row ? {...row,...sent} : sent;
      let stamps = null;
      let changes = [];
      if (sent && item.stamps && typeof item.stamps === 'object' && !Array.isArray(item.stamps)) {
        try {
          const merged = mergeStampedFields(row, sent, old?.field_stamps ?? null, item.stamps, deviceClass, writerId, item.baseVersion === version);
          incoming = merged.row;
          stamps = merged.stamps;
          changes = merged.changes;
        } catch (error) {
          if (error instanceof ProtocolError && (error.code === 'E_FIELD_TIE' || error.code === 'E_FIELD_GROUP')) {
            conflicts.push({table:item.table,key:item.key,version,row,code:error.code});
            continue;
          }
          throw error;
        }
      }
      // A stored tombstone is the server's deletion. A missing row is a new
      // record. A later row must not restore a tombstone, even when the client
      // has adopted that version as its base.
      if (old && old.payload == null && sent != null) {
        conflicts.push({table:item.table,key:item.key,version,row:null});
        continue;
      }
      if (version !== item.baseVersion && encode(row) !== encode(incoming)) conflicts.push({table:item.table,key:item.key,version,row});
      else if (closedGroupWrite(item.table, incoming, old)) {
        conflicts.push({table:item.table,key:item.key,version,row,code:'E_GROUP_CLOSED'});
      }
      else {
        const sessionReason = completedSessionWriteReason(db, id, item, incoming, row, accepted);
        if (sessionReason) {
          conflicts.push({table:item.table,key:item.key,version,row,code:sessionReason});
          continue;
        }
        const payrollReason = payrollWriteReason(db, id, item, incoming, row, batchSessions);
        if (payrollReason) {
          skipped.push({table:item.table,key:item.key,reason:payrollReason});
          continue;
        }
        assertInstitutionWrite(db, id, item.table, incoming, !old || old.payload == null, row);
        accepted.push({table:item.table,key:item.key,version:encode(row)===encode(incoming)?version:version+1,row:incoming,stamps,changes});
      }
    }
    return {conflicts, accepted, derived, skipped};
}
const completedPricingFields = [
  'class_id', 'institution_id', 'duration_minutes', 'lesson_type',
  'actual_start', 'actual_end', 'scheduled_at', 'completion_snapshot',
  'occurrence_key', 'pricing_order_key', 'trial_kind',
];
function completedOccurrenceKey(row) {
  const key = row?.occurrence_key;
  return typeof key === 'string' && key.trim() !== '' ? key : null;
}
function completedOccurrenceOwner(db, userId, occurrenceKey, exceptId) {
  return db.prepare(`SELECT payload FROM sync_records WHERE user_id=? AND table_name='tutoring_sessions' AND payload IS NOT NULL
    AND json_extract(payload,'$.status')='completed'
    AND json_extract(payload,'$.occurrence_key')=?
    AND json_extract(payload,'$.id')<>? LIMIT 1`).get(userId, occurrenceKey, exceptId ?? '');
}
function completedSessionWriteReason(db, userId, item, incoming, stored, accepted) {
  if (item.table !== 'tutoring_sessions' || incoming == null) return null;
  if (stored?.status === 'completed' && incoming.status === 'completed') {
    for (const field of completedPricingFields) {
      if (encode(stored[field] ?? null) !== encode(incoming[field] ?? null)) return 'E_COMPLETED_LOCKED';
    }
  }
  if (incoming.status !== 'completed') return null;
  const occurrenceKey = completedOccurrenceKey(incoming);
  if (!occurrenceKey) return null;
  const owner = completedOccurrenceOwner(db, userId, occurrenceKey, incoming.id);
  if (owner) return 'E_OCCURRENCE_TAKEN';
  if (accepted.some(row => row.table === 'tutoring_sessions' && row.row?.status === 'completed'
      && completedOccurrenceKey(row.row) === occurrenceKey && row.row.id !== incoming.id)) {
    return 'E_OCCURRENCE_TAKEN';
  }
  return null;
}
function payrollWriteReason(db, userId, item, incoming, stored, batchSessions) {
  if (!serverOwnedTables.has(item.table)) return null;
  if (incoming == null) return 'append_only';
  if (item.table === 'salary_ledger_entries') {
    if (!Number.isSafeInteger(incoming.amount_fen)) return 'amount';
    if (typeof incoming.source_id !== 'string' || incoming.source_id.trim() === '') return 'source';
    if (incoming.source_type === 'session' && !batchSessions.has(incoming.source_id) && !sessionStored(db, userId, incoming.source_id)) return 'source';
    if (stored && stored.status === 'settled' && (stored.amount_fen !== incoming.amount_fen || stored.id !== incoming.id)) return 'sealed';
    if (incoming.period_key && periodSealed(db, userId, incoming.scope_id, incoming.period_key) && (!stored || stored.amount_fen !== incoming.amount_fen)) return 'sealed';
  }
  if (item.table === 'salary_period_records' && stored && (stored.status === 'locked' || stored.status === 'settled')
      && (stored.amount_fen !== incoming.amount_fen || stored.status !== incoming.status)) return 'sealed';
  return null;
}
function sessionStored(db, userId, sessionId) {
  return !!db.prepare(`SELECT 1 FROM sync_records WHERE user_id=? AND table_name='tutoring_sessions' AND payload IS NOT NULL AND json_extract(payload,'$.id')=?`).get(userId, sessionId);
}
function periodSealed(db, userId, scopeId, periodKey) {
  return !!db.prepare(`SELECT 1 FROM sync_records WHERE user_id=? AND table_name='salary_period_records' AND payload IS NOT NULL
    AND json_extract(payload,'$.scope_id')=? AND json_extract(payload,'$.period_key')=?
    AND json_extract(payload,'$.status') IN ('locked','settled')`).get(userId, scopeId, periodKey);
}
// Recompute rules-mode salary after accepted source data, inside the push
// transaction. A failure never rejects the source data: it is rolled back to
// the savepoint, recorded, and retried on the next sync.
function afterAccepted(db,id,now,accepted=[],{settleCompleted=false}={}) {
  const config = salaryConfig(db);
  if (!config.enabled) return null;
  if (!serverCalculates(db)) return {status:'pending_primary'};
  db.exec('SAVEPOINT salary_recompute');
  try {
    const settleSessionIds = settleCompleted
      ? new Set(accepted.filter(item => item.table === 'tutoring_sessions' && item.row?.status === 'completed').map(item => item.row.id))
      : new Set();
    const done = recomputeSalary(db,id,{now,commit:serverCommit(db,id,now),limiter:config.limiter,settleSessionIds});
    const completed = accepted.filter(item => item.table === 'tutoring_sessions' && item.row?.status === 'completed');
    if (done?.deferred && completed.length) {
      throw new ProtocolError(409, '记课金额暂时无法确认，本次记课没有保存', 'E_LESSON_UNPRICED');
    }
    const completedIds = done?.deferred ? [] : completed.map(item => item.row.id);
    const blocked = new Set((done?.blocked ?? []).map(item => item.sessionId));
    const fatal = new Set(['E_RULE_UNAVAILABLE', 'E_REVISION_MISSING', 'E_REVISION_CONFLICT']);
    const confirmed = db.prepare(`SELECT 1 FROM sync_records WHERE user_id=? AND table_name='salary_ledger_entries' AND payload IS NOT NULL
      AND json_extract(payload,'$.source_type')='session' AND json_extract(payload,'$.source_id')=?
      AND json_extract(payload,'$.entry_kind')='normal' LIMIT 1`);
    if (completedIds.some(sessionId => (blocked.has(sessionId)
        || (done?.problems ?? []).some(problem => problem.sessionId === sessionId && fatal.has(problem.code)))
        && !confirmed.get(id, sessionId))) {
      throw new ProtocolError(409, '记课金额暂时无法确认，本次记课没有保存', 'E_LESSON_UNPRICED');
    }
    db.exec('RELEASE salary_recompute');
    if (!done) return null;
    return done.deferred ? {status:'deferred'} : {status:'confirmed',revision:done.revision,resultHash:done.resultHash};
  } catch (error) {
    db.exec('ROLLBACK TO salary_recompute');
    db.exec('RELEASE salary_recompute');
    const completesSession = accepted.some(item => item.table === 'tutoring_sessions' && item.row?.status === 'completed');
    if (completesSession) throw new ProtocolError(409, '记课金额暂时无法确认，本次记课没有保存', 'E_LESSON_UNPRICED');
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
    assertChangedRows(pack, accepted);
    assertChangeRelations(pack, accepted);
    const normalized = pack;
    const revision=(oldSnapshot?.revision ?? 0)+1;
    const cursor = db.prepare('SELECT cursor FROM sync_accounts WHERE user_id=?').get(id).cursor+1;
    for (const item of accepted) db.prepare(`INSERT INTO sync_records(user_id,table_name,record_key,version,payload,field_stamps) VALUES(?,?,?,?,?,?)
      ON CONFLICT(user_id,table_name,record_key) DO UPDATE SET version=excluded.version,payload=excluded.payload,field_stamps=COALESCE(excluded.field_stamps,sync_records.field_stamps)`)
      .run(id,item.table,item.key,item.version,item.row===null?null:encode(item.row),item.stamps?JSON.stringify(item.stamps):null);
    const audit = db.prepare(`INSERT INTO field_change_audit(
      user_id, operation_id, table_name, record_key, field_name, before_value, after_value,
      device_class, updated_at, received_at, reason) VALUES (?,?,?,?,?,?,?,?,?,?,?)`);
    for (const item of accepted) {
      for (const change of item.changes ?? []) {
        audit.run(id, operationId, item.table, item.key, change.field,
          change.before == null ? null : JSON.stringify(change.before),
          change.after == null ? null : JSON.stringify(change.after),
          change.deviceClass, change.updatedAt, now, change.reason);
      }
    }
    if(oldSnapshot) db.prepare('INSERT OR REPLACE INTO snapshot_history VALUES(?,?,?)').run(id,oldSnapshot.revision,oldSnapshot.payload);
    db.prepare('INSERT INTO snapshots VALUES(?,?,?) ON CONFLICT(user_id) DO UPDATE SET revision=excluded.revision,payload=excluded.payload').run(id,revision,JSON.stringify(normalized));
    db.prepare('DELETE FROM snapshot_history WHERE user_id=? AND revision<?').run(id,revision-4);
    db.prepare('UPDATE sync_accounts SET cursor=? WHERE user_id=?').run(cursor,id);
    db.prepare('INSERT INTO sync_changes VALUES(?,?,?)').run(id,cursor,JSON.stringify({records:accepted,operationId,...extra}));
    return {cursor,revision};
}
function assertChangedRows(pack, accepted) {
  for (const item of accepted) {
    if (item.table === 'sync_resources') continue;
    const allowed = syncColumns[item.table];
    if (!allowed) throw failure('数据包包含不支持的数据表');
    if (item.row == null) continue;
    if (Object.keys(item.row).some(key => !allowed.includes(key))) throw failure('数据包包含不支持的字段');
  }
  if (accepted.some(item => item.table === 'trial_lessons' || item.table === 'salary_rewards' || item.table === 'tutoring_sessions')) {
    assertTrialRewardLinks(pack);
  }
}
function assertChangeRelations(pack, accepted) {
  const deleted = new Map();
  for (const item of accepted) {
    if (item.row != null) continue;
    let key;
    try { key = JSON.parse(item.key); } catch { continue; }
    if (!Array.isArray(key) || key.length !== 1) continue;
    const ids = deleted.get(item.table) ?? new Set();
    ids.add(key[0]);
    deleted.set(item.table, ids);
  }
  const links = [...packRelations.required, ...packRelations.optional];
  for (const [child, column, parent] of links) {
    const gone = deleted.get(parent);
    if (!gone?.size) continue;
    for (const row of pack.tables[child] ?? []) {
      const value = row?.[column];
      if (value != null && value !== '' && gone.has(value)) {
        throw failure('关联资料不完整，操作已保留，请先处理依赖资料', 422);
      }
    }
  }
  for (const item of accepted) {
    if (item.row == null) continue;
    for (const [child, column, parent] of links) {
      if (child !== item.table) continue;
      const value = item.row[column];
      if (value == null || value === '') continue;
      const parents = pack.tables[parent] ?? [];
      if (!parents.some(row => row?.id === value)) throw failure('关联资料不完整，操作已保留，请先处理依赖资料', 422);
    }
  }
}

// Salary settlement and correction requests (routes are wired in server.mjs).
// The server recomputes from authoritative data; a client never submits an amount.
export function settleSalaryRecord(db,id,input,now) {
  if (!serverCalculates(db)) throw failure('请在计薪主设备上确认发放', 409);
  return transaction(db, () => settleSalary(db,id,input,{now,commit:serverCommit(db,id,now)}));
}
export function confirmSalaryAdjustment(db,id,input,now) {
  if (!serverCalculates(db)) throw failure('请在计薪主设备上确认发放', 409);
  return transaction(db, () => confirmSalaryCorrection(db,id,input,{now,commit:serverCommit(db,id,now)}));
}
// Optional periodic sweep: applies due period locks and deferred recomputation for
// every account. Lazy execution on push and pull already guarantees that no device
// sees or edits a period after its lock date before the lock is applied.
export function runDueSalaryWork(db,now) {
  if (!serverCalculates(db)) return 0;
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
