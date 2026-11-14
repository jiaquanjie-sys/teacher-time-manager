import { randomUUID, createHash } from 'node:crypto';
import { mkdirSync, writeFileSync, readFileSync, existsSync, renameSync } from 'node:fs';
import { join } from 'node:path';
import { commitMigrationRecords, migrationReply, syncTransaction, encode, recordKey } from './record-sync.mjs';
import { activeEntries, lockedPeriods } from './salary-ledger.mjs';
import { localParts, accountTimezone } from './salary-ledger-core.mjs';

// 规则框架迁移（方案第十五节第三、五、八部分；任务 11）：
// - 账号迁移状态是同步表 rule_migration_state 中 id='account' 的记录，其同步版本号就是 compare-and-set 的依据；
// - 每个账号同一时间只能有一个「准备中」的迁移操作，服务器生成 migration_operation_id，后发起的电脑不能覆盖；
// - 提交在一个服务端事务中写入迁移记录、复算薪资账本并确认状态；同一操作重试返回同一回执，不重复记账。

export const INITIAL_EFFECTIVE_DATE = '2026-11-01';
export const MIGRATION_PROTOCOL = 1;
const OPEN_TTL = 2 * 3600000;
const STATE_KEY = recordKey('rule_migration_state', {id: 'account'});
// 迁移只改这些源数据表；薪资账本、权益等由服务器复算写入（D33）。
const MIGRATION_TABLES = new Set(['salary_institutions', 'salary_institution_grade_rates', 'tutoring_classes', 'tutoring_sessions',
  'institution_rule_revisions', 'institution_rule_effective_events', 'rule_migration_state', 'rule_migration_backup', 'student_institution_events',
  'user_rule_packages', 'custom_field_definitions', 'salary_group_rule_effective_events']);
// 回退（任务 12）由客户端用旧代码重算，旧薪资记录随回退一起提交。
const ROLLBACK_TABLES = new Set([...MIGRATION_TABLES, 'salary_records']);
const KINDS = ['switch', 'legacy_import', 'rollback', 'rebind', 'forced_switch'];
const SWITCH_KINDS = new Set(['switch', 'legacy_import', 'rebind', 'forced_switch']);
const RESULTS = new Set(['consistent', 'different', 'error', 'switched', 'rolled_back', 'partial_rollback']);
export const ROLLBACK_REASON = '回退到旧算法';
export const RESWITCH_REASON = '再次切换到新框架';
// 回退时追加的旧算法调整记录：来源为 migration，明细固定为 legacy_rollback，再次切换时据此冲销。
const ROLLBACK_LINE = 'legacy_rollback';
const REMIND_DAYS = 30;
const failure = (message, status = 400, code) => Object.assign(new Error(message), {status, ...(code ? {code} : {})});
const sha = value => createHash('sha256').update(value).digest('hex');
const token = (value, name) => {
  if (typeof value !== 'string' || !/^[a-zA-Z0-9_-]{16,100}$/.test(value)) throw failure(`${name}无效`);
  return value;
};

const operationsTable = name => `CREATE TABLE ${name}(
      operation_id TEXT PRIMARY KEY,
      user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      kind TEXT NOT NULL CHECK(kind IN (${KINDS.map(k => `'${k}'`).join(',')})),
      idempotency_key TEXT NOT NULL,
      device TEXT NOT NULL DEFAULT '',
      status TEXT NOT NULL CHECK(status IN ('prepared','committed','abandoned')),
      base_state_version INTEGER NOT NULL,
      digest TEXT,
      receipt TEXT,
      created INTEGER NOT NULL,
      updated INTEGER NOT NULL,
      committed_at INTEGER,
      UNIQUE(user_id,idempotency_key))`;

export function installRuleMigration(db) {
  // 任务 11 建表时只允许 switch / legacy_import：重建一次以接受回退与再次绑定的操作类型。
  const existing = db.prepare("SELECT sql FROM sqlite_master WHERE type='table' AND name='rule_migration_operations'").get();
  if (existing && !existing.sql.includes("'rollback'")) {
    db.exec('BEGIN IMMEDIATE');
    try {
      db.exec(`DROP INDEX IF EXISTS rule_migration_operations_open;
        ALTER TABLE rule_migration_operations RENAME TO rule_migration_operations_v1;
        ${operationsTable('rule_migration_operations')};
        INSERT INTO rule_migration_operations SELECT * FROM rule_migration_operations_v1;
        DROP TABLE rule_migration_operations_v1;`);
      db.exec('COMMIT');
    } catch (error) { db.exec('ROLLBACK'); throw error; }
  }
  db.exec(`
    ${operationsTable('IF NOT EXISTS rule_migration_operations')};
    CREATE UNIQUE INDEX IF NOT EXISTS rule_migration_operations_open ON rule_migration_operations(user_id) WHERE status='prepared';
    CREATE TABLE IF NOT EXISTS rule_framework_settings(
      key TEXT PRIMARY KEY,
      value TEXT NOT NULL,
      updated INTEGER NOT NULL,
      updated_by TEXT NOT NULL);
  `);
}

function accountState(db, userId) {
  const row = db.prepare('SELECT version,payload FROM sync_records WHERE user_id=? AND table_name=? AND record_key=?').get(userId, 'rule_migration_state', STATE_KEY);
  return {version: row?.version ?? 0, row: row?.payload ? JSON.parse(row.payload) : null};
}
const publicOperation = op => op && {operationId: op.operation_id, kind: op.kind, status: op.status, device: op.device,
  created: op.created, committedAt: op.committed_at ?? null};

export function frameworkSettings(db) {
  const rows = Object.fromEntries(db.prepare('SELECT key,value FROM rule_framework_settings').all().map(r => [r.key, r.value]));
  return {compatibilityEndsOn: rows.compatibility_ends_on ?? null};
}

const shiftDays = (date, days) => new Date(Date.parse(`${date}T00:00:00Z`) + days * 86400000).toISOString().slice(0, 10);
function addMonths(date, months) {
  const [y, m, d] = date.split('-').map(Number);
  const target = new Date(Date.UTC(y, m - 1 + months, 1));
  const last = new Date(Date.UTC(target.getUTCFullYear(), target.getUTCMonth() + 1, 0)).getUTCDate();
  return new Date(Date.UTC(target.getUTCFullYear(), target.getUTCMonth(), Math.min(d, last))).toISOString().slice(0, 10);
}

/** 框架在本服务器上线的日期：第一次确认的切换操作。后台据此建议「上线后 3 个月」的兼容期结束日期（D19）。 */
export function frameworkLaunch(db) {
  const first = db.prepare("SELECT min(committed_at) t FROM rule_migration_operations WHERE status='committed'").get()?.t;
  if (first == null) return {launchedOn: null, suggestedCompatibilityEndsOn: null};
  const launchedOn = localParts(new Date(first).toISOString(), 'Asia/Shanghai').date;
  return {launchedOn, suggestedCompatibilityEndsOn: addMonths(launchedOn, 3)};
}

/**
 * 旧算法兼容期（方案 15.6、D19、D24）：结束日期当天仍在兼容期内，次日起结束。按账号时区的当天日期判断；
 * 结束前 30 天起软件内提醒。没有设定结束日期时既不提醒也不结束。
 */
export function compatibilityState(db, userId, now) {
  const {compatibilityEndsOn: endsOn} = frameworkSettings(db);
  const prefs = userId ? db.prepare("SELECT payload FROM sync_records WHERE user_id=? AND table_name='user_preferences' AND payload IS NOT NULL LIMIT 1").get(userId) : null;
  const today = localParts(new Date(now).toISOString(), accountTimezone(prefs ? JSON.parse(prefs.payload) : null)).date;
  if (!endsOn) return {endsOn: null, remindFrom: null, today, reminding: false, ended: false, forcedEffectiveFrom: null};
  const remindFrom = shiftDays(endsOn, -REMIND_DAYS);
  const ended = today > endsOn;
  return {endsOn, remindFrom, today, reminding: !ended && today >= remindFrom, ended, forcedEffectiveFrom: ended ? `${today.slice(0, 7)}-01` : null};
}

export function setFrameworkSettings(db, input, actor, now) {
  const value = input?.compatibilityEndsOn;
  if (value !== null && (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(value) || Number.isNaN(Date.parse(`${value}T00:00:00Z`)))) {
    throw failure('兼容期结束日期格式应为 YYYY-MM-DD');
  }
  if (value !== null && value < INITIAL_EFFECTIVE_DATE) throw failure(`兼容期结束日期不能早于框架生效日 ${INITIAL_EFFECTIVE_DATE}`);
  if (value === null) db.prepare("DELETE FROM rule_framework_settings WHERE key='compatibility_ends_on'").run();
  else db.prepare("INSERT INTO rule_framework_settings VALUES('compatibility_ends_on',?,?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value,updated=excluded.updated,updated_by=excluded.updated_by")
    .run(value, now, actor);
  return frameworkSettings(db);
}

// ------------------------------------------------------------------ 回退的账本处理（方案 15.4、D18、D29）

const storedRows = (db, userId, table) => db.prepare('SELECT payload FROM sync_records WHERE user_id=? AND table_name=? AND payload IS NOT NULL')
  .all(userId, table).map(r => JSON.parse(r.payload));
const lineKey = (sourceType, sourceId, lineId) => `${sourceType}\u0000${sourceId}\u0000${lineId}`;
const idList = (value, name) => {
  if (!Array.isArray(value) || value.some(v => typeof v !== 'string' || !v || v.length > 100)) throw failure(`${name}无效`);
  return new Set(value);
};
function ledgerWriter(ledger, stamp) {
  const {active, counts} = activeEntries(ledger);
  const nextId = key => { const n = (counts.get(key) ?? 0) + 1; counts.set(key, n); return `le:${key.replaceAll('\u0000', ':')}:${n}`; };
  const base = {reverses_entry_id: null, calculation_hash: '', output_hash: '', revision_id: null, status: 'confirmed', settled_at: null,
    server_revision: null, confirmed_at: stamp, created_at: stamp};
  return {
    active,
    reverse: (e, reason) => ({...base, id: nextId(lineKey(e.source_type, e.source_id, e.line_id)), source_type: e.source_type, source_id: e.source_id,
      calculation_scope: e.calculation_scope, scope_id: e.scope_id, period_key: e.period_key ?? null, line_id: e.line_id, entry_kind: 'reversal',
      amount_fen: -e.amount_fen, revision_id: e.revision_id ?? null, reverses_entry_id: e.id, reason}),
    legacy: (scope, scopeId, periodKey, sourceId, fen) => ({...base, id: nextId(lineKey('migration', sourceId, ROLLBACK_LINE)), source_type: 'migration',
      source_id: sourceId, calculation_scope: scope, scope_id: scopeId, period_key: periodKey ?? null, line_id: ROLLBACK_LINE, entry_kind: 'adjustment',
      amount_fen: fen, reason: ROLLBACK_REASON}),
  };
}

/**
 * 回退范围内仍有效、且已结算或所在期间已锁定的新框架账本记录，按「课次 / 权益 / 期间」分组。
 * 这些记录永不删除：用户逐项选择改回旧算法（追加等额冲销 + 旧算法调整）或保持不变（部分回退）。
 */
export function frozenRollbackItems(ledger, periodRecords, institutions, groups) {
  const {active} = activeEntries(ledger);
  const locked = lockedPeriods(periodRecords);
  const items = new Map();
  for (const e of active.values()) {
    if (e.source_type === 'migration') continue;
    const inScope = e.calculation_scope === 'group' ? groups.has(e.scope_id) : institutions.has(e.scope_id);
    const frozen = e.status === 'settled' || (e.period_key != null && locked.has(`${e.scope_id}\u0000${e.period_key}`));
    if (!inScope || !frozen) continue;
    const kind = e.source_type === 'session' || e.source_type === 'obligation' ? e.source_type : 'period';
    const sourceId = kind === 'period' ? `${e.scope_id}|${e.period_key}` : e.source_id;
    const key = `${kind}:${sourceId}`;
    if (!items.has(key)) items.set(key, {kind, sourceId, scope: e.calculation_scope, scopeId: e.scope_id, periodKey: e.period_key ?? null, entries: []});
    items.get(key).entries.push(e);
  }
  return items;
}

function legacyRecordFen(records, stored, sessionId) {
  const pick = r => r?.session_id === sessionId;
  const sent = records.find(r => r.table === 'salary_records' && pick(r.row));
  const row = sent ? sent.row : stored.find(pick);
  if (!row) return 0;
  return Math.round(Number(row.adjusted_amount ?? row.calculated_amount ?? 0) * 100);
}

function planRollbackLedger(db, userId, input, stamp) {
  const spec = input.rollback;
  if (!spec || typeof spec !== 'object' || Array.isArray(spec)) throw failure('回退内容缺少机构与已结算项的选择', 400, 'E_ROLLBACK');
  const institutions = idList(spec.institutions, '回退机构');
  const groups = idList(spec.groups ?? [], '回退计薪组');
  if (!institutions.size) throw failure('请至少选择一个回退的机构', 400, 'E_ROLLBACK');
  if (!Array.isArray(spec.decisions)) throw failure('已结算项的选择无效', 400, 'E_ROLLBACK');
  const records = input.records;
  const sentState = new Map(records.filter(r => r.table === 'rule_migration_state' && r.row?.scope_type === 'institution').map(r => [r.row.scope_id, r.row]));
  const storedState = new Map(storedRows(db, userId, 'rule_migration_state').filter(s => s.scope_type === 'institution').map(s => [s.scope_id, s]));
  const sentInstitutions = new Map(records.filter(r => r.table === 'salary_institutions' && r.row).map(r => [r.row.id, r.row]));
  const storedInstitutions = new Map(storedRows(db, userId, 'salary_institutions').map(i => [i.id, i]));
  for (const id of institutions) {
    if (!['active', 'partial_rollback'].includes(storedState.get(id)?.status)) throw failure(`机构 ${id} 不是由迁移切换到规则包的机构，不能回退`, 400, 'E_ROLLBACK_SCOPE');
    if ((sentInstitutions.get(id) ?? storedInstitutions.get(id))?.calc_mode === 'rules') throw failure(`回退后机构 ${id} 仍为规则模式`, 400, 'E_ROLLBACK_SCOPE');
    if (!['rolled_back', 'partial_rollback'].includes(sentState.get(id)?.status)) throw failure(`缺少机构 ${id} 的回退状态`, 400, 'E_ROLLBACK_STATE');
  }
  const ledger = storedRows(db, userId, 'salary_ledger_entries');
  const items = frozenRollbackItems(ledger, storedRows(db, userId, 'salary_period_records'), institutions, groups);
  const decisions = new Map();
  for (const d of spec.decisions) {
    const key = `${d?.kind}:${d?.sourceId}`;
    if (!items.has(key) || decisions.has(key) || !['revert', 'keep'].includes(d.choice)) throw failure('已结算项的选择与服务器账本不一致，请同步后重新运行回退', 409, 'E_ROLLBACK_STALE');
    if (d.choice === 'revert' && (!Number.isSafeInteger(d.legacyFen) || d.legacyFen < 0)) throw failure('旧算法金额无效', 400, 'E_ROLLBACK');
    decisions.set(key, d);
  }
  if (decisions.size !== items.size) throw failure('还有已结算或已锁定的金额没有选择改回或保留', 409, 'E_ROLLBACK_STALE');
  const writer = ledgerWriter(ledger, stamp);
  const storedSalary = storedRows(db, userId, 'salary_records');
  const writes = [];
  const kept = [];
  const keptScopes = new Set();
  let reverted = 0;
  for (const [key, item] of items) {
    const d = decisions.get(key);
    const fen = item.entries.reduce((s, e) => s + e.amount_fen, 0);
    if (d.choice === 'keep') {
      kept.push({kind: item.kind, sourceId: item.sourceId, scopeId: item.scopeId, periodKey: item.periodKey, fen, entryIds: item.entries.map(e => e.id)});
      keptScopes.add(item.scopeId);
      continue;
    }
    // 课次的旧算法金额以本次一起提交（或已同步）的旧薪资记录为准，不接受另报的金额。
    if (item.kind === 'session' && d.legacyFen !== legacyRecordFen(records, storedSalary, item.sourceId)) {
      throw failure('旧算法金额与提交的旧薪资记录不一致', 400, 'E_ROLLBACK_AMOUNT');
    }
    for (const e of item.entries) writes.push(writer.reverse(e, ROLLBACK_REASON));
    // 权益兑现在旧算法中另记为奖励课（随旧薪资记录提交），这里只冲销。
    if (item.kind !== 'obligation') writes.push(writer.legacy(item.scope, item.scopeId, item.periodKey, item.sourceId, d.legacyFen));
    reverted++;
  }
  // 界面和报告不得把部分回退称为完全回退：保留了新框架金额的机构必须是 partial_rollback。
  const groupKept = [...groups].some(g => keptScopes.has(g));
  for (const id of institutions) {
    const status = sentState.get(id).status;
    if (keptScopes.has(id) && status !== 'partial_rollback') throw failure(`机构 ${id} 保留了新框架的已结算金额，只能标记为部分回退`, 400, 'E_ROLLBACK_STATE');
    if (!keptScopes.has(id) && !groupKept && status === 'partial_rollback') throw failure(`机构 ${id} 没有保留项，应为完全回退`, 400, 'E_ROLLBACK_STATE');
  }
  return {writes, summary: {institutions: [...institutions].sort(), groups: [...groups].sort(), reverted, kept,
    partial: kept.length > 0}};
}

// 再次切换（D14、15.4）：回退时追加的旧算法调整不再成立，追加等额冲销；新框架金额由随后的复算重新入账。
function planReswitchLedger(db, userId, records, stamp) {
  const switching = new Set(records.filter(r => r.table === 'salary_institutions' && r.row?.calc_mode === 'rules').map(r => r.row.id));
  if (!switching.size) return {writes: []};
  const ledger = storedRows(db, userId, 'salary_ledger_entries');
  const writer = ledgerWriter(ledger, stamp);
  const writes = [];
  for (const e of writer.active.values()) {
    if (e.source_type === 'migration' && e.line_id === ROLLBACK_LINE && e.calculation_scope === 'institution' && switching.has(e.scope_id)) {
      writes.push(writer.reverse(e, RESWITCH_REASON));
    }
  }
  return {writes};
}

export function createRuleMigration({db, clock = Date.now, directory}) {
  installRuleMigration(db);
  const backups = join(directory, 'migration-backups');
  const expire = (userId, now) => db.prepare("UPDATE rule_migration_operations SET status='abandoned',updated=? WHERE user_id=? AND status='prepared' AND updated<?")
    .run(now, userId, now - OPEN_TTL);

  return {
    status(userId) {
      const {version, row} = accountState(db, userId);
      const open = db.prepare("SELECT * FROM rule_migration_operations WHERE user_id=? AND status='prepared'").get(userId);
      const last = db.prepare('SELECT * FROM rule_migration_operations WHERE user_id=? ORDER BY created DESC,rowid DESC LIMIT 1').get(userId);
      // 回退与重新切换需要切换时的操作（取迁移前快照）；按时间倒序列出已确认的切换。
      const switches = db.prepare(`SELECT operation_id,kind,committed_at FROM rule_migration_operations WHERE user_id=? AND status='committed'
        AND kind<>'rollback' ORDER BY committed_at DESC,rowid DESC`).all(userId).map(o => ({operationId: o.operation_id, kind: o.kind, committedAt: o.committed_at}));
      return {supported: true, protocol: MIGRATION_PROTOCOL, rollback: true, initialEffectiveDate: INITIAL_EFFECTIVE_DATE, state: row, stateVersion: version,
        openOperation: publicOperation(open), lastOperation: publicOperation(last), switches, ...frameworkSettings(db),
        compatibility: compatibilityState(db, userId, clock())};
    },

    /** 开始一次迁移：比较账号迁移状态版本；已有其他电脑的准备中操作时拒绝（D-15.5 并发只接受第一个）。 */
    begin(userId, input) {
      const key = token(input?.idempotencyKey, '幂等键');
      const kind = input?.kind ?? 'switch';
      if (!KINDS.includes(kind)) throw failure('迁移类型无效');
      if (!Number.isSafeInteger(input?.stateVersion) || input.stateVersion < 0) throw failure('迁移状态版本无效');
      const device = typeof input?.device === 'string' ? input.device.slice(0, 80) : '';
      return syncTransaction(db, () => {
        const now = clock();
        const same = db.prepare('SELECT * FROM rule_migration_operations WHERE user_id=? AND idempotency_key=?').get(userId, key);
        if (same) return {operation: publicOperation(same), stateVersion: same.base_state_version};
        const compat = compatibilityState(db, userId, now);
        if (kind === 'rollback' && compat.ended) throw failure(`旧算法兼容期已于 ${compat.endsOn} 结束，不能再回退到旧算法`, 409, 'E_COMPAT_ENDED');
        if (kind === 'forced_switch' && !compat.ended) throw failure('旧算法兼容期尚未结束，不需要强制切换', 409, 'E_COMPAT_OPEN');
        if (kind === 'rollback' && !['active', 'partial_rollback', 'rolled_back'].includes(accountState(db, userId).row?.status)) {
          throw failure('账号还没有切换到规则包框架，不需要回退', 409, 'E_NOT_SWITCHED');
        }
        expire(userId, now);
        const open = db.prepare("SELECT * FROM rule_migration_operations WHERE user_id=? AND status='prepared'").get(userId);
        if (open) throw failure(`另一台电脑正在运行迁移助手（${open.device || '未命名设备'}），请等它完成或在那台电脑上放弃后再试`, 409, 'E_MIGRATION_BUSY');
        const {version} = accountState(db, userId);
        if (version !== input.stateVersion) throw failure('账号迁移状态已在其他电脑上变化，请同步后重新运行迁移助手', 409, 'E_MIGRATION_STALE');
        const operationId = `mig-${randomUUID()}`;
        db.prepare(`INSERT INTO rule_migration_operations(operation_id,user_id,kind,idempotency_key,device,status,base_state_version,created,updated)
          VALUES(?,?,?,?,?,'prepared',?,?,?)`).run(operationId, userId, kind, key, device, version, now, now);
        return {operation: publicOperation(db.prepare('SELECT * FROM rule_migration_operations WHERE operation_id=?').get(operationId)), stateVersion: version};
      });
    },

    abandon(userId, input) {
      const operationId = token(input?.operationId, '迁移操作');
      const changed = db.prepare("UPDATE rule_migration_operations SET status='abandoned',updated=? WHERE operation_id=? AND user_id=? AND status='prepared'")
        .run(clock(), operationId, userId);
      return {abandoned: changed.changes > 0};
    },

    /**
     * 提交切换：服务器事务中 compare-and-set 账号迁移状态 → 接收迁移记录 → 复算账本 → 确认操作。
     * 同一操作、同一内容的重试直接返回保存的回执；内容不同则拒绝。
     */
    commit(userId, input, view) {
      const operationId = token(input?.operationId, '迁移操作');
      if (!Array.isArray(input?.records) || !input.records.length) throw failure('迁移内容为空');
      const digest = sha(encode({operationId, records: input.records, rollback: input.rollback}));
      return syncTransaction(db, () => {
        const now = clock();
        const op = db.prepare('SELECT * FROM rule_migration_operations WHERE operation_id=? AND user_id=?').get(operationId, userId);
        if (!op) throw failure('迁移操作不存在，请重新运行迁移助手', 404, 'E_MIGRATION_UNKNOWN');
        if (op.status === 'committed') {
          if (op.digest !== digest) throw failure('同一迁移操作的重试内容不一致', 409, 'E_MIGRATION_DIGEST');
          return {...migrationReply(view, JSON.parse(op.receipt)), replayed: true};
        }
        if (op.status !== 'prepared') throw failure('迁移操作已放弃或过期，请重新运行迁移助手', 409, 'E_MIGRATION_ABANDONED');
        const rollback = op.kind === 'rollback';
        const tables = rollback ? ROLLBACK_TABLES : MIGRATION_TABLES;
        for (const r of input.records) if (!tables.has(r?.table)) throw failure(`迁移不能修改 ${String(r?.table)}`);
        const {version} = accountState(db, userId);
        if (version !== op.base_state_version) throw failure('账号迁移状态已变化，请同步后重新运行迁移助手', 409, 'E_MIGRATION_STALE');
        if (rollback) {
          const compat = compatibilityState(db, userId, now);
          if (compat.ended) throw failure(`旧算法兼容期已于 ${compat.endsOn} 结束，不能再回退到旧算法`, 409, 'E_COMPAT_ENDED');
        }
        const allowed = rollback ? ['active', 'rolled_back', 'partial_rollback'] : ['active', 'legacy_retained', 'rolled_back', 'partial_rollback'];
        const state = input.records.find(r => r.table === 'rule_migration_state' && r.key === STATE_KEY);
        if (!state?.row || state.row.migration_operation_id !== operationId || !allowed.includes(state.row.status)
          || (rollback && state.row.operation_kind !== 'rollback')) {
          throw failure('迁移内容缺少本次操作的账号迁移状态', 400, 'E_MIGRATION_STATE');
        }
        for (const r of input.records) {
          if (r.table === 'rule_migration_state' && r.row && r.row.migration_operation_id !== operationId) throw failure('迁移状态记录不属于本次操作');
          if (r.table === 'rule_migration_backup' && r.row && r.row.migration_operation_id !== operationId) throw failure('迁移备份记录不属于本次操作');
        }
        if (!rollback && input.rollback != null) throw failure('切换操作不能附带回退选择');
        const stamp = new Date(now).toISOString();
        const ledger = rollback ? planRollbackLedger(db, userId, input, stamp) : planReswitchLedger(db, userId, input.records, stamp);
        const {result, raw} = commitMigrationRecords(db, userId, {generation: input.generation, records: input.records, operationId}, now, view,
          (accepted, revision) => {
            // 服务器确认的资料修订号写进迁移状态（方案 15.3：服务端事务中确认状态）。
            for (const a of accepted) if (a.table === 'rule_migration_state' && a.row) a.row = {...a.row, server_revision: revision};
            // 回退的冲销与旧算法调整、再次切换时对回退调整的冲销：与迁移记录在同一个变更组里确认（D18、D29）。
            for (const row of ledger.writes) accepted.push({table: 'salary_ledger_entries', key: recordKey('salary_ledger_entries', row), version: 1,
              row: {...row, server_revision: revision}});
          });
        if (ledger.summary) { result.rollback = ledger.summary; raw.rollback = ledger.summary; }
        db.prepare("UPDATE rule_migration_operations SET status='committed',digest=?,receipt=?,updated=?,committed_at=? WHERE operation_id=?")
          .run(digest, JSON.stringify(raw), now, now, operationId);
        return result;
      });
    },

    /** 迁移前快照（客户端加密后上传）：回退必需的数据，换设备后仍可取回。 */
    uploadBackup(userId, input) {
      const operationId = token(input?.operationId, '迁移操作');
      if (typeof input?.data !== 'string' || input.data.length > 22 * 1024 * 1024) throw failure('迁移快照过大或格式无效', 413);
      if (typeof input.keyId !== 'string' || !/^[a-f0-9]{16,64}$/.test(input.keyId)) throw failure('快照密钥标识无效');
      const bytes = Buffer.from(input.data, 'base64');
      const contentHash = sha(bytes);
      if (input.contentHash !== contentHash) throw failure('迁移快照摘要不一致，请重新上传');
      const op = db.prepare('SELECT status FROM rule_migration_operations WHERE operation_id=? AND user_id=?').get(operationId, userId);
      if (!op) throw failure('迁移操作不存在', 404, 'E_MIGRATION_UNKNOWN');
      const existing = db.prepare('SELECT * FROM migration_backup_refs WHERE user_id=? AND migration_operation_id=? AND content_hash=?').get(userId, operationId, contentHash);
      if (existing) return {id: existing.id, contentHash, keyId: existing.key_id};
      const id = randomUUID();
      const objectKey = `${userId}/${id}.bin`;
      const file = join(backups, objectKey);
      mkdirSync(join(backups, userId), {recursive: true});
      writeFileSync(`${file}.part`, bytes);
      renameSync(`${file}.part`, file);
      const now = clock();
      syncTransaction(db, () => {
        db.prepare('INSERT INTO migration_backup_refs(id,user_id,migration_operation_id,object_key,content_hash,key_id,expires_at,created_at) VALUES(?,?,?,?,?,?,NULL,?)')
          .run(id, userId, operationId, objectKey, contentHash, input.keyId, now);
        db.prepare("INSERT INTO migration_backup_access(ref_id,actor,action,created) VALUES(?,?,'upload',?)").run(id, `user:${userId}`, now);
      });
      return {id, contentHash, keyId: input.keyId};
    },

    downloadBackup(userId, operationId) {
      const ref = db.prepare('SELECT * FROM migration_backup_refs WHERE user_id=? AND migration_operation_id=? ORDER BY created_at DESC LIMIT 1').get(userId, operationId ?? '');
      if (!ref) throw failure('没有该迁移操作的回退快照', 404);
      const file = join(backups, ref.object_key);
      if (!existsSync(file)) throw failure('回退快照文件缺失，请联系管理员', 410);
      const bytes = readFileSync(file);
      if (sha(bytes) !== ref.content_hash) throw failure('回退快照已损坏，请联系管理员', 410);
      db.prepare("INSERT INTO migration_backup_access(ref_id,actor,action,created) VALUES(?,?,'download',?)").run(ref.id, `user:${userId}`, clock());
      return {id: ref.id, operationId: ref.migration_operation_id, keyId: ref.key_id, contentHash: ref.content_hash, data: bytes.toString('base64')};
    },

    /**
     * 迁移报告（D13）：成功摘要只含数量与合计，完整报告只用内部 ID。同一报告 ID 重传不重复保存，便于客户端失败重试。
     * 服务器另外拒绝像手机号的内容，作为不含个人信息的兜底检查。
     */
    report(userId, input) {
      const id = token(input?.id, '报告编号');
      if (!RESULTS.has(input?.result)) throw failure('报告结果无效');
      if (typeof input.appVersion !== 'string' || !/^\d{1,6}\.\d{1,6}\.\d{1,6}$/.test(input.appVersion)) throw failure('软件版本无效');
      if (!Number.isInteger(input.ruleLanguage) || input.ruleLanguage < 1) throw failure('规则语言版本无效');
      if (!input.summary || typeof input.summary !== 'object' || Array.isArray(input.summary)) throw failure('报告摘要无效');
      if (input.details != null && (typeof input.details !== 'object' || Array.isArray(input.details))) throw failure('完整报告无效');
      const summary = JSON.stringify(input.summary);
      const details = input.details == null ? null : JSON.stringify(input.details);
      if (summary.length > 64 * 1024 || (details?.length ?? 0) > 4 * 1024 * 1024) throw failure('报告过大', 413);
      if (/(?<!\d)1[3-9]\d{9}(?!\d)/.test(summary + (details ?? ''))) throw failure('报告不能包含手机号等个人信息');
      const operationId = input.operationId == null ? null : token(input.operationId, '迁移操作');
      const existing = db.prepare('SELECT user_id FROM rule_migration_reports WHERE id=?').get(id);
      if (existing) {
        if (existing.user_id !== userId) throw failure('报告编号冲突', 409);
        return {id, duplicate: true};
      }
      db.prepare('INSERT INTO rule_migration_reports(id,user_id,migration_operation_id,app_version,rule_language,created,result,summary,details) VALUES(?,?,?,?,?,?,?,?,?)')
        .run(id, userId, operationId, input.appVersion, input.ruleLanguage, clock(), input.result, summary, details);
      return {id, duplicate: false};
    },
  };
}

// ------------------------------------------------------------------ 后台

export function listMigrationReports(db, {page = 1, result = ''} = {}) {
  const where = result && RESULTS.has(result) ? 'WHERE r.result=?' : '';
  const args = where ? [result] : [];
  const rows = db.prepare(`SELECT r.id,r.user_id,r.migration_operation_id,r.app_version,r.rule_language,r.created,r.result,r.summary,
      (r.details IS NOT NULL) has_details,(SELECT real_name FROM account_profiles WHERE user_id=r.user_id) real_name
    FROM rule_migration_reports r ${where} ORDER BY r.created DESC,r.id LIMIT 50 OFFSET ?`).all(...args, (Math.max(1, page) - 1) * 50)
    .map(r => ({...r, has_details: !!r.has_details, summary: JSON.parse(r.summary)}));
  return {rows, total: db.prepare(`SELECT count(*) n FROM rule_migration_reports r ${where}`).get(...args).n};
}

export function migrationReport(db, id) {
  const r = db.prepare('SELECT * FROM rule_migration_reports WHERE id=?').get(id ?? '');
  if (!r) throw failure('报告不存在', 404);
  return {...r, summary: JSON.parse(r.summary), details: r.details == null ? null : JSON.parse(r.details)};
}

/**
 * 兼容期提醒用：仍有机构处于旧算法、保留旧算法或回退状态的账号（方案 15.6）。
 * 逐个列出仍按旧算法计算的机构（没有迁移状态的为「尚未迁移」）；隐藏且没有迁移状态的种子机构（D25）不列。
 */
export function legacyAccounts(db) {
  const byUser = new Map();
  const entry = userId => {
    if (!byUser.has(userId)) byUser.set(userId, {account: null, states: new Map(), legacy: []});
    return byUser.get(userId);
  };
  for (const r of db.prepare("SELECT user_id,payload FROM sync_records WHERE table_name='rule_migration_state' AND payload IS NOT NULL").all()) {
    const row = JSON.parse(r.payload);
    if (row.scope_type === 'account') entry(r.user_id).account = row.status;
    else if (row.scope_type === 'institution') entry(r.user_id).states.set(row.scope_id, row);
  }
  for (const r of db.prepare(`SELECT user_id,payload FROM sync_records WHERE table_name='salary_institutions' AND payload IS NOT NULL
    AND coalesce(json_extract(payload,'$.calc_mode'),'legacy')='legacy' ORDER BY user_id,record_key`).all()) {
    const inst = JSON.parse(r.payload);
    const item = entry(r.user_id);
    if (inst.user_visible === 0 && !item.states.has(inst.id)) continue;
    item.legacy.push(inst);
  }
  const out = [];
  for (const [userId, item] of byUser) {
    if (!item.legacy.length) continue;
    const profile = db.prepare('SELECT real_name FROM account_profiles WHERE user_id=?').get(userId);
    out.push({userId, realName: profile?.real_name ?? null, account: item.account ?? 'not_migrated',
      institutions: item.legacy.map(i => ({id: i.id, name: i.name ?? '', status: item.states.get(i.id)?.status ?? 'not_migrated',
        effectivePath: item.states.get(i.id)?.effective_path ?? null}))});
  }
  return out;
}
