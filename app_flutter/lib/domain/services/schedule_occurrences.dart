import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';
import 'package:teacher_time_manager/domain/services/occurrence_helpers.dart';
import 'package:teacher_time_manager/domain/services/semester_calendar.dart';

String firstMatchingDateOnOrAfter(String effectiveFrom, int dayOfWeek) {
  var cursor = parseDateOnly(effectiveFrom);
  while (jsDateToDayOfWeek(cursor) != dayOfWeek) {
    cursor = addCalendarDays(cursor, 1);
  }
  return toLocalDateString(cursor);
}

/// 辅导排课首次 occurrence 的开始时刻（用于 T-003 学校课冲突检测）。
DateTime firstOccurrenceStart({
  required String effectiveFrom,
  required int dayOfWeek,
  required String startTime,
  TutoringRecurrence recurrence = TutoringRecurrence.weekly,
  List<String> selectedDates = const [],
}) {
  if (recurrence == TutoringRecurrence.dates) {
    final dates = [...selectedDates]..sort();
    final firstDate = dates.isEmpty ? effectiveFrom : dates.first;
    return parseTimeOnDate(parseDateOnly(firstDate), startTime);
  }
  final dateOnly = firstMatchingDateOnOrAfter(effectiveFrom, dayOfWeek);
  return parseTimeOnDate(parseDateOnly(dateOnly), startTime);
}

bool matchesRecurrence(TutoringSchedule schedule, String dateOnly) {
  if (schedule.recurrence == TutoringRecurrence.dates) {
    return schedule.selectedDates.contains(dateOnly);
  }
  if (dateOnly.compareTo(schedule.effectiveFrom) < 0) {
    return false;
  }
  final effectiveTo = schedule.effectiveTo;
  if (effectiveTo != null &&
      effectiveTo.isNotEmpty &&
      dateOnly.compareTo(effectiveTo) > 0) {
    return false;
  }
  final date = parseDateOnly(dateOnly);
  if (jsDateToDayOfWeek(date) != schedule.dayOfWeek) {
    return false;
  }
  switch (schedule.recurrence) {
    case TutoringRecurrence.weekly:
      return true;
    case TutoringRecurrence.biweekly:
      final first = firstMatchingDateOnOrAfter(
        schedule.effectiveFrom,
        schedule.dayOfWeek,
      );
      final weeks = calendarDaysBetween(parseDateOnly(first), date) ~/ 7;
      return weeks % 2 == 0;
    case TutoringRecurrence.once:
      return dateOnly ==
          firstMatchingDateOnOrAfter(
              schedule.effectiveFrom, schedule.dayOfWeek);
    case TutoringRecurrence.dates:
      return schedule.selectedDates.contains(dateOnly);
  }
}

List<ScheduleOccurrence> expandSchedulesInRange(
  List<TutoringSchedule> schedules, {
  required DateTime start,
  required DateTime end,
}) {
  final results = <ScheduleOccurrence>[];
  final cursorStart = parseDateOnly(toLocalDateString(start));
  final cursorEnd = parseDateOnly(toLocalDateString(end));

  for (var cursor = cursorStart;
      !cursor.isAfter(cursorEnd);
      cursor = addCalendarDays(cursor, 1)) {
    final dateOnly = toLocalDateString(cursor);
    for (final schedule in schedules) {
      if (!matchesRecurrence(schedule, dateOnly)) continue;
      final occStart = parseTimeOnDate(cursor, schedule.startTime);
      final occEnd = parseTimeOnDate(cursor, schedule.endTime);
      if (!occEnd.isAfter(start) || !occStart.isBefore(end)) continue;
      results.add(
        ScheduleOccurrence(
          schedule: schedule,
          dateOnly: dateOnly,
          start: occStart,
          end: occEnd,
          occurrenceKey: buildOccurrenceKey(schedule.id, dateOnly),
        ),
      );
    }
  }

  results.sort((left, right) => left.start.compareTo(right.start));
  return results;
}

/// 展开该排课模板的全部课次日期。长期周期（无截止日期）返回 `null`，表示仍有未发生课次。
List<String>? occurrenceDatesOf(TutoringSchedule schedule) {
  switch (schedule.recurrence) {
    case TutoringRecurrence.dates:
      return [...schedule.selectedDates]..sort();
    case TutoringRecurrence.once:
      return [
        firstMatchingDateOnOrAfter(schedule.effectiveFrom, schedule.dayOfWeek),
      ];
    case TutoringRecurrence.weekly:
    case TutoringRecurrence.biweekly:
      final to = schedule.effectiveTo?.trim() ?? '';
      if (to.isEmpty) return null;
      final dates = <String>[];
      var cursor = parseDateOnly(schedule.effectiveFrom);
      final end = parseDateOnly(to);
      while (!cursor.isAfter(end)) {
        final dateOnly = toLocalDateString(cursor);
        if (matchesRecurrence(schedule, dateOnly)) dates.add(dateOnly);
        cursor = addCalendarDays(cursor, 1);
      }
      return dates;
  }
}

/// 该排课已无「未记课」课次：全部课次已完成或已取消，可归入历史。
bool isScheduleFullyRecorded(
  TutoringSchedule schedule,
  List<TutoringSession> sessions,
) {
  final dates = occurrenceDatesOf(schedule);
  if (dates == null || dates.isEmpty) return false;
  for (final date in dates) {
    final key = buildOccurrenceKey(schedule.id, date);
    final completed = isOccurrenceCompleted(sessions, key, schedule.id, date);
    final skipped = isOccurrenceSkipped(sessions, key, schedule.id, date);
    if (!completed && !skipped) return false;
  }
  return true;
}
