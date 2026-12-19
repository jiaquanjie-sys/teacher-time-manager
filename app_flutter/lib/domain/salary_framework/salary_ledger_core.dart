import 'dart:convert';

import 'package:salary_rules/salary_rules.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

// 规则框架计算核心：输入是账号资料各表的行（列名与服务器同步记录一致），输出期望的派生状态。
// 服务端 server/src/salary-ledger-core.mjs 是逐项对应的 JS 实现，两端用
// server/test/fixtures/salary-ledger/scenarios.json 的同一批样例核对结果哈希；改动任一端都必须同步另一端。

const String defaultSalaryTimezone = 'Asia/Shanghai';
const String salaryCoreVersion = 'ttm-salary-ledger@1';
const String _rewardNote = '试听转化奖励';
const String _rewardDisabled = '奖励禁用';
final RegExp _utcPattern = RegExp(
    r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,3})?(Z|[+-]\d{2}:\d{2})$');
final RegExp _datePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');
final RegExp _timePattern = RegExp(r'^([01]\d|2[0-3]):[0-5]\d$');
final RegExp _decimalPattern = RegExp(r'^-?(0|[1-9]\d*)(\.\d+)?$');
final RegExp _orderKeyPattern = RegExp(r'^([^|]+)\|(\d{1,9})\|(.+)$');
final RegExp _zonePattern =
    RegExp(r'^(UTC|[A-Za-z]+(?:/[A-Za-z0-9_+\-]+){1,2})$');
const List<String> _stages = ['session', 'obligation', 'period'];

typedef SalaryRow = Map<String, Object?>;
typedef SalaryEngine = Map<String, Object?> Function(Map<String, Object?>);

/// JSON 进、JSON 出调用本机引擎（与服务端调用编译产物的 JSON 接口相同）。
Map<String, Object?> localSalaryEngine(Map<String, Object?> request) =>
    parseJson(handleJsonRequest(canonicalJson(request))) as Map<String, Object?>;

// ------------------------------------------------------------------ 数值

/// 精确十进制数值；SQLite REAL 取最短十进制写法，指数写法视为无效。
Rational? salaryDecimal(Object? value) {
  if (value == null) return null;
  if (value is Rational) return value;
  if (value is int) return Rational.fromInt(value);
  var text = value.toString();
  if (value is double && text.endsWith('.0')) {
    text = text.substring(0, text.length - 2);
  }
  return _decimalPattern.hasMatch(text) ? Rational.tryParseDecimal(text) : null;
}

/// 引擎输出的整数（分、期数、逻辑时钟）解析为 [Rational]，转回 int。
int? _int(Object? value) => value is Rational ? value.toSafeInt() : value as int?;

String _decimalText(Object? value) => value is Rational
    ? value.toCanonicalString()
    : value is int
        ? value.toString()
        : '$value';

int salaryFenOf(Object? value) {
  final r = value is String ? Rational.tryParseDecimal(value) : salaryDecimal(value);
  if (r == null) throw FormatException('金额 $value 不是十进制数');
  return r.toCents().toInt();
}

/// 规则包正文已经读取学生自定义时薪时，账本不再改写引擎结果。
bool salaryPackageHonorsCustomHourlyRate(String packageText) =>
    packageText.contains('customHourlyRate');

/// 期间公式直接使用课次明细金额时，课次改价会自动进入期间结果。
bool salaryPeriodUsesSessionLineAmounts(String packageText) =>
    packageText.contains('item.lines');

Rational? salaryCustomHourlyRateOf(Object? raw) {
  final rate = salaryDecimal(raw);
  if (rate == null || rate.isNegative) return null;
  return rate;
}

Map<String, Object?> salaryParamsWithDefaults(String packageText, Object? snapshot) {
  final parsed = parseJson(packageText);
  final defaults = <String, Object?>{};
  if (parsed is Map && parsed['parameters'] is List) {
    for (final item in parsed['parameters'] as List) {
      if (item is Map && item['key'] is String && item.containsKey('default')) {
        defaults[item['key'] as String] = item['default'];
      }
    }
  }
  if (snapshot is Map) {
    return {
      ...defaults,
      for (final e in snapshot.entries) e.key as String: e.value,
    };
  }
  return defaults;
}

Rational? salaryGradeBaseHourly(Object? params, String? gradeKey) {
  if (params is! Map || gradeKey == null || gradeKey.isEmpty) return null;
  final grades = params['grades'];
  if (grades is! Map) return null;
  final row = grades[gradeKey];
  if (row is! Map) return null;
  return salaryDecimal(row['hourly'] ?? row['baseHourly']);
}

int salaryRatioFen(int customNormalFen, int originalNoShowFen, int originalNormalFen) {
  if (originalNormalFen == 0) return originalNoShowFen;
  final numerator = BigInt.from(customNormalFen) * BigInt.from(originalNoShowFen);
  final denominator = BigInt.from(originalNormalFen);
  var quotient = numerator ~/ denominator;
  final remainder = numerator.remainder(denominator).abs();
  if (remainder * BigInt.two >= denominator.abs()) {
    quotient += numerator.isNegative ? -BigInt.one : BigInt.one;
  }
  return quotient.toInt();
}

String salaryFenText(int fen) =>
    Rational(BigInt.from(fen), BigInt.from(100)).toFixed(2);

int salaryCustomRegularFen({
  required Rational customRate,
  required int minutes,
  required int packageFen,
  Rational? gradeHourly,
}) {
  final hours = Rational.fromInt(minutes) / Rational.fromInt(60);
  final customFen = (customRate * hours).toCents().toInt();
  if (gradeHourly == null) return customFen;
  final gradeFen = (gradeHourly * hours).toCents().toInt();
  return customFen + (packageFen - gradeFen);
}

int salaryCustomTrialFen(Rational customRate) =>
    (customRate / Rational.fromInt(3)).toCents().toInt();

void salaryRewriteSessionAmounts(Map<String, Object?> session) {
  final lines = (session['lines'] as List).cast<Map<String, Object?>>();
  session['totalFen'] =
      lines.fold<int>(0, (sum, line) => sum + (line['amountFen'] as int));
  session['outputHash'] = digestOf({
    'customHourlyPriority': true,
    'previous': session['outputHash'],
    'lines': [
      for (final line in lines) [line['lineId'], line['amountFen']]
    ],
  });
}

void salarySetLineFen(Map<String, Object?> line, int fen) {
  line['amountFen'] = fen;
  line['amount'] = salaryFenText(fen);
}

int? _salaryLessonMinutes(_Lesson lesson) =>
    lesson.minutes != null && lesson.minutes! >= 0 ? lesson.minutes : null;

Map<String, Object?>? _salaryAttendingLessonResult({
  required SalaryEngine engine,
  required _Package pkg,
  required Map<String, Object?> input,
  required String lessonId,
}) {
  final attending = engine({
    'op': 'sessions',
    'package': pkg.text,
    'params': pkg.params,
    'input': {
      ...input,
      'lessons': [
        for (final lesson in (input['lessons'] as List).cast<Map<String, Object?>>())
          lesson['id'] == lessonId ? {...lesson, 'noShow': false} : lesson
      ],
    },
  });
  if (attending['ok'] != true) return null;
  for (final out in ((attending['result'] as Map)['lessons'] as List)
      .cast<Map<String, Object?>>()) {
    if (out['lessonId'] == lessonId) return out;
  }
  return null;
}

void _applyCustomHourlySessionOverrides({
  required List<_Lesson> priced,
  required Map<String, Map<String, Object?>> sessions,
  required Map<Object?, SalaryRow> students,
  required _Package pkg,
  required Map<String, Object?> input,
  required SalaryEngine engine,
  required Map<String, Map<String, int>> engineLineFen,
}) {
  if (salaryPackageHonorsCustomHourlyRate(pkg.text)) return;
  for (final lesson in priced) {
    final session = sessions[lesson.id];
    if (session == null) continue;
    engineLineFen[lesson.id] = {
      for (final line in (session['lines'] as List).cast<Map<String, Object?>>())
        line['lineId'] as String: line['amountFen'] as int
    };
    if (lesson.kind == 'conversion_reward') continue;
    final custom = salaryCustomHourlyRateOf(
        students[lesson.studentId]?['custom_hourly_rate']);
    if (custom == null) continue;
    final minutes = _salaryLessonMinutes(lesson);
    if (minutes == null) continue;
    final lines = (session['lines'] as List).cast<Map<String, Object?>>();
    if (lines.isEmpty) continue;
    final gradeHourly = salaryGradeBaseHourly(
        salaryParamsWithDefaults(pkg.text, pkg.params), lesson.gradeKey);
    int customNormalFen() {
      if (lesson.kind == 'trial') return salaryCustomTrialFen(custom);
      final packageFen = engineLineFen[lesson.id]!.values.fold<int>(0, (a, b) => a + b);
      return salaryCustomRegularFen(
        customRate: custom,
        minutes: minutes,
        packageFen: packageFen,
        gradeHourly: gradeHourly,
      );
    }

    if (!lesson.noShow) {
      final targetId = lesson.kind == 'trial' ? 'trial' : 'regular';
      final line = lines.cast<Map<String, Object?>?>().firstWhere(
          (item) => item?['lineId'] == targetId,
          orElse: () => lines.length == 1 ? lines.first : null);
      if (line == null) continue;
      salarySetLineFen(line, customNormalFen());
      salaryRewriteSessionAmounts(session);
      continue;
    }

    final attending = _salaryAttendingLessonResult(
        engine: engine, pkg: pkg, input: input, lessonId: lesson.id);
    if (attending == null) continue;
    final originalNormalFen = _int(attending['totalFen']) ?? 0;
    final originalNoShowFen = session['totalFen'] as int;
    final attendingFen = lesson.kind == 'trial'
        ? salaryCustomTrialFen(custom)
        : salaryCustomRegularFen(
            customRate: custom,
            minutes: minutes,
            packageFen: originalNormalFen,
            gradeHourly: gradeHourly,
          );
    final noShowFen =
        salaryRatioFen(attendingFen, originalNoShowFen, originalNormalFen);
    salarySetLineFen(lines.first, noShowFen);
    salaryRewriteSessionAmounts(session);
  }
}

void _applyCustomHourlyPeriodOverrides({
  required _Package pkg,
  required List<_Lesson> members,
  required Map<String, Map<String, Object?>> sessions,
  required Map<Object?, SalaryRow> students,
  required Map<String, Map<String, int>> engineLineFen,
  required Map<String, Object?> periodRow,
}) {
  if (salaryPackageHonorsCustomHourlyRate(pkg.text) ||
      salaryPeriodUsesSessionLineAmounts(pkg.text)) {
    return;
  }
  var delta = 0;
  for (final lesson in members) {
    if (salaryCustomHourlyRateOf(
            students[lesson.studentId]?['custom_hourly_rate']) ==
        null) {
      continue;
    }
    final session = sessions[lesson.id];
    final original = engineLineFen[lesson.id];
    if (session == null || original == null) continue;
    for (final line in (session['lines'] as List).cast<Map<String, Object?>>()) {
      if (line['replaced'] != true) continue;
      final lineId = line['lineId'] as String;
      delta += (line['amountFen'] as int) - (original[lineId] ?? line['amountFen'] as int);
    }
  }
  if (delta == 0) return;
  final lines = (periodRow['lines'] as List).cast<Map<String, Object?>>();
  final replaceLines = [
    for (final line in lines)
      if (line['mode'] == 'replace') line
  ];
  if (replaceLines.isEmpty) return;
  final target = replaceLines.length == 1
      ? replaceLines.first
      : replaceLines.reduce((a, b) =>
          (a['amountFen'] as int).abs() >= (b['amountFen'] as int).abs() ? a : b);
  target['amountFen'] = (target['amountFen'] as int) + delta;
  periodRow['totalFen'] =
      lines.fold<int>(0, (sum, line) => sum + (line['amountFen'] as int));
  periodRow['outputHash'] = digestOf({
    'customHourlyPriority': true,
    'previous': periodRow['outputHash'],
    'lines': [
      for (final line in lines) [line['lineId'], line['amountFen']]
    ],
  });
}

// ------------------------------------------------------------------ 时间与计价键

String? normalizeSalaryUtc(Object? text) {
  if (text is! String || !_utcPattern.hasMatch(text)) return null;
  final parsed = DateTime.tryParse(text);
  if (parsed == null) return null;
  return DateTime.fromMillisecondsSinceEpoch(parsed.millisecondsSinceEpoch,
          isUtc: true)
      .toIso8601String();
}

class SalaryOrderKey {
  const SalaryOrderKey(this.utc, this.clock, this.id, {this.fresh = false});
  final String utc;
  final int clock;
  final String id;
  final bool fresh;

  int compareTo(SalaryOrderKey other) {
    final byUtc = utc.compareTo(other.utc);
    if (byUtc != 0) return byUtc;
    if (clock != other.clock) return clock - other.clock;
    return id.compareTo(other.id);
  }

  String get text => formatSalaryOrderKey(utc, clock, id);
}

SalaryOrderKey? parseSalaryOrderKey(Object? text) {
  final m = text is String ? _orderKeyPattern.firstMatch(text) : null;
  return m == null
      ? null
      : SalaryOrderKey(m.group(1)!, int.parse(m.group(2)!), m.group(3)!);
}

String formatSalaryOrderKey(String utc, int clock, String id) =>
    '$utc|${clock.toString().padLeft(6, '0')}|$id';

String? _occurrenceUtc(SalaryRow row) {
  final start = row['actual_start'];
  return normalizeSalaryUtc(
      start is String && start.isNotEmpty ? start : row['scheduled_at']);
}

/// 课次的计价键：保存的键与当前时间、课次 ID 一致时沿用其逻辑时钟，否则按时钟 0 推导。
SalaryOrderKey? effectiveSalaryOrderKey(SalaryRow row) {
  final utc = _occurrenceUtc(row);
  if (utc == null) return null;
  final id = row['id'] as String;
  final saved = parseSalaryOrderKey(row['pricing_order_key']);
  final fresh = saved != null && saved.utc == utc && saved.id == id;
  return SalaryOrderKey(utc, fresh ? saved.clock : 0, id, fresh: fresh);
}

bool _zonesReady = false;
final Map<String, tz.Location?> _zones = {};
tz.Location? _zone(String name) {
  if (!_zonesReady) {
    tz_data.initializeTimeZones();
    _zonesReady = true;
  }
  return _zones.putIfAbsent(name, () {
    try {
      return tz.getLocation(name);
    } catch (_) {
      return null;
    }
  });
}

bool validSalaryTimezone(Object? name) =>
    name is String && _zonePattern.hasMatch(name) && _zone(name) != null;

({String date, String time}) salaryLocalParts(String utc, String timezone) {
  final local = tz.TZDateTime.from(DateTime.parse(utc), _zone(timezone)!);
  String two(int v) => v.toString().padLeft(2, '0');
  return (
    date: '${local.year.toString().padLeft(4, '0')}-${two(local.month)}-${two(local.day)}',
    time: '${two(local.hour)}:${two(local.minute)}',
  );
}

String salaryAccountTimezone(SalaryRow? preferences) {
  final zone = preferences?['timezone'];
  return validSalaryTimezone(zone) ? zone as String : defaultSalaryTimezone;
}

class FrozenOccurrence {
  const FrozenOccurrence(this.key, this.timezone, this.date, this.time);
  final SalaryOrderKey key;
  final String timezone;
  final String date;
  final String time;
}

/// 课次冻结的时区、本地日期与开始时间：沿用记课时写入的快照；计价键失效（旧版改过时间）时按冻结时区重新推导。
FrozenOccurrence? frozenSalaryOccurrence(SalaryRow row, String accountZone) {
  final key = effectiveSalaryOrderKey(row);
  if (key == null) return null;
  final saved = row['occurrence_timezone'];
  final timezone = validSalaryTimezone(saved) ? saved as String : accountZone;
  final local = salaryLocalParts(key.utc, timezone);
  final stored = row['occurrence_local_date'];
  final date = key.fresh && stored is String && _datePattern.hasMatch(stored)
      ? stored
      : local.date;
  final storedTime = row['occurrence_local_time'];
  final time = key.fresh && storedTime is String && _timePattern.hasMatch(storedTime)
      ? storedTime
      : local.time;
  return FrozenOccurrence(key, timezone, date, time);
}

// ------------------------------------------------------------------ 生效修订

class RevisionResolution {
  const RevisionResolution(this.status, {this.event, this.revision});
  final String status;
  final SalaryRow? event;
  final SalaryRow? revision;
  bool get ok => status == 'ok';
}

/// 追加式生效事件 → 某机构（或计薪组，[scopeColumn] 为 group_id）某阶段在某日的修订。
/// 被取代的事件失效；同一阶段同一生效日只能有一个有效事件。
class SalaryRevisionIndex {
  SalaryRevisionIndex(List<SalaryRow> revisions, List<SalaryRow> events,
      {String scopeColumn = 'institution_id'}) {
    for (final r in revisions) {
      _revisions[r['id'] as String] = r;
    }
    final superseded = {
      for (final e in events)
        if (e['supersedes_event_id'] != null) e['supersedes_event_id'],
    };
    for (final e in events) {
      if (superseded.contains(e['id']) || !_stages.contains(e['stage'])) {
        continue;
      }
      _active.putIfAbsent('${e[scopeColumn]}\u0000${e['stage']}', () => []).add(e);
    }
    for (final list in _active.values) {
      list.sort((a, b) {
        final c = (a['effective_from'] as String)
            .compareTo(b['effective_from'] as String);
        return c != 0 ? c : (a['id'] as String).compareTo(b['id'] as String);
      });
    }
  }

  final Map<String, SalaryRow> _revisions = {};
  final Map<String, List<SalaryRow>> _active = {};

  RevisionResolution resolve(String? institutionId, String stage, String date) {
    final list = (_active['$institutionId\u0000$stage'] ?? const <SalaryRow>[])
        .where((e) => (e['effective_from'] as String).compareTo(date) <= 0)
        .toList();
    if (list.isEmpty) return const RevisionResolution('none');
    final last = list.last;
    final same =
        list.where((e) => e['effective_from'] == last['effective_from']);
    if (same.length > 1) return RevisionResolution('conflict', event: last);
    if (last['kind'] == 'stop') return RevisionResolution('stopped', event: last);
    final revision = _revisions[last['revision_id']];
    return revision == null
        ? RevisionResolution('missing_revision', event: last)
        : RevisionResolution('ok', event: last, revision: revision);
  }
}

/// 2026-12-06 是已确认的改版决定日。该日所在公历月仍按组完成，2027-01-01 起不再归组。
const groupDecisionDate = '2026-12-06';
const groupLastDate = '2026-12-31';

/// 机构在某日所属的计薪组（D20 的加入/移出历史）。机构没有任何成员事件时沿用 calculation_group_id；
/// 同一机构同一生效日有多个有效事件时视为冲突，不归入任何计薪组。
class SalaryMembershipIndex {
  SalaryMembershipIndex(List<SalaryRow> events, Map<Object?, SalaryRow> institutions)
      : _institutions = institutions {
    final superseded = {
      for (final e in events)
        if (e['supersedes_event_id'] != null) e['supersedes_event_id'],
    };
    for (final e in events) {
      if (superseded.contains(e['id'])) continue;
      _active.putIfAbsent(e['institution_id'] as String, () => []).add(e);
    }
    for (final list in _active.values) {
      list.sort((a, b) {
        final c = (a['effective_from'] as String).compareTo(b['effective_from'] as String);
        return c != 0 ? c : (a['id'] as String).compareTo(b['id'] as String);
      });
    }
  }

  final Map<Object?, SalaryRow> _institutions;
  final Map<String, List<SalaryRow>> _active = {};

  ({String? groupId, bool conflict}) resolve(String? institutionId, String date) {
    if (institutionId == null) return (groupId: null, conflict: false);
    if (date.compareTo(groupLastDate) > 0) return (groupId: null, conflict: false);
    final list = _active[institutionId];
    if (list == null) {
      return (groupId: _nonEmpty(_institutions[institutionId]?['calculation_group_id']), conflict: false);
    }
    final upto = list.where((e) {
      final from = e['effective_from'] as String;
      if (from.compareTo(date) > 0) return false;
      return !(e['action'] == 'join' && from.compareTo(groupDecisionDate) > 0);
    }).toList();
    if (upto.isEmpty) return (groupId: null, conflict: false);
    final last = upto.last;
    if (upto.where((e) => e['effective_from'] == last['effective_from']).length > 1) {
      return (groupId: null, conflict: true);
    }
    return (groupId: last['action'] == 'join' ? last['group_id'] as String : null, conflict: false);
  }
}

/// 规则包声明的自定义字段（D34）：稳定 ID、归属与别名（别名只能指向本包的字段）。
class SalaryFieldDecl {
  const SalaryFieldDecl(this.id, this.key, this.owner, this.aliasIds);
  final String id;
  final String key;
  final String owner;
  final List<String> aliasIds;
  Set<String> get keys => {key, for (final a in aliasIds) salaryFieldKeyOf(a)!};
}

final RegExp _fieldIdPattern = RegExp(r'^([^:]+):([^:]+):(\d+)$');

/// 字段 ID「包ID:key:schemaVersion」中的 key；格式不符时为 null。
String? salaryFieldKeyOf(String id) => _fieldIdPattern.firstMatch(id)?.group(2);
String? salaryFieldPackageOf(String id) => _fieldIdPattern.firstMatch(id)?.group(1);

List<SalaryFieldDecl> salaryFieldDecls(String packageText) {
  final pkg = parseJson(packageText);
  if (pkg is! Map) return const [];
  final packageId = pkg['id'] as String;
  final out = <SalaryFieldDecl>[];
  for (final raw in (pkg['customFields'] as List? ?? const [])) {
    final f = raw as Map;
    final version = f['schemaVersion'] is Rational
        ? (f['schemaVersion'] as Rational).toSafeInt() ?? 1
        : 1;
    final aliases = <String>[];
    for (final a in (f['aliases'] as List? ?? const [])) {
      if (a is! String || a.isEmpty) continue;
      final id = _fieldIdPattern.hasMatch(a) ? a : '$packageId:$a:$version';
      if (salaryFieldPackageOf(id) == packageId && !aliases.contains(id)) aliases.add(id);
    }
    out.add(SalaryFieldDecl('$packageId:${f['key']}:$version', f['key'] as String,
        f['owner'] as String, aliases));
  }
  return out;
}

// ------------------------------------------------------------------ 输入整理

Object? _parseExact(Object? text) {
  if (text is! String || text.trim().isEmpty) return null;
  try {
    return parseJson(text);
  } catch (_) {
    return null;
  }
}

Map<String, Object?> _snapshot(Object? text) {
  if (text is! String || text.trim().isEmpty) return const {};
  try {
    final v = jsonDecode(text);
    return v is Map<String, Object?> ? v : const {};
  } catch (_) {
    return const {};
  }
}

Map<String, Object?> _objectExact(Object? text) {
  final v = _parseExact(text);
  return v is Map<String, Object?> ? v : const {};
}

Rational? _rewardHours(Object? notes) {
  final text = (notes as String? ?? '').trim();
  if (!text.startsWith('$_rewardNote｜')) return null;
  final hours = text.substring(_rewardNote.length + 1).trim();
  return _decimalPattern.hasMatch(hours) ? Rational.tryParseDecimal(hours) : null;
}

String? _nonEmpty(Object? value) =>
    value is String && value.isNotEmpty ? value : null;

bool _isRewardNote(Object? notes) {
  final t = (notes as String? ?? '').trim();
  return t == _rewardNote || t.startsWith('$_rewardNote｜');
}

/// 自定义字段值按 JSON 解析；数字只接受十进制写法，其他无法解析的文本按字符串处理。
Object? _fieldValue(Object? text) {
  if (text == null) return null;
  final raw = text.toString();
  final parsed = _parseExact(raw);
  if ((parsed is Rational || parsed is int) &&
      !_decimalPattern.hasMatch(raw.trim())) {
    return raw;
  }
  return parsed == null && raw.trim() != 'null' ? raw : parsed;
}

Map<String, Object?>? _withoutNulls(Object? map) => map is Map<String, Object?>
    ? {
        for (final e in map.entries)
          if (e.value != null) e.key: e.value
      }
    : null;

const Map<String, String> _branchType = {
  'regular': 'regular',
  'trial': 'trial',
  'conversionReward': 'conversion_reward',
};

class _Lesson {
  _Lesson(this.row);
  final SalaryRow row;
  late final String id;
  late final String studentId;
  SalaryRow? student;
  String? institutionId;
  bool rules = false;
  late final FrozenOccurrence occurrence;
  late final String kind;
  bool noShow = false;
  int? minutes;
  String? gradeKey;
  Map<String, Object?>? conversion;
  SalaryRow? revision;
}

class _Package {
  _Package(this.text, this.info, this.params) : fields = salaryFieldDecls(text);
  final String text;
  final Map<String, Object?> info;
  final Object params;
  final List<SalaryFieldDecl> fields;
}

/// 期望的派生状态（与 JS 版 computeSalaryState 的输出同形）。
class SalaryState {
  SalaryState(this.raw);
  final Map<String, Object?> raw;
  List<Map<String, Object?>> get sessions => _list('sessions');
  List<Map<String, Object?>> get periods => _list('periods');
  List<Map<String, Object?>> get redemptions => _list('redemptions');
  List<Map<String, Object?>> get obligations => _list('obligations');
  List<Map<String, Object?>> get obligationEvents => _list('obligationEvents');
  List<Map<String, Object?>> get blocked => _list('blocked');
  List<Map<String, Object?>> get problems => _list('problems');
  List<String> get frozen => (raw['frozen'] as List).cast<String>();
  String get resultHash => raw['resultHash'] as String;
  List<Map<String, Object?>> _list(String key) =>
      (raw[key] as List).cast<Map<String, Object?>>();
}

/// 计算期望的派生状态。
/// - [state]：{preferences, institutions, students, gradeRates, sessions, revisions, events, fieldValues, obligations,
///   groupRevisions, groupEvents, memberships, obligationEvents（已存权益事件）, migrationStates（迁移状态，回退机构的权益处理用）}
/// - [packageText]：已校验的规则包文本，缺失或校验失败时返回 null；
/// - [asOf]：账号时区的当天日期，用于没有业务事件时推进权益到期；不传则只在事件发生时推进。
SalaryState computeSalaryState(Map<String, Object?> state,
    {SalaryEngine engine = localSalaryEngine,
    required String? Function(SalaryRow revision) packageText,
    String? asOf}) {
  List<SalaryRow> rowsOf(String key) => (state[key] as List? ?? const []).cast<SalaryRow>();
  final zone = salaryAccountTimezone(state['preferences'] as SalaryRow?);
  final institutions = {for (final i in rowsOf('institutions')) i['id']: i};
  final students = {for (final s in rowsOf('students')) s['id']: s};
  final labels = <Object?, Map<String, Object?>>{};
  for (final g in rowsOf('gradeRates')) {
    final label = g['grade_label'];
    final map = labels.putIfAbsent(g['institution_id'], () => {});
    if (label is String && label.isNotEmpty) map[g['grade_level'] as String] = label;
  }
  final fields = <String, List<SalaryRow>>{};
  for (final v in rowsOf('fieldValues')) {
    fields.putIfAbsent('${v['owner_type']}\u0000${v['owner_id']}', () => []).add(v);
  }
  final index = SalaryRevisionIndex(rowsOf('revisions'), rowsOf('events'));
  bool isRules(Object? id) => institutions[id]?['calc_mode'] == 'rules';
  final blocked = <Map<String, Object?>>[];
  final problems = <Map<String, Object?>>[];
  void block(_Lesson l, String code, String message) => blocked.add(
      {'sessionId': l.id, 'institutionId': l.institutionId, 'code': code, 'message': message});

  final loaded = <String, _Package?>{};
  _Package? packageOf(SalaryRow revision) => loaded.putIfAbsent(revision['id'] as String, () {
        final text = packageText(revision);
        if (text == null) return null;
        final checked = engine({'op': 'check', 'package': text});
        final params = _parseExact(revision['params_snapshot'] ?? '{}');
        if (checked['ok'] != true || params is! Map<String, Object?>) return null;
        return _Package(text, checked['result'] as Map<String, Object?>, params);
      });
  final membership = SalaryMembershipIndex(rowsOf('memberships'), institutions);
  String? groupAt(Object? institutionId, String date) =>
      membership.resolve(institutionId as String?, date).groupId;

  // 自定义字段（D34）：只取修订所用规则包声明的字段 ID；字段 ID 没有值时按本包别名取值。
  Map<String, SalaryRow> ownerRows(String ownerType, Object? ownerId) => {
        for (final v in fields['$ownerType\u0000$ownerId'] ?? const <SalaryRow>[])
          v['definition_id'] as String: v
      };
  Map<String, Object?>? fieldsFor(String ownerType, Object? ownerId, SalaryRow revision) {
    final pkg = packageOf(revision);
    if (pkg == null) return null;
    final rows = ownerRows(ownerType, ownerId);
    final out = <String, Object?>{};
    for (final d in pkg.fields) {
      if (d.owner != ownerType) continue;
      final row = rows[d.id] ?? [for (final a in d.aliasIds) rows[a]].nonNulls.firstOrNull;
      final value = row == null ? null : _fieldValue(row['value']);
      if (value != null) out[d.id] = value;
    }
    return out.isEmpty ? null : out;
  }

  // 声明字段既没有值也没有别名值、却有同名字段（旧 schemaVersion、旧类型或其他规则包）的值时，
  // 必须先显式迁移或映射：保留旧值，停止受影响记录的计算。
  String? fieldBlock(SalaryRow revision, String ownerType, Object? ownerId) {
    final pkg = packageOf(revision);
    if (pkg == null) return null;
    final rows = ownerRows(ownerType, ownerId);
    if (rows.isEmpty) return null;
    for (final d in pkg.fields) {
      if (d.owner != ownerType || rows.containsKey(d.id) || d.aliasIds.any(rows.containsKey)) {
        continue;
      }
      final keys = d.keys;
      if (rows.keys.any((id) => id != d.id && keys.contains(salaryFieldKeyOf(id)))) return d.id;
    }
    return null;
  }

  String? lessonFieldBlock(_Lesson l, SalaryRow revision) =>
      fieldBlock(revision, 'lesson', l.id) ??
      fieldBlock(revision, 'student', l.studentId) ??
      fieldBlock(revision, 'institution', l.institutionId);

  final lessons = <_Lesson>[];
  for (final row in rowsOf('sessions')) {
    if (row['status'] != 'completed') continue;
    final l = _Lesson(row)
      ..id = row['id'] as String
      ..studentId = (row['class_id'] as String?) ?? '';
    l.student = students[l.studentId];
    l.institutionId = _nonEmpty(row['institution_id']) ??
        _nonEmpty(l.student?['institution_id']);
    l.rules = isRules(l.institutionId);
    final snapshot = _snapshot(row['completion_snapshot']);
    l.kind = row['lesson_type'] == 'trial'
        ? 'trial'
        : _isRewardNote(row['notes'])
            ? 'conversion_reward'
            : 'regular';
    l.noShow = snapshot['attendance'] == 'no_show';
    final minutes = row['duration_minutes'];
    l.minutes = minutes is int && minutes >= 0 ? minutes : null;
    l.gradeKey =
        _nonEmpty(snapshot['gradeLevel']) ?? _nonEmpty(l.student?['grade_level']);
    final conversion = snapshot['conversion'];
    l.conversion = conversion is Map<String, Object?> ? conversion : null;
    final occurrence = frozenSalaryOccurrence(row, zone);
    if (occurrence == null) {
      if (l.rules) block(l, 'E_SESSION_TIME', '课次时间格式无效，无法确定计价顺序');
      continue;
    }
    l.occurrence = occurrence;
    lessons.add(l);
  }
  lessons.sort((a, b) => a.occurrence.key.compareTo(b.occurrence.key));

  final fixedIds = (state['fixedSessionIds'] as List? ?? const []).cast<String>().toSet();
  final fixedPeriods = rowsOf('fixedPeriods');
  bool isFixed(_Lesson l) {
    if (fixedIds.contains(l.id)) return true;
    for (final period in fixedPeriods) {
      final date = salaryLocalParts(l.occurrence.key.utc,
          period['period_timezone'] as String).date;
      if (date.compareTo(period['period_start'] as String) < 0 ||
          date.compareTo(period['period_end'] as String) >= 0) continue;
      final scope = period['calculation_scope'];
      if (scope == 'institution' && period['scope_id'] == l.institutionId ||
          scope == 'group' && period['scope_id'] == groupAt(l.institutionId, date)) {
        return true;
      }
    }
    return false;
  }
  final fixedLessons = {for (final l in lessons) if (isFixed(l)) l.id};

  Map<String, Object?> lessonInput(_Lesson l, SalaryRow revision) {
    final o = l.occurrence;
    final group = groupAt(l.institutionId, o.date);
    final reward = l.kind == 'conversion_reward' ? _rewardHours(l.row['notes']) : null;
    final f = fieldsFor('lesson', l.id, revision);
    return {
      'id': l.id,
      'type': l.kind,
      'noShow': l.noShow,
      if (l.minutes != null) 'minutes': l.minutes,
      'date': o.date,
      'startTime': o.time,
      'timezone': o.timezone,
      'utc': o.key.utc,
      if (l.institutionId != null) 'institutionId': l.institutionId,
      if (group != null) 'groupId': group,
      'studentId': l.studentId.isNotEmpty ? l.studentId : 'trial:${l.id}',
      if (l.gradeKey != null) 'gradeKey': l.gradeKey,
      if (l.kind == 'trial')
        'trial': {
          'kind': (l.row['trial_kind'] as String?)?.isNotEmpty == true
              ? l.row['trial_kind']
              : 'new_sign',
          'converted': l.conversion != null,
        },
      if (reward != null) 'rewardHours': reward,
      if (f != null) 'fields': f,
    };
  }

  Map<String, Object?> studentInput(String studentId, SalaryRow revision) {
    final rate = salaryDecimal(students[studentId]?['custom_hourly_rate']);
    final f = fieldsFor('student', studentId, revision);
    return {
      if (rate != null) 'customHourlyRate': rate,
      if (f != null) 'fields': f,
    };
  }

  Map<String, Object?> institutionInput(Object? id, SalaryRow revision) {
    final f = fieldsFor('institution', id, revision);
    return {'id': id, if (f != null) 'fields': f};
  }

  Map<String, Object?> pricingKey(_Lesson l) =>
      {'utc': l.occurrence.key.utc, 'clock': l.occurrence.key.clock, 'id': l.id};

  // 单节课阶段：按修订分组批量计价，学生累计课时按全序计价键依次计入（D30）。
  final groups = <String, List<_Lesson>>{};
  final frozen = <String>[];
  for (final l in lessons) {
    if (!l.rules) continue;
    if (fixedLessons.contains(l.id)) {
      frozen.add(l.id);
      continue;
    }
    final r = index.resolve(l.institutionId, 'session', l.occurrence.date);
    if (r.status == 'none' || r.status == 'stopped') {
      frozen.add(l.id);
      continue;
    }
    if (!r.ok) {
      final conflict = r.status == 'conflict';
      block(l, conflict ? 'E_REVISION_CONFLICT' : 'E_REVISION_MISSING',
          conflict ? '同一阶段同一生效日有多个有效生效事件' : '生效事件引用的规则修订不存在');
      continue;
    }
    if (packageOf(r.revision!) == null) {
      block(l, 'E_RULE_UNAVAILABLE', '规则版本未下载或校验失败');
      continue;
    }
    final unmigrated = lessonFieldBlock(l, r.revision!);
    if (unmigrated != null) {
      block(l, 'E_FIELD_MIGRATION', '自定义字段 $unmigrated 尚未迁移：旧值已保留，迁移或逐项映射后恢复计算');
      continue;
    }
    l.revision = r.revision;
    groups.putIfAbsent(r.revision!['id'] as String, () => []).add(l);
  }
  final sessions = <String, Map<String, Object?>>{};
  final engineLineFen = <String, Map<String, int>>{};
  for (final revisionId in groups.keys.toList()..sort()) {
    final priced = groups[revisionId]!;
    final revision = priced.first.revision!;
    final pkg = packageOf(revision)!;
    final ids = {for (final l in priced) l.id};
    final studentIds = {
      for (final l in priced)
        l.studentId.isNotEmpty ? l.studentId : 'trial:${l.id}'
    };
    final batch = <Map<String, Object?>>[];
    for (final l in lessons) {
      final sid = l.studentId.isNotEmpty ? l.studentId : 'trial:${l.id}';
      if (!studentIds.contains(sid)) continue;
      if (ids.contains(l.id)) {
        batch.add({...lessonInput(l, revision), 'pricingKey': pricingKey(l), 'price': true});
      } else if (l.kind == 'regular' && !l.noShow && (l.minutes ?? 0) > 0) {
        final group = groupAt(l.institutionId, l.occurrence.date);
        batch.add({
          'id': l.id,
          'type': 'regular',
          'minutes': l.minutes,
          'studentId': l.studentId,
          if (l.institutionId != null) 'institutionId': l.institutionId,
          if (group != null) 'groupId': group,
          'pricingKey': pricingKey(l),
          'price': false,
        });
      }
    }
    final input = {
      'lessons': batch,
      'students': {
        for (final id in studentIds.toList()..sort()) id: studentInput(id, revision)
      },
      'grades': labels[revision['institution_id']] ?? <String, Object?>{},
      'institution': institutionInput(revision['institution_id'], revision),
    };
    final response = engine(
        {'op': 'sessions', 'package': pkg.text, 'params': pkg.params, 'input': input});
    if (response['ok'] != true) {
      final error = response['error'] as Map<String, Object?>;
      for (final l in priced) {
        block(l, error['code'] as String, error['message'] as String);
      }
      continue;
    }
    for (final out in ((response['result'] as Map)['lessons'] as List)
        .cast<Map<String, Object?>>()) {
      final l = priced.firstWhere((x) => x.id == out['lessonId']);
      sessions[l.id] = {
        'sessionId': l.id,
        'institutionId': l.institutionId,
        'studentId': l.studentId,
        'revisionId': revisionId,
        'date': l.occurrence.date,
        'timezone': l.occurrence.timezone,
        'orderKey': l.occurrence.key.text,
        'branch': out['branch'],
        'periodKey': null,
        'lines': [
          for (final line in (out['lines'] as List).cast<Map<String, Object?>>())
            {
              'lineId': line['lineId'],
              'label': line['line'],
              'kind': line['kind'],
              'amountFen': _int(line['amountFen']),
              'amount': line['amount'],
              'replaced': false,
            }
        ],
        'totalFen': _int(out['totalFen']),
        'calculationHash': out['calculationHash'],
        'outputHash': out['outputHash'],
      };
    }
    _applyCustomHourlySessionOverrides(
      priced: priced,
      sessions: sessions,
      students: students,
      pkg: pkg,
      input: input,
      engine: engine,
      engineLineFen: engineLineFen,
    );
  }

  // 期间阶段：期间使用期初生效的修订；修订在期间中途生效时，本期间沿用期初修订。
  final windows = <String, Map<String, Object?>?>{};
  Map<String, Object?>? windowOf(SalaryRow revision, String date, String timezone) =>
      windows.putIfAbsent('${revision['id']}\u0000$date\u0000$timezone', () {
        final pkg = packageOf(revision);
        if (pkg == null || pkg.info['periodDefinition'] == null) return null;
        final r = engine({
          'op': 'periodFor',
          'package': pkg.text,
          'input': {'date': date, 'timezone': timezone}
        });
        return r['ok'] == true ? r['result'] as Map<String, Object?> : null;
      });
  ({String status, SalaryRow? revision, SalaryRow? event, Map<String, Object?>? window})
      resolvePeriod(SalaryRevisionIndex scopes, String? scopeId, String date) {
    const none = (status: 'none', revision: null, event: null, window: null);
    final r = scopes.resolve(scopeId, 'period', date);
    if (!r.ok) {
      return (status: r.status, revision: null, event: null, window: null);
    }
    if (packageOf(r.revision!) == null) {
      return (status: 'unavailable', revision: null, event: null, window: null);
    }
    final window = windowOf(r.revision!, date, r.event!['effective_timezone'] as String);
    if (window == null) return none;
    if ((window['start'] as String).compareTo(r.event!['effective_from'] as String) >= 0) {
      return (status: 'ok', revision: r.revision, event: r.event, window: window);
    }
    final previous = scopes.resolve(scopeId, 'period', window['start'] as String);
    if (!previous.ok) {
      return (
        status: previous.status == 'conflict' ? 'conflict' : 'none',
        revision: null,
        event: null,
        window: null
      );
    }
    if (packageOf(previous.revision!) == null) {
      return (status: 'unavailable', revision: null, event: null, window: null);
    }
    final earlier = windowOf(
        previous.revision!, date, previous.event!['effective_timezone'] as String);
    return earlier == null
        ? none
        : (status: 'ok', revision: previous.revision, event: previous.event, window: earlier);
  }
  String periodProblemCode(String status) => status == 'conflict'
      ? 'E_REVISION_CONFLICT'
      : status == 'unavailable'
          ? 'E_RULE_UNAVAILABLE'
          : 'E_REVISION_MISSING';

  // 计薪组级规则（D32）：绑定在计薪组上，按课次发生日所属的计薪组读取 period.groupLessons。
  final groupIndex = SalaryRevisionIndex(rowsOf('groupRevisions'), rowsOf('groupEvents'),
      scopeColumn: 'group_id');
  final lessonById = {for (final l in lessons) l.id: l};
  final fieldBlocked = [
    for (final b in blocked)
      if (b['code'] == 'E_FIELD_MIGRATION') lessonById[b['sessionId']]!
  ];

  final periodGroups = <String,
      ({String scope, String scopeId, SalaryRow revision, String timezone, Map<String, Object?> window})>{};
  for (final l in lessons) {
    final s = sessions[l.id];
    if (s == null) continue;
    final r = resolvePeriod(index, l.institutionId, l.occurrence.date);
    if (r.status == 'conflict' || r.status == 'unavailable' || r.status == 'missing_revision') {
      problems.add({
        'scope': 'period',
        'institutionId': l.institutionId,
        'sessionId': l.id,
        'code': periodProblemCode(r.status),
      });
      continue;
    }
    if (r.status != 'ok') continue;
    final key = '1\u0000${l.institutionId}\u0000${r.revision!['id']}\u0000${r.window!['key']}';
    periodGroups.putIfAbsent(
        key,
        () => (
              scope: 'institution',
              scopeId: l.institutionId!,
              revision: r.revision!,
              timezone: r.event!['effective_timezone'] as String,
              window: r.window!
            ));
    s['periodKey'] = r.window!['key'];
  }
  for (final l in lessons) {
    if (!sessions.containsKey(l.id)) continue;
    final m = membership.resolve(l.institutionId, l.occurrence.date);
    if (m.conflict) {
      problems.add({'scope': 'group', 'code': 'E_MEMBERSHIP_CONFLICT', 'institutionId': l.institutionId, 'sessionId': l.id});
    }
    final groupId = m.groupId;
    if (groupId == null) continue;
    final r = resolvePeriod(groupIndex, groupId, l.occurrence.date);
    if (r.status == 'conflict' || r.status == 'unavailable' || r.status == 'missing_revision') {
      problems.add({
        'scope': 'period',
        'calculationScope': 'group',
        'scopeId': groupId,
        'sessionId': l.id,
        'code': periodProblemCode(r.status),
      });
      continue;
    }
    if (r.status != 'ok') continue;
    // 已经开始的共同计薪周期仍按组计算。下一周期起改由各机构单独计算，
    // 边界用账号时区的当天，缺省时用 Asia/Shanghai，不用设备本地日期抢边界。
    final openedThrough = asOf ??
        salaryLocalParts(
                DateTime.now().toUtc().toIso8601String(), defaultSalaryTimezone)
            .date;
    if ((r.window!['start'] as String).compareTo(openedThrough) > 0) continue;
    periodGroups.putIfAbsent(
        '2\u0000$groupId\u0000${r.revision!['id']}\u0000${r.window!['key']}',
        () => (
              scope: 'group',
              scopeId: groupId,
              revision: r.revision!,
              timezone: r.event!['effective_timezone'] as String,
              window: r.window!
            ));
  }

  final periods = <Map<String, Object?>>[];
  for (final key in periodGroups.keys.toList()..sort()) {
    final g = periodGroups[key]!;
    final group = g.scope == 'group';
    final pkg = packageOf(g.revision)!;
    final start = g.window['start'] as String, end = g.window['end'] as String;
    bool inScope(_Lesson l) =>
        (group ? groupAt(l.institutionId, l.occurrence.date) == g.scopeId : l.institutionId == g.scopeId) &&
        l.occurrence.date.compareTo(start) >= 0 &&
        l.occurrence.date.compareTo(end) < 0;
    // A period must never be recomputed using only its unfixed subset.
    // Persisted period results remain available through the history reader.
    if (lessons.any((l) => fixedLessons.contains(l.id) && inScope(l))) {
      problems.add({
        'scope': 'period', 'calculationScope': g.scope,
        'scopeId': g.scopeId, 'periodKey': g.window['key'],
        'code': 'E_FIXED_HISTORY',
      });
      continue;
    }
    final members = [
      for (final l in lessons)
        if (sessions.containsKey(l.id) && inScope(l)) l
    ];
    final periodOwner = '${g.scopeId}|${g.window['key']}';
    final unmigrated = fieldBlocked.where(inScope).isNotEmpty
        ? 'E_FIELD_MIGRATION'
        : fieldBlock(g.revision, 'period', periodOwner) != null ||
                (group &&
                    members.any((l) =>
                        fieldBlock(g.revision, 'lesson', l.id) != null ||
                        fieldBlock(g.revision, 'student', l.studentId) != null))
            ? 'E_FIELD_MIGRATION'
            : null;
    if (unmigrated != null) {
      problems.add({
        'scope': 'period',
        if (group) 'calculationScope': 'group' else 'institutionId': g.scopeId,
        'scopeId': g.scopeId,
        'periodKey': g.window['key'],
        'code': unmigrated,
      });
      continue;
    }
    final grades = <String, Object?>{};
    if (group) {
      for (final id in ({for (final l in members) l.institutionId}.nonNulls.toList()..sort())) {
        for (final e in (labels[id] ?? const <String, Object?>{}).entries) {
          grades.putIfAbsent(e.key, () => e.value);
        }
      }
    } else {
      grades.addAll(labels[g.scopeId] ?? const <String, Object?>{});
    }
    final periodFields = fieldsFor('period', periodOwner, g.revision);
    final input = {
      'period': {'key': g.window['key']},
      'timezone': g.timezone,
      group ? 'groupLessons' : 'lessons': [
        for (final l in members)
          {
            ...lessonInput(l, g.revision),
            'lines': {
              for (final x in (sessions[l.id]!['lines'] as List).cast<Map<String, Object?>>())
                x['lineId'] as String: salaryDecimal(x['amount'])
            },
          }
      ],
      'students': {
        for (final id in ({for (final l in members) l.studentId}.toList()..sort()))
          id: studentInput(id, g.revision)
      },
      'grades': grades,
      if (group) 'group': {'id': g.scopeId} else 'institution': institutionInput(g.scopeId, g.revision),
      if (periodFields != null) 'fields': periodFields,
    };
    final response = engine(
        {'op': 'period', 'package': pkg.text, 'params': pkg.params, 'input': input});
    if (response['ok'] != true) {
      final error = response['error'] as Map<String, Object?>;
      problems.add({
        'scope': 'period',
        if (group) 'calculationScope': 'group' else 'institutionId': g.scopeId,
        if (group) 'scopeId': g.scopeId,
        'periodKey': g.window['key'],
        'code': error['code'],
        'message': error['message'],
      });
      continue;
    }
    final out = response['result'] as Map<String, Object?>;
    final modes = {
      for (final l in (((pkg.info['period'] as Map?)?['lines'] as List?) ?? const [])
          .cast<Map<String, Object?>>())
        l['lineId']: l['mode']
    };
    for (final item in (out['replaced'] as List).cast<Map<String, Object?>>()) {
      final lineIds = (item['lineIds'] as List).cast<String>();
      for (final line in ((sessions[item['lessonId']]?['lines'] as List?) ?? const [])
          .cast<Map<String, Object?>>()) {
        if (lineIds.contains(line['lineId'])) line['replaced'] = true;
      }
    }
    final period = out['period'] as Map<String, Object?>;
    periods.add({
      'scope': g.scope,
      'scopeId': g.scopeId,
      'revisionId': g.revision['id'],
      'periodType': period['type'],
      'periodKey': period['key'],
      'start': period['start'],
      'end': period['end'],
      'timezone': period['timezone'],
      'lines': [
        for (final l in (out['lines'] as List).cast<Map<String, Object?>>())
          {
            'lineId': l['lineId'],
            'label': l['line'],
            'kind': l['kind'],
            'settlement': l['settlement'],
            'mode': modes[l['lineId']] ?? 'add',
            'amountFen': _int(l['amountFen']),
            'lockOnOrAfter': l['lockOnOrAfter'],
          }
      ],
      'totalFen': _int(out['totalFen']),
      'calculationHash': out['calculationHash'],
      'outputHash': out['outputHash'],
    });
    _applyCustomHourlyPeriodOverrides(
      pkg: pkg,
      members: members,
      sessions: sessions,
      students: students,
      engineLineFen: engineLineFen,
      periodRow: periods.last,
    );
  }

  // 每条组级明细只有一个归属方（D32）：期间与组级期间重叠、期初属于该计薪组的机构，
  // 不再输出与组级明细同一 lineId 的期间明细。
  for (final gp in periods.where((p) => p['scope'] == 'group').toList()) {
    final owned = {
      for (final l in (gp['lines'] as List).cast<Map<String, Object?>>()) l['lineId']
    };
    for (final ip in periods.where((p) => p['scope'] == 'institution')) {
      final ipStart = ip['start'] as String;
      if (groupAt(ip['scopeId'], ipStart) != gp['scopeId'] ||
          ipStart.compareTo(gp['end'] as String) >= 0 ||
          (gp['start'] as String).compareTo(ip['end'] as String) >= 0) {
        continue;
      }
      final lines = (ip['lines'] as List).cast<Map<String, Object?>>();
      for (final line in lines.where((l) => owned.contains(l['lineId']))) {
        problems.add({
          'scope': 'group',
          'code': 'E_GROUP_LINE_DUPLICATE',
          'groupId': gp['scopeId'],
          'institutionId': ip['scopeId'],
          'periodKey': ip['periodKey'],
          'lineId': line['lineId'],
        });
      }
      final kept = [for (final l in lines) if (!owned.contains(l['lineId'])) l];
      if (kept.length == lines.length) continue;
      ip['lines'] = kept;
      ip['totalFen'] = kept.fold<int>(0, (sum, l) => sum + (l['amountFen'] as int));
    }
  }

  // 延迟权益：每次从业务事件重放；已存在的权益沿用其创建时的修订与计价资料（D42）。
  final storedObligations = rowsOf('obligations');
  final stored = {for (final o in storedObligations) o['source_event_id']: o};
  final preservedObligations = <Object?>{};
  for (final obligation in storedObligations) {
    final sourceId = obligation['source_event_id'] as String? ?? '';
    final sourceSession = sourceId.startsWith('conv:') ? sourceId.substring(5) : null;
    final hasFixedHistory = fixedLessons.contains(sourceSession) ||
        rowsOf('obligationEvents').any((event) =>
          event['obligation_id'] == obligation['id'] && fixedLessons.contains(event['session_id']));
    if (!hasFixedHistory) continue;
    final hasOpenTrigger = lessons.any((lesson) =>
      lesson.studentId == obligation['student_id'] &&
      !fixedLessons.contains(lesson.id) &&
      lesson.occurrence.key.text.compareTo(obligation['created_order_key'] as String? ?? '') > 0);
    if (!hasOpenTrigger) preservedObligations.add(obligation['id']);
  }
  final revisionsById = {for (final r in rowsOf('revisions')) r['id']: r};
  final sources = <String>{};
  final events = <({String revisionId, bool creates, Map<String, Object?> event})>[];
  for (final l in lessons) {
    final c = l.conversion;
    if (l.kind != 'trial' || c == null) continue;
    final existing = stored['conv:${l.id}'];
    if (preservedObligations.contains(existing?['id']) ||
        fixedLessons.contains(l.id) && existing == null) {
      sources.add('conv:${l.id}');
      continue;
    }
    // 回退「改回旧算法」时这笔奖励已交给旧算法另记的奖励课（legacyRewardSessionId，任务 12）：来源仍在，
    // 已存权益与事件保持原状、不再重放；那节奖励课按单节课计价，奖励只付一次。
    final handover = c['legacyRewardSessionId'];
    if (handover is String && handover.isNotEmpty) {
      final handedTo = students[c['toClassId']];
      if (handedTo != null && isRules(handedTo['institution_id'])) sources.add('conv:${l.id}');
      continue;
    }
    // 扩科不发奖励。用户关闭奖励，或备注标了「奖励禁用」，也不交给规则包。
    final trialKind = (l.row['trial_kind'] as String?) ?? '';
    if (trialKind == 'expand' ||
        c['rewardEnabled'] == false ||
        (l.row['notes'] as String? ?? '').contains(_rewardDisabled)) {
      continue;
    }
    final target = students[c['toClassId']];
    // 旧机构试听即使学生后来转到规则机构，也不能按新规则重算转化奖励。
    if (!l.rules || target == null || !isRules(target['institution_id'])) continue;
    // 奖励是这节试听之后的第一节正式课。排序用试听课上课时间，不用后来补记转化、
    // 重建学生时写下的时间，否则已经上完的那节正式课会排到转化之前，奖励发不出来。
    final utc = l.occurrence.key.utc;
    final id = 'conv:${l.id}';
    sources.add(id);
    final date = l.occurrence.date;
    final previous = stored[id];
    final context = previous == null ? null : _objectExact(previous['pricing_context']);
    var revisionId = previous?['revision_id'] as String?;
    if (previous == null) {
      final r = index.resolve(target['institution_id'] as String?, 'obligation', date);
      if (!r.ok) {
        if (r.status != 'none' && r.status != 'stopped') {
          problems.add({
            'scope': 'obligation',
            'institutionId': target['institution_id'],
            'sourceEventId': id,
            'code': r.status == 'conflict' ? 'E_REVISION_CONFLICT' : 'E_REVISION_MISSING',
          });
        }
        continue;
      }
      revisionId = r.revision!['id'] as String;
    }
    final revision = revisionsById[revisionId];
    if (revision == null) continue;
    if (context == null && fieldBlock(revision, 'student', target['id']) != null) {
      problems.add({
        'scope': 'obligation',
        'institutionId': target['institution_id'],
        'sourceEventId': id,
        'code': 'E_FIELD_MIGRATION',
      });
      continue;
    }
    final contextStudent = context?['student'] as Map<String, Object?>?;
    final contextGrade = context?['grade'] as Map<String, Object?>?;
    final rate = context != null
        ? salaryDecimal(contextStudent?['customHourlyRate'])
        : salaryDecimal(target['custom_hourly_rate']);
    final studentFields = context != null
        ? _withoutNulls(contextStudent?['fields'])
        : fieldsFor('student', target['id'], revision);
    final gradeKey = context != null ? (contextGrade?['key']) : target['grade_level'];
    final gradeLabel = context != null
        ? (contextGrade?['label'])
        : (labels[target['institution_id']]?[target['grade_level']]);
    events.add((
      revisionId: revisionId!,
      creates: true,
      event: {
        'id': id,
        'type': 'trial_converted',
        'pricingKey': {'utc': utc, 'clock': 0, 'id': id},
        'date': date,
        'revisionId': revisionId,
        'studentId': target['id'],
        'institutionId': target['institution_id'],
        'student': {
          if (rate != null) 'customHourlyRate': rate,
          if (studentFields != null && studentFields.isNotEmpty) 'fields': studentFields,
        },
        'grade': {
          if (gradeKey != null && gradeKey != '') 'key': gradeKey,
          if (gradeLabel != null && gradeLabel != '') 'label': gradeLabel,
        },
        'trial': {
          'kind': (l.row['trial_kind'] as String?)?.isNotEmpty == true
              ? l.row['trial_kind']
              : 'new_sign',
          'converted': true,
        },
      }
    ));
  }
  for (final l in lessons) {
    if (!sessions.containsKey(l.id)) continue;
    final r = index.resolve(l.institutionId, 'obligation', l.occurrence.date);
    final id = 'lesson:${l.id}';
    sources.add(id);
    if (!r.ok) continue;
    final rate = salaryDecimal(l.student?['custom_hourly_rate']);
    final label = l.gradeKey == null ? null : labels[l.institutionId]?[l.gradeKey];
    final input = lessonInput(l, r.revision!);
    final studentFields = fieldsFor('student', l.studentId, r.revision!);
    events.add((
      revisionId: r.revision!['id'] as String,
      creates: false,
      event: {
        'id': id,
        'type': 'lesson_completed',
        'pricingKey': {
          'utc': l.occurrence.key.utc,
          'clock': l.occurrence.key.clock,
          'id': id
        },
        'date': l.occurrence.date,
        'revisionId': r.revision!['id'],
        'studentId': l.studentId,
        'institutionId': l.institutionId,
        'lesson': {
          'type': input['type'],
          'noShow': input['noShow'],
          if (input.containsKey('minutes')) 'minutes': input['minutes'],
          'date': input['date'],
          'startTime': input['startTime'],
          'timezone': input['timezone'],
          'utc': input['utc'],
          if (input.containsKey('institutionId')) 'institutionId': input['institutionId'],
        },
        'student': {
          if (rate != null) 'customHourlyRate': rate,
          if (studentFields != null) 'fields': studentFields,
        },
        'grade': {
          if (l.gradeKey != null) 'key': l.gradeKey,
          if (label != null) 'label': label,
        },
        if (input['trial'] != null) 'trial': input['trial'],
      }
    ));
  }
  // 来源已删除、但规则声明 onSourceDeleted 为 keep 的权益：用创建时保存的来源事件继续重放。
  final retained = <String>{};
  final storedSorted = [...storedObligations]
    ..sort((a, b) => (a['id'] as String).compareTo(b['id'] as String));
  for (final o in storedSorted) {
    if (sources.contains(o['source_event_id']) || preservedObligations.contains(o['id'])) continue;
    final saved = _objectExact(o['snapshot']);
    final savedState = saved['state'];
    final source = saved['source'];
    final policies = savedState is Map ? savedState['policies'] : null;
    if (policies is! Map ||
        policies['onSourceDeleted'] != 'keep' ||
        source is! Map<String, Object?> ||
        source['id'] != o['source_event_id']) {
      continue;
    }
    retained.add(o['id'] as String);
    events.add((revisionId: o['revision_id'] as String, creates: true, event: source));
  }
  final creators = {for (final e in events) e.revisionId}.toList()..sort();
  final obligations = <Map<String, Object?>>[];
  final obligationEvents = <Map<String, Object?>>[];
  final redemptions = <Map<String, Object?>>[];
  final produced = <String>{};
  String keyText(Map<String, Object?> k) =>
      formatSalaryOrderKey(k['utc'] as String, _int(k['clock'])!, k['id'] as String);
  for (final revisionId in creators) {
    final revision = revisionsById[revisionId];
    final pkg = revision == null ? null : packageOf(revision);
    if (pkg == null || ((pkg.info['obligations'] as List?) ?? const []).isEmpty) continue;
    final list = [
      for (final e in events)
        if (!e.creates || e.revisionId == revisionId) e.event
    ];
    final response = engine({
      'op': 'obligations',
      'package': pkg.text,
      'params': pkg.params,
      'input': {'events': list, if (asOf != null) 'asOf': asOf}
    });
    if (response['ok'] != true) {
      final error = response['error'] as Map<String, Object?>;
      problems.add({
        'scope': 'obligation',
        'revisionId': revisionId,
        'code': error['code'],
        'message': error['message'],
      });
      continue;
    }
    final result = response['result'] as Map<String, Object?>;
    final states = (result['obligations'] as List).cast<Map<String, Object?>>();
    final keep = {
      for (final o in states)
        if (o['revisionId'] == revisionId) o['id'] as String
    };
    final eventsById = {for (final e in list) e['id']: e};
    for (final o in states) {
      if (!keep.contains(o['id'])) continue;
      produced.add(o['id'] as String);
      final created = o['created'] as Map<String, Object?>;
      obligations.add({
        'id': o['id'],
        'template_id': o['templateId'],
        'source_event_id': o['sourceEventId'],
        'student_id': o['studentId'],
        'institution_id': o['institutionId'],
        'revision_id': o['revisionId'],
        'pricing_version': o['pricingVersion'],
        'pricing_context': canonicalJson(o['pricingContext']),
        'unit': o['unit'],
        'total_value': _decimalText(o['total']),
        'remaining': _decimalText(o['remaining']),
        'status': o['status'],
        'expires_at': o['expiresOn'],
        'snapshot': canonicalJson({'state': o, 'source': eventsById[o['sourceEventId']]}),
        'created_order_key': keyText(created),
      });
      if (retained.contains(o['id'])) {
        obligationEvents.add({
          'id': '${o['id']}:retained:source',
          'obligation_id': o['id'],
          'event_type': 'retained',
          'trigger_event_id': null,
          'order_key': keyText(created),
          'reason': '来源事件已删除，规则声明保留',
        });
      }
    }
    for (final a in (result['actions'] as List).cast<Map<String, Object?>>()) {
      if (!keep.contains(a['obligationId'])) continue;
      final e = eventsById[a['eventId']];
      final orderKey = e == null ? '' : keyText(e['pricingKey'] as Map<String, Object?>);
      if (a['action'] == 'created') {
        obligationEvents.add({
          'id': '${a['obligationId']}:created',
          'obligation_id': a['obligationId'],
          'event_type': 'created',
          'trigger_event_id': a['eventId'],
          'order_key': orderKey,
          'reason': '',
        });
      } else if (a['action'] == 'cancelled' || a['action'] == 'expired') {
        obligationEvents.add({
          'id': '${a['obligationId']}:${a['action']}:${a['eventId'] ?? 'asOf'}',
          'obligation_id': a['obligationId'],
          'event_type': a['action'],
          'trigger_event_id': a['eventId'],
          'order_key': orderKey,
          'reason': a['reason'] ?? '',
        });
      }
    }
    final templateOf = {for (final o in states) o['id']: o['templateId']};
    final declared = pkg.info['obligationSettlement'];
    for (final r in (result['redemptions'] as List).cast<Map<String, Object?>>()) {
      if (!keep.contains(r['obligationId'])) continue;
      final obligationId = r['obligationId'] as String;
      // 兑现金额的结算方式由规则包声明（per_lesson 可单独结算；不写为 with_period，只随期间锁定）。
      final settlement =
          (declared is Map ? declared[templateOf[obligationId]] : null) as String? ?? 'with_period';
      final eventId = r['eventId'] as String;
      final trigger = eventsById[eventId];
      final sessionId =
          eventId.startsWith('lesson:') ? eventId.substring('lesson:'.length) : null;
      final sourceId = '$obligationId@$eventId';
      final context = r['pricingContext'] as Map<String, Object?>;
      obligationEvents.add({
        'id': '$obligationId:redeemed:$eventId',
        'obligation_id': obligationId,
        'event_type': 'redeemed',
        'trigger_event_id': eventId,
        'session_id': sessionId,
        'installment': _int(r['installment']),
        'units': _decimalText(r['units']),
        'pricing_revision_id': r['pricingRevisionId'],
        'pricing_context': canonicalJson(context),
        'order_key':
            trigger == null ? '' : keyText(trigger['pricingKey'] as Map<String, Object?>),
        'reason': '',
      });
      final institutionId = obligations
          .where((o) => o['id'] == obligationId)
          .map((o) => o['institution_id'])
          .firstOrNull;
      final base = {
        'sourceId': sourceId,
        'obligationId': obligationId,
        'eventId': eventId,
        'sessionId': sessionId,
        'institutionId': institutionId,
        'revisionId': r['pricingRevisionId'],
        'periodKey': sessionId == null ? null : sessions[sessionId]?['periodKey'],
        'settlement': settlement,
      };
      if (r['unit'] == 'money') {
        final fen = salaryFenOf(r['units']);
        redemptions.add({
          ...base,
          'lines': [
            {
              'lineId': obligationId.split(':').first,
              'label': '延迟权益',
              'kind': 'base',
              'amountFen': fen,
              'replaced': false
            }
          ],
          'totalFen': fen,
          'calculationHash': '',
          'outputHash':
              digestOf({'obligation': obligationId, 'event': eventId, 'units': r['units']}),
        });
        continue;
      }
      final pricing = revisionsById[r['pricingRevisionId']];
      final ppkg = pricing == null ? null : packageOf(pricing);
      if (ppkg == null) {
        problems.add({'scope': 'obligation', 'obligationId': obligationId, 'code': 'E_RULE_UNAVAILABLE'});
        continue;
      }
      final type = _branchType[r['redeemAs']];
      final triggerLesson = trigger?['lesson'] as Map<String, Object?>?;
      final triggerKey = trigger?['pricingKey'] as Map<String, Object?>?;
      final lesson = {
        'id': sourceId,
        'type': type,
        'noShow': false,
        'date': trigger?['date'],
        'timezone': triggerLesson?['timezone'] ?? zone,
        if (triggerKey != null) 'utc': triggerKey['utc'],
        if (institutionId != null) 'institutionId': institutionId,
        if (type == 'conversion_reward') 'rewardHours': r['units'] else 'hours': r['units'],
      };
      final priced = engine({
        'op': 'session',
        'package': ppkg.text,
        'params': ppkg.params,
        'input': {
          'lesson': lesson,
          'student': context['student'],
          'grade': context['grade'],
          'institution': context['institution'],
        }
      });
      if (priced['ok'] != true) {
        final error = priced['error'] as Map<String, Object?>;
        problems.add({
          'scope': 'obligation',
          'obligationId': obligationId,
          'code': error['code'],
          'message': error['message'],
        });
        continue;
      }
      final out = priced['result'] as Map<String, Object?>;
      redemptions.add({
        ...base,
        'lines': [
          for (final l in (out['lines'] as List).cast<Map<String, Object?>>())
            {
              'lineId': l['lineId'],
              'label': l['line'],
              'kind': l['kind'],
              'amountFen': _int(l['amountFen']),
              'replaced': false
            }
        ],
        'totalFen': _int(out['totalFen']),
        'calculationHash': out['calculationHash'],
        'outputHash': out['outputHash'],
      });
    }
  }
  // 来源转化已不存在的已有权益：取消（剩余保持原值）；来源仍在但本次没有重放（例如机构已停止规则计算、
  // 奖励已交给旧算法奖励课）的权益与已有事件保持原状。
  // 所属机构已回到旧算法（回退，任务 12）：权益和已有事件原样保留、不再参与计算，「已兑现」不撤销；
  // 每笔兑现按回退时的选择（D18）追加一条回退事件：保留原账为 retained，改回或未结算被冲销为 reversed。
  final history = <Object?, List<SalaryRow>>{};
  for (final e in [...rowsOf('obligationEvents')]..sort((a, b) => (a['id'] as String).compareTo(b['id'] as String))) {
    history.putIfAbsent(e['obligation_id'], () => []).add(e);
  }
  final rollbacks = _rollbackStates(rowsOf('migrationStates'));
  final sortedStored = [...storedObligations]
    ..sort((a, b) => (a['id'] as String).compareTo(b['id'] as String));
  for (final o in sortedStored) {
    if (produced.contains(o['id'])) continue;
    final picked = {for (final c in salaryObligationColumns) c: o[c]};
    if (preservedObligations.contains(o['id'])) {
      obligations.add(Map<String,Object?>.of(o));
      obligationEvents.addAll(history[o['id']] ?? const <SalaryRow>[]);
      continue;
    }
    if (sources.contains(o['source_event_id'])) {
      obligations.add(picked);
      for (final e in history[o['id']] ?? const <SalaryRow>[]) {
        obligationEvents.add({for (final c in _obligationEventColumns) c: e[c]});
      }
      continue;
    }
    if (institutions.containsKey(o['institution_id']) && !isRules(o['institution_id'])) {
      obligations.add(picked);
      final own = history[o['id']] ?? const <SalaryRow>[];
      final ids = {for (final e in own) e['id']};
      for (final e in own) {
        obligationEvents.add({for (final c in _obligationEventColumns) c: e[c]});
      }
      final rollback = rollbacks[o['institution_id']];
      for (final e in rollback == null ? const <SalaryRow>[] : own) {
        final id = '${e['id']}:rollback:${rollback!.operationId}';
        if (e['event_type'] != 'redeemed' || ids.contains('${e['id']}:revoked') || ids.contains(id)) continue;
        final kept = rollback.kept.contains('${o['id']}@${e['trigger_event_id']}');
        obligationEvents.add({
          for (final c in _obligationEventColumns) c: e[c],
          'id': id,
          'event_type': kept ? 'retained' : 'reversed',
          'pricing_revision_id': null,
          'pricing_context': null,
          'reason': kept ? _rollbackKeptReason : _rollbackReason,
        });
      }
      continue;
    }
    obligations.add({...picked, 'status': 'cancelled'});
    obligationEvents.add({
      'id': '${o['id']}:cancelled:source',
      'obligation_id': o['id'],
      'event_type': 'cancelled',
      'trigger_event_id': null,
      'order_key': o['created_order_key'],
      'reason': '来源事件已删除',
    });
  }

  int byText(Map<String, Object?> a, Map<String, Object?> b, String key) =>
      (a[key] as String).compareTo(b[key] as String);
  final sessionList = sessions.values.toList()..sort((a, b) => byText(a, b, 'sessionId'));
  obligations.sort((a, b) => byText(a, b, 'id'));
  obligationEvents.sort((a, b) => byText(a, b, 'id'));
  redemptions.sort((a, b) => byText(a, b, 'sourceId'));
  blocked.sort((a, b) => byText(a, b, 'sessionId'));
  frozen.sort();
  List<Object?> lineTuples(Object? lines, List<String> keys) => [
        for (final l in (lines as List).cast<Map<String, Object?>>()) [for (final k in keys) l[k]]
      ];
  final summary = {
    'core': salaryCoreVersion,
    'sessions': [
      for (final s in sessionList)
        {
          'id': s['sessionId'],
          'revision': s['revisionId'],
          'period': s['periodKey'],
          'hash': s['outputHash'],
          'lines': lineTuples(s['lines'], ['lineId', 'kind', 'amountFen', 'replaced']),
        }
    ],
    'redemptions': [
      for (final r in redemptions)
        {
          'id': r['sourceId'],
          'revision': r['revisionId'],
          'hash': r['outputHash'],
          'lines': lineTuples(r['lines'], ['lineId', 'kind', 'amountFen']),
          // 默认的 with_period 不写入摘要：未声明结算方式的规则包结果哈希与引入该字段前相同。
          if (r['settlement'] != 'with_period') 'settlement': r['settlement'],
        }
    ],
    'periods': [
      for (final p in periods)
        {
          'scope': p['scope'] == 'group' ? 'group:${p['scopeId']}' : p['scopeId'],
          'key': p['periodKey'],
          'revision': p['revisionId'],
          'hash': p['outputHash'],
          'lines': lineTuples(p['lines'], ['lineId', 'settlement', 'amountFen', 'lockOnOrAfter']),
        }
    ],
    'obligations': [
      for (final o in obligations) [o['id'], o['status'], o['remaining']]
    ],
    'blocked': [
      for (final b in blocked) [b['sessionId'], b['code']]
    ],
  };
  return SalaryState({
    'sessions': sessionList,
    'frozen': frozen,
    'blocked': blocked,
    'problems': problems,
    'periods': periods,
    'obligations': obligations,
    'obligationEvents': obligationEvents,
    'redemptions': redemptions,
    'resultHash': digestOf(summary),
  });
}

const List<String> salaryObligationColumns = [
  'id', 'template_id', 'source_event_id', 'student_id', 'institution_id', //
  'revision_id', 'pricing_version', 'pricing_context', 'unit', 'total_value',
  'remaining', 'status', 'expires_at', 'snapshot', 'created_order_key',
];

const List<String> _obligationEventColumns = [
  'id', 'obligation_id', 'event_type', 'trigger_event_id', 'session_id', //
  'installment', 'units', 'pricing_revision_id', 'pricing_context', 'order_key', 'reason',
];
const _rollbackReason = '回退到旧算法';
const _rollbackKeptReason = '回退到旧算法：按选择保留已结算的兑现';

/// 已回退（rolled_back / partial_rollback）的机构 → 回退操作 ID 与选择保留的权益兑现（迁移状态 details.kept，`权益ID@触发事件ID`）。
/// 与 salary-ledger-core.mjs 的 rollbackStates 相同。
Map<Object?, ({String operationId, Set<String> kept})> _rollbackStates(List<SalaryRow> states) {
  final out = <Object?, ({String operationId, Set<String> kept})>{};
  for (final s in states) {
    final operationId = s['migration_operation_id'];
    if (s['scope_type'] != 'institution' ||
        !const ['rolled_back', 'partial_rollback'].contains(s['status']) ||
        operationId is! String ||
        operationId.isEmpty) {
      continue;
    }
    final kept = _snapshot(s['details'] ?? '{}')['kept'];
    out[s['scope_id']] = (
      operationId: operationId,
      kept: {
        if (kept is List)
          for (final k in kept)
            if (k is Map && k['kind'] == 'obligation' && k['sourceId'] is String) k['sourceId'] as String
      },
    );
  }
  return out;
}
