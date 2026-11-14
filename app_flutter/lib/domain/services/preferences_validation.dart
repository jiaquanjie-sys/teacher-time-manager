import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/domain/models/user_preferences.dart';

const allowedReminderMinutes = {5, 10, 15, 30, 60, 120};

List<int> parseWorkDays(String workDays) {
  return workDays
      .split(',')
      .map((value) => int.tryParse(value.trim()))
      .whereType<int>()
      .toList();
}

String formatWorkDays(Iterable<int> days) {
  final sorted = [...days]..sort();
  return sorted.join(',');
}

/// JS `Date.getDay()`：0=周日 … 6=周六；Dart `weekday`：1=周一 … 7=周日。
int jsWorkDayFromDateTime(DateTime date) {
  final weekday = date.weekday; // 1..7
  return weekday == 7 ? 0 : weekday;
}

int timeToMinutes(String time) {
  final parts = time.split(':');
  if (parts.length < 2) {
    throw const AppException('时间格式无效', code: 'U-010');
  }
  final hours = int.tryParse(parts[0].trim());
  final minutes = int.tryParse(parts[1].trim());
  if (hours == null || minutes == null) {
    throw const AppException('时间格式无效', code: 'U-010');
  }
  if (hours < 0 || hours > 24 || minutes < 0 || minutes > 59) {
    throw const AppException('时间格式无效', code: 'U-010');
  }
  if (hours == 24 && minutes != 0) {
    throw const AppException('时间格式无效', code: 'U-010');
  }
  return hours * 60 + minutes;
}

/// 作息时间 → 首页课表轴整点（开始向下取整，结束有分钟则向上取整到下一整点）。
({int startHour, int endHour}) resolveAgendaGridHours({
  required String startTime,
  required String endTime,
}) {
  final startMinutes = timeToMinutes(startTime);
  final endMinutes = timeToMinutes(endTime);
  var startHour = (startMinutes ~/ 60).clamp(0, 22);
  final endHour = endMinutes >= 24 * 60
      ? 24
      : (endMinutes % 60 == 0
          ? (endMinutes ~/ 60).clamp(1, 24)
          : ((endMinutes / 60).ceil()).clamp(1, 24));
  var resolvedEnd = endHour;
  if (resolvedEnd - startHour < 4) {
    resolvedEnd = (startHour + 4).clamp(1, 24);
    if (resolvedEnd - startHour < 4) {
      startHour = (resolvedEnd - 4).clamp(0, 22);
    }
  }
  return (startHour: startHour, endHour: resolvedEnd);
}

void validatePreferencesUpdate(
  UserPreferences current,
  UpdatePreferencesInput partial,
) {
  final wakeTime = partial.wakeTime ?? current.wakeTime;
  final sleepTime = partial.sleepTime ?? current.sleepTime;
  final lunchStart = partial.lunchStart ?? current.lunchStart;
  final lunchEnd = partial.lunchEnd ?? current.lunchEnd;
  final workDays = partial.workDays ?? current.workDays;
  final defaultReminderMinutes =
      partial.defaultReminderMinutes ?? current.defaultReminderMinutes;

  if (timeToMinutes(wakeTime) >= timeToMinutes(sleepTime)) {
    throw const AppException('起床时间必须早于睡觉时间', code: 'U-010');
  }

  final wakeMinutes = timeToMinutes(wakeTime);
  final sleepMinutes = timeToMinutes(sleepTime);
  final lunchStartMinutes = timeToMinutes(lunchStart);
  final lunchEndMinutes = timeToMinutes(lunchEnd);

  if (lunchStartMinutes < wakeMinutes ||
      lunchEndMinutes > sleepMinutes ||
      lunchStartMinutes >= lunchEndMinutes) {
    throw const AppException('午休时段不得与起床/睡觉时间冲突', code: 'U-011');
  }

  if (parseWorkDays(workDays).isEmpty) {
    throw const AppException('workDays 至少包含 1 天', code: 'U-012');
  }

  if (!allowedReminderMinutes.contains(defaultReminderMinutes)) {
    throw const AppException(
      'defaultReminderMinutes 必须为 5/10/15/30/60/120 之一',
      code: 'U-020',
    );
  }

  final gridStart = partial.agendaGridStartHour ?? current.agendaGridStartHour;
  final gridEnd = partial.agendaGridEndHour ?? current.agendaGridEndHour;
  if (gridStart < 0 || gridStart > 22) {
    throw const AppException('首页课表开始时间须在 0:00–22:00', code: 'U-030');
  }
  if (gridEnd < 1 || gridEnd > 24) {
    throw const AppException('首页课表结束时间须在 1:00–24:00', code: 'U-031');
  }
  if (gridEnd - gridStart < 4) {
    throw const AppException('首页课表显示时段至少 4 小时', code: 'U-032');
  }
}

class AvailableTimeSlot {
  const AvailableTimeSlot({required this.start, required this.end});

  final DateTime start;
  final DateTime end;
}

DateTime _parseTimeOnDate(DateTime date, String time) {
  final minutes = timeToMinutes(time);
  // 24:00 记为次日 0:00，表示当天结束。
  if (minutes >= 24 * 60) {
    return DateTime(date.year, date.month, date.day + 1);
  }
  return DateTime(date.year, date.month, date.day, minutes ~/ 60, minutes % 60);
}

/// 扣除作息后的可排程时段骨架（供后续排程引擎；对照旧 `computeAvailableTimeSlots`）。
List<AvailableTimeSlot> computeAvailableTimeSlots(
  DateTime date,
  UserPreferences preferences,
) {
  final workDays = parseWorkDays(preferences.workDays);
  if (!workDays.contains(jsWorkDayFromDateTime(date))) {
    return const [];
  }

  final wake = _parseTimeOnDate(date, preferences.wakeTime);
  final lunchStart = _parseTimeOnDate(date, preferences.lunchStart);
  final lunchEnd = _parseTimeOnDate(date, preferences.lunchEnd);
  final sleep = _parseTimeOnDate(date, preferences.sleepTime);

  if (!wake.isBefore(sleep)) {
    return const [];
  }

  final slots = <AvailableTimeSlot>[];
  if (wake.isBefore(lunchStart)) {
    slots.add(AvailableTimeSlot(start: wake, end: lunchStart));
  }
  if (lunchEnd.isBefore(sleep)) {
    slots.add(AvailableTimeSlot(start: lunchEnd, end: sleep));
  }
  return slots.where((slot) => slot.start.isBefore(slot.end)).toList();
}
