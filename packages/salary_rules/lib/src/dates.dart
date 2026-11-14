import 'errors.dart';

/// 不含时区的本地日期（公历）。引擎不内置时区数据库：课次的本地日期由
/// 框架在记课时按当时的 IANA 时区冻结后传入，引擎只做纯日历运算。
class LocalDate implements Comparable<LocalDate> {
  const LocalDate(this.year, this.month, this.day);

  final int year;
  final int month;
  final int day;

  static final RegExp _pattern = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

  static LocalDate? tryParse(String text) {
    final m = _pattern.firstMatch(text);
    if (m == null) return null;
    final y = int.parse(m.group(1)!);
    final mo = int.parse(m.group(2)!);
    final d = int.parse(m.group(3)!);
    if (y < 1900 || y > 9999 || mo < 1 || mo > 12) return null;
    if (d < 1 || d > daysInMonth(y, mo)) return null;
    return LocalDate(y, mo, d);
  }

  static LocalDate parse(String text, String path, [String what = '日期']) {
    final value = tryParse(text);
    if (value == null) {
      throw RuleError('E_DATE', '$what「$text」不是有效的 YYYY-MM-DD 日期', path: path);
    }
    return value;
  }

  static bool isLeapYear(int y) => (y % 4 == 0 && y % 100 != 0) || y % 400 == 0;

  static int daysInMonth(int y, int m) {
    const days = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
    return m == 2 && isLeapYear(y) ? 29 : days[m - 1];
  }

  /// 自 1970-01-01 起的天数（Howard Hinnant 的 days_from_civil）。
  int get epochDay {
    final y = month <= 2 ? year - 1 : year;
    final era = (y >= 0 ? y : y - 399) ~/ 400;
    final yoe = y - era * 400;
    final mp = (month + 9) % 12;
    final doy = (153 * mp + 2) ~/ 5 + day - 1;
    final doe = yoe * 365 + yoe ~/ 4 - yoe ~/ 100 + doy;
    return era * 146097 + doe - 719468;
  }

  static LocalDate fromEpochDay(int days) {
    final z = days + 719468;
    final era = (z >= 0 ? z : z - 146096) ~/ 146097;
    final doe = z - era * 146097;
    final yoe = (doe - doe ~/ 1460 + doe ~/ 36524 - doe ~/ 146096) ~/ 365;
    final doy = doe - (365 * yoe + yoe ~/ 4 - yoe ~/ 100);
    final mp = (5 * doy + 2) ~/ 153;
    final d = doy - (153 * mp + 2) ~/ 5 + 1;
    final m = mp < 10 ? mp + 3 : mp - 9;
    final y = yoe + era * 400 + (m <= 2 ? 1 : 0);
    return LocalDate(y, m, d);
  }

  LocalDate addDays(int days) => fromEpochDay(epochDay + days);

  LocalDate addMonths(int months) {
    final index = year * 12 + (month - 1) + months;
    final y = index ~/ 12;
    final m = index % 12 + 1;
    final d = day <= daysInMonth(y, m) ? day : daysInMonth(y, m);
    return LocalDate(y, m, d);
  }

  /// ISO 星期：1 = 星期一 … 7 = 星期日。
  int get isoWeekday => (epochDay + 3) % 7 + 1;

  @override
  int compareTo(LocalDate other) => epochDay.compareTo(other.epochDay);

  bool operator <(LocalDate other) => compareTo(other) < 0;
  bool operator >=(LocalDate other) => compareTo(other) >= 0;

  @override
  bool operator ==(Object other) =>
      other is LocalDate &&
      other.year == year &&
      other.month == month &&
      other.day == day;

  @override
  int get hashCode => Object.hash(year, month, day);

  @override
  String toString() => '${year.toString().padLeft(4, '0')}-'
      '${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
}

/// UTC 时刻，只接受 `YYYY-MM-DDTHH:MM:SS(.f{1,9})?Z`。
class UtcInstant implements Comparable<UtcInstant> {
  const UtcInstant(this.epochSecond, this.nanos, this.text);

  final int epochSecond;
  final int nanos;
  final String text;

  static final RegExp _pattern =
      RegExp(r'^(\d{4}-\d{2}-\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.(\d{1,9}))?Z$');

  static UtcInstant parse(String text, String path) {
    final m = _pattern.firstMatch(text);
    final date = m == null ? null : LocalDate.tryParse(m.group(1)!);
    if (m == null || date == null) {
      throw RuleError('E_DATE', 'UTC 时间「$text」格式不正确，应为 2026-11-01T02:00:00Z 形式',
          path: path);
    }
    final hh = int.parse(m.group(2)!);
    final mm = int.parse(m.group(3)!);
    final ss = int.parse(m.group(4)!);
    if (hh > 23 || mm > 59 || ss > 59) {
      throw RuleError('E_DATE', 'UTC 时间「$text」的时分秒无效', path: path);
    }
    final fraction = m.group(5) ?? '';
    final nanos = fraction.isEmpty ? 0 : int.parse(fraction.padRight(9, '0'));
    return UtcInstant(
        date.epochDay * 86400 + hh * 3600 + mm * 60 + ss, nanos, text);
  }

  @override
  int compareTo(UtcInstant other) {
    final bySecond = epochSecond.compareTo(other.epochSecond);
    return bySecond != 0 ? bySecond : nanos.compareTo(other.nanos);
  }
}

/// 全序计价键：业务发生 UTC 时间、来源逻辑时钟、稳定 UUID（D30）。
class PricingKey implements Comparable<PricingKey> {
  const PricingKey(this.utc, this.clock, this.id);

  final UtcInstant utc;
  final int clock;
  final String id;

  @override
  int compareTo(PricingKey other) {
    final byTime = utc.compareTo(other.utc);
    if (byTime != 0) return byTime;
    final byClock = clock.compareTo(other.clock);
    if (byClock != 0) return byClock;
    return id.compareTo(other.id);
  }

  Map<String, Object?> toJson() => {'utc': utc.text, 'clock': clock, 'id': id};
}

final RegExp localTimePattern = RegExp(r'^([01]\d|2[0-3]):[0-5]\d$');

final RegExp ianaZonePattern =
    RegExp(r'^(UTC|[A-Za-z]+(?:/[A-Za-z0-9_+\-]+){1,2})$');
