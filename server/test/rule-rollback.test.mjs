import {test} from 'node:test';
import assert from 'node:assert/strict';
import {mkdtempSync, rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createService} from '../src/server.mjs';
import {issueCodes, redeemCode} from '../src/membership.mjs';
import {packageFile, contentHash} from '../tool/salary-ledger-fixtures.mjs';
import {DatabaseSync} from 'node:sqlite';
import {setFrameworkSettings, compatibilityState, frameworkLaunch, legacyAccounts, installRuleMigration, frozenRollbackItems} from '../src/rule-migration.mjs';

const HEADERS = {'X-TTM-App-Version': '0.2.37', 'X-TTM-Schema': '52'};
const stamp = '2026-11-01T00:00:00.000Z';
const PKG = 'fixture.ledger.obligations';

async function harness() {
  const directory = mkdtempSync(join(tmpdir(), 'ttm-rule-rollback-'));
  let now = Date.parse('2026-11-06T04:00:00.000Z');
  const service = createService({directory, clock: () => now});
  await new Promise(resolve => service.server.listen(0, '127.0.0.1', resolve));
  const base = `http://127.0.0.1:${service.server.address().port}`;
  const call = async (path, method = 'GET', data, token) => {
    const response = await fetch(base + path, {method,
      headers: {'Content-Type': 'application/json', 'X-TTM-Protocol': '2026-12-06', 'X-TTM-Platform': 'windows', 'X-TTM-Client-Now':String(now),'X-TTM-Server-Seen':String(now),...HEADERS, ...(token ? {Authorization: `Bearer ${token}`} : {})},
      body: data ? JSON.stringify(data) : undefined});
    return {status: response.status, body: await response.json()};
  };
  return {service, call, setNow: iso => { now = Date.parse(iso); },
    close: async () => { await service.close(); rmSync(directory, {recursive: true, force: true}); }};
}

const row = {
  pkg: () => ({package_id: PKG, version: '1.0.0', content_hash: contentHash(PKG), source: 'authored', share_code: null, content: packageFile(PKG), hidden: 0, created_at: stamp, updated_at: stamp}),
  institution: (id, mode = 'legacy') => ({id, name: id, calc_mode: mode, created_at: stamp, updated_at: stamp}),
  student: (id, inst, grade) => ({id, name: id, institution_id: inst, grade_level: grade, custom_hourly_rate: null, created_at: stamp, updated_at: stamp}),
  grade: (inst, level, label) => ({institution_id: inst, grade_level: level, hourly_rate: 0, grade_label: label}),
  session: (id, cls, utc, minutes, extra = {}) => ({id, class_id: cls, scheduled_at: utc, actual_start: utc, actual_end: null, status: 'completed',
    duration_minutes: minutes, lesson_type: 'regular', notes: '', completion_snapshot: '{"gradeLevel":"senior_1"}', trial_kind: null, institution_id: 'inst-a',
    pricing_order_key: null, occurrence_timezone: null, occurrence_local_date: null, linked_schedule_id: null, occurrence_key: null, created_at: stamp, updated_at: stamp, ...extra}),
  salary: (id, session, yuan) => ({id, session_id: session, calculated_amount: yuan, adjusted_amount: null, adjustment_reason: null, is_settled: 0, settled_at: null, created_at: stamp}),
  event: (id, stage, kind, revision, supersedes, reason) => ({id, institution_id: 'inst-a', stage, kind, revision_id: revision, effective_from: '2026-11-01',
    effective_timezone: 'Asia/Shanghai', supersedes_event_id: supersedes, reason, created_at: stamp}),
  state: (scopeType, scopeId, status, operationId, kind, extra = {}) => ({id: scopeType === 'account' ? 'account' : `${scopeType}:${scopeId}`, scope_type: scopeType,
    scope_id: scopeId, status, effective_path: 'initial', effective_from: '2026-11-01', migration_operation_id: operationId, operation_kind: kind,
    server_revision: null, details: '{}', updated_at: stamp, ...extra}),
};
const keyOf = (table, r) => JSON.stringify(table === 'user_rule_packages' ? [r.package_id, r.version]
  : table === 'salary_institution_grade_rates' ? [r.institution_id, r.grade_level] : [r.id]);

test('operation table from task 11 is rebuilt once to accept rollback, rebind and forced switch, keeping its rows', () => {
  const db = new DatabaseSync(':memory:');
  db.exec(`CREATE TABLE users(id TEXT PRIMARY KEY); INSERT INTO users VALUES('u');
    CREATE TABLE rule_migration_operations(operation_id TEXT PRIMARY KEY, user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      kind TEXT NOT NULL CHECK(kind IN ('switch','legacy_import')), idempotency_key TEXT NOT NULL, device TEXT NOT NULL DEFAULT '',
      status TEXT NOT NULL CHECK(status IN ('prepared','committed','abandoned')), base_state_version INTEGER NOT NULL, digest TEXT, receipt TEXT,
      created INTEGER NOT NULL, updated INTEGER NOT NULL, committed_at INTEGER, UNIQUE(user_id,idempotency_key));
    INSERT INTO rule_migration_operations VALUES('mig-old','u','switch','k1','A','committed',0,'d','{}',1,1,1);`);
  installRuleMigration(db);
  installRuleMigration(db);
  db.prepare("INSERT INTO rule_migration_operations VALUES('mig-new','u','rollback','k2','A','prepared',1,NULL,NULL,2,2,NULL)").run();
  assert.deepEqual(db.prepare('SELECT operation_id,kind FROM rule_migration_operations ORDER BY created').all().map(r => [r.operation_id, r.kind]),
    [['mig-old', 'switch'], ['mig-new', 'rollback']]);
  assert.throws(() => db.prepare("INSERT INTO rule_migration_operations VALUES('mig-x','u','rollback','k3','A','prepared',1,NULL,NULL,3,3,NULL)").run(),
    /UNIQUE/, '每个账号同时只有一个准备中的操作');
  db.close();
});

test('rollback: D18 revert appends reversal + legacy adjustment, keep marks partial rollback, re-switch reverses the adjustment, compatibility end closes rollback', async () => {
  const h = await harness();
  try {
    const a = await h.call('/v1/register', 'POST', {phone: '13849549444', realName: '回退用户', password: 'test-password-one'});
    let token = a.body.token;
    const userId = a.body.userId;
    redeemCode(h.service.db, userId, issueCodes(h.service.db, {days: 365})[0].code, Date.parse('2026-11-06T04:00:00.000Z'));
    const boot = (await h.call('/v2/sync/bootstrap', 'POST', {revision: 0}, token)).body;
    const versions = new Map();
    const records = items => items.map(([table, r]) => {
      const key = keyOf(table, r);
      return {table, key, baseVersion: versions.get(`${table}:${key}`) ?? 0, row: r};
    });
    const remember = list => { for (const r of list) versions.set(`${r.table}:${r.key}`, r.version); };
    let n = 0;
    const push = async items => {
      const response = await h.call('/v2/sync/push', 'POST', {generation: boot.generation, operationId: `push${String(++n).padStart(14, '0')}`, records: records(items)}, token);
      assert.equal(response.status, 200, JSON.stringify(response.body));
      remember(response.body.records);
    };
    const pullAll = async () => remember((await h.call('/v2/sync/pull', 'POST', {generation: boot.generation, cursor: 0}, token)).body.changes.flatMap(c => c.records));
    const stored = table => h.service.db.prepare('SELECT payload FROM sync_records WHERE user_id=? AND table_name=? AND payload IS NOT NULL').all(userId, table).map(r => JSON.parse(r.payload));
    const ledger = () => stored('salary_ledger_entries');
    const active = () => { const l = ledger(); return l.filter(e => e.entry_kind !== 'reversal' && !l.some(x => x.reverses_entry_id === e.id)); };
    const begin = async (kind, key) => {
      const status = (await h.call('/v2/rule-migration/status', 'GET', undefined, token)).body;
      return h.call('/v2/rule-migration/begin', 'POST', {idempotencyKey: key, stateVersion: status.stateVersion, device: 'A', kind}, token);
    };

    await push([['user_rule_packages', row.pkg()], ['salary_institutions', row.institution('inst-a')],
      ['salary_institution_grade_rates', row.grade('inst-a', 'senior_1', '高一')], ['tutoring_classes', row.student('stu', 'inst-a', 'senior_1')],
      ['tutoring_sessions', row.session('s1', 'stu', '2026-11-03T02:00:00.000Z', 60)], ['tutoring_sessions', row.session('s2', 'stu', '2026-11-04T02:00:00.000Z', 60)],
      ['salary_records', row.salary('rec1', 's1', 95)], ['salary_records', row.salary('rec2', 's2', 95)]]);

    // 切换。
    const sw = (await begin('switch', 'switch-key-000000001')).body.operation.operationId;
    const revision = {id: 'r1', institution_id: 'inst-a', package_id: PKG, version: '1.0.0', package_source: 'user', content_hash: contentHash(PKG),
      params_snapshot: '{}', reason: '迁移助手：首次切换', created_at: stamp};
    const applies = ['session', 'obligation', 'period'].map(stage => row.event(`e-${stage}`, stage, 'apply', 'r1', null, '迁移助手：首次切换'));
    const switchBody = {operationId: sw, generation: boot.generation, records: records([
      ['salary_institutions', row.institution('inst-a', 'rules')], ['institution_rule_revisions', revision], ...applies.map(e => ['institution_rule_effective_events', e]),
      ['rule_migration_state', row.state('account', '', 'active', sw, 'switch')], ['rule_migration_state', row.state('institution', 'inst-a', 'active', sw, 'switch')],
      ['rule_migration_backup', {id: `${sw}:institution:inst-a`, migration_operation_id: sw, entity_type: 'institution', entity_id: 'inst-a', institution_id: 'inst-a',
        payload: JSON.stringify(row.institution('inst-a')), created_at: stamp}]])};
    const switched = await h.call('/v2/rule-migration/commit', 'POST', switchBody, token);
    assert.equal(switched.status, 200, JSON.stringify(switched.body));
    remember(switched.body.records);
    await pullAll();
    const s1Fen = active().filter(e => e.source_id === 's1').reduce((s, e) => s + e.amount_fen, 0);
    assert.ok(s1Fen > 0 && active().some(e => e.source_id === 's2'));
    assert.equal((await h.call('/v2/salary/settle', 'POST', {kind: 'session', sessionId: 's1'}, token)).status, 200);
    await pullAll();
    assert.equal(frameworkLaunch(h.service.db).suggestedCompatibilityEndsOn, '2027-02-06', '上线后 3 个月（D19）');

    // 回退：服务器先确认，已结算项必须逐项选择。
    const rb = (await begin('rollback', 'rollback-key-000001')).body.operation.operationId;
    const stops = applies.map(e => row.event(`stop-${e.stage}`, e.stage, 'stop', null, e.id, '回退到旧算法'));
    const rollbackRecords = status => records([
      ['salary_institutions', row.institution('inst-a', 'legacy')], ...stops.map(e => ['institution_rule_effective_events', e]),
      ['salary_records', {...row.salary('rec1', 's1', 95), is_settled: 1, settled_at: stamp}],
      ['rule_migration_state', row.state('account', '', status, rb, 'rollback')], ['rule_migration_state', row.state('institution', 'inst-a', status, rb, 'rollback')]]);
    const body = (status, decisions) => ({operationId: rb, generation: boot.generation, records: rollbackRecords(status),
      rollback: {institutions: ['inst-a'], groups: [], decisions}});
    assert.deepEqual((await h.call('/v2/rule-migration/commit', 'POST', body('rolled_back', []), token)).body.code, 'E_ROLLBACK_STALE');
    assert.deepEqual((await h.call('/v2/rule-migration/commit', 'POST', body('rolled_back', [{kind: 'session', sourceId: 's1', choice: 'revert', legacyFen: 1}]), token)).body.code,
      'E_ROLLBACK_AMOUNT', '旧算法金额以提交的旧薪资记录为准');
    assert.deepEqual((await h.call('/v2/rule-migration/commit', 'POST', body('rolled_back', [{kind: 'session', sourceId: 's1', choice: 'keep'}]), token)).body.code,
      'E_ROLLBACK_STATE', '保留了新框架金额不能称为完全回退');
    const revertBody = body('rolled_back', [{kind: 'session', sourceId: 's1', choice: 'revert', legacyFen: 9500}]);
    const rolled = await h.call('/v2/rule-migration/commit', 'POST', revertBody, token);
    assert.equal(rolled.status, 200, JSON.stringify(rolled.body));
    assert.deepEqual([rolled.body.rollback.reverted, rolled.body.rollback.kept, rolled.body.rollback.partial], [1, [], false]);
    const inReceipt = rolled.body.records.filter(r => r.table === 'salary_ledger_entries').map(r => r.row);
    assert.deepEqual(inReceipt.map(e => [e.source_type, e.entry_kind, e.reason]).sort(),
      [['migration', 'adjustment', '回退到旧算法'], ['session', 'reversal', '回退到旧算法']], '冲销与旧算法调整在回执中一并确认');
    assert.equal(inReceipt.find(e => e.entry_kind === 'adjustment').amount_fen, 9500);
    remember(rolled.body.records);
    const afterRollback = ledger();
    assert.ok(afterRollback.some(e => e.source_id === 's2' && e.entry_kind === 'reversal' && e.reason === '回退到旧算法'), '未结算金额由复算冲销');
    assert.ok(afterRollback.some(e => e.source_id === 's1' && e.status === 'settled' && e.entry_kind === 'normal'), '原已结算记录不删除');
    assert.deepEqual(active().filter(e => e.source_type === 'session'), []);
    assert.equal(stored('salary_adjustment_suggestions').filter(s => s.status === 'open').length, 0);
    const replay = await h.call('/v2/rule-migration/commit', 'POST', revertBody, token);
    assert.deepEqual([replay.body.replayed, replay.body.rollback.reverted, ledger().length], [true, 1, afterRollback.length], '重复提交不重复记账');
    await pullAll();

    // 再次切换：冲销回退时的旧算法调整，按原生效日重新入账。
    const re = (await begin('switch', 'switch-key-000000002')).body.operation.operationId;
    const reapply = stops.map(e => row.event(`re-${e.stage}`, e.stage, 'apply', 'r1', e.id, '迁移助手：首次切换'));
    const reswitched = await h.call('/v2/rule-migration/commit', 'POST', {operationId: re, generation: boot.generation, records: records([
      ['salary_institutions', row.institution('inst-a', 'rules')], ...reapply.map(e => ['institution_rule_effective_events', e]),
      ['rule_migration_state', row.state('account', '', 'active', re, 'switch')], ['rule_migration_state', row.state('institution', 'inst-a', 'active', re, 'switch')]])}, token);
    assert.equal(reswitched.status, 200, JSON.stringify(reswitched.body));
    assert.deepEqual(reswitched.body.records.filter(r => r.table === 'salary_ledger_entries').map(r => [r.row.source_type, r.row.entry_kind, r.row.reason]),
      [['migration', 'reversal', '再次切换到新框架']]);
    remember(reswitched.body.records);
    await pullAll();
    assert.deepEqual(active().filter(e => e.source_type !== 'session').length, 0);
    assert.deepEqual(active().filter(e => e.source_type === 'session').map(e => e.source_id).sort(), ['s1', 's2']);

    // 部分回退：保留已结算金额。
    assert.equal((await h.call('/v2/salary/settle', 'POST', {kind: 'session', sessionId: 's1'}, token)).status, 200);
    await pullAll();
    const rb2 = (await begin('rollback', 'rollback-key-000002')).body.operation.operationId;
    const stops2 = reapply.map(e => row.event(`stop2-${e.stage}`, e.stage, 'stop', null, e.id, '回退到旧算法'));
    const partial = await h.call('/v2/rule-migration/commit', 'POST', {operationId: rb2, generation: boot.generation, records: records([
      ['salary_institutions', row.institution('inst-a', 'legacy')], ...stops2.map(e => ['institution_rule_effective_events', e]),
      ['rule_migration_state', row.state('account', '', 'partial_rollback', rb2, 'rollback')],
      ['rule_migration_state', row.state('institution', 'inst-a', 'partial_rollback', rb2, 'rollback')]]),
      rollback: {institutions: ['inst-a'], groups: [], decisions: [{kind: 'session', sourceId: 's1', choice: 'keep'}]}}, token);
    assert.equal(partial.status, 200, JSON.stringify(partial.body));
    remember(partial.body.records);
    await pullAll();
    assert.deepEqual([partial.body.rollback.partial, partial.body.rollback.kept.map(k => [k.kind, k.sourceId])], [true, [['session', 's1']]]);
    assert.deepEqual(active().filter(e => e.source_type === 'session').map(e => [e.source_id, e.status]), [['s1', 'settled']], '保留项原账不变');
    assert.equal(stored('salary_adjustment_suggestions').filter(s => s.status === 'open').length, 0, '保留项不再形成调整建议');
    assert.deepEqual(legacyAccounts(h.service.db).map(r => [r.account, r.institutions.map(i => i.status)]), [['partial_rollback', ['partial_rollback']]]);

    // 兼容期：结束后回退入口关闭，可以强制切换（D24）。
    setFrameworkSettings(h.service.db, {compatibilityEndsOn: '2027-02-06'}, 'admin', 1);
    h.setNow('2027-01-10T04:00:00.000Z');
    // 拨动时钟后登录会话按服务器时钟过期，重新登录。
    token = (await h.call('/v1/login', 'POST', {phone: '13849549444', password: 'test-password-one'})).body.token;
    assert.deepEqual(compatibilityState(h.service.db, userId, Date.parse('2027-01-10T04:00:00.000Z')),
      {endsOn: '2027-02-06', remindFrom: '2027-01-07', today: '2027-01-10', reminding: true, ended: false, forcedEffectiveFrom: null});
    assert.equal((await begin('forced_switch', 'forced-key-00000001')).body.code, 'E_COMPAT_OPEN');
    h.setNow('2027-02-07T04:00:00.000Z');
    const login = await h.call('/v1/login', 'POST', {phone: '13849549444', password: 'test-password-one'});
    const status = (await h.call('/v2/rule-migration/status', 'GET', undefined, login.body.token)).body;
    assert.deepEqual([status.compatibility.ended, status.compatibility.forcedEffectiveFrom, status.switches.length], [true, '2027-02-01', 2]);
    const closed = await h.call('/v2/rule-migration/begin', 'POST', {idempotencyKey: 'rollback-key-000003', stateVersion: status.stateVersion, kind: 'rollback'}, login.body.token);
    assert.deepEqual([closed.status, closed.body.code], [409, 'E_COMPAT_ENDED']);
    const forced = await h.call('/v2/rule-migration/begin', 'POST', {idempotencyKey: 'forced-key-00000002', stateVersion: status.stateVersion, kind: 'forced_switch'}, login.body.token);
    assert.equal(forced.status, 200, JSON.stringify(forced.body));
    // 强制切换从当月 1 日起（D24）：保留项所在的 11 月课落在生效日以前，按回退时的选择保留，不形成调整建议。
    const fo = forced.body.operation.operationId;
    const forcedEvents = ['session', 'obligation', 'period'].map(stage => ({...row.event(`forced-${stage}`, stage, 'apply', 'r1', null, '强制切换'), effective_from: '2027-02-01'}));
    const forcedState = extra => ({effective_path: 'forced', effective_from: '2027-02-01', ...extra});
    const committedForced = await h.call('/v2/rule-migration/commit', 'POST', {operationId: fo, generation: boot.generation, records: records([
      ['salary_institutions', row.institution('inst-a', 'rules')], ...forcedEvents.map(e => ['institution_rule_effective_events', e]),
      ['rule_migration_state', row.state('account', '', 'active', fo, 'forced_switch', forcedState())],
      ['rule_migration_state', row.state('institution', 'inst-a', 'active', fo, 'forced_switch',
        forcedState({details: JSON.stringify({keptFromRollback: [{kind: 'session', sourceId: 's1'}]})}))]])}, login.body.token);
    assert.equal(committedForced.status, 200, JSON.stringify(committedForced.body));
    assert.deepEqual(active().filter(e => e.source_type === 'session').map(e => [e.source_id, e.status]), [['s1', 'settled']]);
    assert.equal(stored('salary_adjustment_suggestions').filter(s => s.status === 'open').length, 0);
  } finally {
    await h.close();
  }
});

test('rollback keeps obligation history consistent with D18: kept redemption → retained, reverted → reversed, never revoked or cancelled', async () => {
  const h = await harness();
  try {
    const a = await h.call('/v1/register', 'POST', {phone: '13849549445', realName: '权益回退', password: 'test-password-one'});
    let token = a.body.token;
    const userId = a.body.userId;
    redeemCode(h.service.db, userId, issueCodes(h.service.db, {days: 365})[0].code, Date.parse('2026-11-06T04:00:00.000Z'));
    const boot = (await h.call('/v2/sync/bootstrap', 'POST', {revision: 0}, token)).body;
    const versions = new Map();
    const records = items => items.map(([table, r]) => {
      const key = keyOf(table, r);
      return {table, key, baseVersion: versions.get(`${table}:${key}`) ?? 0, row: r};
    });
    const remember = list => { for (const r of list) versions.set(`${r.table}:${r.key}`, r.version); };
    let n = 0;
    const push = async items => {
      const response = await h.call('/v2/sync/push', 'POST', {generation: boot.generation, operationId: `push${String(++n).padStart(14, '0')}`, records: records(items)}, token);
      assert.equal(response.status, 200, JSON.stringify(response.body));
      remember(response.body.records);
    };
    const pullAll = async () => remember((await h.call('/v2/sync/pull', 'POST', {generation: boot.generation, cursor: 0}, token)).body.changes.flatMap(c => c.records));
    const stored = table => h.service.db.prepare('SELECT payload FROM sync_records WHERE user_id=? AND table_name=? AND payload IS NOT NULL').all(userId, table).map(r => JSON.parse(r.payload));
    const ledger = () => stored('salary_ledger_entries');
    const active = () => { const l = ledger(); return l.filter(e => e.entry_kind !== 'reversal' && !l.some(x => x.reverses_entry_id === e.id)); };
    const begin = async (kind, key) => {
      const status = (await h.call('/v2/rule-migration/status', 'GET', undefined, token)).body;
      return h.call('/v2/rule-migration/begin', 'POST', {idempotencyKey: key, stateVersion: status.stateVersion, device: 'A', kind}, token);
    };
    const CUM = 'fixture.ledger.cumulative';
    const conversion = (to, at) => JSON.stringify({conversion: {toClassId: to, at, timezone: 'Asia/Shanghai'}});
    const trial = (id, to, at) => row.session(id, 'pool', at, 40, {lesson_type: 'trial', trial_kind: 'new_sign', completion_snapshot: conversion(to, at)});

    await push([['user_rule_packages', {...row.pkg(), package_id: CUM, content_hash: contentHash(CUM), content: packageFile(CUM)}],
      ['salary_institutions', row.institution('inst-a')], ['salary_institution_grade_rates', row.grade('inst-a', 'senior_1', '高一')],
      ...['pool', 'stu1', 'stu2'].map(id => ['tutoring_classes', row.student(id, 'inst-a', 'senior_1')]),
      ['tutoring_sessions', trial('t1', 'stu1', '2026-11-02T08:00:00.000Z')], ['tutoring_sessions', trial('t2', 'stu2', '2026-11-02T09:00:00.000Z')],
      ['tutoring_sessions', row.session('s1', 'stu1', '2026-11-05T02:00:00.000Z', 60)], ['tutoring_sessions', row.session('s2', 'stu2', '2026-11-06T02:00:00.000Z', 60)]]);

    const sw = (await begin('switch', 'switch-key-obl-00001')).body.operation.operationId;
    const revision = {id: 'r1', institution_id: 'inst-a', package_id: CUM, version: '1.0.0', package_source: 'user', content_hash: contentHash(CUM),
      params_snapshot: JSON.stringify({grades: {senior_1: {hourly: 90, rewardHours: 2}}}), reason: '迁移助手：首次切换', created_at: stamp};
    const applies = ['session', 'obligation', 'period'].map(stage => row.event(`e-${stage}`, stage, 'apply', 'r1', null, '迁移助手：首次切换'));
    const switched = await h.call('/v2/rule-migration/commit', 'POST', {operationId: sw, generation: boot.generation, records: records([
      ['salary_institutions', row.institution('inst-a', 'rules')], ['institution_rule_revisions', revision], ...applies.map(e => ['institution_rule_effective_events', e]),
      ['rule_migration_state', row.state('account', '', 'active', sw, 'switch')], ['rule_migration_state', row.state('institution', 'inst-a', 'active', sw, 'switch')],
      ['rule_migration_backup', {id: `${sw}:institution:inst-a`, migration_operation_id: sw, entity_type: 'institution', entity_id: 'inst-a', institution_id: 'inst-a',
        payload: JSON.stringify(row.institution('inst-a')), created_at: stamp}]])}, token);
    assert.equal(switched.status, 200, JSON.stringify(switched.body));
    remember(switched.body.records);

    // 11 月期末加 3 天后同步时服务器锁定 11 月：两笔兑现都落在已锁定期间内（D18 的冻结项）。
    h.setNow('2026-12-05T04:00:00.000Z');
    token = (await h.call('/v1/login', 'POST', {phone: '13849549445', password: 'test-password-one'})).body.token;
    await pullAll();
    const keptSource = 'conversion_reward:conv:t1@lesson:s1', revertedSource = 'conversion_reward:conv:t2@lesson:s2';
    const redemptionFen = source => active().filter(e => e.source_type === 'obligation' && e.source_id === source).reduce((s, e) => s + e.amount_fen, 0);
    const [keptFen, revertedFen] = [redemptionFen(keptSource), redemptionFen(revertedSource)];
    assert.ok(keptFen > 0 && revertedFen > 0, '两笔转化奖励已兑现');
    assert.ok(stored('salary_period_records').some(r => r.scope_id === 'inst-a' && r.period_key === '2026-11' && r.status === 'locked'));
    const obligationsBefore = stored('salary_obligations').map(o => [o.id, o.status, o.remaining]).sort();
    const items = frozenRollbackItems(ledger(), stored('salary_period_records'), new Set(['inst-a']), new Set());
    assert.ok(items.has(`obligation:${keptSource}`) && items.has(`obligation:${revertedSource}`));

    // 部分回退：保留第一笔兑现（及其他冻结项），改回第二笔兑现。
    const rb = (await begin('rollback', 'rollback-key-obl-001')).body.operation.operationId;
    const decisions = [...items.values()].map(i => i.kind === 'obligation' && i.sourceId === revertedSource
      ? {kind: i.kind, sourceId: i.sourceId, choice: 'revert', legacyFen: 0} : {kind: i.kind, sourceId: i.sourceId, choice: 'keep'});
    const kept = decisions.filter(d => d.choice === 'keep').map(d => ({kind: d.kind, sourceId: d.sourceId}));
    const details = JSON.stringify({kept});
    const stops = applies.map(e => row.event(`stop-${e.stage}`, e.stage, 'stop', null, e.id, '回退到旧算法'));
    const rolled = await h.call('/v2/rule-migration/commit', 'POST', {operationId: rb, generation: boot.generation, records: records([
      ['salary_institutions', row.institution('inst-a', 'legacy')], ...stops.map(e => ['institution_rule_effective_events', e]),
      ['rule_migration_state', row.state('account', '', 'partial_rollback', rb, 'rollback')],
      ['rule_migration_state', row.state('institution', 'inst-a', 'partial_rollback', rb, 'rollback', {details})]]),
      rollback: {institutions: ['inst-a'], groups: [], decisions}}, token);
    assert.equal(rolled.status, 200, JSON.stringify(rolled.body));
    remember(rolled.body.records);
    await pullAll();

    // 权益历史与 D18 选择一致：不撤销、不取消；保留 → retained，改回 → reversed，原因与账本相同。
    const events = stored('salary_obligation_events');
    assert.ok(!events.some(e => e.event_type === 'revoked' || e.event_type === 'cancelled'), JSON.stringify(events.map(e => [e.id, e.event_type])));
    assert.deepEqual(events.filter(e => e.id.includes(':rollback:')).map(e => [e.id, e.event_type, e.reason]).sort(), [
      [`conversion_reward:conv:t1:redeemed:lesson:s1:rollback:${rb}`, 'retained', '回退到旧算法：按选择保留已结算的兑现'],
      [`conversion_reward:conv:t2:redeemed:lesson:s2:rollback:${rb}`, 'reversed', '回退到旧算法']]);
    assert.deepEqual(stored('salary_obligations').map(o => [o.id, o.status, o.remaining]).sort(), obligationsBefore, '权益状态原样保留');
    // 账本金额不变：保留的兑现仍有效，改回的只由回退追加一次等额冲销。
    assert.deepEqual([redemptionFen(keptSource), redemptionFen(revertedSource)], [keptFen, 0]);
    assert.deepEqual(ledger().filter(e => e.source_id === revertedSource && e.entry_kind === 'reversal').map(e => [e.amount_fen, e.reason]), [[-revertedFen, '回退到旧算法']]);
    assert.equal(stored('salary_adjustment_suggestions').filter(s => s.status === 'open').length, 0);

    // 之后的复算不再追加任何权益事件或账本记录。
    const counts = [events.length, ledger().length];
    await push([['tutoring_classes', {...row.student('pool', 'inst-a', 'senior_1'), name: '试听池'}]]);
    await pullAll();
    assert.deepEqual([stored('salary_obligation_events').length, ledger().length], counts);
  } finally {
    await h.close();
  }
});

test('revert then re-switch: the reward handed to the legacy reward lesson is paid once, obligation history stays accurate, no suggestions', async () => {
  const h = await harness();
  try {
    const a = await h.call('/v1/register', 'POST', {phone: '13849549446', realName: '改回再切换', password: 'test-password-one'});
    const token = a.body.token;
    const userId = a.body.userId;
    redeemCode(h.service.db, userId, issueCodes(h.service.db, {days: 365})[0].code, Date.parse('2026-11-06T04:00:00.000Z'));
    const boot = (await h.call('/v2/sync/bootstrap', 'POST', {revision: 0}, token)).body;
    const versions = new Map();
    const records = items => items.map(([table, r]) => {
      const key = keyOf(table, r);
      return {table, key, baseVersion: versions.get(`${table}:${key}`) ?? 0, row: r};
    });
    const remember = list => { for (const r of list) versions.set(`${r.table}:${r.key}`, r.version); };
    let n = 0;
    const push = async items => {
      const response = await h.call('/v2/sync/push', 'POST', {generation: boot.generation, operationId: `push${String(++n).padStart(14, '0')}`, records: records(items)}, token);
      assert.equal(response.status, 200, JSON.stringify(response.body));
      remember(response.body.records);
    };
    const pullAll = async () => remember((await h.call('/v2/sync/pull', 'POST', {generation: boot.generation, cursor: 0}, token)).body.changes.flatMap(c => c.records));
    const stored = table => h.service.db.prepare('SELECT payload FROM sync_records WHERE user_id=? AND table_name=? AND payload IS NOT NULL').all(userId, table).map(r => JSON.parse(r.payload));
    const ledger = () => stored('salary_ledger_entries');
    const active = () => { const l = ledger(); return l.filter(e => e.entry_kind !== 'reversal' && !l.some(x => x.reverses_entry_id === e.id)); };
    const begin = async (kind, key) => {
      const status = (await h.call('/v2/rule-migration/status', 'GET', undefined, token)).body;
      return h.call('/v2/rule-migration/begin', 'POST', {idempotencyKey: key, stateVersion: status.stateVersion, device: 'A', kind}, token);
    };
    const PER = 'fixture.ledger.per-lesson';
    const conversion = (extra = {}) => JSON.stringify({conversion: {toClassId: 'stu1', at: '2026-11-02T08:00:00.000Z', timezone: 'Asia/Shanghai', ...extra}});
    const trial = (extra = {}) => row.session('t1', 'pool', '2026-11-02T08:00:00.000Z', 40,
      {lesson_type: 'trial', trial_kind: 'new_sign', notes: '试听｜转化→stu1', completion_snapshot: conversion(), ...extra});

    await push([['user_rule_packages', {...row.pkg(), package_id: PER, content_hash: contentHash(PER), content: packageFile(PER)}],
      ['salary_institutions', row.institution('inst-a')], ['salary_institution_grade_rates', row.grade('inst-a', 'senior_1', '高一')],
      ['tutoring_classes', row.student('pool', 'inst-a', 'senior_1')], ['tutoring_classes', row.student('stu1', 'inst-a', 'senior_1')],
      ['tutoring_sessions', trial()]]);

    // 1. 切换。
    const sw = (await begin('switch', 'switch-key-handover-01')).body.operation.operationId;
    const revision = {id: 'r1', institution_id: 'inst-a', package_id: PER, version: '1.0.0', package_source: 'user', content_hash: contentHash(PER),
      params_snapshot: JSON.stringify({grades: {senior_1: {hourly: 90, rewardHours: 2}}}), reason: '迁移助手：首次切换', created_at: stamp};
    const applies = ['session', 'obligation', 'period'].map(stage => row.event(`e-${stage}`, stage, 'apply', 'r1', null, '迁移助手：首次切换'));
    const switched = await h.call('/v2/rule-migration/commit', 'POST', {operationId: sw, generation: boot.generation, records: records([
      ['salary_institutions', row.institution('inst-a', 'rules')], ['institution_rule_revisions', revision], ...applies.map(e => ['institution_rule_effective_events', e]),
      ['rule_migration_state', row.state('account', '', 'active', sw, 'switch')], ['rule_migration_state', row.state('institution', 'inst-a', 'active', sw, 'switch')],
      ['rule_migration_backup', {id: `${sw}:institution:inst-a`, migration_operation_id: sw, entity_type: 'institution', entity_id: 'inst-a', institution_id: 'inst-a',
        payload: JSON.stringify(row.institution('inst-a')), created_at: stamp}]])}, token);
    assert.equal(switched.status, 200, JSON.stringify(switched.body));
    remember(switched.body.records);

    // 2. 下一节正式课兑现奖励；3. 按 per_lesson 单独结算这笔兑现。
    await push([['tutoring_sessions', row.session('n1', 'stu1', '2026-11-05T02:00:00.000Z', 60)]]);
    const R = 'conversion_reward:conv:t1@lesson:n1', O = 'conversion_reward:conv:t1';
    assert.deepEqual(active().filter(e => e.source_id === R).map(e => e.amount_fen), [18000]);
    assert.equal((await h.call('/v2/salary/settle', 'POST', {kind: 'obligation', sourceId: R}, token)).status, 200);
    await pullAll();

    // 4. 回退并改回：旧算法在触发课次另记奖励课 w1（已结算），结构化转化记下交接。
    const rb = (await begin('rollback', 'rollback-key-handover1')).body.operation.operationId;
    const stops = applies.map(e => row.event(`stop-${e.stage}`, e.stage, 'stop', null, e.id, '回退到旧算法'));
    const reward = row.session('w1', 'stu1', '2026-11-05T02:00:00.000Z', 120, {notes: '试听转化奖励｜2'});
    const rolled = await h.call('/v2/rule-migration/commit', 'POST', {operationId: rb, generation: boot.generation, records: records([
      ['salary_institutions', row.institution('inst-a', 'legacy')], ...stops.map(e => ['institution_rule_effective_events', e]),
      ['tutoring_sessions', trial({notes: '试听｜转化→stu1｜奖励已发', completion_snapshot: conversion({legacyRewardSessionId: 'w1'})})],
      ['tutoring_sessions', reward], ['salary_records', {...row.salary('rec-w1', 'w1', 180), is_settled: 1, settled_at: stamp}],
      ['salary_records', row.salary('rec-n1', 'n1', 90)],
      ['rule_migration_state', row.state('account', '', 'rolled_back', rb, 'rollback')], ['rule_migration_state', row.state('institution', 'inst-a', 'rolled_back', rb, 'rollback')]]),
      rollback: {institutions: ['inst-a'], groups: [], decisions: [{kind: 'obligation', sourceId: R, choice: 'revert', legacyFen: 18000}]}}, token);
    assert.equal(rolled.status, 200, JSON.stringify(rolled.body));
    remember(rolled.body.records);
    await pullAll();
    assert.deepEqual(active().filter(e => e.source_type !== 'migration'), [], '回退后没有有效的新框架金额');
    const eventsAfterRollback = stored('salary_obligation_events').map(e => [e.id.replace(O, 'O'), e.event_type, e.reason]).sort();
    assert.deepEqual(eventsAfterRollback, [['O:created', 'created', ''], ['O:redeemed:lesson:n1', 'redeemed', ''],
      [`O:redeemed:lesson:n1:rollback:${rb}`, 'reversed', '回退到旧算法']]);

    // 5. 再次切换：迁移助手保留交接（备注为「奖励已发」→ 规则不再兑现这笔奖励）。
    const re = (await begin('switch', 'switch-key-handover-02')).body.operation.operationId;
    const reapply = stops.map(e => row.event(`re-${e.stage}`, e.stage, 'apply', 'r1', e.id, '迁移助手：回退后再次切换'));
    const reswitched = await h.call('/v2/rule-migration/commit', 'POST', {operationId: re, generation: boot.generation, records: records([
      ['salary_institutions', row.institution('inst-a', 'rules')], ...reapply.map(e => ['institution_rule_effective_events', e]),
      ['tutoring_sessions', trial({notes: '试听｜转化→stu1｜奖励已发',
        completion_snapshot: conversion({rewardEnabled: false, legacyMarker: 'granted', legacyRewardSessionId: 'w1'})})],
      ['rule_migration_state', row.state('account', '', 'active', re, 'switch')], ['rule_migration_state', row.state('institution', 'inst-a', 'active', re, 'switch')]])}, token);
    assert.equal(reswitched.status, 200, JSON.stringify(reswitched.body));
    remember(reswitched.body.records);
    await pullAll();
    // 旧算法奖励课 w1 按单节课计价，与旧算法金额相同（迁移助手随后沿用结算）。
    assert.equal((await h.call('/v2/salary/settle', 'POST', {kind: 'session', sessionId: 'w1'}, token)).status, 200);
    await pullAll();

    // 奖励只付一次：w1 的单节课金额；原兑现只有「已结算 + 回退冲销」，没有再次入账。
    assert.deepEqual(active().filter(e => ['n1', 'w1', R].includes(e.source_id)).map(e => [e.source_id, e.line_id, e.amount_fen, e.status]).sort(),
      [['n1', 'regular', 9000, 'confirmed'], ['w1', 'conversion_reward', 18000, 'settled']]);
    assert.deepEqual(ledger().filter(e => e.source_id === R).map(e => [e.entry_kind, e.amount_fen, e.reason]).sort(),
      [['normal', 18000, ''], ['reversal', -18000, '回退到旧算法']]);
    // 权益与事件原样保留：不取消、不撤销，也不再兑现。
    assert.deepEqual(stored('salary_obligations').map(o => [o.id, o.status, o.remaining]), [[O, 'fulfilled', '0']]);
    assert.deepEqual(stored('salary_obligation_events').map(e => [e.id.replace(O, 'O'), e.event_type, e.reason]).sort(), eventsAfterRollback);
    assert.equal(stored('salary_adjustment_suggestions').filter(s => s.status === 'open').length, 0);
  } finally {
    await h.close();
  }
});
