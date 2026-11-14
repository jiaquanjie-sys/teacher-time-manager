// 旧计薪算法的 JS 移植，只供预检工具对照使用（只读）。逐行对应 app_flutter/lib/domain/services/
// grade_salary.dart、student_hour_bonus.dart、session_salary_sync.dart、conversion_reward_service.dart、
// institution_salary.dart 与 tutoring_dashboard_metrics.dart 的现行行为，保留二进制浮点与中间取整，
// 用来区分「规则包写错」与「旧代码浮点取整 / 旧缺陷」。不得用于生成任何金额记录。

export const DEFAULT_INSTITUTION = 'inst-default';
export const FALLBACK_HOURLY = {junior_high: 80, senior_1: 90, senior_2: 95, senior_3: 100};
export const REWARD_NOTE = '试听转化奖励';

// Dart 的 double.round()：四舍五入、远离零。
export const dartRound = x => (x < 0 ? -Math.round(-x) : Math.round(x));
export const roundMoney = v => dartRound(v * 100) / 100;
export const toFen = v => dartRound(v * 100);

// Dart 的 double.tryParse('$value') ?? fallback。
const decimalText = /^[+-]?(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?$/;
export function jsonDouble(value, fallback = 0) {
  if (typeof value === 'number') return value;
  const text = String(value).trim();
  return decimalText.test(text) ? Number(text) : fallback;
}

function parseJsonText(text) {
  const trimmed = (text ?? '').trim();
  if (!trimmed) return null;
  try { return JSON.parse(trimmed); } catch { return null; }
}

export function parseBonusRule(text) {
  const decoded = parseJsonText(text);
  if (!decoded || typeof decoded !== 'object' || Array.isArray(decoded)) return null;
  const tiers = [];
  if (Array.isArray(decoded.tiers)) {
    for (const row of decoded.tiers) {
      if (!row || typeof row !== 'object' || Array.isArray(row)) continue;
      const afterHours = jsonDouble(row.afterHours);
      const addPerHour = jsonDouble(row.addPerHour);
      if (afterHours < 0 || addPerHour < 0) continue;
      tiers.push({afterHours, addPerHour});
    }
  }
  tiers.sort((a, b) => a.afterHours - b.afterHours);
  const f = decoded.trialFlat;
  const trialFlat = f && typeof f === 'object' && !Array.isArray(f)
    ? {newSignConverted: jsonDouble(f.newSignConverted), newSignUnconverted: jsonDouble(f.newSignUnconverted),
       expandConverted: jsonDouble(f.expandConverted), expandUnconverted: jsonDouble(f.expandUnconverted)}
    : null;
  const enabled = decoded.enabled === true;
  return {enabled, tiers, trialFlat, usable: enabled && tiers.length > 0};
}

export function parseComplexRule(text) {
  const decoded = parseJsonText(text);
  if (!decoded || typeof decoded !== 'object' || Array.isArray(decoded)) return null;
  const list = v => (Array.isArray(v) ? v.filter(r => r && typeof r === 'object' && !Array.isArray(r)) : []);
  const baseTiers = list(decoded.baseTiers).map(r => ({ratioMin: jsonDouble(r.ratioMin), ratioMax: jsonDouble(r.ratioMax), baseSalary: jsonDouble(r.baseSalary)}))
    .sort((a, b) => a.ratioMin - b.ratioMin);
  const ladderTiers = list(decoded.ladderTiers).map(r => ({fromHour: jsonDouble(r.fromHour), toHour: r.toHour == null ? null : jsonDouble(r.toHour), hourlyRate: jsonDouble(r.hourlyRate)}))
    .sort((a, b) => a.fromHour - b.fromHour);
  const gradeRates = list(decoded.gradeRates).map(r => ({
    gradeLevel: String(r.gradeLevel ?? '').trim(), gradeLabel: String(r.gradeLabel ?? '').trim(),
    countsAsSenior: r.countsAsSenior === true, rates: Array.isArray(r.rates) ? r.rates.map(x => jsonDouble(x)) : [],
  }));
  const enabled = decoded.enabled !== false;
  const taskHours = jsonDouble(decoded.taskHours);
  return {enabled, taskHours, baseTiers, ladderTiers, gradeRates, usable: enabled && taskHours >= 0 && baseTiers.length > 0};
}

export const isConversionRewardSession = s => s.lessonType === 'regular' && (s.notes.trim() === REWARD_NOTE || s.notes.trim().startsWith(`${REWARD_NOTE}｜`));
export const hasCustomHourlyRate = rate => rate != null && rate >= 0;
export const isTrialConverted = notes => notes.includes('转化→');
export const normalizeTrialKind = kind => (kind === 'new_sign' || kind === 'expand' ? kind : 'new_sign');

export function extractConversionRewardHours(notes) {
  const trimmed = (notes ?? '').trim();
  if (!trimmed.startsWith(REWARD_NOTE)) return null;
  const suffix = trimmed.slice(REWARD_NOTE.length);
  if (!suffix.startsWith('｜')) return null;
  const text = suffix.slice(1).trim();
  if (!decimalText.test(text)) return null;
  const hours = Number(text);
  return hours > 0 ? dartRound(hours * 100) / 100 : null;
}

// 账号资料 → 旧代码使用的结构。表行即数据库行（列名原样）。
export function legacyModel(tables) {
  const institutions = new Map();
  const rates = new Map();
  for (const r of tables.salary_institution_grade_rates ?? []) {
    if (!rates.has(r.institution_id)) rates.set(r.institution_id, []);
    rates.get(r.institution_id).push({
      gradeLevel: String(r.grade_level), gradeLabel: String(r.grade_label ?? ''), hourlyRate: Number(r.hourly_rate),
      trialRate: r.trial_rate == null ? 0 : Number(r.trial_rate), conversionRewardHours: Number(r.conversion_reward_hours ?? 0),
      sortOrder: Number(r.sort_order ?? 0), billingGradeLevel: r.billing_grade_level == null ? '' : String(r.billing_grade_level),
    });
  }
  for (const row of tables.salary_institutions ?? []) {
    institutions.set(row.id, {
      id: row.id, row, salaryRuleKind: row.salary_rule_kind ?? 'grade_hourly',
      overtimeBonusEnabled: !!Number(row.overtime_bonus_enabled ?? 0) || row.overtime_bonus_enabled === true,
      overtimeBonusPerHour: row.overtime_bonus_per_hour == null ? 0 : Number(row.overtime_bonus_per_hour),
      overtimeBonusScope: row.overtime_bonus_scope ?? 'excess_only',
      monthlyHourQuota: row.monthly_hour_quota == null ? null : Number(row.monthly_hour_quota),
      complex: parseComplexRule(row.complex_salary_rule_json),
      bonus: parseBonusRule(row.student_hour_bonus_rule_json),
      gradeRates: rates.get(row.id) ?? [],
    });
  }
  const classes = new Map((tables.tutoring_classes ?? []).map(c => [c.id, {
    id: c.id, gradeLevel: String(c.grade_level ?? ''), customHourlyRate: c.custom_hourly_rate == null ? null : Number(c.custom_hourly_rate),
    institutionId: c.institution_id ?? null,
  }]));
  const sessions = (tables.tutoring_sessions ?? []).map(s => {
    let snapshot = null;
    try { snapshot = s.completion_snapshot ? JSON.parse(s.completion_snapshot) : null; } catch { snapshot = null; }
    if (snapshot && (typeof snapshot !== 'object' || Array.isArray(snapshot))) snapshot = null;
    const lessonType = s.lesson_type === 'trial' ? 'trial' : 'regular';
    const status = s.status;
    const session = {
      id: s.id, classId: s.class_id, scheduledAt: s.scheduled_at, actualStart: s.actual_start ?? null, status,
      durationMinutes: s.duration_minutes == null ? null : Number(s.duration_minutes), lessonType, notes: String(s.notes ?? ''),
      snapshot, trialKind: s.trial_kind ?? null, institutionId: s.institution_id ?? null, localDate: s.occurrence_local_date ?? null,
    };
    session.snapshotGrade = typeof snapshot?.gradeLevel === 'string' && snapshot.gradeLevel ? snapshot.gradeLevel : null;
    session.isNoShow = status === 'completed' && lessonType === 'regular' && snapshot?.attendance === 'no_show';
    session.isReward = isConversionRewardSession(session);
    session.anchor = session.actualStart ?? session.scheduledAt;
    session.anchorMs = Date.parse(session.anchor);
    return session;
  });
  const records = new Map((tables.salary_records ?? []).map(r => [r.session_id, {
    id: r.id, calculatedAmount: Number(r.calculated_amount), adjustedAmount: r.adjusted_amount == null ? null : Number(r.adjusted_amount),
    isSettled: !!Number(r.is_settled ?? 0),
  }]));
  return {institutions, classes, sessions, records};
}

const rateRow = (model, cls) => {
  const inst = model.institutions.get(cls.institutionId ?? DEFAULT_INSTITUTION);
  return inst?.gradeRates.find(r => r.gradeLevel === cls.gradeLevel) ?? null;
};

export function resolveHourlyRate(gradeLevel, customHourlyRate, institutionHourlyRate) {
  if (hasCustomHourlyRate(customHourlyRate)) return customHourlyRate;
  if (institutionHourlyRate != null && institutionHourlyRate >= 0) return institutionHourlyRate;
  return FALLBACK_HOURLY[gradeLevel] ?? 0;
}

const bonusAt = (hours, rule) => rule.tiers.reduce((sum, t) => (hours >= t.afterHours ? sum + t.addPerHour : sum), 0);

// student_hour_bonus.dart calculateStudentHourBonusSalary；raw 为取整前的值。
export function studentHourBonusSalary(baseHourlyRate, durationMinutes, priorCompletedHours, rule) {
  if (durationMinutes <= 0 || baseHourlyRate < 0) return {amount: 0, raw: 0};
  if (!rule.usable) { const raw = baseHourlyRate * (durationMinutes / 60); return {amount: roundMoney(raw), raw}; }
  const from = Math.max(0, priorCompletedHours);
  const to = from + durationMinutes / 60;
  if (to <= from) return {amount: 0, raw: 0};
  const points = new Set([from, to]);
  for (const t of rule.tiers) if (t.afterHours > from && t.afterHours < to) points.add(t.afterHours);
  const sorted = [...points].sort((a, b) => a - b);
  let total = 0;
  for (let i = 0; i < sorted.length - 1; i++) {
    const a = sorted[i], b = sorted[i + 1];
    if (b <= a) continue;
    total += (baseHourlyRate + bonusAt(a, rule)) * (b - a);
  }
  return {amount: roundMoney(total), raw: total};
}

// grade_salary.dart calculateSessionSalary。
export function calculateSessionSalary({gradeLevel, lessonType, durationMinutes, customHourlyRate, institutionHourlyRate, institutionTrialRate, bonusRule, priorCompletedHours = 0, trialKind, trialConverted = false}) {
  if (lessonType === 'trial') {
    if (bonusRule && bonusRule.enabled && bonusRule.trialFlat) {
      const f = bonusRule.trialFlat;
      const raw = normalizeTrialKind(trialKind) === 'expand'
        ? (trialConverted ? f.expandConverted : f.expandUnconverted)
        : (trialConverted ? f.newSignConverted : f.newSignUnconverted);
      return {amount: roundMoney(raw), raw};
    }
    const hourly = resolveHourlyRate(gradeLevel, customHourlyRate, institutionHourlyRate);
    if (!hasCustomHourlyRate(customHourlyRate) && institutionTrialRate != null && institutionTrialRate >= 0) {
      return {amount: roundMoney(institutionTrialRate), raw: institutionTrialRate};
    }
    return {amount: roundMoney(hourly / 3), raw: hourly / 3};
  }
  const hourly = resolveHourlyRate(gradeLevel, customHourlyRate, institutionHourlyRate);
  if (bonusRule?.usable) return studentHourBonusSalary(hourly, durationMinutes, priorCompletedHours, bonusRule);
  const raw = hourly * (durationMinutes / 60);
  return {amount: roundMoney(raw), raw};
}

const countsForPrior = s => !s.isNoShow && s.status === 'completed' && s.lessonType === 'regular' && !s.isReward;

// agenda_repository.dart sumCompletedRegularHoursBefore：同一学生、开始时间严格早于本课（同一时刻互不计入）。
export function priorCompletedRegularHours(model, session) {
  let minutes = 0;
  for (const s of model.sessions) {
    if (s.classId !== session.classId || s.id === session.id || !countsForPrior(s)) continue;
    if (!Number.isFinite(s.anchorMs) || !Number.isFinite(session.anchorMs) || !(s.anchorMs < session.anchorMs)) continue;
    minutes += s.durationMinutes ?? 0;
  }
  return minutes / 60;
}

// 是否有同一学生、同一时刻的其他计入累计的正式课（D30 有意改变的行为只影响这类课）。
export const hasSameInstantSibling = (model, session) =>
  model.sessions.some(s => s.classId === session.classId && s.id !== session.id && countsForPrior(s) && s.anchorMs === session.anchorMs);

// session_salary_sync.dart calculateAmountForSession（含 _recalculateBonusPricing 对带价格快照课次的覆盖），
// 以及 conversion_reward_service.dart 兑现奖励课时的计价。返回 {amount, raws, frozen}。
// gradeLevel 可指定课次快照中的年级：旧代码重算时用学生当前年级（盘点 L12），写入记录时用的是当时的年级。
export function legacySessionAmount(model, session, {gradeLevel} = {}) {
  const current = model.classes.get(session.classId);
  if (!current) return null;
  const cls = gradeLevel ? {...current, gradeLevel} : current;
  const custom = hasCustomHourlyRate(cls.customHourlyRate) ? cls.customHourlyRate : null;
  const row = custom == null ? rateRow(model, cls) : null;
  const institutionHourlyRate = row ? row.hourlyRate : null;
  const institutionTrialRate = row ? row.trialRate : null;
  if (session.isReward) {
    const r = calculateSessionSalary({gradeLevel: cls.gradeLevel, lessonType: 'regular', durationMinutes: session.durationMinutes ?? 0,
      customHourlyRate: cls.customHourlyRate, institutionHourlyRate, institutionTrialRate});
    return {amount: r.amount, raws: [r.raw], frozen: false};
  }
  if (session.isNoShow && typeof session.snapshot?.noShowAmount === 'number') {
    return {amount: session.snapshot.noShowAmount, raws: [], frozen: true};
  }
  const institution = cls.institutionId ? model.institutions.get(cls.institutionId) ?? null : null;
  const bonusRule = institution?.bonus ?? null;
  const prior = session.lessonType === 'regular' && bonusRule?.usable ? priorCompletedRegularHours(model, session) : 0;
  let r = calculateSessionSalary({
    gradeLevel: cls.gradeLevel, lessonType: session.lessonType, durationMinutes: session.durationMinutes ?? 0,
    customHourlyRate: cls.customHourlyRate, institutionHourlyRate, institutionTrialRate, bonusRule,
    priorCompletedHours: prior, trialKind: session.trialKind, trialConverted: isTrialConverted(session.notes),
  });
  const pricing = session.snapshot?.salaryPricing;
  if (!session.isNoShow && pricing && typeof pricing === 'object') {
    const rule = parseBonusRule(JSON.stringify(pricing.bonusRule ?? null));
    if (rule) r = studentHourBonusSalary(Number(pricing.baseHourlyRate), session.durationMinutes ?? 0, priorCompletedRegularHours(model, session), rule);
  }
  if (session.isNoShow) {
    const half = dartRound(r.amount * 50) / 100;
    return {amount: half, raws: [r.raw, r.amount * 50 / 100], frozen: false};
  }
  return {amount: r.amount, raws: [r.raw], frozen: false};
}

// 课次所属机构：旧代码按学生当前机构，学生没有机构时归文小星（inst-default）。
export const legacyInstitutionOf = (model, session) => session.institutionId ?? model.classes.get(session.classId)?.institutionId ?? DEFAULT_INSTITUTION;

// institution_salary.dart computeInstitutionOvertimeBonusDetails；sessions 为已筛进期间的课次（按记课时间顺序累加）。
export function legacyOvertime(model, sessions) {
  const hoursByInstitution = new Map();
  for (const s of sessions) {
    if (s.isNoShow || s.status !== 'completed' || s.lessonType === 'trial' || s.isReward) continue;
    const cls = model.classes.get(s.classId);
    if (!cls || hasCustomHourlyRate(cls.customHourlyRate)) continue;
    const id = cls.institutionId ?? DEFAULT_INSTITUTION;
    hoursByInstitution.set(id, (hoursByInstitution.get(id) ?? 0) + (s.durationMinutes ?? 0) / 60);
  }
  const details = new Map();
  for (const [id, hours] of hoursByInstitution) {
    const inst = model.institutions.get(id);
    const quota = inst?.monthlyHourQuota;
    if (!inst || inst.complex?.usable || !inst.overtimeBonusEnabled || quota == null || quota <= 0 || hours <= quota) continue;
    const raw = inst.overtimeBonusScope === 'all_hours' ? hours * inst.overtimeBonusPerHour : (hours - quota) * inst.overtimeBonusPerHour;
    details.set(id, {hours, quota, bonus: roundMoney(raw), raw});
  }
  return details;
}

// ---------------------------------------------------------------- 全职（institution_salary.dart）

function normalizeComplexGrade(gradeLevel, rule, institutionGradeRates) {
  if (institutionGradeRates.length) {
    const row = institutionGradeRates.find(r => r.gradeLevel === gradeLevel);
    if (row) return row.billingGradeLevel.trim() === '' ? row.gradeLevel : row.billingGradeLevel;
  }
  return gradeLevel;
}

const isSeniorGradeLevel = g => g === 'senior_1' || g === 'senior_2' || g === 'senior_3';

function unitPrice(rule, gradeLevel) {
  const row = rule.gradeRates.find(r => r.gradeLevel === gradeLevel);
  if (!row) return Infinity;
  return row.rates.length ? row.rates[0] : Infinity;
}

function cheapestFirst(rule, hoursByGrade) {
  return [...hoursByGrade.entries()].filter(([, h]) => h > 0.0001).sort((l, r) => {
    const byPrice = unitPrice(rule, l[0]) - unitPrice(rule, r[0]);
    if (byPrice !== 0 && !Number.isNaN(byPrice)) return byPrice;
    return l[0] < r[0] ? -1 : l[0] > r[0] ? 1 : 0;
  });
}

function splitTaskHours(rule, hoursByGrade) {
  let remaining = rule.taskHours;
  const leftover = new Map();
  for (const [key, hours] of cheapestFirst(rule, hoursByGrade)) {
    if (remaining <= 0) { leftover.set(key, roundMoney(hours)); continue; }
    if (hours <= remaining) { remaining = roundMoney(remaining - hours); leftover.set(key, 0); }
    else { leftover.set(key, roundMoney(hours - remaining)); remaining = 0; }
  }
  return leftover;
}

function bandHours(fromHour, toHour, taskHours, completedHours) {
  if (completedHours <= taskHours) return 0;
  const bandEnd = toHour ?? completedHours;
  const start = taskHours > fromHour ? taskHours : fromHour;
  const end = completedHours < bandEnd ? completedHours : bandEnd;
  return end - start > 0 ? end - start : 0;
}

function gradeRateForBand(rule, gradeLevel, bandIndex, fallback) {
  for (const row of rule.gradeRates) {
    if (row.gradeLevel !== gradeLevel) continue;
    if (bandIndex >= 0 && bandIndex < row.rates.length) return row.rates[bandIndex];
  }
  return fallback;
}

function ladderSteps(rule, completedHours, hoursByGrade) {
  const bands = rule.ladderTiers;
  if (completedHours <= rule.taskHours || !bands.length) return [];
  const leftover = splitTaskHours(rule, hoursByGrade);
  if (!(rule.gradeRates.length && leftover.size)) {
    return bands.map(b => bandHours(b.fromHour, b.toHour, rule.taskHours, completedHours))
      .map((h, i) => ({hours: h, amount: roundMoney(h * bands[i].hourlyRate)})).filter(s => s.hours > 0);
  }
  const steps = [];
  let cursor = rule.taskHours;
  const eps = 0.0001;
  const indexAt = c => bands.findIndex(b => c >= b.fromHour && (b.toHour == null || c < b.toHour));
  for (const [key, value] of cheapestFirst(rule, leftover)) {
    let remaining = value;
    while (remaining > eps && cursor < completedHours - eps) {
      const bandIndex = indexAt(cursor);
      if (bandIndex < 0) {
        const next = bands.filter(b => b.fromHour > cursor).map(b => b.fromHour).sort((a, b) => a - b)[0];
        if (next == null || next >= completedHours) break;
        cursor = next;
        continue;
      }
      const band = bands[bandIndex];
      const cap = Math.min(completedHours, band.toHour ?? completedHours);
      const space = cap - cursor;
      if (space <= eps) { cursor = cap; continue; }
      const take = remaining < space ? remaining : space;
      const rate = gradeRateForBand(rule, key, bandIndex, band.hourlyRate);
      steps.push({hours: roundMoney(take), amount: roundMoney(take * rate)});
      remaining = roundMoney(remaining - take);
      cursor = roundMoney(cursor + take);
    }
  }
  return steps;
}

// computeComplexSalaryBreakdown，seniorHours 兜底按首页传入的 0。
export function legacyComplexBreakdown(institution, hoursByGrade) {
  const rule = institution.complex;
  if (!rule?.usable) return null;
  const completedHours = roundMoney([...hoursByGrade.values()].reduce((a, b) => a + b, 0));
  let senior = 0;
  if (rule.gradeRates.length) {
    const known = new Map(rule.gradeRates.map(r => [r.gradeLevel, r]));
    for (const [key, hours] of hoursByGrade) {
      const row = known.get(key);
      if (row ? row.countsAsSenior : isSeniorGradeLevel(key)) senior += hours;
    }
  }
  const seniorHours = roundMoney(senior);
  const ratio = completedHours <= 0 ? 0 : seniorHours / completedHours;
  const tiers = rule.baseTiers;
  let matched = null;
  for (let i = 0; i < tiers.length; i++) {
    const t = tiers[i];
    if (ratio >= t.ratioMin && (ratio < t.ratioMax || (i === tiers.length - 1 && ratio <= t.ratioMax))) { matched = t; break; }
  }
  const baseSalary = completedHours <= 0 ? 0 : roundMoney(matched?.baseSalary ?? 0);
  const steps = ladderSteps(rule, completedHours, hoursByGrade);
  const ladderPay = roundMoney(steps.reduce((a, s) => a + s.amount, 0));
  return {completedHours, seniorHours, ratio, baseSalary, ladderPay, totalSalary: roundMoney(baseSalary + ladderPay)};
}

// 首页看板的全职月度课时：已完成、非鸽子正式课（不含奖励课），机构开启全职；含自定义时薪学生（盘点 L3 相关）。
export function legacyComplexMonth(model, institution, sessions) {
  const byGrade = new Map();
  let customHours = 0;
  for (const s of sessions) {
    if (s.status !== 'completed' || s.isNoShow || s.lessonType !== 'regular' || s.isReward || s.durationMinutes == null) continue;
    const cls = model.classes.get(s.classId);
    if (!cls || (cls.institutionId ?? DEFAULT_INSTITUTION) !== institution.id) continue;
    const key = normalizeComplexGrade(cls.gradeLevel, institution.complex, institution.gradeRates);
    const hours = (s.durationMinutes ?? 0) / 60;
    byGrade.set(key, (byGrade.get(key) ?? 0) + hours);
    if (hasCustomHourlyRate(cls.customHourlyRate)) customHours += hours;
  }
  if (!byGrade.size) return {breakdown: null, customHours};
  return {breakdown: legacyComplexBreakdown(institution, byGrade), customHours};
}

// 取整前的值离半分很近：二进制浮点可能把 x.xx5 舍错（盘点 L7，方案改为精确十进制）。
export const nearHalfCent = v => Number.isFinite(v) && Math.abs(Math.abs(v * 100) % 1 - 0.5) < 1e-6;
