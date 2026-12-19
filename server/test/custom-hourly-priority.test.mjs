import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {requestEngine} from '../src/salary-engine.mjs';
import {computeSalaryState} from '../src/salary-ledger-core.mjs';

const root = join(dirname(fileURLToPath(import.meta.url)), '..', '..');
const official = id => readFileSync(join(root, 'rule-packs', 'official', `${id}.ttmrule`), 'utf8');
const monthReplacePackage = `{
  "format": "ttm-salary-rule",
  "language": 1,
  "id": "fixture.custom.hourly.month",
  "name": "月薪替换测试",
  "version": "1.0.0",
  "source": "user",
  "parameters": [
    { "key": "grades", "label": "年级基础时薪表", "type": "grade_columns",
      "columns": [ { "key": "baseHourly", "label": "基础时薪", "type": "money", "min": 0 } ],
      "default": { "senior_1": { "baseHourly": 95 } } },
    { "key": "tierAdd", "label": "档位加价", "type": "tiers",
      "fields": [ { "key": "add", "label": "每小时加价", "type": "money", "min": 0 } ],
      "default": [ { "from": 50, "add": 5 } ] },
    { "key": "trialUnits", "label": "试听折算课时", "type": "number", "min": 0, "default": 0.33 },
    { "key": "regularNoShowRate", "label": "正式课鸽子课比例", "type": "percent", "default": 50 }
  ],
  "definitions": {
    "itemRegular": { "and": [ { "==": [ { "var": "item.lesson.type" }, "regular" ] }, { "not": { "var": "item.lesson.noShow" } } ] },
    "regularBaseAmount": { "sum": [ { "var": "period.lessons" }, { "ref": "itemRegular" },
      { "*": [ { "var": "item.lesson.hours" }, { "lookup": [ "grades", { "var": "item.grade.key" }, "baseHourly" ] } ] } ] },
    "regularHours": { "sum": [ { "var": "period.lessons" }, { "ref": "itemRegular" }, { "var": "item.lesson.hours" } ] },
    "regularMonthAmount": { "+": [ { "ref": "regularBaseAmount" }, { "tiered": [ { "ref": "regularHours" }, { "param": "tierAdd" }, "excess_only" ] } ] }
  },
  "periodDefinition": { "type": "calendar_month", "timezone": "account_frozen" },
  "session": {
    "regular": { "lineId": "regular", "line": "正式课",
      "amount": { "*": [ { "lookup": [ "grades", { "var": "grade.key" }, "baseHourly" ] }, { "var": "lesson.hours" } ] } },
    "trial": { "lineId": "trial", "line": "试听课",
      "amount": { "*": [ { "lookup": [ "grades", { "var": "grade.key" }, "baseHourly" ] }, { "param": "trialUnits" } ] } },
    "noShow": { "lineId": "no_show", "line": "鸽子课",
      "amount": { "case": [ { "var": "lesson.type" }, "regular",
        { "*": [ { "var": "normalAmount" }, { "/": [ { "param": "regularNoShowRate" }, 100 ] } ] }, 0 ] } }
  },
  "period": {
    "lines": [ { "lineId": "regular_month", "line": "正式课月薪（含档位）", "mode": "replace",
      "settlement": "lock_on_settle", "amount": { "ref": "regularMonthAmount" }, "detail": { "ref": "regularHours" } } ],
    "replaces": [ { "sessionLineIds": [ "regular" ], "when": { "ref": "itemRegular" } } ]
  }
}`;

const student = (id, custom, grade = 'senior_1') => ({
  id, institution_id: 'inst-r', grade_level: grade, custom_hourly_rate: custom,
});
const lesson = (id, studentId, utc, minutes, extra = {}) => ({
  id, class_id: studentId, scheduled_at: utc, actual_start: utc, status: 'completed',
  duration_minutes: minutes, lesson_type: extra.trial ? 'trial' : 'regular',
  notes: extra.rewardHours ? `试听转化奖励｜${extra.rewardHours}` : '',
  completion_snapshot: JSON.stringify({gradeLevel: extra.grade ?? 'senior_1', ...(extra.noShow ? {attendance: 'no_show'} : {})}),
  trial_kind: extra.trial ? 'new_sign' : null, institution_id: 'inst-r',
  pricing_order_key: `${utc}|000000|${id}`, occurrence_timezone: 'Asia/Shanghai',
  occurrence_local_date: utc.slice(0, 10),
});
const state = (packageId, students, sessions) => ({
  preferences: {timezone: 'Asia/Shanghai'},
  institutions: [{id: 'inst-r', calc_mode: 'rules', calculation_group_id: null}],
  students,
  gradeRates: ['senior_1', 'custom_3'].map(grade => ({institution_id: 'inst-r', grade_level: grade, grade_label: grade})),
  sessions,
  revisions: [{
    id: 'r1', institution_id: 'inst-r', package_id: packageId, version: '1.0.0', package_source: 'user',
    content_hash: '0'.repeat(64), params_snapshot: '{}', reason: '', created_at: '2026-11-01T00:00:00.000Z',
  }],
  events: ['session', 'obligation', 'period'].map(stage => ({
    id: `e-${stage}`, institution_id: 'inst-r', stage, kind: 'apply', revision_id: 'r1',
    effective_from: '2026-11-01', effective_timezone: 'Asia/Shanghai', supersedes_event_id: null,
    reason: '', created_at: '2026-11-01T00:00:00.000Z',
  })),
});
const price = (packageId, packageText, students, sessions) => computeSalaryState(
  state(packageId, students, sessions),
  {engine: requestEngine, packageText: () => packageText, asOf: '2026-11-20'},
);
const lineFen = (result, id, lineId) => result.sessions.find(row => row.sessionId === id).lines.find(line => line.lineId === lineId).amountFen;

test('wenxiaoxing custom hourly overrides lesson pay and keeps overtime hours', () => {
  const result = price('official.wenxiaoxing-parttime', official('official.wenxiaoxing-parttime'), [
    student('plain', null), student('custom', 120),
  ], [
    lesson('p1', 'plain', '2026-11-02T02:00:00.000Z', 60),
    lesson('c1', 'custom', '2026-11-03T02:00:00.000Z', 60),
    lesson('c2', 'custom', '2026-11-04T02:00:00.000Z', 60, {trial: true}),
    lesson('c3', 'custom', '2026-11-05T02:00:00.000Z', 60, {noShow: true}),
    lesson('c4', 'custom', '2026-11-06T02:00:00.000Z', 3000),
  ]);
  assert.deepEqual(result.blocked, []);
  assert.equal(lineFen(result, 'p1', 'regular'), 9000);
  assert.equal(lineFen(result, 'c1', 'regular'), 12000);
  assert.equal(lineFen(result, 'c2', 'trial'), 4000);
  assert.equal(lineFen(result, 'c3', 'no_show'), 6000);
  assert.equal(result.periods[0].lines.find(line => line.lineId === 'overtime_bonus').amountFen, 2000);
});

test('ruixue keeps cumulative bonus and grade conversion reward', () => {
  const result = price('official.ruixue', official('official.ruixue'), [
    student('custom', 120, 'custom_3'),
  ], [
    lesson('r1', 'custom', '2026-11-02T02:00:00.000Z', 1200, {grade: 'custom_3'}),
    lesson('r2', 'custom', '2026-11-03T02:00:00.000Z', 60, {grade: 'custom_3'}),
    lesson('r3', 'custom', '2026-11-04T02:00:00.000Z', 60, {grade: 'custom_3', trial: true}),
    lesson('r4', 'custom', '2026-11-05T02:00:00.000Z', 90, {grade: 'custom_3', rewardHours: '1.5'}),
  ]);
  assert.deepEqual(result.blocked, []);
  assert.equal(lineFen(result, 'r1', 'regular'), 240000);
  assert.equal(lineFen(result, 'r2', 'regular'), 13500);
  assert.equal(lineFen(result, 'r3', 'trial'), 4000);
  assert.equal(lineFen(result, 'r4', 'conversion_reward'), 13500);
});

test('grade-hourly package already honoring custom rates stays unchanged', () => {
  const result = price('official.grade-hourly', official('official.grade-hourly'), [
    student('custom', 150),
  ], [lesson('g1', 'custom', '2026-11-02T02:00:00.000Z', 120)]);
  assert.deepEqual(result.blocked, []);
  assert.equal(lineFen(result, 'g1', 'regular'), 30000);
});

test('monthly replace uses custom base pay and keeps tier add', () => {
  const result = price('fixture.custom.hourly.month', monthReplacePackage, [
    student('plain', null), student('custom', 120),
  ], [
    lesson('m1', 'plain', '2026-11-02T02:00:00.000Z', 60),
    lesson('m2', 'custom', '2026-11-03T02:00:00.000Z', 60),
    lesson('m3', 'custom', '2026-11-04T02:00:00.000Z', 60, {trial: true}),
  ]);
  assert.deepEqual(result.blocked, []);
  assert.equal(lineFen(result, 'm2', 'regular'), 12000);
  assert.equal(lineFen(result, 'm3', 'trial'), 4000);
  assert.equal(result.sessions.find(row => row.sessionId === 'm2').lines[0].replaced, true);
  assert.equal(result.periods[0].lines[0].amountFen, 21500);
});
