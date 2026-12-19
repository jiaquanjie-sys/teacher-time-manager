import {requestEngine, createCalculationLimiter} from './salary-engine.mjs';
import {computeSalaryState, canonicalJson, accountTimezone, localParts, CORE_VERSION} from './salary-ledger-core.mjs';

// 服务器权威复算与不可变薪资账本（D29、D33）。课次等源数据由客户端同步；
// 账本、期间记录、延迟权益只由服务器写入，以服务器来源的同步记录下发到所有设备。
export const serverOwnedTables = new Set(['salary_ledger_entries', 'salary_period_records', 'salary_obligations', 'salary_obligation_events',
  'salary_adjustment_suggestions']);
const sourceTables = ['user_preferences', 'salary_institutions', 'tutoring_classes', 'salary_institution_grade_rates', 'tutoring_sessions',
  'institution_rule_revisions', 'institution_rule_effective_events', 'custom_field_values', 'user_rule_packages',
  'salary_group_rule_revisions', 'salary_group_rule_effective_events', 'salary_group_membership_events', 'rule_migration_state', ...serverOwnedTables];
const failure = (message, status = 400, code) => Object.assign(new Error(message), {status, code});
const managedSources = new Set(['session', 'obligation']);

export function installSalaryLedger(db) {
  db.exec(`
    CREATE TABLE IF NOT EXISTS salary_ledger_state(user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
      pending INTEGER NOT NULL DEFAULT 0, next_lock_due TEXT, revision INTEGER, result_hash TEXT, core TEXT, updated INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS salary_ledger_diagnostics(id INTEGER PRIMARY KEY AUTOINCREMENT, user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      kind TEXT NOT NULL, detail TEXT NOT NULL, created INTEGER NOT NULL);
    CREATE INDEX IF NOT EXISTS salary_ledger_diagnostics_user ON salary_ledger_diagnostics(user_id,created);
  `);
  // 「作用域（机构/计薪组）+ 期间 + lineId」只能有一条已锁定或已结算的期间记录（D32）：第二次输出由数据库拒绝。
  db.exec(`CREATE UNIQUE INDEX IF NOT EXISTS sync_salary_period_line_owner ON sync_records(user_id,
    json_extract(payload,'$.calculation_scope'), json_extract(payload,'$.scope_id'), json_extract(payload,'$.period_key'), json_extract(payload,'$.line_id'))
    WHERE table_name='salary_period_records' AND payload IS NOT NULL AND json_extract(payload,'$.status') IN ('locked','settled')`);
}

export function diagnose(db, userId, kind, detail, now) {
  db.prepare('INSERT INTO salary_ledger_diagnostics(user_id,kind,detail,created) VALUES(?,?,?,?)').run(userId, kind, JSON.stringify(detail), now);
}

/** 账号是否需要复算：有规则模式机构，或已有服务器账本数据。 */
export function accountUsesRules(db, userId) {
  return !!db.prepare(`SELECT 1 FROM sync_records WHERE user_id=? AND payload IS NOT NULL AND (
    (table_name='salary_institutions' AND json_extract(payload,'$.calc_mode')='rules')
    OR table_name IN ('salary_ledger_entries','salary_period_records','salary_obligations')) LIMIT 1`).get(userId);
}

export function loadSalaryAccount(db, userId) {
  const rows = {};
  for (const table of sourceTables) rows[table] = [];
  const marks = sourceTables.map(() => '?').join(',');
  for (const r of db.prepare(`SELECT table_name,payload FROM sync_records WHERE user_id=? AND payload IS NOT NULL AND table_name IN (${marks}) ORDER BY table_name,record_key`).all(userId, ...sourceTables)) {
    rows[r.table_name].push(JSON.parse(r.payload));
  }
  return {
    state: {
      preferences: rows.user_preferences[0] ?? null, institutions: rows.salary_institutions, students: rows.tutoring_classes,
      gradeRates: rows.salary_institution_grade_rates, sessions: rows.tutoring_sessions, revisions: rows.institution_rule_revisions,
      events: rows.institution_rule_effective_events, fieldValues: rows.custom_field_values,
      obligations: withMigrationSeeds(rows.salary_obligations, rows.rule_migration_state),
      groupRevisions: rows.salary_group_rule_revisions, groupEvents: rows.salary_group_rule_effective_events,
      memberships: rows.salary_group_membership_events,
      obligationEvents: rows.salary_obligation_events, migrationStates: rows.rule_migration_state,
    },
    userPackages: rows.user_rule_packages,
    keptSessions: keptRollbackSessions(rows.rule_migration_state),
    existing: {ledger: rows.salary_ledger_entries, periodRecords: rows.salary_period_records, obligations: rows.salary_obligations,
      obligationEvents: rows.salary_obligation_events, suggestions: rows.salary_adjustment_suggestions},
  };
}

/**
 * 迁移助手（任务 11）把旧备注中尚未兑现的转化奖励登记为「权益种子」（账号迁移状态 details.obligationSeeds）：
 * 来源事件、2026-11-01 的规则修订与当日学生资料快照（D38、D42）。权益还没写入时，计算核心按种子的修订与快照创建它；
 * 写入后以已存权益为准。客户端 RulesFramework.loadState 做同样的合并。
 */
export function withMigrationSeeds(obligations, states) {
  const account = (states ?? []).find(s => s.scope_type === 'account' && s.scope_id === '');
  let seeds = [];
  try { seeds = JSON.parse(account?.details ?? '{}').obligationSeeds ?? []; } catch { seeds = []; }
  if (!Array.isArray(seeds) || !seeds.length) return obligations;
  const stored = new Set(obligations.map(o => o.source_event_id));
  const out = [...obligations];
  for (const s of seeds) {
    // 种子 ID 与引擎生成的权益 ID（模板 ID:来源事件 ID）相同，引擎创建后不会再作为「已有权益」输出。
    if (!s || typeof s.id !== 'string' || typeof s.source_event_id !== 'string' || typeof s.revision_id !== 'string'
      || !s.id.endsWith(`:${s.source_event_id}`) || stored.has(s.source_event_id)) continue;
    out.push({id: s.id, source_event_id: s.source_event_id, revision_id: s.revision_id, snapshot: '{}',
      pricing_context: typeof s.pricing_context === 'string' ? s.pricing_context : canonicalJson(s.pricing_context ?? {})});
    stored.add(s.source_event_id);
  }
  return out;
}

/** 部分回退时用户选择保留的课次（D18）：机构迁移状态 details.kept，再次切换后记在 keptFromRollback。 */
export function keptRollbackSessions(states) {
  const out = new Set();
  for (const s of states ?? []) {
    if (s.scope_type !== 'institution') continue;
    let details = {};
    try { details = JSON.parse(s.details ?? '{}'); } catch { details = {}; }
    for (const k of [...(details.kept ?? []), ...(details.keptFromRollback ?? [])]) if (k?.kind === 'session' && typeof k.sourceId === 'string') out.add(k.sourceId);
  }
  return out;
}

/** 账号时区的当天日期：期间锁定与权益到期都按它判断。 */
export const accountToday = (state, now) => localParts(new Date(now).toISOString(), accountTimezone(state.preferences)).date;

/** 规则内容：官方包取服务器目录中已发布（含已下架）的版本，自制包取账号同步的 user_rule_packages；摘要不符视为不可用。 */
export function packageResolver(db, userPackages, engine = requestEngine) {
  const cache = new Map();
  let official = null;
  try { official = db.prepare("SELECT content FROM rule_packages WHERE id=? AND version=? AND status IN ('published','retired')"); } catch { official = null; }
  return revision => {
    const key = [revision.package_source, revision.package_id, revision.version, revision.content_hash].join('\u0000');
    if (cache.has(key)) return cache.get(key);
    let text = revision.package_source === 'official'
      ? official?.get(revision.package_id, revision.version)?.content ?? null
      : userPackages.find(p => p.package_id === revision.package_id && p.version === revision.version)?.content ?? null;
    if (text !== null) {
      const c = engine({op: 'canonical', package: text});
      if (!c.ok || c.result.contentHash !== revision.content_hash || c.result.id !== revision.package_id || c.result.version !== revision.version) text = null;
    }
    cache.set(key, text);
    return text;
  };
}

// ------------------------------------------------------------------ 账本对账

const entryKind = kind => kind === 'base' ? 'normal' : kind === 'deduction' ? 'deduction' : 'adjustment';
const lineKey = (sourceType, sourceId, lineId) => `${sourceType}\u0000${sourceId}\u0000${lineId}`;
const periodKeyOf = (scopeId, periodKey) => `${scopeId}\u0000${periodKey}`;
const recordId = (scope, scopeId, periodKey, lineId, status) => `pr:${scope}:${scopeId}:${periodKey}:${lineId}:${status}`;
const same = (a, b, columns) => columns.every(c => (a[c] ?? null) === (b[c] ?? null));
const periodColumns = ['calculation_scope', 'scope_id', 'period_type', 'period_key', 'period_start', 'period_end', 'period_timezone', 'line_id',
  'line_label', 'settlement', 'amount_fen', 'revision_id', 'status', 'snapshot', 'calculation_hash', 'locked_at', 'settled_at'];
const obligationMutable = ['remaining', 'status', 'snapshot'];
const obligationFixed = ['template_id', 'source_event_id', 'student_id', 'institution_id', 'revision_id', 'pricing_version', 'pricing_context', 'unit',
  'total_value', 'expires_at', 'created_order_key'];

/** 期望明细：单节课（被期间替代的明细只作参考，不入账）与权益兑现。 */
export function desiredEntries(desired) {
  const out = new Map();
  for (const s of desired.sessions) for (const l of s.lines) {
    if (l.replaced) continue;
    out.set(lineKey('session', s.sessionId, l.lineId), {sourceType: 'session', sourceId: s.sessionId, scopeId: s.institutionId, periodKey: s.periodKey,
      lineId: l.lineId, kind: l.kind, amountFen: l.amountFen, revisionId: s.revisionId, calculationHash: s.calculationHash, outputHash: s.outputHash});
  }
  for (const r of desired.redemptions) for (const l of r.lines) {
    out.set(lineKey('obligation', r.sourceId, l.lineId), {sourceType: 'obligation', sourceId: r.sourceId, scopeId: r.institutionId, periodKey: r.periodKey,
      lineId: l.lineId, kind: l.kind, amountFen: l.amountFen, revisionId: r.revisionId, calculationHash: r.calculationHash, outputHash: r.outputHash});
  }
  return out;
}

/** 每个来源明细当前有效的记录：不是冲销、也没有被冲销。 */
export function activeEntries(ledger) {
  const reversed = new Set(ledger.filter(e => e.reverses_entry_id).map(e => e.reverses_entry_id));
  const active = new Map();
  const counts = new Map();
  for (const e of ledger) {
    const key = lineKey(e.source_type, e.source_id, e.line_id);
    counts.set(key, (counts.get(key) ?? 0) + 1);
    if (e.entry_kind === 'reversal' || reversed.has(e.id)) continue;
    active.set(key, e);
  }
  return {active, counts};
}

export function lockedPeriods(periodRecords) {
  return new Set(periodRecords.filter(r => r.status === 'locked' || r.status === 'settled').map(r => periodKeyOf(r.scope_id, r.period_key)));
}

/** 已锁定期间明细的现行金额：锁定金额加上之后确认的调整。 */
function adjustedPeriodFen(ledger, lockedRow) {
  const source = `${lockedRow.scope_id}|${lockedRow.period_key}`;
  return lockedRow.amount_fen + ledger.filter(e => e.source_type === 'adjustment' && e.source_id === source && e.line_id === lockedRow.line_id)
    .reduce((sum, e) => sum + e.amount_fen, 0);
}

/**
 * 计算账本写入：未结算且所在期间未锁定的明细自动「等额冲销 + 重记」；已结算或已锁定的明细不改，
 * 只生成待确认的调整建议（D29）。返回 `{writes: [{table,row}], suggestions, nextLockDue}`。
 */
export function planLedger({desired, existing, now, today, revision, legacyScopes = new Set(), keptSessions = new Set(), settleSessionIds = new Set()}) {
  const writes = [];
  const suggestions = [];
  const stamp = new Date(now).toISOString();
  const {active, counts} = activeEntries(existing.ledger);
  const locked = lockedPeriods(existing.periodRecords);
  const wanted = desiredEntries(desired);
  const blocked = new Set(desired.blocked.map(b => b.sessionId));
  const frozenSessions = new Set(desired.frozen ?? []);
  const obligationsFailed = desired.problems.some(p => p.scope === 'obligation');
  const nextId = key => { const n = (counts.get(key) ?? 0) + 1; counts.set(key, n); return `le:${key.replaceAll('\u0000', ':')}:${n}`; };
  const entry = (key, fields) => ({calculation_scope: 'institution', period_key: null, reverses_entry_id: null, reason: '', calculation_hash: '', output_hash: '',
    revision_id: null, status: 'confirmed', settled_at: null, server_revision: revision, confirmed_at: stamp, created_at: stamp, id: nextId(key), ...fields});
  const frozen = e => e.status === 'settled' || (e.period_key != null && locked.has(periodKeyOf(e.scope_id, e.period_key)));
  const reverse = (key, e, reason) => writes.push({table: 'salary_ledger_entries', row: entry(key, {source_type: e.source_type, source_id: e.source_id,
    scope_id: e.scope_id, period_key: e.period_key, line_id: e.line_id, entry_kind: 'reversal', amount_fen: -e.amount_fen, revision_id: e.revision_id,
    reverses_entry_id: e.id, reason})});
  const settleNow = w => w.sourceType === 'session' && settleSessionIds.has(w.sourceId);
  const record = (key, w) => {
    const settleLesson = settleNow(w);
    writes.push({table: 'salary_ledger_entries', row: entry(key, {source_type: w.sourceType, source_id: w.sourceId,
      scope_id: w.scopeId, period_key: w.periodKey, line_id: w.lineId, entry_kind: entryKind(w.kind), amount_fen: w.amountFen, revision_id: w.revisionId,
      reason: w.kind === 'base' ? '' : '规则明细', calculation_hash: w.calculationHash, output_hash: w.outputHash,
      status: settleLesson ? 'settled' : 'confirmed', settled_at: settleLesson ? stamp : null})});
  };
  const suggest = (kind, key, e, w, reason) => suggestions.push({id: `${kind}:${key.replaceAll('\u0000', ':')}:${e?.id ?? 'new'}:${w?.outputHash ?? 'none'}`,
    source_type: e?.source_type ?? w.sourceType, source_id: e?.source_id ?? w.sourceId, scope_id: e?.scope_id ?? w.scopeId ?? '',
    period_key: e?.period_key ?? w?.periodKey ?? null, line_id: e?.line_id ?? w.lineId, entry_id: e?.id ?? null,
    current_fen: e?.amount_fen ?? 0, expected_fen: w?.amountFen ?? 0, reason});

  for (const [key, w] of wanted) {
    const e = active.get(key);
    if (!e) {
      if (w.periodKey != null && locked.has(periodKeyOf(w.scopeId, w.periodKey))) suggest('add', key, null, w, '期间已锁定后补记的课次');
      else record(key, w);
      continue;
    }
    if (e.amount_fen === w.amountFen && e.output_hash === w.outputHash && e.revision_id === w.revisionId) {
      if (settleNow(w) && e.status !== 'settled') {
        writes.push({table: 'salary_ledger_entries', row: {...e, status: 'settled', settled_at: stamp}});
      }
      continue;
    }
    if (frozen(e)) {
      if (e.amount_fen !== w.amountFen) suggest('replace', key, e, w, e.status === 'settled' ? '已结算记录的源数据已变化' : '期间已锁定后源数据已变化');
      continue;
    }
    reverse(key, e, '源数据变化后重新计算');
    record(key, w);
  }
  for (const [key, e] of active) {
    if (wanted.has(key) || !managedSources.has(e.source_type)) continue;
    if (e.source_type === 'session' && blocked.has(e.source_id)) continue;
    if (e.source_type === 'obligation' && obligationsFailed) continue;
    // 机构已回退到旧算法（任务 12）：未结算的新框架金额随之冲销；已结算、已锁定的按回退时的选择处理（D18），不再形成调整建议。
    // 部分回退后再次切换到较晚的生效日（如兼容期结束后的强制切换），保留项所在的课落在生效日以前，同样按回退时的选择保留。
    const rolledBack = e.calculation_scope !== 'group' && legacyScopes.has(e.scope_id);
    const keptBeforeEffective = e.source_type === 'session' && keptSessions.has(e.source_id) && frozenSessions.has(e.source_id);
    if (frozen(e)) {
      if (e.source_type === 'session' && e.status === 'settled' && !rolledBack && !keptBeforeEffective) {
        reverse(key, e, '撤销记课后冲销已结算金额');
        continue;
      }
      if (!rolledBack && !keptBeforeEffective) suggest('reverse', key, e, null, e.status === 'settled' ? '已结算记录对应的课次或权益已不存在' : '期间已锁定后课次或权益已不存在');
      continue;
    }
    reverse(key, e, rolledBack ? '回退到旧算法' : '课次或权益已不存在');
  }

  // 期间记录：preview 随源数据更新；lock_on_period_end 到期由服务器锁定；锁定后差额只形成建议。
  const records = new Map(existing.periodRecords.map(r => [r.id, r]));
  const lockedLines = new Map(existing.periodRecords.filter(r => r.status === 'locked' || r.status === 'settled')
    .map(r => [`${r.calculation_scope}\u0000${r.scope_id}\u0000${r.period_key}\u0000${r.line_id}`, r]));
  const previews = new Set();
  let nextLockDue = null;
  const periodProblems = new Set([...desired.problems.filter(p => p.scope === 'period').map(p => p.scopeId ?? p.institutionId),
    ...desired.blocked.map(b => b.institutionId)]);
  assertSingleOwner(desired.periods);
  for (const p of desired.periods) {
    for (const l of p.lines) {
      const base = {calculation_scope: p.scope, scope_id: p.scopeId, period_type: p.periodType, period_key: p.periodKey, period_start: p.start,
        period_end: p.end, period_timezone: p.timezone, line_id: l.lineId, line_label: l.label, settlement: l.settlement, amount_fen: l.amountFen,
        revision_id: p.revisionId, snapshot: canonicalJson({calculationHash: p.calculationHash, outputHash: p.outputHash, mode: l.mode, kind: l.kind,
          lockOnOrAfter: l.lockOnOrAfter}), calculation_hash: p.calculationHash};
      const id = recordId(p.scope, p.scopeId, p.periodKey, l.lineId, 'preview');
      previews.add(id);
      const preview = {id, ...base, status: 'preview', locked_at: null, settled_at: null};
      const old = records.get(id);
      if (!old || !same(old, preview, periodColumns)) writes.push({table: 'salary_period_records', row: {...preview, created_at: old?.created_at ?? stamp, updated_at: stamp}});
      const lockKey = `${p.scope}\u0000${p.scopeId}\u0000${p.periodKey}\u0000${l.lineId}`;
      const lockedRow = lockedLines.get(lockKey);
      if (lockedRow) {
        const current = adjustedPeriodFen(existing.ledger, lockedRow);
        if (current !== l.amountFen) suggestions.push({id: `period:${lockKey.replaceAll('\u0000', ':')}:${lockedRow.id}:${p.outputHash}`,
          source_type: 'period', source_id: `${p.scopeId}|${p.periodKey}`, scope_id: p.scopeId, period_key: p.periodKey, line_id: l.lineId,
          entry_id: lockedRow.id, current_fen: current,
          expected_fen: l.amountFen, reason: lockedRow.status === 'settled' ? '已结算期间的源数据已变化' : '期间已锁定后源数据已变化'});
        continue;
      }
      if (l.settlement !== 'lock_on_period_end' || !l.lockOnOrAfter) continue;
      if (today < l.lockOnOrAfter) { if (!nextLockDue || l.lockOnOrAfter < nextLockDue) nextLockDue = l.lockOnOrAfter; continue; }
      writes.push(...lockWrites(p, l, base, {stamp, revision, status: 'locked', entry, nextId}));
    }
  }
  for (const r of existing.periodRecords) {
    if (r.status !== 'preview' || previews.has(r.id) || periodProblems.has(r.scope_id)) continue;
    writes.push({table: 'salary_period_records', row: {...r, status: 'void', updated_at: stamp}});
  }

  // 延迟权益：来源与计价快照不可改；状态与剩余随重放推进；状态事件只追加，已兑现但不再成立的追加撤销事件。
  const storedObligations = new Map(existing.obligations.map(o => [o.id, o]));
  const conflicts = [];
  if (!obligationsFailed) {
    for (const o of desired.obligations) {
      const old = storedObligations.get(o.id);
      if (!old) { writes.push({table: 'salary_obligations', row: {...o, created_at: stamp, updated_at: stamp}}); continue; }
      if (!same(old, o, obligationFixed)) { conflicts.push({obligationId: o.id}); continue; }
      if (!same(old, o, obligationMutable)) writes.push({table: 'salary_obligations', row: {...old, remaining: o.remaining, status: o.status, snapshot: o.snapshot, updated_at: stamp}});
    }
    const storedEvents = new Map(existing.obligationEvents.map(e => [e.id, e]));
    const wantedEvents = new Set(desired.obligationEvents.map(e => e.id));
    for (const e of desired.obligationEvents) {
      if (storedEvents.has(e.id) || !storedObligations.has(e.obligation_id) && !desired.obligations.some(o => o.id === e.obligation_id)) continue;
      writes.push({table: 'salary_obligation_events', row: {trigger_event_id: null, session_id: null, installment: null, units: null, pricing_revision_id: null,
        pricing_context: null, ...e, created_at: stamp}});
    }
    for (const e of existing.obligationEvents) {
      if (e.event_type !== 'redeemed' || wantedEvents.has(e.id) || storedEvents.has(`${e.id}:revoked`)) continue;
      writes.push({table: 'salary_obligation_events', row: {id: `${e.id}:revoked`, obligation_id: e.obligation_id, event_type: 'revoked',
        trigger_event_id: e.trigger_event_id, session_id: e.session_id, installment: e.installment, units: e.units, pricing_revision_id: null,
        pricing_context: null, order_key: e.order_key, reason: '兑现条件已不成立', created_at: stamp}});
    }
    // 没有业务事件时，到期由服务器按日期推进：下一次处理日取最早的到期日。
    for (const o of desired.obligations) {
      if (o.status === 'active' && o.expires_at && o.expires_at > today && (!nextLockDue || o.expires_at < nextLockDue)) nextLockDue = o.expires_at;
    }
  }
  writes.push(...suggestionWrites(existing.suggestions ?? [], suggestions, stamp));
  return {writes, suggestions, nextLockDue, conflicts};
}

/**
 * 每个「作用域 + 期间 + lineId」只能有一个账本归属（D32）。计算核心已保证唯一，这里在写入前再核对一次：
 * 重复输出时拒绝本次复算（回滚到保存点），不写任何一条。
 */
export function assertSingleOwner(periods) {
  const seen = new Set();
  for (const p of periods) for (const l of p.lines) {
    const key = `${p.scope}\u0000${p.scopeId}\u0000${p.periodKey}\u0000${l.lineId}`;
    if (seen.has(key)) throw failure(`期间明细重复输出：${p.scope === 'group' ? '计薪组' : '机构'} ${p.scopeId} ${p.periodKey} ${l.lineId}`, 409, 'E_DUPLICATE_LINE');
    seen.add(key);
  }
}

// 调整建议随账号同步（迁移 051）：新出现的写为 open，不再成立的改为 superseded，已确认的保持 applied。
function suggestionWrites(stored, wanted, stamp) {
  const writes = [];
  const old = new Map(stored.map(s => [s.id, s]));
  const ids = new Set(wanted.map(s => s.id));
  for (const s of wanted) {
    const row = old.get(s.id);
    if (row?.status === 'open' || row?.status === 'applied') continue;
    writes.push({table: 'salary_adjustment_suggestions', row: {...s, status: 'open', server_revision: null, created_at: row?.created_at ?? stamp, updated_at: stamp}});
  }
  for (const row of stored) {
    if (row.status === 'open' && !ids.has(row.id)) writes.push({table: 'salary_adjustment_suggestions', row: {...row, status: 'superseded', updated_at: stamp}});
  }
  return writes;
}

function lockWrites(p, l, base, {stamp, status, entry}) {
  const settled = status === 'settled';
  const row = {id: recordId(p.scope, p.scopeId, p.periodKey, l.lineId, 'locked'), ...base, status, locked_at: stamp, settled_at: settled ? stamp : null,
    created_at: stamp, updated_at: stamp};
  const key = lineKey('period', `${p.scopeId}|${p.periodKey}`, l.lineId);
  return [{table: 'salary_period_records', row}, {table: 'salary_ledger_entries', row: entry(key, {source_type: 'period', source_id: `${p.scopeId}|${p.periodKey}`,
    calculation_scope: p.scope, scope_id: p.scopeId, period_key: p.periodKey, line_id: l.lineId, entry_kind: entryKind(l.kind), amount_fen: l.amountFen, revision_id: p.revisionId,
    reason: l.kind === 'base' ? '' : '规则明细', calculation_hash: p.calculationHash, output_hash: p.outputHash,
    status: settled ? 'settled' : 'confirmed', settled_at: settled ? stamp : null})}];
}

// ------------------------------------------------------------------ 复算入口

const defaultLimiter = createCalculationLimiter({max: 120, windowMs: 60000});

function writeState(db, userId, fields, now) {
  const old = db.prepare('SELECT * FROM salary_ledger_state WHERE user_id=?').get(userId);
  const next = {pending: 0, next_lock_due: null, revision: null, result_hash: null, core: CORE_VERSION, ...(old ?? {}), ...fields};
  db.prepare(`INSERT INTO salary_ledger_state(user_id,pending,next_lock_due,revision,result_hash,core,updated) VALUES(?,?,?,?,?,?,?)
    ON CONFLICT(user_id) DO UPDATE SET pending=excluded.pending,next_lock_due=excluded.next_lock_due,revision=excluded.revision,
    result_hash=excluded.result_hash,core=excluded.core,updated=excluded.updated`)
    .run(userId, next.pending, next.next_lock_due, next.revision, next.result_hash, next.core, now);
}

export const salaryLedgerState = (db, userId) => db.prepare('SELECT pending,next_lock_due,revision,result_hash,core FROM salary_ledger_state WHERE user_id=?').get(userId) ?? null;
export const openSuggestions = (db, userId) => db.prepare(`SELECT payload FROM sync_records WHERE user_id=? AND table_name='salary_adjustment_suggestions'
  AND payload IS NOT NULL AND json_extract(payload,'$.status')='open' ORDER BY record_key`).all(userId).map(r => JSON.parse(r.payload));

/**
 * 在调用方事务内复算账号并写入服务器来源的同步记录。`commit(records, extra)` 由 record-sync 提供，
 * 返回新的资料修订号。超出按账号限流时只记待复算，下一次同步再算，源数据照常接收。
 */
export function recomputeSalary(db, userId, {now, commit, engine = requestEngine, limiter = defaultLimiter, force = false, settleSessionIds = new Set()}) {
  if (!accountUsesRules(db, userId)) return null;
  const {state, existing, userPackages, keptSessions} = loadSalaryAccount(db, userId);
  const cost = Math.min(120, 1 + Math.floor(state.sessions.length / 200));
  if (!force) {
    try { limiter.take(userId, cost); } catch (error) {
      if (error.code !== 'E_RATE_LIMIT') throw error;
      writeState(db, userId, {pending: 1}, now);
      return {deferred: true};
    }
  }
  const today = accountToday(state, now);
  const desired = computeSalaryState(state, {engine, packageText: packageResolver(db, userPackages, engine), asOf: today});
  const legacyScopes = new Set(state.institutions.filter(i => i.calc_mode !== 'rules').map(i => i.id));
  const plan = planLedger({desired, existing, now, today, revision: null, legacyScopes, keptSessions, settleSessionIds});
  return applyPlan(db, userId, {desired, plan, existing, now, commit});
}

function applyPlan(db, userId, {desired, plan, now, commit}) {
  for (const c of plan.conflicts) diagnose(db, userId, 'obligation_snapshot_conflict', c, now);
  for (const p of desired.problems) diagnose(db, userId, 'problem', p, now);
  let revision = salaryLedgerState(db, userId)?.revision ?? null;
  if (plan.writes.length) {
    revision = commit(plan.writes, {salary: {resultHash: desired.resultHash, core: CORE_VERSION}}, rev => stampRevision(plan.writes, rev));
  }
  writeState(db, userId, {pending: 0, next_lock_due: plan.nextLockDue, revision, result_hash: desired.resultHash}, now);
  return {revision, resultHash: desired.resultHash, writes: plan.writes.length, suggestions: plan.suggestions.length, blocked: desired.blocked, problems: desired.problems};
}

// 账本记录的确认修订号就是写入它的那次资料修订号。
function stampRevision(writes, revision) {
  for (const w of writes) {
    if ((w.table === 'salary_ledger_entries' || w.table === 'salary_adjustment_suggestions') && w.row.server_revision == null) w.row.server_revision = revision;
  }
}

/** 是否需要惰性处理：有待复算标记，或已到自动锁定日或权益到期日。 */
export function salaryDue(db, userId, now) {
  const s = salaryLedgerState(db, userId);
  if (!s) return false;
  if (s.pending) return true;
  if (!s.next_lock_due) return false;
  const preferences = db.prepare("SELECT payload FROM sync_records WHERE user_id=? AND table_name='user_preferences' AND payload IS NOT NULL LIMIT 1").get(userId);
  const zone = accountTimezone(preferences ? JSON.parse(preferences.payload) : null);
  return localParts(new Date(now).toISOString(), zone).date >= s.next_lock_due;
}

// ------------------------------------------------------------------ 结算与纠错（由接口调用）

/**
 * 结算请求：服务器先用权威资料复算，再把指定记录标为已结算；不接受客户端提交的金额。
 * - `{kind: 'session', sessionId}`：该课次当前有效的单节明细；被期间替代的明细不能单独结算。
 * - `{kind: 'obligation', sourceId}`：一笔延迟权益兑现（`<权益ID>@<触发事件ID>`），规则包声明 `settlement: per_lesson` 时才能单独结算。
 * - `{kind: 'period', institutionId | groupId, periodKey, lineId}`：结算方式为 lock_on_settle 的机构级或计薪组级期间明细。
 */
export function settleSalary(db, userId, input, {now, commit, engine = requestEngine}) {
  const result = recomputeSalary(db, userId, {now, commit, engine, force: true});
  if (!result) throw failure('该账号没有按规则计薪的机构', 409, 'E_NOT_RULES');
  const {state, existing, userPackages} = loadSalaryAccount(db, userId);
  const desired = computeSalaryState(state, {engine, packageText: packageResolver(db, userPackages, engine), asOf: accountToday(state, now)});
  const stamp = new Date(now).toISOString();
  if (input?.kind === 'session') {
    const s = desired.sessions.find(x => x.sessionId === input.sessionId);
    if (!s) throw failure('课次没有可结算的规则金额', 409, 'E_NOT_FOUND');
    if (s.lines.length && s.lines.every(l => l.replaced)) throw failure('该课已由期间计算替代，不能单独结算', 409, 'E_REPLACED');
    const {active} = activeEntries(existing.ledger);
    const writes = [];
    for (const l of s.lines) {
      if (l.replaced) continue;
      const e = active.get(lineKey('session', s.sessionId, l.lineId));
      if (!e || e.amount_fen !== l.amountFen || e.output_hash !== s.outputHash) throw failure('账本尚未与最新资料一致，请稍后重试', 409, 'E_STALE');
      if (e.status === 'settled') continue;
      writes.push({table: 'salary_ledger_entries', row: {...e, status: 'settled', settled_at: stamp}});
    }
    const revision = writes.length ? commit(writes, {salary: {resultHash: desired.resultHash, core: CORE_VERSION, settled: input}}) : result.revision;
    return {revision, resultHash: desired.resultHash, settled: writes.map(w => w.row.id)};
  }
  if (input?.kind === 'obligation') {
    // 延迟权益兑现：规则包声明 settlement: per_lesson 时像单节课一样单独结算；with_period 只随期间锁定。
    const r = desired.redemptions.find(x => x.sourceId === input.sourceId);
    if (!r) throw failure('该兑现没有可结算的规则金额', 409, 'E_NOT_FOUND');
    if (r.settlement !== 'per_lesson') throw failure('该规则包声明兑现金额随期间结算，不能单独结算', 409, 'E_SETTLEMENT');
    const {active} = activeEntries(existing.ledger);
    const writes = [];
    for (const l of r.lines) {
      const e = active.get(lineKey('obligation', r.sourceId, l.lineId));
      if (!e || e.amount_fen !== l.amountFen || e.output_hash !== r.outputHash) throw failure('账本尚未与最新资料一致，请稍后重试', 409, 'E_STALE');
      if (e.status === 'settled') continue;
      writes.push({table: 'salary_ledger_entries', row: {...e, status: 'settled', settled_at: stamp}});
    }
    const revision = writes.length ? commit(writes, {salary: {resultHash: desired.resultHash, core: CORE_VERSION, settled: input}}) : result.revision;
    return {revision, resultHash: desired.resultHash, settled: writes.map(w => w.row.id)};
  }
  if (input?.kind === 'period') {
    const [scope, scopeId] = input.groupId ? ['group', input.groupId] : ['institution', input.institutionId];
    const p = desired.periods.find(x => x.scope === scope && x.scopeId === scopeId && x.periodKey === input.periodKey);
    const l = p?.lines.find(x => x.lineId === input.lineId);
    if (!l) throw failure('期间明细不存在', 409, 'E_NOT_FOUND');
    if (l.settlement !== 'lock_on_settle') throw failure(l.settlement === 'realtime' ? '该明细为实时计算，不能结算' : '该明细由服务器在期末自动锁定', 409, 'E_SETTLEMENT');
    if (lockedPeriods(existing.periodRecords.filter(r => r.line_id === l.lineId)).has(periodKeyOf(p.scopeId, p.periodKey))) throw failure('该期间明细已结算', 409, 'E_SETTLED');
    const {counts} = activeEntries(existing.ledger);
    const nextId = key => { const n = (counts.get(key) ?? 0) + 1; counts.set(key, n); return `le:${key.replaceAll('\u0000', ':')}:${n}`; };
    const entry = (key, fields) => ({calculation_scope: 'institution', period_key: null, reverses_entry_id: null, reason: '', calculation_hash: '', output_hash: '',
      revision_id: null, status: 'confirmed', settled_at: null, server_revision: null, confirmed_at: stamp, created_at: stamp, id: nextId(key), ...fields});
    const base = {calculation_scope: p.scope, scope_id: p.scopeId, period_type: p.periodType, period_key: p.periodKey, period_start: p.start,
      period_end: p.end, period_timezone: p.timezone, line_id: l.lineId, line_label: l.label, settlement: l.settlement, amount_fen: l.amountFen,
      revision_id: p.revisionId, snapshot: canonicalJson({calculationHash: p.calculationHash, outputHash: p.outputHash, mode: l.mode, kind: l.kind, lockOnOrAfter: null}),
      calculation_hash: p.calculationHash};
    const writes = lockWrites(p, l, base, {stamp, status: 'settled', entry});
    const revision = commit(writes, {salary: {resultHash: desired.resultHash, core: CORE_VERSION, settled: input}}, rev => stampRevision(writes, rev));
    return {revision, resultHash: desired.resultHash, amountFen: l.amountFen};
  }
  throw failure('结算请求格式无效', 400, 'E_REQUEST');
}

/**
 * 确认调整建议：原记录不变，追加等额冲销，再按服务器复算的正确金额重记（D29）。
 * 输入 `{suggestionId}`；建议已过时（资料又变化）时拒绝，客户端刷新后重试。
 */
export function confirmSalaryCorrection(db, userId, input, {now, commit, engine = requestEngine}) {
  recomputeSalary(db, userId, {now, commit, engine, force: true});
  const s = openSuggestions(db, userId).find(x => x.id === input?.suggestionId);
  if (!s) throw failure('调整建议已过时，请刷新后重试', 409, 'E_STALE');
  const {state, existing, userPackages} = loadSalaryAccount(db, userId);
  const desired = computeSalaryState(state, {engine, packageText: packageResolver(db, userPackages, engine), asOf: accountToday(state, now)});
  const stamp = new Date(now).toISOString();
  const {active, counts} = activeEntries(existing.ledger);
  const nextId = key => { const n = (counts.get(key) ?? 0) + 1; counts.set(key, n); return `le:${key.replaceAll('\u0000', ':')}:${n}`; };
  const reason = `确认调整：${s.reason}`;
  const writes = [];
  if (s.source_type === 'period') {
    const locked = existing.periodRecords.find(r => r.id === s.entry_id);
    const [scopeId, periodKey] = s.source_id.split('|');
    const line = desired.periods.find(p => p.scopeId === scopeId && p.periodKey === periodKey)?.lines.find(l => l.lineId === s.line_id);
    const key = lineKey('period', s.source_id, s.line_id);
    const e = active.get(key);
    const delta = locked ? (line?.amountFen ?? 0) - adjustedPeriodFen(existing.ledger, locked) : 0;
    if (!locked || delta === 0) throw failure('调整建议已过时，请刷新后重试', 409, 'E_STALE');
    writes.push({table: 'salary_ledger_entries', row: {id: nextId(key), source_type: 'adjustment', source_id: s.source_id, calculation_scope: locked.calculation_scope,
      scope_id: scopeId, period_key: periodKey, line_id: s.line_id, entry_kind: 'adjustment', amount_fen: delta, revision_id: e?.revision_id ?? locked.revision_id,
      status: 'confirmed', reverses_entry_id: null, reason, calculation_hash: '', output_hash: '', server_revision: null, confirmed_at: stamp, settled_at: null, created_at: stamp}});
  } else {
    const key = lineKey(s.source_type, s.source_id, s.line_id);
    const e = active.get(key);
    const w = desiredEntries(desired).get(key);
    if (s.entry_id && (!e || e.id !== s.entry_id)) throw failure('调整建议已过时，请刷新后重试', 409, 'E_STALE');
    if ((e?.amount_fen ?? 0) === (w?.amountFen ?? 0) && !(e && !w)) throw failure('调整建议已过时，请刷新后重试', 409, 'E_STALE');
    if (e) writes.push({table: 'salary_ledger_entries', row: {id: nextId(key), source_type: e.source_type, source_id: e.source_id, calculation_scope: e.calculation_scope,
      scope_id: e.scope_id, period_key: e.period_key, line_id: e.line_id, entry_kind: 'reversal', amount_fen: -e.amount_fen, revision_id: e.revision_id,
      status: 'confirmed', reverses_entry_id: e.id, reason, calculation_hash: '', output_hash: '', server_revision: null, confirmed_at: stamp, settled_at: null, created_at: stamp}});
    if (w) writes.push({table: 'salary_ledger_entries', row: {id: nextId(key), source_type: w.sourceType, source_id: w.sourceId, calculation_scope: 'institution',
      scope_id: w.scopeId, period_key: w.periodKey, line_id: w.lineId, entry_kind: entryKind(w.kind), amount_fen: w.amountFen, revision_id: w.revisionId,
      status: 'confirmed', reverses_entry_id: null, reason, calculation_hash: w.calculationHash, output_hash: w.outputHash, server_revision: null,
      confirmed_at: stamp, settled_at: null, created_at: stamp}});
  }
  const entries = writes.map(w => w.row.id);
  writes.push({table: 'salary_adjustment_suggestions', row: {...s, status: 'applied', updated_at: stamp}});
  const revision = commit(writes, {salary: {resultHash: desired.resultHash, core: CORE_VERSION, corrected: s.id}}, rev => stampRevision(writes, rev));
  return {revision, resultHash: desired.resultHash, entries};
}
