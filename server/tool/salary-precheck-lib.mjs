import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {DatabaseSync} from 'node:sqlite';
import {engineInfo, requestEngine} from '../src/salary-engine.mjs';
import {
  DEFAULT_INSTITUTION, extractConversionRewardHours, hasCustomHourlyRate, hasSameInstantSibling, isTrialConverted,
  legacyInstitutionOf, legacyModel, legacyOvertime, legacySessionAmount, nearHalfCent, normalizeTrialKind, toFen,
} from './salary-precheck-legacy.mjs';

// 计薪规则框架 · 服务器全量预检（任务 08）：用服务端引擎和官方规则包只读重算每个账号的全部已完成课次与每个月，
// 与现有金额逐笔比对，差异按 D36 分为「应一致 / 方案有意改变 / 旧代码缺陷」三类。报告只含内部 ID，不含学生姓名、电话和备注。

export const TOOL_ID = 'salary-precheck@1';
export const officialDir = fileURLToPath(new URL('../../rule-packs/official/', import.meta.url));
export const CATEGORY = {must: '应一致', intended: '方案有意改变', defect: '旧代码缺陷'};
export const EFFECTIVE_DATE = '2026-11-01';
const TABLES = ['salary_institutions', 'salary_institution_grade_rates', 'tutoring_classes', 'tutoring_sessions', 'salary_records'];

const fen = value => (value == null ? null : toFen(value));
const yuan = f => (f == null ? null : (f / 100).toFixed(2));
const shortHash = text => createHash('sha256').update(String(text)).digest('hex').slice(0, 12);

// ----------------------------------------------------------------- 资料来源（全部只读）

export function readSqliteTables(file) {
  const db = new DatabaseSync(file, {readOnly: true});
  try {
    const exists = new Set(db.prepare("SELECT name FROM sqlite_master WHERE type='table'").all().map(r => r.name));
    const tables = {};
    for (const t of TABLES) tables[t] = exists.has(t) ? db.prepare(`SELECT * FROM "${t}"`).all().map(r => ({...r})) : [];
    const schemaVersion = exists.has('schema_version') ? db.prepare('SELECT max(version) v FROM schema_version').get().v : null;
    return {tables, schemaVersion};
  } finally { db.close(); }
}

export function tablesFromPack(pack) {
  const tables = {};
  for (const t of TABLES) tables[t] = Array.isArray(pack?.tables?.[t]) ? pack.tables[t] : [];
  return {tables, schemaVersion: pack?.schemaVersion ?? null};
}

// 服务器 cloud.sqlite：逐个账号读取云端快照（数据包）；账号以用户 ID 的摘要标识。
export function* readCloudSnapshots(file) {
  const db = new DatabaseSync(file, {readOnly: true});
  try {
    for (const row of db.prepare('SELECT user_id, revision, payload FROM snapshots ORDER BY user_id').iterate()) {
      yield {label: `user-${shortHash(row.user_id)}`, revision: row.revision, ...tablesFromPack(JSON.parse(row.payload))};
    }
  } finally { db.close(); }
}

// ----------------------------------------------------------------- 时间

export function localDate(ms, offsetMinutes) {
  return new Date(ms + offsetMinutes * 60000).toISOString().slice(0, 10);
}

function monthsBetween(first, last) {
  const out = [];
  let [y, m] = first.split('-').map(Number);
  const [ly, lm] = last.split('-').map(Number);
  while (y < ly || (y === ly && m <= lm)) {
    out.push(`${y}-${String(m).padStart(2, '0')}`);
    m += 1; if (m > 12) { m = 1; y += 1; }
  }
  return out;
}

// ----------------------------------------------------------------- 引擎调用

const packageText = new Map();
export function officialPackageText(id) {
  if (!packageText.has(id)) packageText.set(id, readFileSync(join(officialDir, `${id}.ttmrule`), 'utf8'));
  return packageText.get(id);
}

function engine(request) {
  const response = requestEngine(request);
  if (!response.ok) throw Object.assign(new Error(response.error.aiText), {engineError: response.error});
  return response.result;
}

// ----------------------------------------------------------------- 单个账号

export function precheckAccount(source, {asOfDate, timezone = 'Asia/Shanghai', offsetMinutes = 480} = {}) {
  const model = legacyModel(source.tables);
  const asOfMonth = (asOfDate ?? localDate(Date.now(), offsetMinutes)).slice(0, 7);
  const completed = model.sessions.filter(s => s.status === 'completed' && Number.isFinite(s.anchorMs));
  for (const s of completed) s.date = s.localDate ?? localDate(s.anchorMs, offsetMinutes);
  const items = [];
  const notes = [];
  const institutions = [];
  const addItem = item => items.push(item);

  const attribution = new Map();
  for (const s of completed) {
    const id = legacyInstitutionOf(model, s);
    if (!attribution.has(id)) attribution.set(id, []);
    attribution.get(id).push(s);
  }
  for (const [id, list] of attribution) {
    if (!model.institutions.has(id)) {
      notes.push({code: 'N_UNKNOWN_INSTITUTION', message: `有 ${list.length} 节已完成课次归属的机构 ${id} 不存在，未参与比对`, sessionIds: list.map(s => s.id)});
    }
  }
  const unattributedClasses = [...model.classes.values()].filter(c => !c.institutionId);
  if (unattributedClasses.length) {
    const ids = new Set(unattributedClasses.map(c => c.id));
    const lessons = completed.filter(s => ids.has(s.classId));
    notes.push({code: 'L3', category: CATEGORY.defect,
      message: `${unattributedClasses.length} 名学生没有所属机构（其中 ${unattributedClasses.filter(c => hasCustomHourlyRate(c.customHourlyRate)).length} 名有自定义时薪），旧代码按文小星（inst-default）的年级价与超课时口径归集；`
        + `预检同样按文小星归属，迁移助手须按学生确认归属（D39）。涉及已完成课次 ${lessons.length} 节`,
      studentIds: [...ids], sessionIds: lessons.map(s => s.id)});
  }
  const nullKind = completed.filter(s => s.lessonType === 'trial' && !s.trialKind);
  if (nullKind.length) {
    notes.push({code: 'N_TRIAL_KIND', message: `${nullKind.length} 节已完成试听未标记新签/扩科，按新签处理（与旧代码相同）`, sessionIds: nullKind.map(s => s.id)});
  }
  const pending = model.sessions.filter(s => s.lessonType === 'trial' && /奖励待:[\d.]+/.test(s.notes) && s.status !== 'cancelled');
  if (pending.length) {
    notes.push({code: 'N_PENDING_REWARD', message: `${pending.length} 笔待兑现的转化奖励：迁移时转为延迟权益，以 2026-11-01 生效的规则修订与学生资料作为 origin 计价快照（D38）`, sessionIds: pending.map(s => s.id)});
  }

  for (const [id, inst] of model.institutions) {
    const lessons = attribution.get(id) ?? [];
    const classes = [...model.classes.values()].filter(c => (c.institutionId ?? DEFAULT_INSTITUTION) === id);
    const studentGradeKeys = [...new Set([...classes.map(c => c.gradeLevel), ...lessons.map(s => s.snapshotGrade).filter(Boolean)])].sort();
    const conversion = engine({op: 'legacyConvert', input: {
      institution: inst.row,
      gradeRates: (source.tables.salary_institution_grade_rates ?? []).filter(r => r.institution_id === id),
      students: classes.map(c => ({id: c.id, gradeKey: c.gradeLevel, ...(c.customHourlyRate != null ? {customHourlyRate: c.customHourlyRate} : {})})),
      studentGradeKeys,
    }});
    const moved = new Set(conversion.needsReclassification.map(r => r.studentId));
    const summary = {
      id, name: inst.row.name ?? '', legacyKind: inst.salaryRuleKind, status: conversion.status,
      package: conversion.package, features: conversion.features, warnings: conversion.warnings,
      reasons: conversion.reasons, options: conversion.options, possibleOfficialMatch: conversion.possibleOfficialMatch,
      needsReclassification: conversion.needsReclassification.map(r => ({studentId: r.studentId, customHourlyRate: r.customHourlyRate})),
      params: conversion.params, lessonCount: lessons.length, matched: 0, months: [],
    };
    institutions.push(summary);
    if (conversion.possibleOfficialMatch) {
      notes.push({code: 'N_OFFICIAL_MATCH', institutionId: id, message: `${summary.name}（${id}）：${conversion.possibleOfficialMatch.message}`});
    }
    if (conversion.status !== 'converted') {
      notes.push({code: 'N_NO_PACKAGE', institutionId: id,
        message: `${summary.name}（${id}）没有官方规则包（${conversion.reasons.map(r => r.message).join('；')}）。可选：暂时保留旧算法，或制作自制规则包；`
          + `该机构 ${lessons.length} 节已完成课次不参与比对，切换前仍按旧算法计算`,
        sessionIds: lessons.map(s => s.id)});
      continue;
    }
    if (moved.size) {
      const movedLessons = lessons.filter(s => moved.has(s.classId));
      notes.push({code: 'N_RECLASSIFY', institutionId: id,
        message: `${summary.name}：${moved.size} 名学生有自定义时薪，「${conversion.package.name}」规则包不使用自定义时薪，需要在迁移时归到支持自定义时薪的机构规则；`
          + `预检把这些学生的 ${movedLessons.length} 节课按归到通用「年级时薪」（同一年级价格表）预演，并从本机构的期间汇总中排除`,
        studentIds: [...moved], sessionIds: movedLessons.map(s => s.id)});
    }
    if (!lessons.length) continue;
    const text = officialPackageText(conversion.package.id);
    const groups = [{packageText: text, params: conversion.params, lessons: lessons.filter(s => !moved.has(s.classId)), reclassified: false}];
    if (moved.size) {
      const p = conversion.params;
      groups.push({packageText: officialPackageText('official.grade-hourly'), reclassified: true, lessons: lessons.filter(s => moved.has(s.classId)),
        params: {grades: p.grades, customTrialDivisor: 3, noShowRate: p.noShowRate, trialNoShowRate: p.trialNoShowRate, rewardNoShowRate: p.rewardNoShowRate}});
    }
    const priced = new Map();
    let failed = false;
    for (const group of groups.filter(g => g.lessons.length)) {
      const studentIds = new Set(group.lessons.map(s => s.classId));
      const students = {};
      for (const sid of studentIds) {
        const cls = model.classes.get(sid);
        students[sid] = {gradeKey: cls.gradeLevel, ...(hasCustomHourlyRate(cls.customHourlyRate) ? {customHourlyRate: cls.customHourlyRate} : {})};
      }
      group.students = students;
      const attributed = new Set(group.lessons.map(s => s.id));
      const engineLessons = completed.filter(s => studentIds.has(s.classId)).map(s => engineLesson(model, s, timezone, attributed.has(s.id)));
      try {
        const result = engine({op: 'sessions', package: group.packageText, params: group.params, input: {lessons: engineLessons, students}});
        for (const l of result.lessons) priced.set(l.lessonId, l);
      } catch (e) {
        addItem({category: CATEGORY.must, kind: 'engine', institutionId: id, reason: '规则包计算失败', detail: e.engineError ?? String(e)});
        failed = true;
      }
      for (const s of group.lessons) {
        const result = priced.get(s.id);
        if (!result) continue;
        const record = model.records.get(s.id);
        const oldFen = record ? fen(record.adjustedAmount ?? record.calculatedAmount) : null;
        const newFen = result.totalFen;
        if (oldFen === newFen) { summary.matched++; continue; }
        const port = legacySessionAmount(model, s, {gradeLevel: s.snapshotGrade});
        const portNow = legacySessionAmount(model, s);
        const base = {kind: 'session', institutionId: id, sessionId: s.id, studentId: s.classId, date: s.date, lessonType: engineType(s),
          old: yuan(oldFen), new: yuan(newFen), diff: yuan(newFen - (oldFen ?? 0)), lines: result.lines.map(l => ({lineId: l.lineId, amount: l.amount})),
          legacyRecompute: port ? port.amount.toFixed(2) : null, legacyRecomputeCurrentGrade: portNow ? portNow.amount.toFixed(2) : null,
          ...(group.reclassified ? {reclassified: true} : {})};
        addItem({...base, ...classifySession(model, inst, s, port, oldFen, newFen)});
      }
    }
    if (failed) continue;
    const regraded = lessons.filter(s => s.snapshotGrade && s.snapshotGrade !== model.classes.get(s.classId).gradeLevel);
    if (regraded.length) {
      notes.push({code: 'L12', category: CATEGORY.defect, institutionId: id,
        message: `${inst.row.name ?? id}：${regraded.length} 节已完成课次的课时年级（课次快照）与学生当前年级不同。旧代码重算时会按当前年级改价（盘点 L12）；`
          + '规则包按课次快照中的年级计价，与已入账金额一致，预检也按快照年级计算',
        sessionIds: regraded.map(s => s.id)});
    }

    const pkg = engine({op: 'check', package: text});
    if (!pkg.period) continue;
    const months = monthsBetween(lessons.map(s => s.date).sort()[0].slice(0, 7), asOfMonth);
    const main = groups[0];
    for (const month of months) {
      const inMonth = lessons.filter(s => s.date.startsWith(month));
      const mainInMonth = main.lessons.filter(s => s.date.startsWith(month));
      const monthLessons = mainInMonth.map(s => ({...engineLesson(model, s, timezone, true),
        lines: Object.fromEntries(Object.entries(priced.get(s.id).amounts).map(([k, v]) => [k, JSON.rawJSON(v)]))}));
      const period = engine({op: 'period', package: text, params: conversion.params,
        input: {period: {key: month}, timezone, lessons: monthLessons, students: main.students ?? {}}});
      const replaced = new Map(period.replaced.map(r => [r.lessonId, new Set(r.lineIds)]));
      let perLesson = 0;
      for (const s of inMonth) {
        for (const l of priced.get(s.id).lines) if (!replaced.get(s.id)?.has(l.lineId)) perLesson += l.amountFen;
      }
      const periodFen = period.totalFen;
      const legacyMonth = legacyMonthFigures(model, inst, s => legacyInstitutionOf(model, s) === id && s.date.startsWith(month), completed);
      const row = {month, lessons: inMonth.length, legacyTotal: yuan(legacyMonth.totalFen), newTotal: yuan(perLesson + periodFen),
        legacyPeriod: yuan(legacyMonth.overtimeFen), newPeriod: yuan(periodFen),
        periodLines: period.lines.map(l => ({lineId: l.lineId, amount: l.amount}))};
      summary.months.push(row);
      compareMonth(addItem, conversion, id, month, legacyMonth, period);
    }
    if (conversion.features.overtime) yearView(addItem, model, inst, id, completed, summary.months);
  }

  const counts = Object.fromEntries(Object.values(CATEGORY).map(c => [c, items.filter(i => i.category === c).length]));
  for (const i of institutions) {
    i.counts = Object.fromEntries(Object.values(CATEGORY).map(c => [c, items.filter(x => x.category === c && x.institutionId === i.id).length]));
  }
  return {
    schemaVersion: source.schemaVersion ?? null,
    lessonCount: completed.length,
    recordCount: model.records.size,
    institutions,
    counts,
    items,
    notes,
  };
}

function engineType(s) {
  return s.lessonType === 'trial' ? 'trial' : s.isReward ? 'conversion_reward' : 'regular';
}

function engineLesson(model, s, timezone, price) {
  const cls = model.classes.get(s.classId);
  const type = engineType(s);
  const lesson = {id: s.id, studentId: s.classId, type, noShow: s.isNoShow, minutes: s.durationMinutes ?? 0,
    utc: new Date(s.anchorMs).toISOString(), date: s.date, timezone, gradeKey: s.snapshotGrade ?? cls.gradeLevel, price};
  if (type === 'trial') lesson.trial = {kind: normalizeTrialKind(s.trialKind), converted: isTrialConverted(s.notes)};
  if (type === 'conversion_reward') {
    const hours = extractConversionRewardHours(s.notes);
    lesson.rewardHours = JSON.rawJSON(hours != null ? String(hours) : ((s.durationMinutes ?? 0) / 60).toFixed(4));
  }
  return lesson;
}

function classifySession(model, inst, s, port, oldFen, newFen) {
  if (oldFen == null) return {category: CATEGORY.must, code: 'NO_RECORD', reason: '已完成课次没有薪资记录'};
  const portFen = port ? fen(port.amount) : null;
  if (port && portFen === oldFen) {
    if (port.raws.some(nearHalfCent)) {
      return {category: CATEGORY.intended, code: 'L7', reason: '精确十进制取整：旧代码在二进制浮点上取整，恰好半分的金额舍入方向不同（D35）'};
    }
    if (inst.bonus?.usable && s.lessonType === 'regular' && !s.isReward && hasSameInstantSibling(model, s)) {
      return {category: CATEGORY.intended, code: 'L8', reason: '同一时刻的多节课按稳定顺序依次计入累计课时（D30），旧代码彼此不计入'};
    }
    return {category: CATEGORY.must, code: 'PACKAGE', reason: '规则包结果与旧算法不同，需要修改规则包'};
  }
  if (!port || portFen !== newFen) {
    return {category: CATEGORY.must, code: 'PACKAGE', reason: `规则包结果与旧算法按当前配置重算的结果（${port ? port.amount.toFixed(2) : '无'}）也不同，需要修改规则包`};
  }
  // 规则包与旧算法在同一份当前资料上结果相同，只是已入账金额当时按别的价格或旧版本公式写入。
  if (s.date >= EFFECTIVE_DATE) {
    return {category: CATEGORY.must, code: 'STALE_EFFECTIVE', reason: `已入账金额与按当前配置重算的结果不同，且课次在生效日 ${EFFECTIVE_DATE} 之后：切换后会按新框架重算并改变金额，需要先核对价格`};
  }
  const cls = model.classes.get(s.classId);
  const row = inst.gradeRates.find(r => r.gradeLevel === (s.snapshotGrade ?? cls.gradeLevel));
  const hourly = hasCustomHourlyRate(cls.customHourlyRate) ? cls.customHourlyRate : row?.hourlyRate;
  const hours = extractConversionRewardHours(s.notes);
  if (s.isReward && hourly != null && hours != null && toFen(hourly * hours) === oldFen) {
    return {category: CATEGORY.defect, code: 'STALE_REWARD', reason: '早期版本按「时薪 × 奖励课时」写入奖励课金额，现行旧代码先把奖励课时取整到分钟再计价；规则包按现行旧代码。该课在 2026-11-01 之前，迁移时冻结为 legacy-v0、不重算'};
  }
  if (port.frozen) {
    return {category: CATEGORY.defect, code: 'STALE_NOSHOW', reason: '鸽子课金额在旧代码中已冻结（noShowAmount），之后机构价格已修改；该课在生效日之前时冻结为 legacy-v0、不重算'};
  }
  return {category: CATEGORY.defect, code: 'STALE', reason: '已入账金额是按当时的机构价格写入的，之后价格修改时旧代码没有重算未结算记录（盘点 L9 一类）；规则包与旧代码按当前价格重算的结果相同。生效日之前的课迁移时冻结为 legacy-v0、不重算'};
}

// 首页看板的旧月度口径：本机构当月已入账单节金额 + 超课时（开启全职的机构没有官方规则包，不参与比对）。
function legacyMonthFigures(model, inst, inPeriod, completed) {
  const sessions = completed.filter(s => s.durationMinutes != null && inPeriod(s));
  let recordsFen = 0;
  for (const s of sessions) {
    const record = model.records.get(s.id);
    if (record) recordsFen += fen(record.adjustedAmount ?? record.calculatedAmount);
  }
  const overtime = legacyOvertime(model, sessions).get(inst.id) ?? null;
  const overtimeFen = overtime ? fen(overtime.bonus) : 0;
  return {recordsFen, overtime, overtimeFen, totalFen: recordsFen + overtimeFen};
}

function lineFen(period, lineId) {
  const line = period.lines.find(l => l.lineId === lineId);
  return line ? line.amountFen : 0;
}

function compareMonth(addItem, conversion, institutionId, month, legacy, period) {
  if (conversion.features.overtime) {
    const newFen = lineFen(period, 'overtime_bonus');
    if (newFen !== legacy.overtimeFen) {
      const o = legacy.overtime;
      const boundary = o && (nearHalfCent(o.raw) || Math.abs(o.hours - o.quota) < 1e-9);
      addItem({kind: 'month', line: 'overtime_bonus', institutionId, month, old: yuan(legacy.overtimeFen), new: yuan(newFen), diff: yuan(newFen - legacy.overtimeFen),
        lines: period.lines.map(l => ({lineId: l.lineId, amount: l.amount})),
        ...(boundary
          ? {category: CATEGORY.intended, code: 'L7', reason: '超课时课时或金额在浮点边界上：方案改为精确十进制比较与取整'}
          : {category: CATEGORY.must, code: 'PACKAGE', reason: '超课时奖励与旧算法不同，需要修改规则包'})});
    }
  }
}

// 盘点 L1：首页年视图用全年课时与月配额比较；新框架按月计算后相加。
function yearView(addItem, model, inst, institutionId, completed, months) {
  const years = [...new Set(months.map(m => m.month.slice(0, 4)))];
  for (const year of years) {
    const sessions = completed.filter(s => s.durationMinutes != null && s.date.startsWith(year) && legacyInstitutionOf(model, s) === institutionId);
    const legacy = legacyOvertime(model, sessions).get(institutionId);
    const oldFen = legacy ? fen(legacy.bonus) : 0;
    const newFen = months.filter(m => m.month.startsWith(year)).reduce((sum, m) => sum + Math.round(Number(m.newPeriod) * 100), 0);
    if (oldFen !== newFen) {
      addItem({category: CATEGORY.defect, code: 'L1', kind: 'year', line: 'overtime_bonus', institutionId, year,
        old: yuan(oldFen), new: yuan(newFen), diff: yuan(newFen - oldFen),
        reason: `首页「年」视图把全年课时 ${legacy ? legacy.hours.toFixed(2) : '0'} 小时与月配额 ${inst.monthlyHourQuota} 小时比较；新框架逐月计算超课时再相加（只影响年视图显示，不影响已入账金额）`});
    }
  }
}

// ----------------------------------------------------------------- 报告

export function buildReport(accounts, {asOfDate, timezone = 'Asia/Shanghai'} = {}) {
  const info = engineInfo();
  const totals = Object.fromEntries(Object.values(CATEGORY).map(c => [c, accounts.reduce((sum, a) => sum + (a.result.counts[c] ?? 0), 0)]));
  return {
    tool: TOOL_ID,
    engine: info.engineId,
    engineArtifactSha256: info.artifactSha256,
    officialPackages: Object.fromEntries(accounts.flatMap(a => a.result.institutions).filter(i => i.package)
      .map(i => [i.package.id, {version: i.package.version, contentHash: engine({op: 'canonical', package: officialPackageText(i.package.id)}).contentHash}])),
    asOfDate, timezone,
    totals,
    accounts: accounts.map(a => ({label: a.label, source: a.source, ...a.result})),
    confirmations: confirmationItems(),
  };
}

// 用户已确认的口径（2026-11-05）：鸽子课、议价学生等怎么计薪由各机构的规则包决定，官方规则的细节也都能由老师调整。
export function confirmationItems() {
  return [
    {code: 'D41', title: '鸽子课', text: '官方规则包按课型分别设鸽子课计薪比例，都是可调参数：正式课默认 50%（正常金额先取整到分，再按比例取整，与旧代码相同），试听课默认 0%，转化奖励课默认 0%。'},
    {code: 'CUSTOM', title: '自定义时薪（议价学生）', text: '文小星、睿学没有议价学生，这两个官方规则包不使用自定义时薪；通用「年级时薪」「年级时薪 + 超课时」明确支持。转换器把文小星、睿学中的议价学生列为「需要重新归类」，由迁移助手请用户归到支持的机构；预检按归到通用「年级时薪」预演。'},
    {code: 'FULLTIME', title: '文小星全职', text: '不提供全职官方规则包。开启了全职的机构转换结果为「没有官方规则包」，可暂时保留旧算法或制作自制规则包（D17）；预检不比对这类机构。'},
    {code: 'PARAMS', title: '官方规则细节可调', text: '超课时开关、月配额、每小时加价、计算方式，三种鸽子课比例，试听价、一口价、奖励课时、累计加价档位、自定义时薪试听比例都是参数；目录默认值：文小星兼职超课时开启、50 小时、每小时 +10 元。'},
    {code: 'SETTLE', title: '期间金额的结算方式', text: '超课时奖励实时计算、不能结算。规则语言中结算方式不能由参数选择，需要结算后锁定时，请复制为自制规则包后修改。'},
    {code: 'HISTORY', title: '6 月的历史记录', text: '2026-11-01 之前按旧价格或早期公式写入的记录冻结为 legacy-v0，不做调整。'},
    {code: 'MATCH', title: '与官方机构同名的自建机构', text: '转换结果给出「可能是官方机构」提示，由迁移助手询问是否关联到官方机构。'},
    {code: 'L1', title: '年视图超课时', text: '年视图改为逐月超课时之和，不再用全年课时与月配额比较（只影响显示）。'},
  ];
}

export function renderMarkdown(report) {
  const out = [];
  const t = report.totals;
  out.push('# 计薪规则框架 · 旧金额预检报告', '');
  out.push(`- 工具：${report.tool}；引擎：${report.engine}（产物 SHA-256 ${report.engineArtifactSha256.slice(0, 12)}…）`);
  out.push(`- 计算日期：${report.asOfDate}；时区：${report.timezone}`);
  out.push(`- 官方规则包：${Object.entries(report.officialPackages).map(([id, p]) => `${id}@${p.version}（${p.contentHash.slice(0, 12)}…）`).join('、') || '无'}`);
  out.push(`- 差异合计：应一致 ${t[CATEGORY.must]} 条；方案有意改变 ${t[CATEGORY.intended]} 条；旧代码缺陷 ${t[CATEGORY.defect]} 条`, '');
  out.push('报告只含内部 ID（课次、学生、机构），不含学生姓名、电话和备注。金额单位为元。', '');
  for (const a of report.accounts) {
    out.push(`## 账号 ${a.label}`, '');
    out.push(`来源：${a.source}；结构版本 ${a.schemaVersion ?? '未知'}；已完成课次 ${a.lessonCount} 节；薪资记录 ${a.recordCount} 条。`, '');
    out.push(`差异：应一致 ${a.counts[CATEGORY.must]} 条；方案有意改变 ${a.counts[CATEGORY.intended]} 条；旧代码缺陷 ${a.counts[CATEGORY.defect]} 条。`, '');
    out.push('| 机构 | 旧规则类型 | 转换结果 | 规则包 | 已完成课次 | 单节一致 | 应一致 | 方案有意改变 | 旧代码缺陷 | 转换提示 |', '|---|---|---|---|---|---|---|---|---|---|');
    for (const i of a.institutions) {
      out.push(`| ${i.name}（${i.id}） | ${i.legacyKind} | ${i.status === 'converted' ? '已转换' : '无官方规则包'} | ${i.package ? `${i.package.id}@${i.package.version}` : '—'} | ${i.lessonCount} | ${i.matched} | ${i.counts[CATEGORY.must]} | ${i.counts[CATEGORY.intended]} | ${i.counts[CATEGORY.defect]} | ${[...i.warnings, ...i.reasons].map(w => w.code).join('、') || '—'} |`);
    }
    out.push('');
    const warned = a.institutions.flatMap(i => [...i.warnings, ...i.reasons].map(w => `- ${i.name}（${i.id}）${w.code}：${w.message}`));
    if (warned.length) out.push('转换提示：', '', ...warned, '');
    if (a.legacyReference) {
      const r = a.legacyReference;
      out.push('旧算法移植核对（与真实旧代码导出的结果逐项比对）：',
        `薪资记录 ${r.records.compared} 条、不同 ${r.records.different.length} 条；首页超课时 ${r.overtime.compared} 项、不同 ${r.overtime.different.length} 项；`
        + `首页月度已赚 ${r.earnedSalary.compared} 项、不同 ${r.earnedSalary.different.length} 项。`, '');
    }
    for (const i of a.institutions.filter(x => x.months.length)) {
      out.push(`### ${i.name}：逐月合计（旧首页口径 / 新框架）`, '');
      out.push('| 月份 | 课次 | 旧合计 | 新合计 | 旧期间金额 | 新期间金额 |', '|---|---|---|---|---|---|');
      for (const m of i.months) out.push(`| ${m.month} | ${m.lessons} | ${m.legacyTotal} | ${m.newTotal} | ${m.legacyPeriod} | ${m.newPeriod} |`);
      out.push('');
    }
    for (const category of Object.values(CATEGORY)) {
      const list = a.items.filter(x => x.category === category);
      out.push(`### ${category}（${list.length} 条）`, '');
      if (!list.length) { out.push('无。', ''); continue; }
      out.push('| 编号 | 机构 | 对象 | 旧金额 | 新金额 | 差额 | 明细行 | 原因 |', '|---|---|---|---|---|---|---|---|');
      for (const x of list) {
        const target = x.kind === 'session' ? `课次 ${x.sessionId}（${x.date}，${x.lessonType}）` : x.kind === 'month' ? `${x.month} 月 ${x.line}` : x.kind === 'year' ? `${x.year} 年 ${x.line}` : x.kind;
        const lines = (x.lines ?? []).map(l => `${l.lineId} ${l.amount}`).join('；') || '—';
        out.push(`| ${x.code ?? '—'} | ${x.institutionId} | ${target} | ${x.old ?? '—'} | ${x.new ?? '—'} | ${x.diff ?? '—'} | ${lines} | ${x.reason} |`);
      }
      out.push('');
    }
    if (a.notes.length) {
      out.push('### 提示（不涉及金额差异）', '');
      for (const n of a.notes) out.push(`- ${n.code}：${n.message}`);
      out.push('');
    }
  }
  out.push('## 待用户确认的口径', '');
  for (const c of report.confirmations) out.push(`- **${c.code} ${c.title}**：${c.text}`);
  out.push('');
  return out.join('\n');
}
