import {createHash} from 'node:crypto';

// 规则框架计算核心：输入是账号资料各表的行（列名与客户端数据库一致），输出期望的派生状态。
// 客户端 app_flutter/lib/domain/salary_framework/salary_ledger_core.dart 是逐项对应的 Dart 实现，
// 两端用 test/fixtures/salary-ledger/ 的同一批样例核对结果哈希；改动任一端都必须同步另一端。

export const DEFAULT_TIMEZONE = 'Asia/Shanghai';
export const CORE_VERSION = 'ttm-salary-ledger@1';
const REWARD_NOTE = '试听转化奖励';
const REWARD_DISABLED = '奖励禁用';
const utcPattern = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,3})?(Z|[+-]\d{2}:\d{2})$/;
const datePattern = /^\d{4}-\d{2}-\d{2}$/;
const timePattern = /^([01]\d|2[0-3]):[0-5]\d$/;
const decimalPattern = /^-?(0|[1-9]\d*)(\.\d+)?$/;
const orderKeyPattern = /^([^|]+)\|(\d{1,9})\|(.+)$/;
const stages = ['session', 'obligation', 'period'];

// ------------------------------------------------------------------ 规范 JSON

const escapes = {'"': '\\"', '\\': '\\\\', '\b': '\\b', '\f': '\\f', '\n': '\\n', '\r': '\\r', '\t': '\\t'};
const quote = s => `"${s.replace(/["\\\u0000-\u001f]/g, c => escapes[c] ?? `\\u${c.charCodeAt(0).toString(16).padStart(4, '0')}`)}"`;

/** 与引擎 canonicalJson 相同：键按 UTF-16 码元排序、无空白、精确十进制原样写出。 */
export function canonicalJson(value) {
  if (value === null || value === undefined) return 'null';
  if (typeof value === 'boolean') return value ? 'true' : 'false';
  if (typeof value === 'number') {
    if (!Number.isFinite(value) || /e/i.test(String(value))) throw new Error(`无法规范化数字 ${value}`);
    return String(value);
  }
  if (typeof value === 'string') return quote(value);
  if (JSON.isRawJSON(value)) return value.rawJSON;
  if (Array.isArray(value)) return `[${value.map(canonicalJson).join(',')}]`;
  const keys = Object.keys(value).filter(k => value[k] !== undefined).sort();
  return `{${keys.map(k => `${quote(k)}:${canonicalJson(value[k])}`).join(',')}}`;
}
export const sha256 = text => createHash('sha256').update(text, 'utf8').digest('hex');
export const digestOf = value => sha256(canonicalJson(value));

// 无损解析：不能被 JS 数字精确表示的十进制保留为 JSON.rawJSON（与引擎封装相同）。
export const parseExact = text => JSON.parse(text, (key, value, context) =>
  typeof value === 'number' && String(value) !== context.source ? JSON.rawJSON(context.source) : value);

// ------------------------------------------------------------------ 数值

/** 精确十进制数值；SQLite REAL 取最短十进制写法，指数写法视为无效。 */
export function decimal(value) {
  if (value === null || value === undefined) return null;
  if (JSON.isRawJSON(value)) return value;
  const text = String(value);
  if (!decimalPattern.test(text)) return null;
  return String(Number(text)) === text ? Number(text) : JSON.rawJSON(text);
}
const decimalText = value => JSON.isRawJSON(value) ? value.rawJSON : String(value);

/** 十进制文本 → 整数分，四舍五入远离零。 */
export function fenOf(value) {
  const text = decimalText(value);
  if (!decimalPattern.test(text)) throw new Error(`金额 ${text} 不是十进制数`);
  const negative = text.startsWith('-');
  const [whole, fraction = ''] = (negative ? text.slice(1) : text).split('.');
  let fen = BigInt(whole) * 100n + BigInt((fraction + '00').slice(0, 2));
  if (fraction.length > 2 && fraction[2] >= '5') fen += 1n;
  return Number(negative ? -fen : fen);
}

const fenText = fen => {
  const sign = fen < 0 ? '-' : '';
  const abs = Math.abs(fen);
  return `${sign}${Math.floor(abs / 100)}.${String(abs % 100).padStart(2, '0')}`;
};
const packageHonorsCustomHourlyRate = text => String(text).includes('customHourlyRate');
const periodUsesSessionLineAmounts = text => String(text).includes('item.lines');
const customHourlyRateOf = raw => {
  const rate = decimal(raw);
  if (rate === null) return null;
  const text = decimalText(rate);
  return text.startsWith('-') ? null : rate;
};
function decimalParts(text) {
  const negative = text.startsWith('-');
  const [whole, fraction = ''] = (negative ? text.slice(1) : text).split('.');
  return {negative, digits: BigInt(`${whole}${fraction}` || '0'), scale: fraction.length};
}
function fenOfRateTimes(rate, minutes, divisor) {
  const text = decimalText(rate);
  if (!decimalPattern.test(text)) throw new Error(`金额 ${text} 不是十进制数`);
  const {negative, digits, scale} = decimalParts(text);
  const numerator = digits * BigInt(minutes) * 100n;
  const denominator = 10n ** BigInt(scale) * BigInt(divisor);
  let quotient = numerator / denominator;
  const remainder = numerator % denominator;
  if (remainder * 2n >= denominator) quotient += 1n;
  return Number(negative ? -quotient : quotient);
}
function paramsWithDefaults(packageText, snapshot) {
  const parsed = JSON.parse(packageText);
  const defaults = {};
  for (const item of parsed.parameters ?? []) {
    if (item?.key && Object.hasOwn(item, 'default')) defaults[item.key] = item.default;
  }
  return snapshot && typeof snapshot === 'object' ? {...defaults, ...snapshot} : defaults;
}
function gradeBaseHourly(params, gradeKey) {
  const row = params?.grades?.[gradeKey];
  if (!row || typeof row !== 'object') return null;
  return decimal(row.hourly ?? row.baseHourly);
}
function ratioFen(customNormalFen, originalNoShowFen, originalNormalFen) {
  if (originalNormalFen === 0) return originalNoShowFen;
  const numerator = BigInt(customNormalFen) * BigInt(originalNoShowFen);
  const denominator = BigInt(originalNormalFen);
  let quotient = numerator / denominator;
  const remainder = numerator % denominator;
  const absDen = denominator < 0n ? -denominator : denominator;
  const absRem = remainder < 0n ? -remainder : remainder;
  if (absRem * 2n >= absDen) quotient += numerator < 0n ? -1n : 1n;
  return Number(quotient);
}
function customRegularFen(customRate, minutes, packageFen, gradeHourly) {
  const customFen = fenOfRateTimes(customRate, minutes, 60);
  if (gradeHourly === null) return customFen;
  return customFen + (packageFen - fenOfRateTimes(gradeHourly, minutes, 60));
}
const customTrialFen = customRate => fenOfRateTimes(customRate, 1, 3);
function rewriteSessionAmounts(session) {
  session.totalFen = session.lines.reduce((sum, line) => sum + line.amountFen, 0);
  session.outputHash = digestOf({
    customHourlyPriority: true,
    previous: session.outputHash,
    lines: session.lines.map(line => [line.lineId, line.amountFen]),
  });
}
function setLineFen(line, fen) {
  line.amountFen = fen;
  line.amount = fenText(fen);
}
function attendingLessonResult(engine, pkg, input, lessonId) {
  const attending = engine({
    op: 'sessions', package: pkg.text, params: pkg.params,
    input: {...input, lessons: input.lessons.map(lesson => lesson.id === lessonId ? {...lesson, noShow: false} : lesson)},
  });
  if (!attending.ok) return null;
  return attending.result.lessons.find(item => item.lessonId === lessonId) ?? null;
}
function applyCustomHourlySessionOverrides({priced, sessions, students, pkg, input, engine, engineLineFen}) {
  if (packageHonorsCustomHourlyRate(pkg.text)) return;
  for (const lesson of priced) {
    const session = sessions.get(lesson.id);
    if (!session) continue;
    engineLineFen.set(lesson.id, Object.fromEntries(session.lines.map(line => [line.lineId, line.amountFen])));
    if (lesson.kind === 'conversion_reward') continue;
    const custom = customHourlyRateOf(students.get(lesson.studentId)?.custom_hourly_rate);
    if (custom === null || lesson.minutes === null) continue;
    if (!session.lines.length) continue;
    const gradeHourly = gradeBaseHourly(paramsWithDefaults(pkg.text, pkg.params), lesson.gradeKey);
    if (!lesson.noShow) {
      const targetId = lesson.kind === 'trial' ? 'trial' : 'regular';
      const line = session.lines.find(item => item.lineId === targetId) ?? (session.lines.length === 1 ? session.lines[0] : null);
      if (!line) continue;
      const packageFen = Object.values(engineLineFen.get(lesson.id)).reduce((sum, fen) => sum + fen, 0);
      setLineFen(line, lesson.kind === 'trial' ? customTrialFen(custom) : customRegularFen(custom, lesson.minutes, packageFen, gradeHourly));
      rewriteSessionAmounts(session);
      continue;
    }
    const attending = attendingLessonResult(engine, pkg, input, lesson.id);
    if (!attending) continue;
    const originalNormalFen = attending.totalFen;
    const originalNoShowFen = session.totalFen;
    const attendingFen = lesson.kind === 'trial'
      ? customTrialFen(custom)
      : customRegularFen(custom, lesson.minutes, originalNormalFen, gradeHourly);
    setLineFen(session.lines[0], ratioFen(attendingFen, originalNoShowFen, originalNormalFen));
    rewriteSessionAmounts(session);
  }
}
function applyCustomHourlyPeriodOverrides({pkg, members, sessions, students, engineLineFen, periodRow}) {
  if (packageHonorsCustomHourlyRate(pkg.text) || periodUsesSessionLineAmounts(pkg.text)) return;
  let delta = 0;
  for (const lesson of members) {
    if (customHourlyRateOf(students.get(lesson.studentId)?.custom_hourly_rate) === null) continue;
    const session = sessions.get(lesson.id);
    const original = engineLineFen.get(lesson.id);
    if (!session || !original) continue;
    for (const line of session.lines) {
      if (line.replaced !== true) continue;
      delta += line.amountFen - (original[line.lineId] ?? line.amountFen);
    }
  }
  if (delta === 0) return;
  const replaceLines = periodRow.lines.filter(line => line.mode === 'replace');
  if (!replaceLines.length) return;
  const target = replaceLines.length === 1
    ? replaceLines[0]
    : replaceLines.reduce((best, line) => Math.abs(line.amountFen) >= Math.abs(best.amountFen) ? line : best);
  target.amountFen += delta;
  periodRow.totalFen = periodRow.lines.reduce((sum, line) => sum + line.amountFen, 0);
  periodRow.outputHash = digestOf({
    customHourlyPriority: true,
    previous: periodRow.outputHash,
    lines: periodRow.lines.map(line => [line.lineId, line.amountFen]),
  });
}

// ------------------------------------------------------------------ 时间与计价键

/** UTC 时间统一成毫秒精度的 `…T..:..:...sssZ`；格式不符时为 null。 */
export function normalizeUtc(text) {
  if (typeof text !== 'string' || !utcPattern.test(text)) return null;
  const ms = Date.parse(text);
  return Number.isFinite(ms) ? new Date(ms).toISOString() : null;
}

export function parseOrderKey(text) {
  const m = typeof text === 'string' ? orderKeyPattern.exec(text) : null;
  return m ? {utc: m[1], clock: Number(m[2]), id: m[3]} : null;
}
export const formatOrderKey = (utc, clock, id) => `${utc}|${String(clock).padStart(6, '0')}|${id}`;
export const compareKeys = (a, b) => a.utc < b.utc ? -1 : a.utc > b.utc ? 1 : a.clock - b.clock || (a.id < b.id ? -1 : a.id > b.id ? 1 : 0);

const occurrenceUtc = row => normalizeUtc(row.actual_start || row.scheduled_at);

/** 课次的计价键：保存的键与当前时间、课次 ID 一致时沿用其逻辑时钟，否则（旧版改了时间）按时钟 0 推导。 */
export function effectiveOrderKey(row) {
  const utc = occurrenceUtc(row);
  if (!utc) return null;
  const saved = parseOrderKey(row.pricing_order_key);
  const fresh = !!saved && saved.utc === utc && saved.id === row.id;
  return {utc, clock: fresh ? saved.clock : 0, id: row.id, fresh};
}

const zoneFormats = new Map();
function zoneFormat(timezone) {
  if (!zoneFormats.has(timezone)) {
    let format = null;
    try {
      format = new Intl.DateTimeFormat('en-CA', {timeZone: timezone, year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', hourCycle: 'h23'});
    } catch { format = null; }
    zoneFormats.set(timezone, format);
  }
  return zoneFormats.get(timezone);
}
export const validTimezone = tz => typeof tz === 'string' && /^(UTC|[A-Za-z]+(?:\/[A-Za-z0-9_+\-]+){1,2})$/.test(tz) && !!zoneFormat(tz);

/** UTC 时刻在 IANA 时区中的本地日期与时分。 */
export function localParts(utc, timezone) {
  const parts = Object.fromEntries(zoneFormat(timezone).formatToParts(new Date(utc)).map(p => [p.type, p.value]));
  return {date: `${parts.year}-${parts.month}-${parts.day}`, time: `${parts.hour}:${parts.minute}`};
}

export function accountTimezone(preferences) {
  const tz = preferences?.timezone;
  return validTimezone(tz) ? tz : DEFAULT_TIMEZONE;
}

/** 课次冻结的时区、本地日期与开始时间：沿用记课时写入的快照；旧版改过时间（计价键失效）时按冻结时区重新推导。 */
export function frozenOccurrence(row, accountZone) {
  const key = effectiveOrderKey(row);
  if (!key) return null;
  const timezone = validTimezone(row.occurrence_timezone) ? row.occurrence_timezone : accountZone;
  const local = localParts(key.utc, timezone);
  const date = key.fresh && datePattern.test(row.occurrence_local_date ?? '') ? row.occurrence_local_date : local.date;
  const time = key.fresh && timePattern.test(row.occurrence_local_time ?? '') ? row.occurrence_local_time : local.time;
  return {key, timezone, date, time};
}

// ------------------------------------------------------------------ 生效修订

/**
 * 追加式生效事件 → 某机构（或计薪组，scopeColumn 为 group_id）某阶段在某日的修订。
 * 被 supersedes_event_id 引用的事件失效；同一阶段同一生效日只能有一个有效事件，否则视为冲突，不猜测。
 */
export function createRevisionIndex(revisions, events, scopeColumn = 'institution_id') {
  const byId = new Map(revisions.map(r => [r.id, r]));
  const superseded = new Set(events.map(e => e.supersedes_event_id).filter(Boolean));
  const active = new Map();
  for (const e of events) {
    if (superseded.has(e.id) || !stages.includes(e.stage)) continue;
    const key = `${e[scopeColumn]}\u0000${e.stage}`;
    if (!active.has(key)) active.set(key, []);
    active.get(key).push(e);
  }
  for (const list of active.values()) list.sort((a, b) => a.effective_from < b.effective_from ? -1 : a.effective_from > b.effective_from ? 1 : a.id < b.id ? -1 : 1);
  return {
    resolve(institutionId, stage, date) {
      const list = (active.get(`${institutionId}\u0000${stage}`) ?? []).filter(e => e.effective_from <= date);
      if (!list.length) return {status: 'none'};
      const last = list.at(-1);
      const same = list.filter(e => e.effective_from === last.effective_from);
      if (same.length > 1) return {status: 'conflict', events: same.map(e => e.id)};
      if (last.kind === 'stop') return {status: 'stopped', event: last};
      const revision = byId.get(last.revision_id);
      return revision ? {status: 'ok', event: last, revision} : {status: 'missing_revision', event: last};
    },
  };
}

const byEffective = (a, b) => a.effective_from < b.effective_from ? -1 : a.effective_from > b.effective_from ? 1 : a.id < b.id ? -1 : 1;
// 2026-12-06 是已确认的改版决定日。该日所在公历月仍按组完成，2027-01-01 起不再归组。
export const groupDecisionDate = '2026-12-06';
export const groupLastDate = '2026-12-31';

/**
 * 机构在某日所属的计薪组（D20 的加入/移出历史）。机构没有任何成员事件时沿用 calculation_group_id；
 * 同一机构同一生效日有多个有效事件时视为冲突，不归入任何计薪组。
 */
export function createMembershipIndex(events, institutions) {
  const superseded = new Set(events.map(e => e.supersedes_event_id).filter(Boolean));
  const active = new Map();
  for (const e of events) {
    if (superseded.has(e.id)) continue;
    if (!active.has(e.institution_id)) active.set(e.institution_id, []);
    active.get(e.institution_id).push(e);
  }
  for (const list of active.values()) list.sort(byEffective);
  return {
    resolve(institutionId, date) {
      if (!institutionId) return {groupId: null, conflict: false};
      if (date > groupLastDate) return {groupId: null, conflict: false};
      const list = active.get(institutionId);
      if (!list) return {groupId: institutions.get(institutionId)?.calculation_group_id || null, conflict: false};
      const upto = list.filter(e => e.effective_from <= date && !(e.action === 'join' && e.effective_from > groupDecisionDate));
      if (!upto.length) return {groupId: null, conflict: false};
      const last = upto.at(-1);
      if (upto.filter(e => e.effective_from === last.effective_from).length > 1) return {groupId: null, conflict: true};
      return {groupId: last.action === 'join' ? last.group_id : null, conflict: false};
    },
  };
}

const fieldIdPattern = /^([^:]+):([^:]+):(\d+)$/;
/** 字段 ID「包ID:key:schemaVersion」中的 key；格式不符时为 null。 */
export const fieldKeyOf = id => fieldIdPattern.exec(id)?.[2] ?? null;
const fieldPackageOf = id => fieldIdPattern.exec(id)?.[1] ?? null;

/** 规则包声明的自定义字段（D34）：稳定 ID、归属与别名（别名只能指向本包的字段）。 */
export function fieldDecls(packageText) {
  const pkg = parseExact(packageText);
  const out = [];
  for (const f of pkg?.customFields ?? []) {
    const version = Number.isSafeInteger(f.schemaVersion) ? f.schemaVersion : 1;
    const aliasIds = [];
    for (const a of f.aliases ?? []) {
      if (typeof a !== 'string' || !a) continue;
      const id = fieldIdPattern.test(a) ? a : `${pkg.id}:${a}:${version}`;
      if (fieldPackageOf(id) === pkg.id && !aliasIds.includes(id)) aliasIds.push(id);
    }
    out.push({id: `${pkg.id}:${f.key}:${version}`, key: f.key, owner: f.owner, aliasIds,
      keys: new Set([f.key, ...aliasIds.map(fieldKeyOf)])});
  }
  return out;
}

// ------------------------------------------------------------------ 输入整理

function json(text) {
  if (typeof text !== 'string' || !text.trim()) return null;
  try { return parseExact(text); } catch { return null; }
}
const objectOf = text => { const v = json(text); return v && typeof v === 'object' && !Array.isArray(v) ? v : {}; };
const rewardHours = notes => {
  const text = (notes ?? '').trim();
  if (!text.startsWith(`${REWARD_NOTE}｜`)) return null;
  return decimal(text.slice(REWARD_NOTE.length + 1).trim());
};
const isRewardNote = notes => { const t = (notes ?? '').trim(); return t === REWARD_NOTE || t.startsWith(`${REWARD_NOTE}｜`); };
const sortById = (a, b) => a.id < b.id ? -1 : a.id > b.id ? 1 : 0;

// 自定义字段值按 JSON 解析；数字只接受十进制写法，其他无法解析的文本按字符串处理。
function fieldValue(text) {
  if (text === null || text === undefined) return null;
  const parsed = json(text);
  if ((typeof parsed === 'number' || JSON.isRawJSON(parsed ?? 0)) && !decimalPattern.test(text.trim())) return text;
  return parsed === null && text.trim() !== 'null' ? text : parsed;
}
const withoutNulls = map => map && typeof map === 'object' && !Array.isArray(map)
  ? Object.fromEntries(Object.entries(map).filter(([, v]) => v !== null)) : undefined;

const branchType = {regular: 'regular', trial: 'trial', conversionReward: 'conversion_reward'};

/**
 * 计算期望的派生状态。
 * - `state`：{preferences, institutions, students, gradeRates, sessions, revisions, events, fieldValues, obligations,
 *   obligationEvents（已存权益事件）, migrationStates（迁移状态，回退机构的权益处理用）}
 * - `engine(request)`：返回引擎 `{ok, result | error}`；
 * - `packageText(revision)`：已校验的规则包文本，缺失或校验失败时返回 null；
 * - `asOf`：账号时区的当天日期，用于没有业务事件时推进权益到期；不传则只在事件发生时推进。
 */
export function computeSalaryState(state, {engine, packageText, asOf = null}) {
  const zone = accountTimezone(state.preferences);
  const institutions = new Map((state.institutions ?? []).map(i => [i.id, i]));
  const students = new Map((state.students ?? []).map(s => [s.id, s]));
  const labels = new Map();
  for (const g of state.gradeRates ?? []) {
    if (!labels.has(g.institution_id)) labels.set(g.institution_id, {});
    if (g.grade_label) labels.get(g.institution_id)[g.grade_level] = g.grade_label;
  }
  const fields = new Map();
  for (const v of state.fieldValues ?? []) {
    const key = `${v.owner_type}\u0000${v.owner_id}`;
    if (!fields.has(key)) fields.set(key, []);
    fields.get(key).push(v);
  }
  const index = createRevisionIndex(state.revisions ?? [], state.events ?? []);
  const isRules = id => institutions.get(id)?.calc_mode === 'rules';
  const blocked = [];
  const problems = [];
  const block = (lesson, code, message) => blocked.push({sessionId: lesson.id, institutionId: lesson.institutionId, code, message});

  const loaded = new Map();
  function packageOf(revision) {
    if (!loaded.has(revision.id)) {
      const text = packageText(revision);
      let info = null;
      let params = null;
      if (text !== null && text !== undefined) {
        const checked = engine({op: 'check', package: text});
        info = checked.ok ? checked.result : null;
        params = json(revision.params_snapshot ?? '{}');
      }
      loaded.set(revision.id, info && params && typeof params === 'object' ? {text, info, params, fields: fieldDecls(text)} : null);
    }
    return loaded.get(revision.id);
  }
  const membership = createMembershipIndex(state.memberships ?? [], institutions);
  const groupAt = (institutionId, date) => membership.resolve(institutionId, date).groupId;

  // 自定义字段（D34）：只取修订所用规则包声明的字段 ID；字段 ID 没有值时按本包别名取值。
  const ownerRows = (ownerType, ownerId) => new Map((fields.get(`${ownerType}\u0000${ownerId}`) ?? []).map(v => [v.definition_id, v]));
  function fieldsFor(ownerType, ownerId, revision) {
    const pkg = packageOf(revision);
    if (!pkg) return undefined;
    const rows = ownerRows(ownerType, ownerId);
    const out = {};
    for (const d of pkg.fields) {
      if (d.owner !== ownerType) continue;
      const row = rows.get(d.id) ?? d.aliasIds.map(a => rows.get(a)).find(Boolean);
      const value = row ? fieldValue(row.value) : null;
      if (value !== null) out[d.id] = value;
    }
    return Object.keys(out).length ? out : undefined;
  }
  // 声明字段既没有值也没有别名值、却有同名字段（旧 schemaVersion、旧类型或其他规则包）的值时，
  // 必须先显式迁移或映射：保留旧值，停止受影响记录的计算。
  function fieldBlock(revision, ownerType, ownerId) {
    const pkg = packageOf(revision);
    if (!pkg) return null;
    const rows = ownerRows(ownerType, ownerId);
    if (!rows.size) return null;
    for (const d of pkg.fields) {
      if (d.owner !== ownerType || rows.has(d.id) || d.aliasIds.some(a => rows.has(a))) continue;
      if ([...rows.keys()].some(id => id !== d.id && d.keys.has(fieldKeyOf(id)))) return d.id;
    }
    return null;
  }
  const lessonFieldBlock = (lesson, revision) => fieldBlock(revision, 'lesson', lesson.id)
    ?? fieldBlock(revision, 'student', lesson.studentId) ?? fieldBlock(revision, 'institution', lesson.institutionId);

  // 已完成课次，按全序计价键排序。
  const lessons = [];
  for (const row of state.sessions ?? []) {
    if (row.status !== 'completed') continue;
    const student = students.get(row.class_id);
    const institutionId = row.institution_id || student?.institution_id || null;
    const snapshot = objectOf(row.completion_snapshot);
    const occurrence = frozenOccurrence(row, zone);
    const kind = row.lesson_type === 'trial' ? 'trial' : isRewardNote(row.notes) ? 'conversion_reward' : 'regular';
    const lesson = {
      id: row.id, row, studentId: row.class_id || '', student, institutionId, rules: isRules(institutionId), occurrence, kind,
      noShow: snapshot.attendance === 'no_show',
      minutes: Number.isSafeInteger(row.duration_minutes) && row.duration_minutes >= 0 ? row.duration_minutes : null,
      gradeKey: (typeof snapshot.gradeLevel === 'string' && snapshot.gradeLevel) || student?.grade_level || null,
      conversion: snapshot.conversion && typeof snapshot.conversion === 'object' ? snapshot.conversion : null,
    };
    if (!occurrence) { if (lesson.rules) block(lesson, 'E_SESSION_TIME', '课次时间格式无效，无法确定计价顺序'); continue; }
    lessons.push(lesson);
  }
  lessons.sort((a, b) => compareKeys(a.occurrence.key, b.occurrence.key));

  function lessonInput(lesson, revision) {
    const o = lesson.occurrence;
    const group = groupAt(lesson.institutionId, o.date);
    return {
      id: lesson.id, type: lesson.kind, noShow: lesson.noShow,
      ...(lesson.minutes === null ? {} : {minutes: lesson.minutes}),
      date: o.date, startTime: o.time, timezone: o.timezone, utc: o.key.utc,
      ...(lesson.institutionId ? {institutionId: lesson.institutionId} : {}),
      ...(group ? {groupId: group} : {}),
      studentId: lesson.studentId || `trial:${lesson.id}`,
      ...(lesson.gradeKey ? {gradeKey: lesson.gradeKey} : {}),
      ...(lesson.kind === 'trial' ? {trial: {kind: lesson.row.trial_kind || 'new_sign', converted: !!lesson.conversion}} : {}),
      ...(lesson.kind === 'conversion_reward' && rewardHours(lesson.row.notes) !== null ? {rewardHours: rewardHours(lesson.row.notes)} : {}),
      ...(fieldsFor('lesson', lesson.id, revision) ? {fields: fieldsFor('lesson', lesson.id, revision)} : {}),
    };
  }
  function studentInput(studentId, revision) {
    const s = students.get(studentId);
    const rate = decimal(s?.custom_hourly_rate);
    const f = fieldsFor('student', studentId, revision);
    return {...(rate === null ? {} : {customHourlyRate: rate}), ...(f ? {fields: f} : {})};
  }
  const institutionInput = (id, revision) => ({id, ...(fieldsFor('institution', id, revision) ? {fields: fieldsFor('institution', id, revision)} : {})});
  const pricingKey = lesson => ({utc: lesson.occurrence.key.utc, clock: lesson.occurrence.key.clock, id: lesson.id});

  // 单节课阶段：按修订分组批量计价，学生累计课时按全序计价键依次计入（D30）。
  const groups = new Map();
  const frozen = [];
  for (const lesson of lessons) {
    if (!lesson.rules) continue;
    const r = index.resolve(lesson.institutionId, 'session', lesson.occurrence.date);
    if (r.status === 'none' || r.status === 'stopped') { frozen.push(lesson.id); continue; }
    if (r.status !== 'ok') { block(lesson, r.status === 'conflict' ? 'E_REVISION_CONFLICT' : 'E_REVISION_MISSING', r.status === 'conflict' ? '同一阶段同一生效日有多个有效生效事件' : '生效事件引用的规则修订不存在'); continue; }
    if (!packageOf(r.revision)) { block(lesson, 'E_RULE_UNAVAILABLE', '规则版本未下载或校验失败'); continue; }
    const unmigrated = lessonFieldBlock(lesson, r.revision);
    if (unmigrated) { block(lesson, 'E_FIELD_MIGRATION', `自定义字段 ${unmigrated} 尚未迁移：旧值已保留，迁移或逐项映射后恢复计算`); continue; }
    lesson.revision = r.revision;
    if (!groups.has(r.revision.id)) groups.set(r.revision.id, []);
    groups.get(r.revision.id).push(lesson);
  }
  const sessions = new Map();
  const engineLineFen = new Map();
  for (const [revisionId, priced] of [...groups].sort(([a], [b]) => a < b ? -1 : 1)) {
    const revision = priced[0].revision;
    const pkg = packageOf(revision);
    const ids = new Set(priced.map(l => l.id));
    const engineStudentId = lesson => lesson.studentId || `trial:${lesson.id}`;
    const studentIds = new Set(priced.map(engineStudentId));
    const batch = [];
    for (const lesson of lessons) {
      if (!studentIds.has(engineStudentId(lesson))) continue;
      if (ids.has(lesson.id)) batch.push({...lessonInput(lesson, revision), pricingKey: pricingKey(lesson), price: true});
      else if (lesson.kind === 'regular' && !lesson.noShow && lesson.minutes > 0) {
        const group = groupAt(lesson.institutionId, lesson.occurrence.date);
        batch.push({id: lesson.id, type: 'regular', minutes: lesson.minutes, studentId: lesson.studentId,
          ...(lesson.institutionId ? {institutionId: lesson.institutionId} : {}), ...(group ? {groupId: group} : {}),
          pricingKey: pricingKey(lesson), price: false});
      }
    }
    const input = {
      lessons: batch,
      students: Object.fromEntries([...studentIds].sort().map(id => [id, studentInput(id, revision)])),
      grades: labels.get(revision.institution_id) ?? {},
      institution: institutionInput(revision.institution_id, revision),
    };
    const response = engine({op: 'sessions', package: pkg.text, params: pkg.params, input});
    if (!response.ok) { for (const lesson of priced) block(lesson, response.error.code, response.error.message); continue; }
    for (const out of response.result.lessons) {
      const lesson = priced.find(l => l.id === out.lessonId);
      sessions.set(lesson.id, {
        sessionId: lesson.id, institutionId: lesson.institutionId, studentId: lesson.studentId, revisionId,
        date: lesson.occurrence.date, timezone: lesson.occurrence.timezone,
        orderKey: formatOrderKey(lesson.occurrence.key.utc, lesson.occurrence.key.clock, lesson.id),
        branch: out.branch, periodKey: null,
        lines: out.lines.map(l => ({lineId: l.lineId, label: l.line, kind: l.kind, amountFen: l.amountFen, amount: l.amount, replaced: false})),
        totalFen: out.totalFen, calculationHash: out.calculationHash, outputHash: out.outputHash,
      });
    }
    applyCustomHourlySessionOverrides({priced, sessions, students, pkg, input, engine, engineLineFen});
  }

  // 期间阶段：期间使用期初生效的修订；修订在期间中途生效时，本期间沿用期初修订（D20、D55）。
  const windows = new Map();
  function windowOf(revision, date, timezone) {
    const key = `${revision.id}\u0000${date}\u0000${timezone}`;
    if (!windows.has(key)) {
      const pkg = packageOf(revision);
      const r = pkg?.info.periodDefinition ? engine({op: 'periodFor', package: pkg.text, input: {date, timezone}}) : null;
      windows.set(key, r?.ok ? r.result : null);
    }
    return windows.get(key);
  }
  function resolvePeriod(scopes, scopeId, date) {
    const r = scopes.resolve(scopeId, 'period', date);
    if (r.status !== 'ok') return r;
    if (!packageOf(r.revision)) return {status: 'unavailable', event: r.event};
    const window = windowOf(r.revision, date, r.event.effective_timezone);
    if (!window) return {status: 'no_period'};
    if (window.start >= r.event.effective_from) return {status: 'ok', revision: r.revision, event: r.event, window};
    const previous = scopes.resolve(scopeId, 'period', window.start);
    if (previous.status !== 'ok') return {status: previous.status === 'conflict' ? 'conflict' : 'none'};
    if (!packageOf(previous.revision)) return {status: 'unavailable', event: previous.event};
    const earlier = windowOf(previous.revision, date, previous.event.effective_timezone);
    return earlier ? {status: 'ok', revision: previous.revision, event: previous.event, window: earlier} : {status: 'no_period'};
  }
  const failed = status => status === 'conflict' || status === 'unavailable' || status === 'missing_revision';
  const periodProblemCode = status => status === 'conflict' ? 'E_REVISION_CONFLICT' : status === 'unavailable' ? 'E_RULE_UNAVAILABLE' : 'E_REVISION_MISSING';

  // 计薪组级规则（D32）：绑定在计薪组上，按课次发生日所属的计薪组读取 period.groupLessons。
  const groupIndex = createRevisionIndex(state.groupRevisions ?? [], state.groupEvents ?? [], 'group_id');
  const lessonById = new Map(lessons.map(l => [l.id, l]));
  const fieldBlocked = blocked.filter(b => b.code === 'E_FIELD_MIGRATION').map(b => lessonById.get(b.sessionId));

  const periodGroups = new Map();
  for (const lesson of lessons) {
    if (!sessions.has(lesson.id)) continue;
    const r = resolvePeriod(index, lesson.institutionId, lesson.occurrence.date);
    if (failed(r.status)) { problems.push({scope: 'period', institutionId: lesson.institutionId, sessionId: lesson.id, code: periodProblemCode(r.status)}); continue; }
    if (r.status !== 'ok') continue;
    const key = `1\u0000${lesson.institutionId}\u0000${r.revision.id}\u0000${r.window.key}`;
    if (!periodGroups.has(key)) periodGroups.set(key, {scope: 'institution', scopeId: lesson.institutionId, revision: r.revision, timezone: r.event.effective_timezone, window: r.window});
    sessions.get(lesson.id).periodKey = r.window.key;
  }
  for (const lesson of lessons) {
    if (!sessions.has(lesson.id)) continue;
    const m = membership.resolve(lesson.institutionId, lesson.occurrence.date);
    if (m.conflict) problems.push({scope: 'group', code: 'E_MEMBERSHIP_CONFLICT', institutionId: lesson.institutionId, sessionId: lesson.id});
    const groupId = m.groupId;
    if (!groupId) continue;
    const r = resolvePeriod(groupIndex, groupId, lesson.occurrence.date);
    if (failed(r.status)) { problems.push({scope: 'period', calculationScope: 'group', scopeId: groupId, sessionId: lesson.id, code: periodProblemCode(r.status)}); continue; }
    if (r.status !== 'ok') continue;
    // 已经开始的共同计薪周期仍按组计算。下一周期起改由各机构单独计算。
    const openedThrough = asOf ?? new Intl.DateTimeFormat('en-CA', {timeZone: 'Asia/Shanghai', year: 'numeric', month: '2-digit', day: '2-digit'}).format(new Date());
    if (r.window.start > openedThrough) continue;
    const key = `2\u0000${groupId}\u0000${r.revision.id}\u0000${r.window.key}`;
    if (!periodGroups.has(key)) periodGroups.set(key, {scope: 'group', scopeId: groupId, revision: r.revision, timezone: r.event.effective_timezone, window: r.window});
  }

  const periods = [];
  for (const [, g] of [...periodGroups].sort(([a], [b]) => a < b ? -1 : 1)) {
    const group = g.scope === 'group';
    const pkg = packageOf(g.revision);
    const inScope = l => (group ? groupAt(l.institutionId, l.occurrence.date) === g.scopeId : l.institutionId === g.scopeId)
      && l.occurrence.date >= g.window.start && l.occurrence.date < g.window.end;
    const members = lessons.filter(l => sessions.has(l.id) && inScope(l));
    const periodOwner = `${g.scopeId}|${g.window.key}`;
    const unmigrated = fieldBlocked.some(inScope) || fieldBlock(g.revision, 'period', periodOwner) !== null
      || (group && members.some(l => fieldBlock(g.revision, 'lesson', l.id) !== null || fieldBlock(g.revision, 'student', l.studentId) !== null));
    if (unmigrated) {
      problems.push({scope: 'period', ...(group ? {calculationScope: 'group'} : {institutionId: g.scopeId}), scopeId: g.scopeId, periodKey: g.window.key, code: 'E_FIELD_MIGRATION'});
      continue;
    }
    const grades = {};
    if (group) {
      for (const id of [...new Set(members.map(l => l.institutionId).filter(Boolean))].sort()) {
        for (const [k, v] of Object.entries(labels.get(id) ?? {})) if (!(k in grades)) grades[k] = v;
      }
    } else Object.assign(grades, labels.get(g.scopeId) ?? {});
    const periodFields = fieldsFor('period', periodOwner, g.revision);
    const input = {
      period: {key: g.window.key}, timezone: g.timezone,
      [group ? 'groupLessons' : 'lessons']: members.map(l => ({...lessonInput(l, g.revision),
        lines: Object.fromEntries(sessions.get(l.id).lines.map(x => [x.lineId, decimal(x.amount)]))})),
      students: Object.fromEntries([...new Set(members.map(l => l.studentId))].sort().map(id => [id, studentInput(id, g.revision)])),
      grades,
      ...(group ? {group: {id: g.scopeId}} : {institution: institutionInput(g.scopeId, g.revision)}),
      ...(periodFields ? {fields: periodFields} : {}),
    };
    const response = engine({op: 'period', package: pkg.text, params: pkg.params, input});
    if (!response.ok) {
      problems.push({scope: 'period', ...(group ? {calculationScope: 'group', scopeId: g.scopeId} : {institutionId: g.scopeId}), periodKey: g.window.key,
        code: response.error.code, message: response.error.message});
      continue;
    }
    const out = response.result;
    const modes = Object.fromEntries((pkg.info.period?.lines ?? []).map(l => [l.lineId, l.mode]));
    for (const item of out.replaced) {
      const s = sessions.get(item.lessonId);
      for (const line of s?.lines ?? []) if (item.lineIds.includes(line.lineId)) line.replaced = true;
    }
    periods.push({
      scope: g.scope, scopeId: g.scopeId, revisionId: g.revision.id,
      periodType: out.period.type, periodKey: out.period.key, start: out.period.start, end: out.period.end, timezone: out.period.timezone,
      lines: out.lines.map(l => ({lineId: l.lineId, label: l.line, kind: l.kind, settlement: l.settlement, mode: modes[l.lineId] ?? 'add',
        amountFen: l.amountFen, lockOnOrAfter: l.lockOnOrAfter ?? null})),
      totalFen: out.totalFen, calculationHash: out.calculationHash, outputHash: out.outputHash,
    });
    applyCustomHourlyPeriodOverrides({pkg, members, sessions, students, engineLineFen, periodRow: periods[periods.length - 1]});
  }

  // 每条组级明细只有一个归属方（D32）：期间与组级期间重叠、期初属于该计薪组的机构，
  // 不再输出与组级明细同一 lineId 的期间明细。
  for (const gp of periods.filter(p => p.scope === 'group')) {
    const owned = new Set(gp.lines.map(l => l.lineId));
    for (const ip of periods.filter(p => p.scope === 'institution')) {
      if (groupAt(ip.scopeId, ip.start) !== gp.scopeId || ip.start >= gp.end || gp.start >= ip.end) continue;
      for (const line of ip.lines.filter(l => owned.has(l.lineId))) {
        problems.push({scope: 'group', code: 'E_GROUP_LINE_DUPLICATE', groupId: gp.scopeId, institutionId: ip.scopeId, periodKey: ip.periodKey, lineId: line.lineId});
      }
      const kept = ip.lines.filter(l => !owned.has(l.lineId));
      if (kept.length === ip.lines.length) continue;
      ip.lines = kept;
      ip.totalFen = kept.reduce((sum, l) => sum + l.amountFen, 0);
    }
  }

  // 延迟权益：每次从业务事件重放；已存在的权益沿用其创建时的修订与计价资料（D42）。
  const stored = new Map((state.obligations ?? []).map(o => [o.source_event_id, o]));
  const revisionsById = new Map((state.revisions ?? []).map(r => [r.id, r]));
  const sources = new Set();
  const events = [];
  for (const lesson of lessons) {
    if (lesson.kind !== 'trial' || !lesson.conversion) continue;
    // 回退「改回旧算法」时这笔奖励已交给旧算法另记的奖励课（legacyRewardSessionId，任务 12）：来源仍在，
    // 已存权益与事件保持原状、不再重放；那节奖励课按单节课计价，奖励只付一次。
    if (typeof lesson.conversion.legacyRewardSessionId === 'string' && lesson.conversion.legacyRewardSessionId) {
      const handedTo = students.get(lesson.conversion.toClassId);
      if (handedTo && isRules(handedTo.institution_id)) sources.add(`conv:${lesson.id}`);
      continue;
    }
    // 扩科不发奖励。用户关闭奖励，或备注标了「奖励禁用」，也不交给规则包。
    const c = lesson.conversion;
    if ((lesson.row.trial_kind ?? '') === 'expand' || c.rewardEnabled === false || (lesson.row.notes ?? '').includes(REWARD_DISABLED)) continue;
    const target = students.get(c.toClassId);
    // 旧机构试听即使学生后来转到规则机构，也不能按新规则重算转化奖励。
    if (!lesson.rules || !target || !isRules(target.institution_id)) continue;
    // 奖励是这节试听之后的第一节正式课。排序用试听课上课时间，不用后来补记转化、
    // 重建学生时写下的时间，否则已经上完的那节正式课会排到转化之前，奖励发不出来。
    const utc = lesson.occurrence.key.utc;
    const id = `conv:${lesson.id}`;
    sources.add(id);
    const date = lesson.occurrence.date;
    const previous = stored.get(id);
    const context = previous ? objectOf(previous.pricing_context) : null;
    let revisionId = previous?.revision_id;
    if (!previous) {
      const r = index.resolve(target.institution_id, 'obligation', date);
      if (r.status !== 'ok') {
        if (r.status !== 'none' && r.status !== 'stopped') problems.push({scope: 'obligation', institutionId: target.institution_id, sourceEventId: id, code: r.status === 'conflict' ? 'E_REVISION_CONFLICT' : 'E_REVISION_MISSING'});
        continue;
      }
      revisionId = r.revision.id;
    }
    const revision = revisionsById.get(revisionId);
    if (!revision) continue;
    if (!context && fieldBlock(revision, 'student', target.id) !== null) {
      problems.push({scope: 'obligation', institutionId: target.institution_id, sourceEventId: id, code: 'E_FIELD_MIGRATION'});
      continue;
    }
    const rate = context ? decimal(context.student?.customHourlyRate) : decimal(target.custom_hourly_rate);
    const studentFields = context ? withoutNulls(context.student?.fields) : fieldsFor('student', target.id, revision);
    const gradeKey = context ? context.grade?.key : target.grade_level;
    const gradeLabel = context ? context.grade?.label : labels.get(target.institution_id)?.[target.grade_level];
    events.push({revisionId, creates: true, event: {
      id, type: 'trial_converted', pricingKey: {utc, clock: 0, id}, date, revisionId, studentId: target.id, institutionId: target.institution_id,
      student: {...(rate === null ? {} : {customHourlyRate: rate}), ...(studentFields && Object.keys(studentFields).length ? {fields: studentFields} : {})},
      grade: {...(gradeKey ? {key: gradeKey} : {}), ...(gradeLabel ? {label: gradeLabel} : {})},
      trial: {kind: lesson.row.trial_kind || 'new_sign', converted: true},
    }});
  }
  for (const lesson of lessons) {
    if (!sessions.has(lesson.id)) continue;
    const r = index.resolve(lesson.institutionId, 'obligation', lesson.occurrence.date);
    const id = `lesson:${lesson.id}`;
    sources.add(id);
    if (r.status !== 'ok') continue;
    const rate = decimal(lesson.student?.custom_hourly_rate);
    const label = lesson.gradeKey ? labels.get(lesson.institutionId)?.[lesson.gradeKey] : null;
    const input = lessonInput(lesson, r.revision);
    events.push({revisionId: r.revision.id, creates: false, event: {
      id, type: 'lesson_completed', pricingKey: {utc: lesson.occurrence.key.utc, clock: lesson.occurrence.key.clock, id}, date: lesson.occurrence.date,
      revisionId: r.revision.id, studentId: lesson.studentId, institutionId: lesson.institutionId,
      lesson: {type: input.type, noShow: input.noShow, ...(input.minutes === undefined ? {} : {minutes: input.minutes}), date: input.date,
        startTime: input.startTime, timezone: input.timezone, utc: input.utc, ...(input.institutionId ? {institutionId: input.institutionId} : {})},
      student: {...(rate === null ? {} : {customHourlyRate: rate}), ...(fieldsFor('student', lesson.studentId, r.revision) ? {fields: fieldsFor('student', lesson.studentId, r.revision)} : {})},
      grade: {...(lesson.gradeKey ? {key: lesson.gradeKey} : {}), ...(label ? {label} : {})},
      ...(input.trial ? {trial: input.trial} : {}),
    }});
  }
  // 来源已删除、但规则声明 onSourceDeleted 为 keep 的权益：用创建时保存的来源事件继续重放。
  const retained = new Set();
  for (const o of [...(state.obligations ?? [])].sort(sortById)) {
    if (sources.has(o.source_event_id)) continue;
    const saved = objectOf(o.snapshot);
    if (saved.state?.policies?.onSourceDeleted !== 'keep' || saved.source?.id !== o.source_event_id) continue;
    retained.add(o.id);
    events.push({revisionId: o.revision_id, creates: true, event: saved.source});
  }
  const creators = [...new Set(events.map(e => e.revisionId))].sort();
  const obligations = [];
  const obligationEvents = [];
  const redemptions = [];
  const produced = new Set();
  for (const revisionId of creators) {
    const revision = revisionsById.get(revisionId);
    const pkg = revision ? packageOf(revision) : null;
    if (!pkg || !pkg.info.obligations?.length) continue;
    const list = events.filter(e => (e.creates ? e.revisionId === revisionId : true)).map(e => e.event);
    const response = engine({op: 'obligations', package: pkg.text, params: pkg.params, input: {events: list, ...(asOf ? {asOf} : {})}});
    if (!response.ok) { problems.push({scope: 'obligation', revisionId, code: response.error.code, message: response.error.message}); continue; }
    const keep = new Set(response.result.obligations.filter(o => o.revisionId === revisionId).map(o => o.id));
    const eventsById = new Map(list.map(e => [e.id, e]));
    for (const o of response.result.obligations) {
      if (!keep.has(o.id)) continue;
      produced.add(o.id);
      obligations.push({
        id: o.id, template_id: o.templateId, source_event_id: o.sourceEventId, student_id: o.studentId, institution_id: o.institutionId,
        revision_id: o.revisionId, pricing_version: o.pricingVersion, pricing_context: canonicalJson(o.pricingContext), unit: o.unit,
        total_value: decimalText(o.total), remaining: decimalText(o.remaining), status: o.status, expires_at: o.expiresOn ?? null,
        snapshot: canonicalJson({state: o, source: eventsById.get(o.sourceEventId) ?? null}),
        created_order_key: formatOrderKey(o.created.utc, o.created.clock, o.created.id),
      });
      if (retained.has(o.id)) obligationEvents.push({id: `${o.id}:retained:source`, obligation_id: o.id, event_type: 'retained', trigger_event_id: null,
        order_key: formatOrderKey(o.created.utc, o.created.clock, o.created.id), reason: '来源事件已删除，规则声明保留'});
    }
    for (const a of response.result.actions) {
      if (!keep.has(a.obligationId)) continue;
      const e = eventsById.get(a.eventId);
      const orderKey = e ? formatOrderKey(e.pricingKey.utc, e.pricingKey.clock, e.pricingKey.id) : '';
      if (a.action === 'created') obligationEvents.push({id: `${a.obligationId}:created`, obligation_id: a.obligationId, event_type: 'created', trigger_event_id: a.eventId, order_key: orderKey, reason: ''});
      else if (a.action === 'cancelled' || a.action === 'expired') obligationEvents.push({id: `${a.obligationId}:${a.action}:${a.eventId ?? 'asOf'}`, obligation_id: a.obligationId, event_type: a.action, trigger_event_id: a.eventId ?? null, order_key: orderKey, reason: a.reason ?? ''});
    }
    const templateOf = new Map(response.result.obligations.map(o => [o.id, o.templateId]));
    for (const r of response.result.redemptions) {
      if (!keep.has(r.obligationId)) continue;
      const trigger = eventsById.get(r.eventId);
      // 兑现金额的结算方式由规则包声明（per_lesson 可单独结算；不写为 with_period，只随期间锁定）。
      const settlement = pkg.info.obligationSettlement?.[templateOf.get(r.obligationId)] ?? 'with_period';
      const sessionId = r.eventId.startsWith('lesson:') ? r.eventId.slice('lesson:'.length) : null;
      const sourceId = `${r.obligationId}@${r.eventId}`;
      obligationEvents.push({id: `${r.obligationId}:redeemed:${r.eventId}`, obligation_id: r.obligationId, event_type: 'redeemed', trigger_event_id: r.eventId,
        session_id: sessionId, installment: r.installment, units: decimalText(r.units), pricing_revision_id: r.pricingRevisionId,
        pricing_context: canonicalJson(r.pricingContext), order_key: trigger ? formatOrderKey(trigger.pricingKey.utc, trigger.pricingKey.clock, trigger.pricingKey.id) : '', reason: ''});
      const institutionId = obligations.find(o => o.id === r.obligationId)?.institution_id;
      const base = {sourceId, obligationId: r.obligationId, eventId: r.eventId, sessionId, institutionId, revisionId: r.pricingRevisionId,
        periodKey: sessionId ? sessions.get(sessionId)?.periodKey ?? null : null, settlement};
      if (r.unit === 'money') {
        redemptions.push({...base, lines: [{lineId: r.obligationId.split(':')[0], label: '延迟权益', kind: 'base', amountFen: fenOf(r.units), replaced: false}],
          totalFen: fenOf(r.units), calculationHash: '', outputHash: digestOf({obligation: r.obligationId, event: r.eventId, units: r.units})});
        continue;
      }
      const pricing = revisionsById.get(r.pricingRevisionId);
      const ppkg = pricing ? packageOf(pricing) : null;
      if (!ppkg) { problems.push({scope: 'obligation', obligationId: r.obligationId, code: 'E_RULE_UNAVAILABLE'}); continue; }
      const type = branchType[r.redeemAs];
      const hours = r.units;
      const lesson = {
        id: sourceId, type, noShow: false, date: trigger?.date, timezone: trigger?.lesson?.timezone ?? zone,
        ...(trigger?.pricingKey ? {utc: trigger.pricingKey.utc} : {}), ...(institutionId ? {institutionId} : {}),
        ...(type === 'conversion_reward' ? {rewardHours: hours} : {hours}),
      };
      const response2 = engine({op: 'session', package: ppkg.text, params: ppkg.params,
        input: {lesson, student: r.pricingContext.student, grade: r.pricingContext.grade, institution: r.pricingContext.institution}});
      if (!response2.ok) { problems.push({scope: 'obligation', obligationId: r.obligationId, code: response2.error.code, message: response2.error.message}); continue; }
      const out = response2.result;
      redemptions.push({...base, lines: out.lines.map(l => ({lineId: l.lineId, label: l.line, kind: l.kind, amountFen: l.amountFen, replaced: false})),
        totalFen: out.totalFen, calculationHash: out.calculationHash, outputHash: out.outputHash});
    }
  }
  // 来源转化已不存在的已有权益：取消（剩余保持原值），其已兑现金额由账本对账冲销或形成调整建议。
  // 来源仍在但本次没有重放（例如机构已停止规则计算、奖励已交给旧算法奖励课）的权益与已有事件保持原状。
  // 所属机构已回到旧算法（回退，任务 12）：权益和已有事件原样保留、不再参与计算，「已兑现」不撤销；
  // 每笔兑现按回退时的选择（D18）追加一条回退事件：保留原账为 retained，改回或未结算被冲销为 reversed。
  const history = new Map();
  for (const e of [...(state.obligationEvents ?? [])].sort(sortById)) {
    if (!history.has(e.obligation_id)) history.set(e.obligation_id, []);
    history.get(e.obligation_id).push(e);
  }
  const rollbacks = rollbackStates(state.migrationStates);
  for (const o of [...(state.obligations ?? [])].sort(sortById)) {
    if (produced.has(o.id)) continue;
    if (sources.has(o.source_event_id)) {
      obligations.push(pick(o, obligationColumns));
      for (const e of history.get(o.id) ?? []) obligationEvents.push(pick(e, obligationEventColumns));
      continue;
    }
    if (institutions.has(o.institution_id) && !isRules(o.institution_id)) {
      obligations.push(pick(o, obligationColumns));
      const own = history.get(o.id) ?? [];
      const ids = new Set(own.map(e => e.id));
      for (const e of own) obligationEvents.push(pick(e, obligationEventColumns));
      const rollback = rollbacks.get(o.institution_id);
      for (const e of rollback ? own : []) {
        const id = `${e.id}:rollback:${rollback.operationId}`;
        if (e.event_type !== 'redeemed' || ids.has(`${e.id}:revoked`) || ids.has(id)) continue;
        const kept = rollback.kept.has(`${o.id}@${e.trigger_event_id}`);
        obligationEvents.push({...pick(e, obligationEventColumns), id, event_type: kept ? 'retained' : 'reversed', pricing_revision_id: null,
          pricing_context: null, reason: kept ? ROLLBACK_KEPT_REASON : ROLLBACK_REASON});
      }
      continue;
    }
    obligations.push({...pick(o, obligationColumns), status: 'cancelled'});
    obligationEvents.push({id: `${o.id}:cancelled:source`, obligation_id: o.id, event_type: 'cancelled', trigger_event_id: null, order_key: o.created_order_key, reason: '来源事件已删除'});
  }

  const sessionList = [...sessions.values()].sort((a, b) => a.sessionId < b.sessionId ? -1 : 1);
  obligations.sort(sortById);
  obligationEvents.sort(sortById);
  redemptions.sort((a, b) => a.sourceId < b.sourceId ? -1 : 1);
  blocked.sort((a, b) => a.sessionId < b.sessionId ? -1 : 1);
  const summary = {
    core: CORE_VERSION,
    sessions: sessionList.map(s => ({id: s.sessionId, revision: s.revisionId, period: s.periodKey, hash: s.outputHash,
      lines: s.lines.map(l => [l.lineId, l.kind, l.amountFen, l.replaced])})),
    // 默认的 with_period 不写入摘要：未声明结算方式的规则包结果哈希与引入该字段前相同。
    redemptions: redemptions.map(r => ({id: r.sourceId, revision: r.revisionId, hash: r.outputHash, lines: r.lines.map(l => [l.lineId, l.kind, l.amountFen]),
      ...(r.settlement === 'with_period' ? {} : {settlement: r.settlement})})),
    periods: periods.map(p => ({scope: p.scope === 'group' ? `group:${p.scopeId}` : p.scopeId, key: p.periodKey, revision: p.revisionId, hash: p.outputHash,
      lines: p.lines.map(l => [l.lineId, l.settlement, l.amountFen, l.lockOnOrAfter])})),
    obligations: obligations.map(o => [o.id, o.status, o.remaining]),
    blocked: blocked.map(b => [b.sessionId, b.code]),
  };
  return {sessions: sessionList, frozen: frozen.sort(), blocked, problems, periods, obligations, obligationEvents, redemptions, resultHash: digestOf(summary)};
}

export const obligationColumns = ['id', 'template_id', 'source_event_id', 'student_id', 'institution_id', 'revision_id', 'pricing_version',
  'pricing_context', 'unit', 'total_value', 'remaining', 'status', 'expires_at', 'snapshot', 'created_order_key'];
const obligationEventColumns = ['id', 'obligation_id', 'event_type', 'trigger_event_id', 'session_id', 'installment', 'units', 'pricing_revision_id',
  'pricing_context', 'order_key', 'reason'];
const pick = (row, columns) => Object.fromEntries(columns.map(c => [c, row[c] ?? null]));
const ROLLBACK_REASON = '回退到旧算法';
const ROLLBACK_KEPT_REASON = '回退到旧算法：按选择保留已结算的兑现';

/** 已回退（rolled_back / partial_rollback）的机构 → 回退操作 ID 与选择保留的权益兑现（迁移状态 details.kept，`权益ID@触发事件ID`）。 */
function rollbackStates(states) {
  const out = new Map();
  for (const s of states ?? []) {
    if (s.scope_type !== 'institution' || !['rolled_back', 'partial_rollback'].includes(s.status) || !s.migration_operation_id) continue;
    let details = {};
    try { details = JSON.parse(s.details ?? '{}') ?? {}; } catch { details = {}; }
    const kept = new Set((Array.isArray(details.kept) ? details.kept : []).filter(k => k?.kind === 'obligation' && typeof k.sourceId === 'string').map(k => k.sourceId));
    out.set(s.scope_id, {operationId: s.migration_operation_id, kept});
  }
  return out;
}
