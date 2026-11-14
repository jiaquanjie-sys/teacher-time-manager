import 'dates.dart';
import 'errors.dart';
import 'json_access.dart';

const Set<String> periodTypes = {
  'calendar_week',
  'calendar_month',
  'calendar_quarter',
  'fixed_cycle',
  'rolling_days',
};

const List<String> weekdayNames = [
  'monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday',
  'sunday', //
];

/// 一个已确定的期间：本地日期半开区间 `[start, end)`。
class PeriodWindow {
  const PeriodWindow(this.key, this.type, this.start, this.end, this.timezone);

  final String key;
  final String type;
  final LocalDate start;
  final LocalDate end;
  final String timezone;

  bool contains(LocalDate date) => date >= start && date < end;

  Map<String, Object?> toJson() => {
        'key': key,
        'type': type,
        'start': start.toString(),
        'end': end.toString(),
        'timezone': timezone,
      };
}

class PeriodDefinition {
  const PeriodDefinition({
    required this.type,
    required this.timezone,
    this.closeDelayDays,
    this.weekStart,
    this.startDay,
    this.days,
  });

  static const PeriodDefinition defaultMonthly =
      PeriodDefinition(type: 'calendar_month', timezone: 'account_frozen');

  final String type;

  /// `account_frozen`（使用期间创建时冻结的账号时区）或明确的 IANA 时区名。
  final String timezone;
  final int? closeDelayDays;

  /// ISO 星期 1～7，仅 `calendar_week`；未声明时为星期一。
  final int? weekStart;

  /// 每月开账日 1～31，仅 `fixed_cycle`；小月取月末。
  final int? startDay;

  /// 滚动天数，仅 `rolling_days`。
  final int? days;

  static PeriodDefinition parse(Object? raw, String path) {
    const what = 'periodDefinition';
    final map = asObject(raw, path, what);
    checkKeys(
        map,
        const {
          'type',
          'timezone',
          'closeDelayDays',
          'weekStart',
          'startDay',
          'days'
        },
        path,
        what);
    var type = requireString(map, 'type', path, what);
    if (type == 'monthly') type = 'calendar_month';
    if (!periodTypes.contains(type)) {
      throw RuleError('E_SCHEMA', '期间类型「$type」不支持；可选：${periodTypes.join('、')}',
          path: pointer(path, 'type'));
    }
    final timezone = requireString(map, 'timezone', path, what);
    if (timezone != 'account_frozen' && !ianaZonePattern.hasMatch(timezone)) {
      throw RuleError('E_SCHEMA',
          '时区「$timezone」应为 account_frozen 或 IANA 时区名（如 Asia/Shanghai）',
          path: pointer(path, 'timezone'));
    }
    final closeDelayDays =
        optionalInt(map, 'closeDelayDays', path, what, max: 31);
    int? weekStart;
    int? startDay;
    int? days;
    void forbid(String key) {
      if (map.containsKey(key)) {
        throw RuleError('E_SCHEMA', '「$key」只适用于对应的期间类型，不能用于 $type',
            path: pointer(path, key));
      }
    }

    if (type == 'calendar_week') {
      final name =
          optionalString(map, 'weekStart', path, what) ?? weekdayNames.first;
      final index = weekdayNames.indexOf(name);
      if (index < 0) {
        throw RuleError(
            'E_SCHEMA', 'weekStart 必须是 ${weekdayNames.join('、')} 之一',
            path: pointer(path, 'weekStart'));
      }
      weekStart = index + 1;
    } else {
      forbid('weekStart');
    }
    if (type == 'fixed_cycle') {
      startDay = optionalInt(map, 'startDay', path, what, min: 1, max: 31);
      if (startDay == null) {
        throw RuleError('E_SCHEMA', 'fixed_cycle 必须声明 startDay（1～31）',
            path: path);
      }
    } else {
      forbid('startDay');
    }
    if (type == 'rolling_days') {
      days = optionalInt(map, 'days', path, what, min: 1, max: 366);
      if (days == null) {
        throw RuleError('E_SCHEMA', 'rolling_days 必须声明 days（1～366）',
            path: path);
      }
    } else {
      forbid('days');
    }
    return PeriodDefinition(
        type: type,
        timezone: timezone,
        closeDelayDays: closeDelayDays,
        weekStart: weekStart,
        startDay: startDay,
        days: days);
  }

  /// 按期间键或期间内任一本地日期确定期间。滚动期间的日期是窗口最后一天（含）。
  PeriodWindow resolve(
      {String? key,
      String? date,
      required String timezone,
      String path = '/input/period'}) {
    if ((key == null) == (date == null)) {
      throw RuleError('E_PERIOD', '期间输入必须二选一给出 key 或 date', path: path);
    }
    final day = date != null
        ? LocalDate.parse(date, pointer(path, 'date'), '期间日期')
        : _dateFromKey(key!, pointer(path, 'key'));
    final window = _windowFor(day, timezone);
    if (key != null && window.key != key) {
      throw RuleError('E_PERIOD', '期间键「$key」与期间边界不对齐，应为「${window.key}」',
          path: pointer(path, 'key'));
    }
    return window;
  }

  PeriodWindow _windowFor(LocalDate day, String timezone) {
    switch (type) {
      case 'calendar_month':
        final start = LocalDate(day.year, day.month, 1);
        final key =
            '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}';
        return PeriodWindow(key, type, start, start.addMonths(1), timezone);
      case 'calendar_quarter':
        final q = (day.month - 1) ~/ 3;
        final start = LocalDate(day.year, q * 3 + 1, 1);
        return PeriodWindow(
            '${day.year}-Q${q + 1}', type, start, start.addMonths(3), timezone);
      case 'calendar_week':
        final offset = (day.isoWeekday - weekStart! + 7) % 7;
        final start = day.addDays(-offset);
        return PeriodWindow('W$start', type, start, start.addDays(7), timezone);
      case 'fixed_cycle':
        var monthIndex = day.year * 12 + day.month - 1;
        if (day < _cycleStart(monthIndex)) monthIndex--;
        final start = _cycleStart(monthIndex);
        return PeriodWindow(
            'C$start', type, start, _cycleStart(monthIndex + 1), timezone);
      default:
        final start = day.addDays(-(days! - 1));
        return PeriodWindow(
            'R$days:$day', type, start, day.addDays(1), timezone);
    }
  }

  /// 某月的开账日；该月天数不足 `startDay` 时取该月最后一天。每个周期的结束日
  /// 就是下个月的开账日，因此周期首尾相接、不重叠也没有空隙。
  LocalDate _cycleStart(int monthIndex) {
    final y = monthIndex ~/ 12;
    final m = monthIndex % 12 + 1;
    final last = LocalDate.daysInMonth(y, m);
    return LocalDate(y, m, startDay! <= last ? startDay! : last);
  }

  LocalDate _dateFromKey(String key, String path) {
    RuleError bad(String example) =>
        RuleError('E_PERIOD', '期间键「$key」格式不正确，$type 的期间键形如 $example',
            path: path);
    switch (type) {
      case 'calendar_month':
        final m = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(key);
        final date = m == null ? null : LocalDate.tryParse('$key-01');
        if (date == null) throw bad('2026-11');
        return date;
      case 'calendar_quarter':
        final m = RegExp(r'^(\d{4})-Q([1-4])$').firstMatch(key);
        if (m == null) throw bad('2026-Q4');
        return LocalDate(
            int.parse(m.group(1)!), (int.parse(m.group(2)!) - 1) * 3 + 1, 1);
      case 'calendar_week':
      case 'fixed_cycle':
        final prefix = type == 'calendar_week' ? 'W' : 'C';
        final date = key.startsWith(prefix)
            ? LocalDate.tryParse(key.substring(1))
            : null;
        if (date == null) throw bad('${prefix}2026-11-02');
        return date;
      default:
        final m = RegExp(r'^R(\d+):(.+)$').firstMatch(key);
        final date = m == null ? null : LocalDate.tryParse(m.group(2)!);
        if (m == null || date == null || int.parse(m.group(1)!) != days) {
          throw bad('R$days:2026-11-15');
        }
        return date;
    }
  }

  Map<String, Object?> toJson() => {
        'type': type,
        'timezone': timezone,
        if (closeDelayDays != null) 'closeDelayDays': closeDelayDays,
        if (weekStart != null) 'weekStart': weekdayNames[weekStart! - 1],
        if (startDay != null) 'startDay': startDay,
        if (days != null) 'days': days,
      };
}
