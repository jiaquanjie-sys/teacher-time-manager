import {test} from 'node:test';
import assert from 'node:assert/strict';
import {mkdtempSync, rmSync, readFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createService} from '../src/server.mjs';
import {bootstrapSync, pushSync, pullSync, completeLesson, configureSalaryLedger, settleSalaryRecord, confirmSalaryAdjustment, salaryLedgerStatus, runDueSalaryWork} from '../src/record-sync.mjs';
import {requestEngine, createCalculationLimiter} from '../src/salary-engine.mjs';
import {computeSalaryState, createMembershipIndex} from '../src/salary-ledger-core.mjs';
import {loadSalaryAccount, packageResolver, activeEntries, assertSingleOwner} from '../src/salary-ledger.mjs';
import {materialize, packageText, summarize, packageFile, contentHash} from '../tool/salary-ledger-fixtures.mjs';
import {syncSchema} from '../src/sync-schema.mjs';

const fixtures = JSON.parse(readFileSync(new URL('./fixtures/salary-ledger/scenarios.json', import.meta.url), 'utf8'));

test('shared scenarios: the server core reproduces the hashes and amounts the client core must match', () => {
  assert.equal(fixtures.scenarios.length, 9);
  for (const s of fixtures.scenarios) {
    const result = computeSalaryState(materialize(s.state), {engine: requestEngine, packageText, ...s.options});
    assert.deepEqual(summarize(result), s.expect, s.name);
  }
  const [first, second, third, fourth, fields, groups, rolledBack, settlement, reswitched] = fixtures.scenarios.map(s => s.expect);
  // 回退改回后再次切换：奖励已交给旧算法奖励课 w-w，只按单节课计价一次；权益与事件保持原状，不取消、不撤销、不再兑现。
  assert.deepEqual(reswitched.redemptions, {});
  assert.deepEqual(reswitched.sessions['w-w'].lines, [['conversion_reward', 18000, false]]);
  assert.deepEqual(reswitched.obligations.map(o => o.slice(0, 2)), [['conversion_reward:conv:t-c', 'cancelled'], ['conversion_reward:conv:t-w', 'fulfilled']]);
  assert.deepEqual(reswitched.obligationEvents.filter(([id]) => id.includes(':conv:t-w')).map(([, type]) => type), ['created', 'redeemed', 'reversed']);
  // 兑现金额结算方式：声明 per_lesson 的可单独结算，未声明的为 with_period；金额相同。
  assert.deepEqual(Object.entries(settlement.redemptions).map(([id, r]) => [id, r.totalFen, r.settlement]).sort(), [
    ['conversion_reward:conv:td@lesson:nd', 18000, 'with_period'], ['conversion_reward:conv:tp@lesson:np', 18000, 'per_lesson']]);
  assert.equal(second.redemptions['conversion_reward:conv:t1@lesson:n1'].settlement, 'with_period');
  // 回退到旧算法（D18）：权益原样保留（不取消），已有事件不撤销；保留的兑现 retained，改回的 reversed；不再产生兑现金额。
  assert.deepEqual(rolledBack.obligations.map(o => o.slice(0, 3)), [['conversion_reward:conv:t1', 'fulfilled', '0'],
    ['conversion_reward:conv:t2', 'fulfilled', '0'], ['conversion_reward:conv:t3', 'active', '2']]);
  assert.deepEqual(rolledBack.obligationEvents.filter(([id]) => id.includes(':rollback:')), [
    ['conversion_reward:conv:t1:redeemed:lesson:s1:rollback:mig-rollback-1', 'retained'],
    ['conversion_reward:conv:t2:redeemed:lesson:s2:rollback:mig-rollback-1', 'reversed']]);
  assert.ok(!rolledBack.obligationEvents.some(([, type]) => type === 'cancelled' || type === 'revoked'));
  assert.deepEqual(rolledBack.redemptions, {});
  const rolledBackState = fixtures.scenarios[6].state;
  const reasons = computeSalaryState(materialize(rolledBackState), {engine: requestEngine, packageText}).obligationEvents
    .filter(e => e.id.includes(':rollback:')).map(e => [e.event_type, e.reason, e.trigger_event_id, e.order_key !== '']);
  assert.deepEqual(reasons, [['retained', '回退到旧算法：按选择保留已结算的兑现', 'lesson:s1', true], ['reversed', '回退到旧算法', 'lesson:s2', true]]);
  // 自定义字段：本包字段 + 别名（level → studentLevel）+ 已迁移的 schemaVersion 2 + 机构字段 = 90 + 10 + 12.5 + 5 + 3。
  assert.equal(fields.sessions.f1.totalFen, 12050);
  // 改类型未迁移（只有 allowance:1）停止计算；映射为空（allowance:2 为 null）后恢复；
  // 其他规则包的同名字段不混用（s3 取本包 false），只有其他包同名旧值的学生必须先映射。
  assert.deepEqual(fields.blocked, [['f2', 'E_FIELD_MIGRATION'], ['g2', 'E_FIELD_MIGRATION']]);
  assert.equal(fields.sessions.f5.totalFen, 9300);
  assert.deepEqual(fields.sessions.g1.lines.find(l => l[0] === 'renew'), ['renew', 0, false]);
  // 计薪组：11 月只有 inst-1（inst-2 的 11 月加入被 12 月加入取代），组内 4 小时超出 1 小时 → 20 元；绩效 A → 50 元；
  // 12 月两个机构合计 5 小时 → 40 元。组内机构的同名期间明细由计薪组唯一归属，组外机构不受影响。
  const period = (scope, id, key) => groups.periods.find(p => p.scope === scope && p.scopeId === id && p.periodKey === key);
  assert.deepEqual(period('group', 'grp-1', '2026-11').lines, [['overtime_bonus', 2000], ['group_level_bonus', 5000]]);
  assert.deepEqual(period('group', 'grp-1', '2026-12').lines, [['overtime_bonus', 4000], ['group_level_bonus', 0]]);
  assert.deepEqual(period('institution', 'inst-1', '2026-11').lines.map(l => l[0]), ['lesson_count_bonus']);
  assert.deepEqual(period('institution', 'inst-2', '2026-11').lines.map(l => l[0]), ['overtime_bonus', 'lesson_count_bonus']);
  assert.deepEqual(period('institution', 'inst-2', '2026-12').lines.map(l => l[0]), ['lesson_count_bonus']);
  assert.deepEqual(period('institution', 'inst-3', '2026-11').lines.map(l => l[0]), ['overtime_bonus', 'lesson_count_bonus']);
  assert.deepEqual(groups.problems.map(p => p.slice(1)), [['E_GROUP_LINE_DUPLICATE', 'inst-1', '2026-11'],
    ['E_GROUP_LINE_DUPLICATE', 'inst-1', '2026-12'], ['E_GROUP_LINE_DUPLICATE', 'inst-2', '2026-12']]);
  // 来源试听已删除，规则声明保留：权益照常兑现；10 天未兑现的到期作废；「奖励禁用」的转化不产生权益。
  assert.equal(fourth.redemptions['signup_reward:conv:t-keep@lesson:k1'].totalFen, 18000);
  assert.deepEqual(fourth.obligations.map(o => o.slice(0, 3)), [['signup_reward:conv:t-exp', 'expired', '2'], ['signup_reward:conv:t-keep', 'fulfilled', '0']]);
  assert.ok(fourth.obligationEvents.some(([id, type]) => id === 'signup_reward:conv:t-keep:retained:source' && type === 'retained'));
  assert.ok(fourth.obligationEvents.some(([id, type]) => id === 'signup_reward:conv:t-exp:expired:asOf' && type === 'expired'));
  // 学生已升高二：已完成的课按完成时冻结的高一价格计。
  assert.equal(fourth.sessions.g1.totalFen, 9000);
  // 同一时刻两节课按逻辑时钟依次累计：19.5 → 20.5 小时跨过 20 小时门槛，两节都不被排除。
  assert.deepEqual([first.sessions.a3.totalFen, first.sessions.a2.totalFen], [9750, 10500]);
  assert.deepEqual(first.frozen, ['a0']);
  assert.equal(first.sessions.a4.lines[0][0], 'no_show');
  assert.equal(first.sessions.a4.totalFen, 1500);
  assert.deepEqual(first.periods[0].lines, [['overtime_bonus', 2500], ['lesson_count_bonus', 400]]);
  // 参数「今天」生效：单节课从 11-10 起用新修订，11 月期间仍用期初修订，新修订从 12 月起计期间。
  assert.deepEqual([second.sessions.p1.revisionId, second.sessions.p2.revisionId], ['o1', 'o2']);
  assert.deepEqual(second.periods.map(p => [p.periodKey, p.revisionId]), [['2026-11', 'o1'], ['2026-12', 'o2']]);
  // 按创建时计价：创建时的修订 o1 与高一资料 → 90 × 2；按兑现时计价：兑现时的修订与高二资料 → 130 × 2。
  assert.equal(second.redemptions['conversion_reward:conv:t1@lesson:n1'].totalFen, 18000);
  assert.equal(third.redemptions['conversion_reward:conv:t1@lesson:n1'].totalFen, 26000);
  // 规则未声明鸽子课：没有薪资；规则不可用：阻止计算，不按默认值代算。
  assert.deepEqual(third.sessions.n2.lines, []);
  assert.deepEqual(third.blocked, [['x1', 'E_RULE_UNAVAILABLE']]);
});

// ------------------------------------------------------------------ 集成

const stamp = '2026-11-01T00:00:00.000Z';
const PKG = 'fixture.ledger.cumulative';
const rows = {
  pkg: (id = PKG) => ({package_id: id, version: '1.0.0', content_hash: contentHash(id), source: 'authored', share_code: null, content: packageFile(id), hidden: 0, created_at: stamp, updated_at: stamp}),
  institution: id => ({id, name: id, calc_mode: 'rules', created_at: stamp, updated_at: stamp}),
  student: (id, inst, grade = 'senior_1', rate = null) => ({id, name: id, institution_id: inst, grade_level: grade, custom_hourly_rate: rate, created_at: stamp, updated_at: stamp}),
  grade: (inst, level, label) => ({institution_id: inst, grade_level: level, hourly_rate: 0, grade_label: label}),
  revision: (id, inst, params = {}, pkg = PKG) => ({id, institution_id: inst, package_id: pkg, version: '1.0.0', package_source: 'user', content_hash: contentHash(pkg),
    params_snapshot: JSON.stringify(params), reason: '', created_at: stamp}),
  event: (id, inst, stage, rev, from) => ({id, institution_id: inst, stage, kind: 'apply', revision_id: rev, effective_from: from, effective_timezone: 'Asia/Shanghai',
    supersedes_event_id: null, reason: '', created_at: stamp}),
  session: (id, cls, utc, minutes, extra = {}) => ({id, class_id: cls, scheduled_at: utc, actual_start: utc, actual_end: null, status: 'completed', duration_minutes: minutes,
    lesson_type: 'regular', notes: '', completion_snapshot: '{}', trial_kind: null, institution_id: null, pricing_order_key: `${utc}|000000|${id}`,
    occurrence_timezone: 'Asia/Shanghai', occurrence_local_date: utc.slice(0, 10), linked_schedule_id: null, occurrence_key: null, created_at: stamp, updated_at: stamp, ...extra}),
};
const keyOf = {
  user_rule_packages: r => [r.package_id, r.version], salary_institution_grade_rates: r => [r.institution_id, r.grade_level],
};

function account() {
  const directory = mkdtempSync(join(tmpdir(), 'ttm-salary-ledger-'));
  const s = createService({directory});
  s.db.prepare('INSERT INTO users VALUES(?,?,?,?)').run('u', 'u@example.com', 's', 'h');
  let now = Date.parse('2026-11-20T04:00:00.000Z');
  configureSalaryLedger(s.db, {clock: () => now, limiter: createCalculationLimiter({max: 1000}), authority: 'server'});
  const boot = bootstrapSync(s.db, 'u', {revision: 0});
  let n = 0;
  const version = (table, key) => s.db.prepare('SELECT version FROM sync_records WHERE user_id=? AND table_name=? AND record_key=?').get('u', table, key)?.version ?? 0;
  const push = (items, view) => pushSync(s.db, 'u', {generation: boot.generation, operationId: `op${String(++n).padStart(14, '0')}`,
    records: items.map(([table, row]) => {
      const key = JSON.stringify(keyOf[table]?.(row) ?? [row.id]);
      return {table, key, baseVersion: version(table, key), row};
    })}, now, view);
  const stored = table => s.db.prepare('SELECT payload FROM sync_records WHERE user_id=? AND table_name=? AND payload IS NOT NULL ORDER BY record_key').all('u', table).map(r => JSON.parse(r.payload));
  const ledger = () => stored('salary_ledger_entries');
  const entries = sourceId => ledger().filter(e => e.source_id === sourceId).sort((a, b) => a.id < b.id ? -1 : 1);
  return {s, boot, push, stored, ledger, entries, at: iso => { now = Date.parse(iso); }, get now() { return now; },
    close: async () => { await s.close(); rmSync(directory, {recursive: true, force: true}); }};
}

const setup = (inst = 'inst-r', pkg = PKG) => [
  ['user_rule_packages', rows.pkg(pkg)], ['salary_institutions', rows.institution(inst)],
  ['salary_institution_grade_rates', rows.grade(inst, 'senior_1', '高一')], ['salary_institution_grade_rates', rows.grade(inst, 'senior_2', '高二')],
  ['institution_rule_revisions', rows.revision('r1', inst, {}, pkg)],
  ...['session', 'obligation', 'period'].map(stage => ['institution_rule_effective_events', rows.event(`e-${stage}`, inst, stage, 'r1', '2026-11-01')]),
];

test('a push is confirmed by server recomputation; unsettled changes reverse and re-enter, settled ones only suggest', async () => {
  const a = account();
  try {
    const receipt = a.push([...setup(), ['tutoring_classes', rows.student('stu', 'inst-r')],
      ['tutoring_sessions', rows.session('s1', 'stu', '2026-11-02T02:00:00.000Z', 1170)],
      ['tutoring_sessions', rows.session('s2', 'stu', '2026-11-03T02:00:00.000Z', 60)],
      ['tutoring_sessions', rows.session('s3', 'stu', '2026-11-03T02:00:00.000Z', 60)]]);
    assert.equal(receipt.salary.status, 'confirmed');
    // 客户端预览与服务器确认使用同一核心与引擎：结果哈希一致。
    const {state, userPackages} = loadSalaryAccount(a.s.db, 'u');
    const preview = computeSalaryState(state, {engine: requestEngine, packageText: packageResolver(a.s.db, userPackages)});
    assert.equal(receipt.salary.resultHash, preview.resultHash);
    assert.deepEqual(a.ledger().filter(e => e.source_type === 'session').map(e => [e.source_id, e.amount_fen, e.status, e.output_hash]).sort(),
      preview.sessions.map(x => [x.sessionId, x.totalFen, 'confirmed', x.outputHash]).sort());
    assert.deepEqual(a.ledger().map(e => e.server_revision), a.ledger().map(() => receipt.salary.revision));
    assert.deepEqual(a.stored('salary_period_records').map(r => [r.line_id, r.status, r.amount_fen]).sort(),
      [['lesson_count_bonus', 'preview', 300], ['overtime_bonus', 'preview', 11500]]);
    const pulled = pullSync(a.s.db, 'u', {generation: a.boot.generation, cursor: 0});
    const server = pulled.changes.find(c => c.operationId.startsWith('server-salary-'));
    assert.equal(server.salary.resultHash, receipt.salary.resultHash);
    assert.ok(server.records.some(r => r.table === 'salary_ledger_entries'));
    // 旧版客户端看不到框架表。
    const oldPull = pullSync(a.s.db, 'u', {generation: a.boot.generation, cursor: 0}, syncSchema.view(49));
    assert.ok(oldPull.changes.flatMap(c => c.records).every(r => !r.table.startsWith('salary_ledger') && r.table !== 'salary_period_records'));

    // 未结算：改时长后自动「冲销 + 重记」，后面的课按新的累计课时重算。
    a.push([['tutoring_sessions', rows.session('s1', 'stu', '2026-11-02T02:00:00.000Z', 1200)]]);
    assert.deepEqual(a.entries('s1').map(e => [e.entry_kind, e.amount_fen, e.reverses_entry_id]),
      [['normal', 175500, null], ['reversal', -175500, a.entries('s1')[0].id], ['normal', 180000, null]]);
    assert.deepEqual(activeEntries(a.ledger()).active.get('session\u0000s3\u0000regular').amount_fen, 10500);

    // 结算后原记录不可改：再次修改只形成待确认建议。
    const settled = settleSalaryRecord(a.s.db, 'u', {kind: 'session', sessionId: 's1'}, a.now);
    assert.equal(settled.settled.length, 1);
    const before = a.entries('s1');
    a.push([['tutoring_sessions', rows.session('s1', 'stu', '2026-11-02T02:00:00.000Z', 1170)]]);
    assert.deepEqual(a.entries('s1'), before);
    const suggestion = salaryLedgerStatus(a.s.db, 'u').suggestions.find(x => x.source_id === 's1');
    assert.deepEqual([suggestion.current_fen, suggestion.expected_fen, suggestion.entry_id, suggestion.scope_id, suggestion.period_key],
      [180000, 175500, before.at(-1).id, 'inst-r', '2026-11']);
    // 建议是服务器来源的同步记录（迁移 051）：新版设备拉取后显示「需确认调整」，结构 50 的设备看不到。
    const synced = pullSync(a.s.db, 'u', {generation: a.boot.generation, cursor: 0}).changes.flatMap(c => c.records)
      .filter(r => r.table === 'salary_adjustment_suggestions');
    assert.ok(synced.some(r => r.row.id === suggestion.id && r.row.status === 'open' && Number.isInteger(r.row.server_revision)));
    assert.ok(pullSync(a.s.db, 'u', {generation: a.boot.generation, cursor: 0}, syncSchema.view(50)).changes
      .flatMap(c => c.records).every(r => r.table !== 'salary_adjustment_suggestions' && !('occurrence_local_time' in (r.row ?? {}))));

    // 客户端提交的金额只作诊断，不改账。
    const forged = {...before.at(-1), amount_fen: 1, status: 'confirmed', settled_at: null};
    a.push([['salary_ledger_entries', forged]]);
    assert.deepEqual(a.entries('s1'), before);
    assert.ok(a.s.db.prepare("SELECT 1 FROM salary_ledger_diagnostics WHERE user_id='u' AND kind='client_derived_rows'").get());

    // 用户确认后追加等额冲销与重记，原已结算记录不变。
    confirmSalaryAdjustment(a.s.db, 'u', {suggestionId: suggestion.id}, a.now);
    const after = a.entries('s1');
    assert.deepEqual(after.slice(0, before.length), before);
    assert.deepEqual(after.slice(before.length).map(e => [e.entry_kind, e.amount_fen, e.reverses_entry_id, e.reason.startsWith('确认调整')]),
      [['reversal', -180000, before.at(-1).id, true], ['normal', 175500, null, true]]);
    assert.equal(after.find(e => e.id === before.at(-1).id).status, 'settled');
    assert.equal(salaryLedgerStatus(a.s.db, 'u').suggestions.some(x => x.source_id === 's1'), false);
    assert.equal(a.stored('salary_adjustment_suggestions').find(x => x.id === suggestion.id).status, 'applied');
    assert.throws(() => confirmSalaryAdjustment(a.s.db, 'u', {suggestionId: suggestion.id}, a.now), /已过时/);
  } finally { await a.close(); }
});

test('period lines lock after closeDelayDays on the server; late offline edits only become suggestions', async () => {
  const a = account();
  try {
    a.at('2026-12-03T04:00:00.000Z');
    a.push([...setup(), ['tutoring_classes', rows.student('stu', 'inst-r')],
      ['tutoring_sessions', rows.session('s1', 'stu', '2026-11-02T02:00:00.000Z', 720)]]);
    assert.equal(salaryLedgerStatus(a.s.db, 'u').state.next_lock_due, '2026-12-04');
    assert.ok(a.stored('salary_period_records').every(r => r.status === 'preview'));
    assert.throws(() => settleSalaryRecord(a.s.db, 'u', {kind: 'period', institutionId: 'inst-r', periodKey: '2026-11', lineId: 'overtime_bonus'}, a.now), /自动锁定/);
    // lock_on_settle：用户发起，服务器复算后结算。
    const settled = settleSalaryRecord(a.s.db, 'u', {kind: 'period', institutionId: 'inst-r', periodKey: '2026-11', lineId: 'lesson_count_bonus'}, a.now);
    assert.equal(settled.amountFen, 100);

    // 北京时间 12-04 零点前，定时任务不锁定；零点后下一次同步时服务器锁定 11 月（惰性执行）。
    assert.equal(runDueSalaryWork(a.s.db, Date.parse('2026-12-03T15:59:00.000Z')), 0);
    a.at('2026-12-03T16:00:00.000Z');
    pullSync(a.s.db, 'u', {generation: a.boot.generation, cursor: 0});
    assert.equal(runDueSalaryWork(a.s.db, a.now), 0);
    const locked = a.stored('salary_period_records').find(r => r.line_id === 'overtime_bonus' && r.status === 'locked');
    assert.equal(locked.amount_fen, 2000);
    assert.equal(a.ledger().find(e => e.source_type === 'period' && e.line_id === 'overtime_bonus').amount_fen, 2000);

    // 离线设备迟到的 11 月修改：源数据照收，已锁定金额不变，形成调整建议。
    a.push([['tutoring_sessions', rows.session('s1', 'stu', '2026-11-02T02:00:00.000Z', 780)],
      ['tutoring_sessions', rows.session('s2', 'stu', '2026-11-05T02:00:00.000Z', 60)]]);
    assert.deepEqual(a.stored('salary_period_records').find(r => r.id === locked.id), locked);
    assert.deepEqual(a.entries('s1').map(e => e.amount_fen), [108000]);
    assert.equal(a.entries('s2').length, 0);
    const suggestions = salaryLedgerStatus(a.s.db, 'u').suggestions;
    assert.deepEqual(suggestions.map(x => [x.source_type, x.source_id, x.line_id, x.current_fen, x.expected_fen]).sort(), [
      ['period', 'inst-r|2026-11', 'lesson_count_bonus', 100, 200],
      ['period', 'inst-r|2026-11', 'overtime_bonus', 2000, 4000],
      ['session', 's1', 'regular', 108000, 117000],
      ['session', 's2', 'regular', 0, 9000],
    ].sort());
    const overtime = suggestions.find(x => x.line_id === 'overtime_bonus');
    confirmSalaryAdjustment(a.s.db, 'u', {suggestionId: overtime.id}, a.now);
    const adjustment = a.ledger().find(e => e.source_type === 'adjustment');
    assert.deepEqual([adjustment.entry_kind, adjustment.amount_fen, adjustment.period_key], ['adjustment', 2000, '2026-11']);
    assert.deepEqual(a.stored('salary_period_records').find(r => r.id === locked.id), locked);
    assert.equal(salaryLedgerStatus(a.s.db, 'u').suggestions.some(x => x.line_id === 'overtime_bonus'), false);
  } finally { await a.close(); }
});

test('origin pricing keeps the conversion-time revision and student data across a grade change and a parameter change', async () => {
  const a = account();
  try {
    a.push([...setup('inst-o'), ['tutoring_classes', rows.student('pool', 'inst-o')], ['tutoring_classes', rows.student('stu-n', 'inst-o', 'senior_1')],
      ['tutoring_sessions', rows.session('t1', 'pool', '2026-11-03T02:00:00.000Z', 40, {lesson_type: 'trial', trial_kind: 'new_sign',
        completion_snapshot: JSON.stringify({conversion: {toClassId: 'stu-n', at: '2026-11-03T08:00:00.000Z'}})})]]);
    const obligation = a.stored('salary_obligations')[0];
    assert.deepEqual([obligation.id, obligation.status, obligation.revision_id, JSON.parse(obligation.pricing_context).grade.key],
      ['conversion_reward:conv:t1', 'active', 'r1', 'senior_1']);
    a.push([['tutoring_classes', rows.student('stu-n', 'inst-o', 'senior_2')],
      ['institution_rule_revisions', rows.revision('r2', 'inst-o', {grades: {senior_1: {hourly: 120, rewardHours: 2}, senior_2: {hourly: 130, rewardHours: 2}}})],
      ['institution_rule_effective_events', rows.event('e2-session', 'inst-o', 'session', 'r2', '2026-11-10')],
      ['institution_rule_effective_events', rows.event('e2-obligation', 'inst-o', 'obligation', 'r2', '2026-11-10')],
      ['tutoring_sessions', rows.session('n1', 'stu-n', '2026-11-12T02:00:00.000Z', 60)]]);
    assert.deepEqual(a.entries('n1').map(e => [e.amount_fen, e.revision_id]), [[13000, 'r2']]);
    assert.deepEqual(a.entries('conversion_reward:conv:t1@lesson:n1').map(e => [e.source_type, e.line_id, e.amount_fen, e.revision_id]),
      [['obligation', 'conversion_reward', 18000, 'r1']]);
    assert.equal(a.stored('salary_obligations')[0].status, 'fulfilled');
    assert.deepEqual(a.stored('salary_obligation_events').map(e => e.event_type).sort(), ['created', 'redeemed']);
    // 来源转化撤销：未结算的兑现金额自动冲销，权益追加取消与撤销事件。
    a.push([['tutoring_sessions', rows.session('t1', 'pool', '2026-11-03T02:00:00.000Z', 40, {lesson_type: 'trial', trial_kind: 'new_sign'})]]);
    assert.deepEqual(a.entries('conversion_reward:conv:t1@lesson:n1').map(e => e.amount_fen), [18000, -18000]);
    assert.equal(a.stored('salary_obligations')[0].status, 'cancelled');
    assert.deepEqual(a.stored('salary_obligation_events').map(e => e.event_type).sort(), ['cancelled', 'created', 'redeemed', 'revoked']);
  } finally { await a.close(); }
});

test('a rule that keeps obligations on source deletion keeps paying; unredeemed obligations expire on the server by date', async () => {
  const a = account();
  try {
    a.at('2026-11-06T04:00:00.000Z');
    const OB = 'fixture.ledger.obligations';
    const trial = (id, to, at, extra = {}) => rows.session(id, 'pool', at, 40, {lesson_type: 'trial', trial_kind: 'new_sign',
      completion_snapshot: JSON.stringify({conversion: {toClassId: to, at}}), ...extra});
    a.push([...setup('inst-k', OB), ['tutoring_classes', rows.student('pool', 'inst-k')], ['tutoring_classes', rows.student('stu-k', 'inst-k')],
      ['tutoring_classes', rows.student('stu-e', 'inst-k')], ['tutoring_classes', rows.student('stu-off', 'inst-k')],
      ['tutoring_sessions', trial('t1', 'stu-k', '2026-11-02T08:00:00.000Z')],
      ['tutoring_sessions', trial('t2', 'stu-e', '2026-11-01T08:00:00.000Z')],
      ['tutoring_sessions', trial('t3', 'stu-off', '2026-11-03T08:00:00.000Z', {notes: '试听｜转化→stu-off｜奖励禁用'})],
      ['tutoring_sessions', rows.session('k1', 'stu-k', '2026-11-05T02:00:00.000Z', 60)]]);
    assert.deepEqual(a.stored('salary_obligations').map(o => [o.id, o.status]).sort(),
      [['signup_reward:conv:t1', 'fulfilled'], ['signup_reward:conv:t2', 'active']]);
    assert.equal(salaryLedgerStatus(a.s.db, 'u').state.next_lock_due, '2026-11-11');
    const paid = a.entries('signup_reward:conv:t1@lesson:k1');
    assert.deepEqual(paid.map(e => e.amount_fen), [18000]);
    // 删除来源试听：规则声明保留，兑现金额不冲销，权益追加「保留」事件。
    a.push([['tutoring_sessions', trial('t1', 'stu-k', '2026-11-02T08:00:00.000Z', {status: 'cancelled'})]]);
    assert.deepEqual(a.entries('signup_reward:conv:t1@lesson:k1'), paid);
    assert.equal(a.stored('salary_obligations').find(o => o.id === 'signup_reward:conv:t1').status, 'fulfilled');
    assert.ok(a.stored('salary_obligation_events').some(e => e.event_type === 'retained' && e.obligation_id === 'signup_reward:conv:t1'));
    // 到期日前（北京时间 11-10 23:59）定时清扫不处理；到期日零点后作废，不需要等下一节课。
    assert.equal(runDueSalaryWork(a.s.db, Date.parse('2026-11-10T15:59:00.000Z')), 0);
    assert.equal(runDueSalaryWork(a.s.db, Date.parse('2026-11-10T16:00:00.000Z')), 1);
    const expired = a.stored('salary_obligations').find(o => o.id === 'signup_reward:conv:t2');
    assert.deepEqual([expired.status, expired.remaining], ['expired', '2']);
    assert.ok(a.stored('salary_obligation_events').some(e => e.id === 'signup_reward:conv:t2:expired:asOf'));
    assert.equal(salaryLedgerStatus(a.s.db, 'u').state.next_lock_due, null);
  } finally { await a.close(); }
});

test('rate limiting defers recomputation without rejecting source data; unavailable rules never rewrite confirmed amounts', async () => {
  const a = account();
  try {
    let t = 0;
    configureSalaryLedger(a.s.db, {limiter: createCalculationLimiter({max: 1, windowMs: 1000, clock: () => t})});
    a.push([...setup(), ['tutoring_classes', rows.student('stu', 'inst-r')], ['tutoring_sessions', rows.session('s1', 'stu', '2026-11-02T02:00:00.000Z', 60)]]);
    assert.throws(
      () => a.push([['tutoring_sessions', rows.session('s2', 'stu', '2026-11-03T02:00:00.000Z', 60)]]),
      (error) => error.status === 409 && error.message === '记课金额暂时无法确认，本次记课没有保存',
    );
    assert.equal(a.stored('tutoring_sessions').some(row => row.id === 's2'), false);
    t = 2000;
    configureSalaryLedger(a.s.db, {limiter: createCalculationLimiter({max: 1000, clock: () => t})});
    a.push([['tutoring_sessions', rows.session('s2', 'stu', '2026-11-03T02:00:00.000Z', 60)]]);
    assert.equal(a.entries('s2')[0].amount_fen, 9000);

    // 规则内容在服务器上不可用：课次阻止计算，已确认的记录不被冲销。
    configureSalaryLedger(a.s.db, {limiter: createCalculationLimiter({max: 1000})});
    a.push([['user_rule_packages', {...rows.pkg(), content: packageFile('fixture.ledger.current-pricing')}]]);
    a.push([['tutoring_sessions', rows.session('s2', 'stu', '2026-11-03T02:00:00.000Z', 120)]]);
    assert.deepEqual(a.entries('s2').map(e => e.amount_fen), [9000]);
    assert.deepEqual(a.entries('s1').map(e => e.amount_fen), [9000]);
    assert.ok(a.stored('salary_period_records').every(r => r.status === 'preview'));
  } finally { await a.close(); }
});

test('completing a lesson confirms the amount in the same operation and keeps nothing when it cannot be priced', async () => {
  const a = account();
  try {
    a.push([...setup(), ['tutoring_classes', rows.student('stu', 'inst-r')]]);
    const session = rows.session('s9', 'stu', '2026-11-04T02:00:00.000Z', 60);
    const body = (row, operationId) => ({
      generation: a.boot.generation,
      operationId,
      record: {table: 'tutoring_sessions', key: JSON.stringify([row.id]), baseVersion: 0, row},
    });
    const done = completeLesson(a.s.db, 'u', body(session, 'lesson-complete-01'), a.now);
    assert.equal(done.salary.status, 'confirmed');
    assert.equal(a.entries('s9')[0].amount_fen, 9000);
    const again = completeLesson(a.s.db, 'u', body(session, 'lesson-complete-01'), a.now);
    assert.equal(again.operationId, 'lesson-complete-01');
    assert.equal(a.entries('s9').length, 1);
    configureSalaryLedger(a.s.db, {limiter: createCalculationLimiter({max: 1, windowMs: 60_000, clock: () => 0})});
    const priced = completeLesson(a.s.db, 'u', body(rows.session('s10', 'stu', '2026-11-05T02:00:00.000Z', 60), 'lesson-complete-02'), a.now);
    assert.equal(priced.salary.status, 'confirmed');
    assert.throws(
      () => completeLesson(a.s.db, 'u', body(rows.session('s11', 'stu', '2026-11-06T02:00:00.000Z', 60), 'lesson-complete-03'), a.now),
      (error) => error.code === 'E_LESSON_UNPRICED',
    );
    assert.equal(a.stored('tutoring_sessions').some(row => row.id === 's11'), false);
    configureSalaryLedger(a.s.db, {limiter: createCalculationLimiter({max: 1000})});
    a.push([['user_rule_packages', {...rows.pkg(), content: packageFile('fixture.ledger.current-pricing')}]]);
    assert.throws(
      () => completeLesson(a.s.db, 'u', body(rows.session('s12', 'stu', '2026-11-07T02:00:00.000Z', 60), 'lesson-complete-04'), a.now),
      (error) => error.status === 409 && error.message === '记课金额暂时无法确认，本次记课没有保存',
    );
    assert.equal(a.stored('tutoring_sessions').some(row => row.id === 's12'), false);
  } finally { await a.close(); }
});

test('an ordinary completed lesson is settled once, and undoing it reverses that settled amount', async () => {
  const a = account();
  try {
    a.push([...setup(), ['tutoring_classes', rows.student('stu', 'inst-r')]]);
    const session = rows.session('s-settle', 'stu', '2026-11-04T02:00:00.000Z', 60);
    const done = completeLesson(a.s.db, 'u', {
      generation: a.boot.generation,
      operationId: 'lesson-settle-0001',
      record: {table: 'tutoring_sessions', key: JSON.stringify([session.id]), baseVersion: 0, row: session},
    }, a.now);
    assert.equal(done.salary.status, 'confirmed');
    assert.deepEqual(a.entries('s-settle').map(e => [e.amount_fen, e.status]), [[9000, 'settled']]);
    assert.ok(a.stored('salary_period_records').every(r => r.status === 'preview'));
    const again = completeLesson(a.s.db, 'u', {
      generation: a.boot.generation,
      operationId: 'lesson-settle-0001',
      record: {table: 'tutoring_sessions', key: JSON.stringify([session.id]), baseVersion: 0, row: session},
    }, a.now);
    assert.equal(again.operationId, 'lesson-settle-0001');
    assert.equal(a.entries('s-settle').length, 1);
    a.push([['tutoring_sessions', {...session, status: 'scheduled', actual_start: null, actual_end: null}]]);
    assert.deepEqual(a.entries('s-settle').map(e => [e.entry_kind, e.amount_fen]).sort(), [['normal', 9000], ['reversal', -9000]].sort());
    assert.equal(a.entries('s-settle').reduce((sum, e) => sum + e.amount_fen, 0), 0);
  } finally { await a.close(); }
});

test('a time edit from an old client without the new columns derives a fresh pricing key and re-prices the lesson', async () => {
  const a = account();
  try {
    a.push([...setup(), ['tutoring_classes', rows.student('stu', 'inst-r')],
      ['tutoring_sessions', rows.session('s1', 'stu', '2026-11-02T02:00:00.000Z', 1170)],
      ['tutoring_sessions', rows.session('s2', 'stu', '2026-11-03T02:00:00.000Z', 60)]]);
    assert.deepEqual([a.entries('s1')[0].amount_fen, a.entries('s2')[0].amount_fen], [175500, 9750]);
    // 0.2.34 把 s2 挪到 s1 之前；它看不到计价键和冻结日期列，服务器保留旧值，计算时按新时间推导。
    const {institution_id, pricing_order_key, occurrence_timezone, occurrence_local_date, ...old} = rows.session('s2', 'stu', '2026-11-01T02:00:00.000Z', 60);
    a.push([['tutoring_sessions', old]], syncSchema.view(49));
    assert.equal(a.stored('tutoring_sessions').find(r => r.id === 's2').pricing_order_key, '2026-11-03T02:00:00.000Z|000000|s2');
    assert.deepEqual(activeEntries(a.ledger()).active.get('session\u0000s2\u0000regular').amount_fen, 9000);
    // s1 之前多了 1 小时：累计 1 → 20.5，跨过 20 小时门槛 = 19 × 90 + 0.5 × 105。
    assert.deepEqual(activeEntries(a.ledger()).active.get('session\u0000s1\u0000regular').amount_fen, 176250);
  } finally { await a.close(); }
});

test('a join after the decision date is not stored and January no longer uses the group', async () => {
  const index = createMembershipIndex([
    {id: 'm', institution_id: 'inst', group_id: 'g', action: 'join', effective_from: '2026-11-01'},
    {id: 'late', institution_id: 'inst', group_id: 'g', action: 'join', effective_from: '2026-12-07'},
  ], new Map([['inst', {calculation_group_id: 'g'}]]));
  assert.equal(index.resolve('inst', '2026-12-31').groupId, 'g');
  assert.equal(index.resolve('inst', '2026-12-20').groupId, 'g');
  assert.equal(index.resolve('inst', '2027-01-01').groupId, null);
  const a = account();
  try {
    const joined = a.push([['salary_group_membership_events', {id: 'm-late', group_id: 'grp-1', institution_id: 'inst-r', action: 'join',
      effective_from: '2026-12-07', effective_timezone: 'Asia/Shanghai', supersedes_event_id: null, reason: '', created_at: stamp}]]);
    assert.equal(joined.conflicts[0].code, 'E_GROUP_CLOSED');
    assert.equal(a.stored('salary_group_membership_events').some(row => row.id === 'm-late'), false);
    const created = a.push([['salary_calculation_groups', {id: 'grp-new', name: '新组', official_institution_id: null, archived: 0,
      created_at: '2026-12-07T00:00:00.000Z', updated_at: stamp}]]);
    assert.equal(created.conflicts[0].code, 'E_GROUP_CLOSED');
  } finally { await a.close(); }
});

test('calculation groups: the group owns its period lines once, locks on the server, and a second owner is rejected', async () => {
  const a = account();
  const G = 'grp-1';
  const GROUP_PKG = 'fixture.ledger.group';
  const member = (id, inst, from) => ['salary_group_membership_events', {id, group_id: G, institution_id: inst, action: 'join', effective_from: from,
    effective_timezone: 'Asia/Shanghai', supersedes_event_id: null, reason: '', created_at: stamp}];
  const institutionRules = inst => [['salary_institutions', rows.institution(inst)], ['salary_institution_grade_rates', rows.grade(inst, 'senior_1', '高一')],
    ['institution_rule_revisions', rows.revision(`r-${inst}`, inst)],
    ...['session', 'obligation', 'period'].map(stage => ['institution_rule_effective_events', rows.event(`e-${inst}-${stage}`, inst, stage, `r-${inst}`, '2026-11-01')])];
  try {
    a.at('2026-11-20T04:00:00.000Z');
    a.push([['user_rule_packages', rows.pkg()], ['user_rule_packages', rows.pkg(GROUP_PKG)], ...institutionRules('inst-1'), ...institutionRules('inst-2'),
      ['salary_calculation_groups', {id: G, name: '文小星主合同', official_institution_id: null, archived: 0, created_at: stamp, updated_at: stamp}],
      ['salary_group_rule_revisions', {id: 'gr1', group_id: G, package_id: GROUP_PKG, version: '1.0.0', package_source: 'user', content_hash: contentHash(GROUP_PKG),
        params_snapshot: '{}', reason: '', created_at: stamp}],
      ['salary_group_rule_effective_events', {id: 'ge1', group_id: G, stage: 'period', kind: 'apply', revision_id: 'gr1', effective_from: '2026-11-01',
        effective_timezone: 'Asia/Shanghai', supersedes_event_id: null, reason: '', created_at: stamp}],
      member('m1', 'inst-1', '2026-11-01'), member('m2', 'inst-2', '2026-11-01'),
      ['tutoring_classes', rows.student('u1', 'inst-1')], ['tutoring_classes', rows.student('u2', 'inst-2')],
      ['tutoring_sessions', rows.session('s1', 'u1', '2026-11-03T02:00:00.000Z', 600)], ['tutoring_sessions', rows.session('s2', 'u2', '2026-11-04T02:00:00.000Z', 180)]]);
    const records = () => a.stored('salary_period_records');
    // 组内 13 小时：机构级「超课时奖励」（10 小时起）不再由机构输出，组级 3 小时起 → 10 小时 × 20 元。
    assert.deepEqual(records().filter(r => r.status === 'preview').map(r => [r.calculation_scope, r.scope_id, r.line_id, r.amount_fen]).sort(), [
      ['group', G, 'group_level_bonus', 0], ['group', G, 'overtime_bonus', 20000],
      ['institution', 'inst-1', 'lesson_count_bonus', 100], ['institution', 'inst-2', 'lesson_count_bonus', 100],
    ].sort());
    // 组级 lock_on_settle 明细按 groupId 结算；lock_on_period_end 明细由服务器在宽限期后锁定。
    assert.throws(() => settleSalaryRecord(a.s.db, 'u', {kind: 'period', groupId: G, periodKey: '2026-11', lineId: 'overtime_bonus'}, a.now), /自动锁定/);
    assert.equal(settleSalaryRecord(a.s.db, 'u', {kind: 'period', groupId: G, periodKey: '2026-11', lineId: 'group_level_bonus'}, a.now).amountFen, 0);
    a.at('2026-12-03T16:00:00.000Z');
    pullSync(a.s.db, 'u', {generation: a.boot.generation, cursor: 0});
    const locked = records().find(r => r.calculation_scope === 'group' && r.line_id === 'overtime_bonus' && r.status === 'locked');
    assert.equal(locked.amount_fen, 20000);
    const entry = a.ledger().find(e => e.source_type === 'period' && e.source_id === `${G}|2026-11` && e.line_id === 'overtime_bonus');
    assert.deepEqual([entry.calculation_scope, entry.scope_id, entry.amount_fen], ['group', G, 20000]);
    // 锁定后组内机构迟到的修改：组级锁定记录不变，只形成以计薪组为作用域的调整建议。
    a.push([['tutoring_sessions', rows.session('s2', 'u2', '2026-11-04T02:00:00.000Z', 240)]]);
    assert.deepEqual(records().find(r => r.id === locked.id), locked);
    assert.ok(salaryLedgerStatus(a.s.db, 'u').suggestions.some(x => x.source_type === 'period' && x.scope_id === G && x.line_id === 'overtime_bonus'
      && x.current_fen === 20000 && x.expected_fen === 22000));
    // 数据库唯一约束：同一计薪组、期间、lineId 不能有第二条已锁定记录。
    const duplicate = {...locked, id: `${locked.id}:again`};
    assert.throws(() => a.s.db.prepare('INSERT INTO sync_records(user_id,table_name,record_key,version,payload) VALUES(?,?,?,?,?)')
      .run('u', 'salary_period_records', JSON.stringify([duplicate.id]), 1, JSON.stringify(duplicate)), /UNIQUE/);
    assert.throws(() => assertSingleOwner([{scope: 'group', scopeId: G, periodKey: '2026-11', lines: [{lineId: 'x'}]},
      {scope: 'group', scopeId: G, periodKey: '2026-11', lines: [{lineId: 'x'}]}]), /重复输出/);
  } finally { await a.close(); }
});

test('redemptions settle per their declared settlement: per_lesson like a lesson, with_period only with the period (D6, D29)', async () => {
  const a = account();
  try {
    const params = {grades: {senior_1: {hourly: 90, rewardHours: 2}}};
    const conversion = (to, at) => JSON.stringify({conversion: {toClassId: to, at, timezone: 'Asia/Shanghai'}});
    const trial = (id, pool, to, at) => rows.session(id, pool, at, 40, {lesson_type: 'trial', trial_kind: 'new_sign', completion_snapshot: conversion(to, at)});
    const institution = (inst, rev, pkg) => [
      ['salary_institutions', rows.institution(inst)], ['salary_institution_grade_rates', rows.grade(inst, 'senior_1', '高一')],
      ['institution_rule_revisions', rows.revision(rev, inst, params, pkg)],
      ...['session', 'obligation', 'period'].map(stage => ['institution_rule_effective_events', rows.event(`${rev}-${stage}`, inst, stage, rev, '2026-11-01')]),
    ];
    a.push([['user_rule_packages', rows.pkg('fixture.ledger.per-lesson')], ['user_rule_packages', rows.pkg()],
      ...institution('inst-p', 'rp', 'fixture.ledger.per-lesson'), ...institution('inst-d', 'rd', PKG),
      ['tutoring_classes', rows.student('pool-p', 'inst-p')], ['tutoring_classes', rows.student('stu-p', 'inst-p')],
      ['tutoring_classes', rows.student('pool-d', 'inst-d')], ['tutoring_classes', rows.student('stu-d', 'inst-d')],
      ['tutoring_sessions', trial('tp', 'pool-p', 'stu-p', '2026-11-03T08:00:00.000Z')], ['tutoring_sessions', rows.session('np', 'stu-p', '2026-11-05T02:00:00.000Z', 60)],
      ['tutoring_sessions', trial('td', 'pool-d', 'stu-d', '2026-11-03T09:00:00.000Z')], ['tutoring_sessions', rows.session('nd', 'stu-d', '2026-11-05T03:00:00.000Z', 60)]]);
    const perLesson = 'conversion_reward:conv:tp@lesson:np', withPeriod = 'conversion_reward:conv:td@lesson:nd';
    assert.deepEqual([a.entries(perLesson).map(e => [e.amount_fen, e.status]), a.entries(withPeriod).map(e => [e.amount_fen, e.status])],
      [[[18000, 'confirmed']], [[18000, 'confirmed']]]);

    // per_lesson：服务器复算后单独结算；重复请求不重复写入。
    const settled = settleSalaryRecord(a.s.db, 'u', {kind: 'obligation', sourceId: perLesson}, a.now);
    assert.equal(settled.settled.length, 1);
    assert.deepEqual(a.entries(perLesson).map(e => [e.amount_fen, e.status]), [[18000, 'settled']]);
    assert.equal(settleSalaryRecord(a.s.db, 'u', {kind: 'obligation', sourceId: perLesson}, a.now).settled.length, 0);
    // 未声明（with_period）的不能单独结算；不存在的兑现报 E_NOT_FOUND。
    assert.throws(() => settleSalaryRecord(a.s.db, 'u', {kind: 'obligation', sourceId: withPeriod}, a.now), e => e.code === 'E_SETTLEMENT' && e.status === 409);
    assert.throws(() => settleSalaryRecord(a.s.db, 'u', {kind: 'obligation', sourceId: 'conversion_reward:conv:x@lesson:y'}, a.now), e => e.code === 'E_NOT_FOUND');
    assert.deepEqual(a.entries(withPeriod).map(e => e.status), ['confirmed']);

    // D29：已结算的兑现不改原账；来源试听删除后只形成待确认的冲销建议，未结算的兑现自动冲销。
    a.push([['tutoring_sessions', {...trial('tp', 'pool-p', 'stu-p', '2026-11-03T08:00:00.000Z'), status: 'cancelled'}],
      ['tutoring_sessions', {...trial('td', 'pool-d', 'stu-d', '2026-11-03T09:00:00.000Z'), status: 'cancelled'}]]);
    assert.deepEqual(a.entries(perLesson).map(e => [e.entry_kind, e.amount_fen, e.status]), [['normal', 18000, 'settled']]);
    assert.deepEqual(a.entries(withPeriod).map(e => [e.entry_kind, e.amount_fen]), [['normal', 18000], ['reversal', -18000]]);
    const suggestion = salaryLedgerStatus(a.s.db, 'u').suggestions.find(x => x.source_id === perLesson);
    assert.deepEqual([suggestion.source_type, suggestion.current_fen, suggestion.expected_fen], ['obligation', 18000, 0]);
  } finally { await a.close(); }
});
