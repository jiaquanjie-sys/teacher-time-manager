// 生成权威复算的共享样例 test/fixtures/salary-ledger/scenarios.json。
// Node 与 Dart（app_flutter/test/salary_ledger_core_test.dart）都读取该文件并核对结果哈希；
// 改了任一端的计算核心或样例后运行：node tool/salary-ledger-fixtures.mjs
import {readFileSync, writeFileSync} from 'node:fs';
import {requestEngine} from '../src/salary-engine.mjs';
import {computeSalaryState} from '../src/salary-ledger-core.mjs';

const dir = new URL('../test/fixtures/salary-ledger/', import.meta.url);
export const fixturePackages = {
  'fixture.ledger.cumulative': 'cumulative.ttmrule',
  'fixture.ledger.current-pricing': 'current-pricing.ttmrule',
  'fixture.ledger.obligations': 'obligations.ttmrule',
  'fixture.ledger.fields': 'fields.ttmrule',
  'fixture.ledger.fields-b': 'fields-b.ttmrule',
  'fixture.ledger.group': 'group.ttmrule',
  'fixture.ledger.per-lesson': 'per-lesson.ttmrule',
};
export const packageFile = id => readFileSync(new URL(fixturePackages[id], dir), 'utf8');
export const contentHash = id => requestEngine({op: 'canonical', package: packageFile(id)}).result.contentHash;

const stamp = '2026-11-01T00:00:00.000Z';
const institution = (id, mode = 'rules') => ({id, name: id, calc_mode: mode, calculation_group_id: null, created_at: stamp, updated_at: stamp});
const student = (id, inst, grade, rate = null) => ({id, name: id, institution_id: inst, grade_level: grade, custom_hourly_rate: rate, created_at: stamp, updated_at: stamp});
const grade = (inst, level, label) => ({institution_id: inst, grade_level: level, grade_label: label, hourly_rate: 0});
const revision = (id, inst, pkg, params = {}) => ({id, institution_id: inst, package_id: pkg, version: '1.0.0', package_source: 'user',
  content_hash: `@${pkg}`, params_snapshot: JSON.stringify(params), reason: '', created_at: stamp});
const event = (id, inst, stage, rev, from, extra = {}) => ({id, institution_id: inst, stage, kind: 'apply', revision_id: rev, effective_from: from,
  effective_timezone: 'Asia/Shanghai', supersedes_event_id: null, reason: '', created_at: stamp, ...extra});
const all = (prefix, inst, rev, from) => ['session', 'obligation', 'period'].map(stage => event(`${prefix}-${stage}`, inst, stage, rev, from));
const session = (id, cls, utc, minutes, extra = {}) => ({id, class_id: cls, scheduled_at: utc, actual_start: utc, status: 'completed',
  duration_minutes: minutes, lesson_type: 'regular', notes: '', completion_snapshot: '{}', trial_kind: null, institution_id: null,
  pricing_order_key: `${utc}|000000|${id}`, occurrence_timezone: 'Asia/Shanghai', occurrence_local_date: utc.slice(0, 10), created_at: stamp, updated_at: stamp, ...extra});
const grades = (s1, s2) => ({grades: {senior_1: {hourly: s1, rewardHours: 2}, senior_2: {hourly: s2, rewardHours: 2}}});

export function scenarios() {
  return [
    {
      name: '同一时刻跨累计门槛、生效前冻结、跨机构累计、任何课型的鸽子课、自定义时薪与月度期间',
      state: {
        preferences: {timezone: 'Asia/Shanghai'},
        institutions: [institution('inst-r'), institution('inst-l', 'legacy')],
        students: [student('stu-a', 'inst-r', 'senior_1'), student('stu-b', 'inst-r', 'senior_2', 120)],
        gradeRates: [grade('inst-r', 'senior_1', '高一'), grade('inst-r', 'senior_2', '高二')],
        sessions: [
          session('a0', 'stu-a', '2026-10-20T02:00:00.000Z', 300),
          session('a-old', 'stu-a', '2026-10-25T02:00:00.000Z', 600, {institution_id: 'inst-l'}),
          session('a1', 'stu-a', '2026-11-02T02:00:00.000Z', 270, {completion_snapshot: '{"gradeLevel":"senior_1"}'}),
          session('a2', 'stu-a', '2026-11-03T02:00:00.000Z', 60, {pricing_order_key: '2026-11-03T02:00:00.000Z|000001|a2'}),
          session('a3', 'stu-a', '2026-11-03T02:00:00.000Z', 60),
          session('a4', 'stu-a', '2026-11-04T02:00:00.000Z', 40, {lesson_type: 'trial', trial_kind: 'new_sign', completion_snapshot: '{"attendance":"no_show"}'}),
          // 冻结的本地开始时间优先于按时区重新推导的结果（期间输入包含开始时间）。
          session('b1', 'stu-b', '2026-11-04T06:00:00.000Z', 360, {occurrence_local_time: '14:30'}),
          session('b2', 'stu-b', '2026-11-05T06:00:00.000Z', 60, {completion_snapshot: '{"attendance":"no_show"}'}),
          session('b3', 'stu-b', '2026-11-06T06:00:00.000Z', 60, {status: 'cancelled'}),
        ],
        revisions: [revision('r1', 'inst-r', 'fixture.ledger.cumulative')],
        events: all('e1', 'inst-r', 'r1', '2026-11-01'),
        fieldValues: [], obligations: [],
      },
    },
    {
      name: '按创建时计价的转化奖励：学生升年级、参数今天生效、期间阶段从下一期间边界生效',
      state: {
        preferences: {timezone: 'Asia/Shanghai'},
        institutions: [institution('inst-o')],
        students: [student('pool', 'inst-o', 'senior_1'), student('stu-n', 'inst-o', 'senior_2'), student('stu-p', 'inst-o', 'senior_1')],
        gradeRates: [grade('inst-o', 'senior_1', '高一'), grade('inst-o', 'senior_2', '高二')],
        sessions: [
          session('t1', 'pool', '2026-11-03T02:00:00.000Z', 40, {lesson_type: 'trial', trial_kind: 'new_sign',
            completion_snapshot: '{"conversion":{"toClassId":"stu-n","at":"2026-11-03T08:00:00.000Z","localDate":"2026-11-03","timezone":"Asia/Shanghai"}}'}),
          session('p1', 'stu-p', '2026-11-05T02:00:00.000Z', 60),
          session('n1', 'stu-n', '2026-11-12T02:00:00.000Z', 60),
          session('p2', 'stu-p', '2026-11-12T03:00:00.000Z', 60),
          session('p3', 'stu-p', '2026-12-02T03:00:00.000Z', 60),
        ],
        revisions: [revision('o1', 'inst-o', 'fixture.ledger.cumulative', grades(90, 100)), revision('o2', 'inst-o', 'fixture.ledger.cumulative', grades(120, 130))],
        events: [...all('eo1', 'inst-o', 'o1', '2026-11-01'), event('eo2-session', 'inst-o', 'session', 'o2', '2026-11-10'),
          event('eo2-obligation', 'inst-o', 'obligation', 'o2', '2026-11-10'), event('eo2-period', 'inst-o', 'period', 'o2', '2026-11-10')],
        fieldValues: [],
        obligations: [{id: 'conversion_reward:conv:t1', template_id: 'conversion_reward', source_event_id: 'conv:t1', student_id: 'stu-n', institution_id: 'inst-o',
          revision_id: 'o1', pricing_version: 'origin', unit: 'hours', total_value: '2', remaining: '2', status: 'active', expires_at: null, snapshot: '{}',
          created_order_key: '2026-11-03T08:00:00.000Z|000000|conv:t1', created_at: stamp, updated_at: stamp,
          pricing_context: '{"grade":{"key":"senior_1","label":"高一"},"institution":{"fields":{},"id":"inst-o"},"student":{"customHourlyRate":null,"fields":{},"id":"stu-n"}}'}],
      },
    },
    {
      name: '按兑现时计价的转化奖励、规则未声明鸽子课、旧版改过时间的计价键、规则不可用时阻止计算',
      state: {
        preferences: {timezone: 'Asia/Shanghai'},
        institutions: [institution('inst-c'), institution('inst-x')],
        students: [student('pool', 'inst-c', 'senior_1'), student('stu-n', 'inst-c', 'senior_2'), student('stu-x', 'inst-x', 'senior_1')],
        gradeRates: [grade('inst-c', 'senior_1', '高一'), grade('inst-c', 'senior_2', '高二')],
        sessions: [
          session('t1', 'pool', '2026-11-03T02:00:00.000Z', 40, {lesson_type: 'trial', trial_kind: 'new_sign',
            completion_snapshot: '{"conversion":{"toClassId":"stu-n","at":"2026-11-03T08:00:00.000Z"}}'}),
          session('n1', 'stu-n', '2026-11-12T02:00:00.000Z', 60),
          session('n2', 'stu-n', '2026-11-13T02:00:00.000Z', 60, {completion_snapshot: '{"attendance":"no_show"}'}),
          session('n3', 'stu-n', '2026-11-30T17:30:00.000Z', 60, {pricing_order_key: '2026-11-29T17:30:00.000Z|000003|n3', occurrence_local_date: '2026-11-30'}),
          session('x1', 'stu-x', '2026-11-12T02:00:00.000Z', 60),
        ],
        revisions: [revision('c1', 'inst-c', 'fixture.ledger.current-pricing', grades(90, 100)), revision('c2', 'inst-c', 'fixture.ledger.current-pricing', grades(120, 130)),
          revision('x', 'inst-x', 'fixture.ledger.unavailable')],
        events: [...all('ec1', 'inst-c', 'c1', '2026-11-01'), event('ec2-session', 'inst-c', 'session', 'c2', '2026-11-10'),
          event('ec2-obligation', 'inst-c', 'obligation', 'c2', '2026-11-10'), ...all('ex', 'inst-x', 'x', '2026-11-01')],
        fieldValues: [], obligations: [],
      },
    },
    retainedAndExpired(),
    customFields(),
    calculationGroups(),
    rolledBackObligations(),
    redemptionSettlement(),
    reswitchAfterRevert(),
  ];
}

// 回退「改回旧算法」后再次切换（任务 12）：t-w 的兑现已交给旧算法另记的奖励课 w-w（legacyRewardSessionId），
// 权益与事件（创建、兑现、回退冲销）保持原状、不取消不撤销，奖励只由 w-w 按单节课计价一次；
// 对照 t-c：用户把奖励改为「不发」，已存权益照旧取消。
function reswitchAfterRevert() {
  const conversion = (to, at, extra = {}) => JSON.stringify({conversion: {toClassId: to, at, timezone: 'Asia/Shanghai', ...extra}});
  const trial = (id, to, at, extra = {}) => session(id, 'pool', at, 40, {lesson_type: 'trial', trial_kind: 'new_sign', completion_snapshot: conversion(to, at), ...extra});
  const base = {
    preferences: {timezone: 'Asia/Shanghai'},
    institutions: [institution('inst-s')],
    students: ['pool', 'stu-w', 'stu-c'].map(id => student(id, 'inst-s', 'senior_1')),
    gradeRates: [grade('inst-s', 'senior_1', '高一')],
    sessions: [
      trial('t-w', 'stu-w', '2026-11-02T08:00:00.000Z'), trial('t-c', 'stu-c', '2026-11-02T09:00:00.000Z'),
      session('n-w', 'stu-w', '2026-11-05T02:00:00.000Z', 60), session('n-c', 'stu-c', '2026-11-06T02:00:00.000Z', 60),
    ],
    revisions: [revision('s1', 'inst-s', 'fixture.ledger.per-lesson', grades(90, 100))],
    events: all('es', 'inst-s', 's1', '2026-11-01'),
    fieldValues: [], obligations: [],
  };
  const before = computeSalaryState(materialize(base), {engine: requestEngine, packageText});
  const redeemed = before.obligationEvents.find(e => e.event_type === 'redeemed' && e.obligation_id.endsWith(':conv:t-w'));
  if (!redeemed || before.obligations.length !== 2) throw new Error('改回后再次切换样例需要 2 条权益');
  const reversed = {...redeemed, id: `${redeemed.id}:rollback:mig-rollback-2`, event_type: 'reversed', pricing_revision_id: null, pricing_context: null,
    reason: '回退到旧算法'};
  return {
    name: '回退改回后再次切换：奖励已交给旧算法奖励课，权益与事件保持原状、只付一次；用户改为不发奖励的照旧取消',
    state: {
      ...base,
      sessions: [
        trial('t-w', 'stu-w', '2026-11-02T08:00:00.000Z', {notes: '试听｜转化→stu-w｜奖励已发', completion_snapshot: conversion('stu-w', '2026-11-02T08:00:00.000Z',
          {rewardEnabled: false, legacyMarker: 'granted', legacyRewardSessionId: 'w-w'})}),
        trial('t-c', 'stu-c', '2026-11-02T09:00:00.000Z', {completion_snapshot: conversion('stu-c', '2026-11-02T09:00:00.000Z', {rewardEnabled: false})}),
        session('n-w', 'stu-w', '2026-11-05T02:00:00.000Z', 60), session('n-c', 'stu-c', '2026-11-06T02:00:00.000Z', 60),
        session('w-w', 'stu-w', '2026-11-05T02:00:00.000Z', 120, {notes: '试听转化奖励｜2'}),
      ],
      obligations: before.obligations.map(o => ({...o, created_at: stamp, updated_at: stamp})),
      obligationEvents: [...before.obligationEvents, reversed].map(e => ({...e, created_at: stamp})),
    },
  };
}

// 兑现金额的结算方式（D6、D29）：规则包声明 per_lesson 的兑现可单独结算，未声明的按 with_period；
// 两家机构用同一套累计加价规则，只差 conversionReward.settlement，金额完全相同。
function redemptionSettlement() {
  const conversion = (to, at) => JSON.stringify({conversion: {toClassId: to, at, timezone: 'Asia/Shanghai'}});
  const trial = (id, pool, to, at) => session(id, pool, at, 40, {lesson_type: 'trial', trial_kind: 'new_sign', completion_snapshot: conversion(to, at)});
  return {
    name: '兑现金额结算方式：声明 per_lesson 的可单独结算，未声明的随期间结算，金额相同',
    state: {
      preferences: {timezone: 'Asia/Shanghai'},
      institutions: [institution('inst-p'), institution('inst-d')],
      students: [student('pool-p', 'inst-p', 'senior_1'), student('stu-p', 'inst-p', 'senior_1'),
        student('pool-d', 'inst-d', 'senior_1'), student('stu-d', 'inst-d', 'senior_1')],
      gradeRates: [grade('inst-p', 'senior_1', '高一'), grade('inst-d', 'senior_1', '高一')],
      sessions: [
        trial('tp', 'pool-p', 'stu-p', '2026-11-03T08:00:00.000Z'), session('np', 'stu-p', '2026-11-05T02:00:00.000Z', 60),
        trial('td', 'pool-d', 'stu-d', '2026-11-03T09:00:00.000Z'), session('nd', 'stu-d', '2026-11-05T03:00:00.000Z', 60),
      ],
      revisions: [revision('rp', 'inst-p', 'fixture.ledger.per-lesson', grades(90, 100)), revision('rd', 'inst-d', 'fixture.ledger.cumulative', grades(90, 100))],
      events: [...all('ep', 'inst-p', 'rp', '2026-11-01'), ...all('ed', 'inst-d', 'rd', '2026-11-01')],
      fieldValues: [], obligations: [],
    },
  };
}

// 回退（任务 12、D18）：先按规则模式算出权益与兑现，再把机构回到旧算法（停用事件 + 部分回退状态）。
// 已有权益与事件原样保留，「已兑现」不撤销；选择保留的兑现追加 retained 回退事件，另一笔追加 reversed；未兑现的权益保持原状态。
function rolledBackObligations() {
  const conversion = (to, at) => JSON.stringify({conversion: {toClassId: to, at, timezone: 'Asia/Shanghai'}});
  const trial = (id, to, at) => session(id, 'pool', at, 40, {lesson_type: 'trial', trial_kind: 'new_sign', completion_snapshot: conversion(to, at)});
  const base = {
    preferences: {timezone: 'Asia/Shanghai'},
    institutions: [institution('inst-b')],
    students: ['pool', 'stu-1', 'stu-2', 'stu-3'].map(id => student(id, 'inst-b', 'senior_1')),
    gradeRates: [grade('inst-b', 'senior_1', '高一')],
    sessions: [
      trial('t1', 'stu-1', '2026-11-02T08:00:00.000Z'), trial('t2', 'stu-2', '2026-11-02T09:00:00.000Z'), trial('t3', 'stu-3', '2026-11-02T10:00:00.000Z'),
      session('s1', 'stu-1', '2026-11-05T02:00:00.000Z', 60), session('s2', 'stu-2', '2026-11-06T02:00:00.000Z', 60),
    ],
    revisions: [revision('b1', 'inst-b', 'fixture.ledger.cumulative', grades(90, 100))],
    events: all('eb', 'inst-b', 'b1', '2026-11-01'),
    fieldValues: [], obligations: [],
  };
  const before = computeSalaryState(materialize(base), {engine: requestEngine, packageText});
  const redeemed = before.obligationEvents.filter(e => e.event_type === 'redeemed');
  if (redeemed.length !== 2 || before.obligations.length !== 3) throw new Error('回退样例需要 3 条权益、2 笔兑现');
  return {
    name: '回退到旧算法：权益与事件原样保留不撤销，保留的兑现追加 retained、改回的追加 reversed，未兑现的保持原状态',
    state: {
      ...base,
      institutions: [institution('inst-b', 'legacy')],
      events: [...base.events, ...base.events.map(e => event(`${e.id}-stop`, 'inst-b', e.stage, null, e.effective_from,
        {kind: 'stop', supersedes_event_id: e.id, reason: '回退到旧算法'}))],
      obligations: before.obligations.map(o => ({...o, created_at: stamp, updated_at: stamp})),
      obligationEvents: before.obligationEvents.map(e => ({...e, created_at: stamp})),
      migrationStates: [{id: 'institution:inst-b', scope_type: 'institution', scope_id: 'inst-b', status: 'partial_rollback', effective_path: 'initial',
        effective_from: '2026-11-01', migration_operation_id: 'mig-rollback-1', operation_kind: 'rollback', server_revision: null, updated_at: stamp,
        details: JSON.stringify({kept: [{kind: 'obligation', sourceId: `${redeemed[0].obligation_id}@${redeemed[0].trigger_event_id}`}]})}],
    },
  };
}

// 自定义字段（D34）：只读本包声明的字段 ID；按别名取值；改类型（新 schemaVersion）未迁移时停止计算；
// 显式映射为空后恢复；其他规则包的同名字段不混用，只有同名字段旧值的学生必须先映射。
function customFields() {
  const F = 'fixture.ledger.fields', B = 'fixture.ledger.fields-b';
  const value = (definition, owner, id, v) => ({definition_id: definition, owner_type: owner, owner_id: id, value: v, updated_at: stamp});
  return {
    name: '自定义字段：命名空间隔离、别名取值、改类型未迁移时停止计算、映射为空后恢复、其他规则包的同名字段不混用',
    state: {
      preferences: {timezone: 'Asia/Shanghai'},
      institutions: [institution('inst-f'), institution('inst-g')],
      students: ['s1', 's2', 's5'].map(id => student(id, 'inst-f', 'senior_1')).concat(['s3', 's4'].map(id => student(id, 'inst-g', 'senior_1'))),
      gradeRates: [grade('inst-f', 'senior_1', '高一'), grade('inst-g', 'senior_1', '高一')],
      sessions: [
        session('f1', 's1', '2026-11-02T02:00:00.000Z', 60), session('f2', 's2', '2026-11-02T03:00:00.000Z', 60),
        session('f5', 's5', '2026-11-02T04:00:00.000Z', 60), session('g1', 's3', '2026-11-02T05:00:00.000Z', 60),
        session('g2', 's4', '2026-11-02T06:00:00.000Z', 60),
      ],
      revisions: [revision('rf', 'inst-f', F), revision('rg', 'inst-g', B)],
      events: [...all('ef', 'inst-f', 'rf', '2026-11-01'), ...all('eg', 'inst-g', 'rg', '2026-11-01')],
      fieldValues: [
        value(`${F}:renewed:1`, 'student', 's1', 'true'),
        value(`${F}:level:1`, 'student', 's1', '"A"'),
        value(`${F}:allowance:1`, 'student', 's1', '"高"'),
        value(`${F}:allowance:2`, 'student', 's1', '12.5'),
        value(`${F}:teacherRank:1`, 'institution', 'inst-f', '"senior"'),
        value(`${F}:allowance:1`, 'student', 's2', '"中"'),
        value(`${F}:allowance:1`, 'student', 's5', '"低"'),
        value(`${F}:allowance:2`, 'student', 's5', null),
        value(`${B}:renewed:1`, 'student', 's3', 'false'),
        value(`${F}:renewed:1`, 'student', 's3', 'true'),
        value(`${F}:renewed:1`, 'student', 's4', 'true'),
      ],
      obligations: [],
    },
  };
}

// 计薪组（D32、D20）：组级规则读取期间内属于该组的课次；inst-2 原定 11 月加入，被改为 12 月加入（取代事件）；
// 组内机构不再输出与组级明细同一 lineId 的期间明细；组级期间字段只属于该组该期间。
function calculationGroups() {
  const G = 'grp-1';
  const membership = (id, inst, action, from, extra = {}) => ({id, group_id: G, institution_id: inst, action, effective_from: from,
    effective_timezone: 'Asia/Shanghai', supersedes_event_id: null, reason: '', created_at: stamp, ...extra});
  const PKG = 'fixture.ledger.cumulative';
  return {
    name: '计薪组：组级规则读取组内课次、按生效日加入、取代事件、组级明细唯一归属、组级期间字段',
    state: {
      preferences: {timezone: 'Asia/Shanghai'},
      institutions: [institution('inst-1'), institution('inst-2'), institution('inst-3')],
      students: [student('u1', 'inst-1', 'senior_1'), student('u2', 'inst-2', 'senior_1'), student('u3', 'inst-3', 'senior_1')],
      gradeRates: ['inst-1', 'inst-2', 'inst-3'].map(i => grade(i, 'senior_1', '高一')),
      sessions: [
        session('n1', 'u1', '2026-11-03T02:00:00.000Z', 120), session('n2', 'u1', '2026-11-10T02:00:00.000Z', 120),
        session('n3', 'u2', '2026-11-04T02:00:00.000Z', 180), session('n4', 'u3', '2026-11-05T02:00:00.000Z', 600),
        session('d1', 'u1', '2026-12-03T02:00:00.000Z', 120), session('d2', 'u2', '2026-12-04T02:00:00.000Z', 180),
      ],
      revisions: [revision('c1', 'inst-1', PKG), revision('c2', 'inst-2', PKG), revision('c3', 'inst-3', PKG)],
      events: [...all('e1', 'inst-1', 'c1', '2026-11-01'), ...all('e2', 'inst-2', 'c2', '2026-11-01'), ...all('e3', 'inst-3', 'c3', '2026-11-01')],
      groupRevisions: [{id: 'gr1', group_id: G, package_id: 'fixture.ledger.group', version: '1.0.0', package_source: 'user',
        content_hash: '@fixture.ledger.group', params_snapshot: '{}', reason: '', created_at: stamp}],
      groupEvents: [{id: 'ge1', group_id: G, stage: 'period', kind: 'apply', revision_id: 'gr1', effective_from: '2026-11-01',
        effective_timezone: 'Asia/Shanghai', supersedes_event_id: null, reason: '', created_at: stamp}],
      memberships: [membership('m1', 'inst-1', 'join', '2026-11-01'), membership('m0', 'inst-2', 'join', '2026-11-01'),
        membership('m2', 'inst-2', 'join', '2026-12-01', {supersedes_event_id: 'm0'})],
      fieldValues: [{definition_id: 'fixture.ledger.group:level:1', owner_type: 'period', owner_id: `${G}|2026-11`, value: '"A"', updated_at: stamp}],
      obligations: [],
    },
  };
}

// 先在来源试听仍在时算出已有权益，再删除来源：规则声明保留时继续兑现；没有兑现的到期作废。
function retainedAndExpired() {
  const conversion = (to, at) => JSON.stringify({conversion: {toClassId: to, at, timezone: 'Asia/Shanghai'}});
  const trial = (id, to, at, extra = {}) => session(id, 'pool', at, 40, {lesson_type: 'trial', trial_kind: 'new_sign', completion_snapshot: conversion(to, at), ...extra});
  const base = {
    preferences: {timezone: 'Asia/Shanghai'},
    institutions: [institution('inst-k')],
    students: [student('pool', 'inst-k', 'senior_1'), student('stu-k', 'inst-k', 'senior_1'), student('stu-e', 'inst-k', 'senior_1'),
      student('stu-off', 'inst-k', 'senior_1'), student('stu-g', 'inst-k', 'senior_2')],
    gradeRates: [grade('inst-k', 'senior_1', '高一'), grade('inst-k', 'senior_2', '高二')],
    sessions: [
      trial('t-keep', 'stu-k', '2026-11-02T08:00:00.000Z'),
      session('k1', 'stu-k', '2026-11-05T02:00:00.000Z', 60),
      trial('t-exp', 'stu-e', '2026-11-01T08:00:00.000Z'),
      trial('t-off', 'stu-off', '2026-11-03T08:00:00.000Z', {notes: '试听｜转化→stu-off｜奖励禁用'}),
      session('off1', 'stu-off', '2026-11-06T02:00:00.000Z', 60),
      // 学生后来升到高二：已完成的课按完成时冻结的年级（高一）计价。
      session('g1', 'stu-g', '2026-11-07T02:00:00.000Z', 60, {completion_snapshot: '{"gradeLevel":"senior_1"}'}),
    ],
    revisions: [revision('k1r', 'inst-k', 'fixture.ledger.obligations')],
    events: all('ek', 'inst-k', 'k1r', '2026-11-01'),
    fieldValues: [], obligations: [],
  };
  const options = {asOf: '2026-11-20'};
  const before = computeSalaryState(materialize(base), {engine: requestEngine, packageText, ...options});
  return {
    name: '规则声明来源删除后保留、按日期到期作废、奖励禁用的转化不产生权益、冻结年级与本地时间',
    options,
    state: {...base, sessions: base.sessions.map(s => s.id === 't-keep' ? {...s, status: 'cancelled'} : s),
      obligations: before.obligations.map(o => ({...o, created_at: stamp, updated_at: stamp}))},
  };
}

/** 把 `@<包ID>` 占位换成内容摘要，规则包内容取样例文件；未知的包视为不可用。 */
export function materialize(state) {
  const hashed = rows => rows?.map(r => r.content_hash.startsWith('@')
    ? {...r, content_hash: fixturePackages[r.package_id] ? contentHash(r.package_id) : '0'.repeat(64)} : r);
  return {...state, revisions: hashed(state.revisions), ...(state.groupRevisions ? {groupRevisions: hashed(state.groupRevisions)} : {})};
}
export const packageText = revision => fixturePackages[revision.package_id] ? packageFile(revision.package_id) : null;

export function summarize(result) {
  return {
    resultHash: result.resultHash,
    sessions: Object.fromEntries(result.sessions.map(s => [s.sessionId, {totalFen: s.totalFen, revisionId: s.revisionId, periodKey: s.periodKey,
      lines: s.lines.map(l => [l.lineId, l.amountFen, l.replaced]), outputHash: s.outputHash}])),
    redemptions: Object.fromEntries(result.redemptions.map(r => [r.sourceId, {totalFen: r.totalFen, revisionId: r.revisionId, outputHash: r.outputHash,
      settlement: r.settlement}])),
    periods: result.periods.map(p => ({scope: p.scope, scopeId: p.scopeId, periodKey: p.periodKey, revisionId: p.revisionId, lines: p.lines.map(l => [l.lineId, l.amountFen]), outputHash: p.outputHash})),
    problems: result.problems.map(p => [p.scope, p.code, p.scopeId ?? p.institutionId ?? null, p.periodKey ?? p.sessionId ?? null]).map(x => JSON.stringify(x)).sort().map(x => JSON.parse(x)),
    obligations: result.obligations.map(o => [o.id, o.status, o.remaining, o.pricing_context]),
    obligationEvents: result.obligationEvents.map(e => [e.id, e.event_type]),
    frozen: result.frozen,
    blocked: result.blocked.map(b => [b.sessionId, b.code]),
  };
}

if (import.meta.url === `file:///${process.argv[1].replaceAll('\\', '/')}` || process.argv[1]?.endsWith('salary-ledger-fixtures.mjs')) {
  const out = scenarios().map(s => ({name: s.name, state: s.state, ...(s.options ? {options: s.options} : {}),
    expect: summarize(computeSalaryState(materialize(s.state), {engine: requestEngine, packageText, ...s.options}))}));
  writeFileSync(new URL('scenarios.json', dir), `${JSON.stringify({packages: fixturePackages, scenarios: out}, null, 1)}\n`);
  console.log(JSON.stringify(out.map(s => s.expect), null, 1));
}
