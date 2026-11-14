import 'package:teacher_time_manager/core/result/app_exception.dart';

DateTime parseDateOnly(String value) {
  final parts = value.split('-').map(int.parse).toList();
  return DateTime(parts[0], parts[1], parts[2]);
}

DateTime addCalendarDays(DateTime date, int days) {
  return DateTime(date.year, date.month, date.day + days);
}

int calendarDaysBetween(DateTime start, DateTime end) {
  final startUtc = DateTime.utc(start.year, start.month, start.day);
  final endUtc = DateTime.utc(end.year, end.month, end.day);
  return endUtc.difference(startUtc).inDays;
}

String toLocalDateString(DateTime date) {
  final local = date.isUtc ? date.toLocal() : date;
  final month = local.month.toString().padLeft(2, '0');
  final day = local.day.toString().padLeft(2, '0');
  return '${local.year}-$month-$day';
}

DateTime? tryParseDateTime(String? iso) {
  if (iso == null || iso.trim().isEmpty) return null;
  return DateTime.tryParse(iso.trim());
}

DateTime parseTimeOnDate(DateTime date, String time) {
  final parts = time.split(':').map((part) => int.tryParse(part) ?? 0).toList();
  final hour = parts.isNotEmpty ? parts[0] : 0;
  final minute = parts.length > 1 ? parts[1] : 0;
  return DateTime(date.year, date.month, date.day, hour, minute);
}

String toUtcIso(DateTime date) => date.toUtc().toIso8601String();

String formatHm(DateTime date) {
  final local = date.isUtc ? date.toLocal() : date;
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

List<String> datesInInclusiveRange(String from, String to) {
  var start = parseDateOnly(from);
  var end = parseDateOnly(to);
  if (start.isAfter(end)) {
    final swap = start;
    start = end;
    end = swap;
  }
  final dates = <String>[];
  for (var cursor = start;
      !cursor.isAfter(end);
      cursor = addCalendarDays(cursor, 1)) {
    dates.add(toLocalDateString(cursor));
  }
  return dates;
}

String formatChineseDate(String dateOnly) {
  final parts = dateOnly.split('-');
  if (parts.length != 3) return dateOnly;
  return '${parts[0]}年${int.parse(parts[1])}月${int.parse(parts[2])}日';
}

String formatAgendaTime(String iso) {
  final date = DateTime.tryParse(iso);
  if (date == null) return iso;
  return formatHm(date);
}

/// 空串、格式不对或日历上不存在的日期（如 2 月 30 日）均视为不合法。
String? dateOnlyError(String raw, {bool allowEmpty = false}) {
  final text = raw.trim();
  if (text.isEmpty) return allowEmpty ? null : '请填写日期';
  final match = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(text);
  if (match == null) return '日期须为年-月-日';
  final year = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  if (year < 2020 || year > 2100) return '年份须在 2020–2100';
  if (month < 1 || month > 12) return '月份须为 1–12';
  final date = DateTime(year, month, day);
  if (date.year != year || date.month != month || date.day != day) {
    return '日期不存在';
  }
  return null;
}

String requireValidDateOnly(String raw, {bool allowEmpty = false}) {
  final error = dateOnlyError(raw, allowEmpty: allowEmpty);
  if (error != null) throw AppException(error);
  final text = raw.trim();
  if (text.isEmpty) return '';
  final parts = text.split('-').map(int.parse).toList();
  return toLocalDateString(DateTime(parts[0], parts[1], parts[2]));
}

int durationMinutesFromRange(String startIso, String endIso) {
  final start = DateTime.tryParse(startIso);
  final end = DateTime.tryParse(endIso);
  if (start == null || end == null) return 0;
  return (end.difference(start).inSeconds / 60).round().clamp(0, 24 * 60);
}

/// 课后反馈「上课时间」：2026年8月19日 10:00–11:00
String formatLessonFeedbackClassTime({
  required String scheduledAt,
  String? actualStart,
  String? actualEnd,
  int? durationMinutes,
}) {
  final start = DateTime.tryParse(actualStart ?? scheduledAt)?.toLocal();
  if (start == null) return '';
  DateTime? end = DateTime.tryParse(actualEnd ?? '')?.toLocal();
  if (end == null && durationMinutes != null && durationMinutes > 0) {
    end = start.add(Duration(minutes: durationMinutes));
  }
  final date = '${start.year}年${start.month}月${start.day}日';
  if (end == null) return '$date ${formatHm(start)}';
  return '$date ${formatHm(start)}–${formatHm(end)}';
}
