import {test} from 'node:test';
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {mkdtempSync, readFileSync, rmSync, statSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {DatabaseSync} from 'node:sqlite';
import {requestEngine} from '../src/salary-engine.mjs';
import {officialRequests} from '../tool/salary-engine-shared.mjs';
import {calculateSessionSalary, legacyComplexBreakdown, legacyModel, legacyOvertime, parseBonusRule, parseComplexRule, roundMoney, studentHourBonusSalary} from '../tool/salary-precheck-legacy.mjs';
import {CATEGORY, precheckAccount, readSqliteTables} from '../tool/salary-precheck-lib.mjs';
import {matchSubset} from './engine-match.mjs';

const requests = officialRequests();
const outsideRepo = Object.keys(requests).length === 0 && '仓库外（例如 Docker 镜像）没有 rule-packs/official，跳过';
const serverDir = fileURLToPath(new URL('../', import.meta.url));

test('official packages pass all four gates in official mode in Node', {skip: outsideRepo}, () => {
  const gates = Object.entries(requests).filter(([, item]) => item.extra?.officialGate);
  assert.equal(gates.length, 4);
  for (const [key, {request}] of gates) {
    const {ok, result} = requestEngine(request);
    assert.ok(ok, key);
    assert.equal(result.accepted, true, `${key}\n${result.aiText ?? ''}`);
    assert.deepEqual(result.gates.map(g => [g.gate, g.status]), [['format', 'passed'], ['tests', 'passed'], ['translation', 'passed'], ['semantic', 'passed']], key);
  }
});

test('official package cases (real legacy results as expectations) pass in Node', {skip: outsideRepo}, () => {
  const cases = Object.entries(requests).filter(([, item]) => item.extra?.officialCase);
  assert.ok(cases.length >= 4);
  for (const [key, {request, extra: {officialCase: c}}] of cases) {
    const response = requestEngine(request);
    assert.equal(response.ok, true, `${key}：${JSON.stringify(response.error)}`);
    const mismatches = [];
    matchSubset(c.expect, response.result, '$', mismatches);
    assert.deepEqual(mismatches, [], key);
  }
});

test('legacy config converter: shared cases give the expected snapshots in Node', {skip: outsideRepo}, () => {
  const cases = Object.entries(requests).filter(([, item]) => item.extra?.convertCase);
  assert.ok(cases.length >= 15);
  for (const [key, {request, extra: {convertCase: c}}] of cases) {
    const response = requestEngine(request);
    assert.equal(response.ok, true, `${key}：${JSON.stringify(response.error)}`);
    const mismatches = [];
    matchSubset(c.expect, response.result, '$', mismatches);
    assert.deepEqual(mismatches, [], key);
    if (!c.paramsValid) continue;
    const pkg = readFileSync(new URL(`../../rule-packs/official/${response.result.package.id}.ttmrule`, import.meta.url), 'utf8');
    const check = requestEngine({op: 'session', package: pkg, params: response.result.params, input: {lesson: {type: 'trial', minutes: 40}, trial: {kind: 'new_sign', converted: false}, grade: {key: Object.keys(response.result.params.grades)[0]}}});
    assert.equal(check.ok, true, `${key}：参数快照不被规则包接受 ${JSON.stringify(check.error)}`);
  }
});

test('explain: Chinese rule description with the teacher\'s actual parameters, same as Dart', {skip: outsideRepo}, () => {
  const pkg = readFileSync(new URL('../../rule-packs/official/official.wenxiaoxing-parttime.ttmrule', import.meta.url), 'utf8');
  const explain = params => requestEngine({op: 'explain', package: pkg, params});
  const defaults = explain(null).result;
  assert.equal(defaults.source, 'package');
  assert.match(defaults.text, /超过 50 小时的部分每小时加 10 元/);
  assert.match(defaults.text, /正式课鸽子课按正常上课金额（先取整到分）的 50% 计薪/);
  assert.match(defaults.text, /试听课鸽子课不计薪/);
  const changed = explain({monthlyQuota: 60, overtimePerHour: JSON.rawJSON('12.5'), noShowRate: 0}).result.text;
  assert.match(changed, /超过 60 小时的部分每小时加 12.5 元/);
  assert.match(changed, /正式课鸽子课不计薪/);
  assert.equal(explain({noShowRate: 101}).error.code, 'E_PARAM_RANGE');
});

test('legacy port reproduces the legacy unit-test numbers', () => {
  const ruixue = parseBonusRule('{"enabled":true,"tiers":[{"afterHours":20,"addPerHour":15},{"afterHours":40,"addPerHour":5}],"trialFlat":{"newSignConverted":80,"newSignUnconverted":30,"expandConverted":50,"expandUnconverted":30}}');
  assert.equal(studentHourBonusSalary(90, 50 * 60, 0, ruixue).amount, 5000);
  assert.equal(studentHourBonusSalary(90, 10 * 60, 50, ruixue).amount, 1100);
  assert.equal(calculateSessionSalary({gradeLevel: 'senior_1', lessonType: 'trial', durationMinutes: 40, bonusRule: ruixue, trialKind: 'expand', trialConverted: true}).amount, 50);
  assert.equal(calculateSessionSalary({gradeLevel: 'senior_1', lessonType: 'trial', durationMinutes: 40, bonusRule: ruixue, trialKind: null, trialConverted: false}).amount, 30);
  assert.equal(calculateSessionSalary({gradeLevel: 'senior_1', lessonType: 'regular', durationMinutes: 60, institutionHourlyRate: 90, bonusRule: {...ruixue, enabled: false, usable: false}, priorCompletedHours: 50}).amount, 90);
  assert.equal(calculateSessionSalary({gradeLevel: 'senior_2', lessonType: 'regular', durationMinutes: 50, institutionHourlyRate: 95}).amount, 79.17);
  assert.equal(calculateSessionSalary({gradeLevel: 'senior_1', lessonType: 'trial', durationMinutes: 40, institutionHourlyRate: 90, institutionTrialRate: 0}).amount, 0);
  assert.equal(calculateSessionSalary({gradeLevel: 'senior_1', lessonType: 'trial', durationMinutes: 40, customHourlyRate: 100}).amount, 33.33);
  assert.equal(roundMoney(2.01 * (30 / 60)), 1, '浮点取整把 1.005 舍成 1.00（盘点 L7）');
  const rule = parseComplexRule('{"enabled":true,"taskHours":50,"baseTiers":[{"ratioMin":0,"ratioMax":0.3,"baseSalary":3500},{"ratioMin":0.3,"ratioMax":1,"baseSalary":4000}],"ladderTiers":[{"fromHour":50,"toHour":80,"hourlyRate":0},{"fromHour":80,"toHour":100,"hourlyRate":0},{"fromHour":100,"toHour":null,"hourlyRate":0}],"gradeRates":[{"gradeLevel":"elementary","countsAsSenior":false,"rates":[65,80,85]},{"gradeLevel":"junior_high","countsAsSenior":false,"rates":[80,90,95]},{"gradeLevel":"senior_1","countsAsSenior":true,"rates":[100,105,110]},{"gradeLevel":"senior_3","countsAsSenior":true,"rates":[115,120,125]}]}');
  const inst = {complex: rule};
  assert.equal(legacyComplexBreakdown(inst, new Map([['junior_high', 30], ['senior_1', 10]])).totalSalary, 3500);
  assert.equal(legacyComplexBreakdown(inst, new Map([['senior_1', 90]])).totalSalary, 8050);
  assert.equal(legacyComplexBreakdown(inst, new Map([['elementary', 30], ['junior_high', 20], ['senior_1', 40]])).totalSalary, 8050);
  assert.equal(legacyComplexBreakdown(inst, new Map([['elementary', 60], ['senior_3', 40]])).totalSalary, 9350);
  const gap = parseComplexRule('{"taskHours":20,"baseTiers":[{"ratioMin":0,"ratioMax":1,"baseSalary":1000}],"ladderTiers":[{"fromHour":20,"toHour":null,"hourlyRate":50}]}');
  assert.equal(legacyComplexBreakdown({complex: gap}, new Map([['x', 24]])).totalSalary, 1200);
  const model = legacyModel({
    salary_institutions: [{id: 'inst-default', overtime_bonus_enabled: 1, overtime_bonus_per_hour: 10, overtime_bonus_scope: 'excess_only', monthly_hour_quota: 50}],
    tutoring_classes: [{id: 'c', grade_level: 'senior_1', institution_id: 'inst-default'}],
    tutoring_sessions: [{id: 's', class_id: 'c', scheduled_at: '2026-10-15T02:00:00.000Z', status: 'completed', duration_minutes: 4210, lesson_type: 'regular', notes: ''}],
  });
  assert.equal(legacyOvertime(model, model.sessions).get('inst-default').bonus, 201.67);
});

const iso = (day, hour = 2) => `2026-${day}T${String(hour).padStart(2, '0')}:00:00.000Z`;
function syntheticDb(file) {
  const db = new DatabaseSync(file);
  db.exec(`CREATE TABLE schema_version(version INTEGER);INSERT INTO schema_version VALUES (49);
    CREATE TABLE salary_institutions(id TEXT, name TEXT, salary_rule_kind TEXT, overtime_bonus_enabled INTEGER, overtime_bonus_per_hour REAL, overtime_bonus_scope TEXT, monthly_hour_quota REAL, complex_salary_rule_json TEXT, student_hour_bonus_rule_json TEXT);
    CREATE TABLE salary_institution_grade_rates(institution_id TEXT, grade_level TEXT, grade_label TEXT, hourly_rate REAL, trial_rate REAL, conversion_reward_hours REAL, sort_order INTEGER, billing_grade_level TEXT);
    CREATE TABLE tutoring_classes(id TEXT, grade_level TEXT, custom_hourly_rate REAL, institution_id TEXT);
    CREATE TABLE tutoring_sessions(id TEXT, class_id TEXT, scheduled_at TEXT, actual_start TEXT, status TEXT, duration_minutes INTEGER, lesson_type TEXT, notes TEXT, completion_snapshot TEXT, trial_kind TEXT);
    CREATE TABLE salary_records(id TEXT, session_id TEXT, calculated_amount REAL, adjusted_amount REAL, is_settled INTEGER);`);
  const ins = (table, row) => db.prepare(`INSERT INTO ${table}(${Object.keys(row).join(',')}) VALUES (${Object.keys(row).map(() => '?').join(',')})`).run(...Object.values(row));
  ins('salary_institutions', {id: 'inst-default', name: '文小星', salary_rule_kind: 'parttime_fulltime', overtime_bonus_enabled: 1, overtime_bonus_per_hour: 10, overtime_bonus_scope: 'excess_only', monthly_hour_quota: 2, complex_salary_rule_json: '', student_hour_bonus_rule_json: null});
  ins('salary_institutions', {id: 'inst-ruixue', name: '睿学', salary_rule_kind: 'student_hour_bonus', overtime_bonus_enabled: 0, overtime_bonus_per_hour: 0, overtime_bonus_scope: 'excess_only', monthly_hour_quota: null, complex_salary_rule_json: '',
    student_hour_bonus_rule_json: '{"enabled":true,"tiers":[{"afterHours":20,"addPerHour":15}],"trialFlat":{"newSignConverted":80,"newSignUnconverted":30,"expandConverted":50,"expandUnconverted":30}}'});
  ins('salary_institutions', {id: 'inst-ft', name: '全职机构', salary_rule_kind: 'parttime_fulltime', overtime_bonus_enabled: 0, overtime_bonus_per_hour: 0, overtime_bonus_scope: 'excess_only', monthly_hour_quota: null,
    complex_salary_rule_json: '{"enabled":true,"taskHours":50,"baseTiers":[{"ratioMin":0,"ratioMax":1,"baseSalary":3500}]}', student_hour_bonus_rule_json: null});
  ins('salary_institutions', {id: 'inst-copy', name: '文小星', salary_rule_kind: 'grade_hourly', overtime_bonus_enabled: 0, overtime_bonus_per_hour: 0, overtime_bonus_scope: 'excess_only', monthly_hour_quota: null, complex_salary_rule_json: '', student_hour_bonus_rule_json: null});
  ins('salary_institution_grade_rates', {institution_id: 'inst-default', grade_level: 'senior_1', grade_label: '高一', hourly_rate: 90, trial_rate: 30, conversion_reward_hours: 1.67, sort_order: 1, billing_grade_level: ''});
  ins('salary_institution_grade_rates', {institution_id: 'inst-ft', grade_level: 'senior_1', grade_label: '高一', hourly_rate: 100, trial_rate: 30, conversion_reward_hours: 0, sort_order: 1, billing_grade_level: ''});
  ins('salary_institution_grade_rates', {institution_id: 'inst-default', grade_level: 'odd', grade_label: '特价', hourly_rate: 2.01, trial_rate: 0, conversion_reward_hours: 0, sort_order: 2, billing_grade_level: ''});
  ins('salary_institution_grade_rates', {institution_id: 'inst-ruixue', grade_level: 'custom_3', grade_label: '高一', hourly_rate: 90, trial_rate: 0, conversion_reward_hours: 0, sort_order: 1, billing_grade_level: ''});
  for (const [id, grade, rate, inst] of [['a', 'senior_1', null, 'inst-default'], ['b', 'odd', null, 'inst-default'], ['c', 'senior_1', 150, 'inst-default'], ['r', 'custom_3', null, 'inst-ruixue'], ['f', 'senior_1', null, 'inst-ft']]) {
    ins('tutoring_classes', {id, grade_level: grade, custom_hourly_rate: rate, institution_id: inst});
  }
  const lesson = (id, classId, at, minutes, amount, extra = {}) => {
    ins('tutoring_sessions', {id, class_id: classId, scheduled_at: at, actual_start: at, status: 'completed', duration_minutes: minutes, lesson_type: 'regular', notes: '', completion_snapshot: null, trial_kind: null, ...extra});
    if (amount != null) ins('salary_records', {id: `rec-${id}`, session_id: id, calculated_amount: amount, adjusted_amount: null, is_settled: 0});
  };
  lesson('a1', 'a', iso('09-03'), 180, 270);
  lesson('a2', 'a', iso('10-03'), 180, 270);
  lesson('a3', 'a', iso('10-04'), 60, 85);
  lesson('a4', 'a', iso('11-02'), 60, 80);
  lesson('b1', 'b', iso('10-05'), 30, 1);
  lesson('c1', 'c', iso('10-06'), 60, 150);
  lesson('t1', 'a', iso('10-07'), 40, 30, {lesson_type: 'trial', notes: '某生｜转化→a'});
  lesson('w1', 'a', iso('10-08'), 100, 150, {notes: '试听转化奖励｜1.67'});
  lesson('r0', 'r', iso('10-01'), 1140, 1710);
  lesson('r1', 'r', iso('10-09'), 120, 195);
  lesson('r2', 'r', iso('10-09'), 120, 195);
  lesson('f1', 'f', iso('10-10'), 60, 999);
  db.close();
}

test('precheck: classification on a synthetic account, and the CLI never writes the source database', () => {
  const dir = mkdtempSync(join(tmpdir(), 'ttm-precheck-test-'));
  try {
    const file = join(dir, 'account.db');
    syntheticDb(file);
    const result = precheckAccount(readSqliteTables(file), {asOfDate: '2026-11-05'});
    const codes = result.items.map(i => `${i.category}:${i.code}:${i.sessionId ?? i.month ?? i.year}`).sort();
    assert.deepEqual(codes, [
      `${CATEGORY.must}:STALE_EFFECTIVE:a4`,
      `${CATEGORY.defect}:L1:2026`,
      `${CATEGORY.defect}:STALE:a3`,
      `${CATEGORY.intended}:L7:b1`,
      `${CATEGORY.intended}:L8:r2`,
    ].sort());
    const byId = Object.fromEntries(result.items.map(i => [i.sessionId ?? i.year, i]));
    assert.deepEqual([byId.b1.old, byId.b1.new], ['1.00', '1.01']);
    assert.deepEqual([byId.r2.old, byId.r2.new], ['195.00', '210.00']);
    assert.deepEqual([byId['2026'].old, byId['2026'].new], ['65.00', '35.00']);
    const wenxiaoxing = result.institutions.find(i => i.id === 'inst-default');
    assert.deepEqual(wenxiaoxing.months.map(m => [m.month, m.legacyPeriod, m.newPeriod]), [['2026-09', '10.00', '10.00'], ['2026-10', '25.00', '25.00'], ['2026-11', '0.00', '0.00']]);
    assert.equal(JSON.stringify(result).includes('某生'), false, '报告不得包含备注中的姓名');
    const notes = Object.fromEntries(result.notes.map(n => [n.code, n]));
    assert.deepEqual(notes.N_RECLASSIFY.studentIds, ['c'], '文小星的议价学生列为需要重新归类，按通用「年级时薪」预演且金额一致');
    assert.deepEqual(notes.N_NO_PACKAGE.sessionIds, ['f1'], '开启全职的机构没有官方规则包，不参与比对');
    assert.equal(notes.N_OFFICIAL_MATCH.institutionId, 'inst-copy');
    assert.equal(result.institutions.find(i => i.id === 'inst-ft').status, 'no_official_package');

    const digest = () => createHash('sha256').update(readFileSync(file)).digest('hex');
    const before = [digest(), statSync(file).mtimeMs];
    const out = join(dir, 'report');
    const run = spawnSync(process.execPath, ['tool/salary-precheck.mjs', '--db', `${file}=测试账号`, '--out', out, '--as-of', '2026-11-05'], {cwd: serverDir, encoding: 'utf8'});
    assert.equal(run.status, 2, `应一致有差异时退出码为 2：${run.stderr}`);
    assert.deepEqual([digest(), statSync(file).mtimeMs], before);
    const report = JSON.parse(readFileSync(join(out, 'precheck-report.json'), 'utf8'));
    assert.equal(report.totals[CATEGORY.must], 1);
    assert.match(readFileSync(join(out, 'precheck-report.md'), 'utf8'), /## 账号 测试账号/);
  } finally {
    rmSync(dir, {recursive: true, force: true});
  }
});
