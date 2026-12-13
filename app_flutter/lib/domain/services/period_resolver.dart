import 'package:teacher_time_manager/domain/models/semester.dart';
import 'package:teacher_time_manager/domain/models/stats.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/teaching_week.dart';

({DateTime start, DateTime end}) dayBounds(DateTime anchor) {
  final start = DateTime(anchor.year, anchor.month, anchor.day);
  return (start: start, end: addCalendarDays(start, 1));
}

({DateTime start, DateTime end}) monthBounds(DateTime anchor) {
  final start = DateTime(anchor.year, anchor.month, 1);
  return (start: start, end: DateTime(anchor.year, anchor.month + 1, 1));
}

({DateTime start, DateTime end}) isoWeekBounds(DateTime anchor) {
  final dayStart = DateTime(anchor.year, anchor.month, anchor.day);
  final start = addCalendarDays(dayStart, -(dayStart.weekday - 1));
  return (start: start, end: addCalendarDays(start, 7));
}

({DateTime start, DateTime end})? teachingWeekBounds(
  DateTime anchor,
  Semester? semester,
) {
  if (semester == null) return null;
  final week = computeTeachingWeek(anchor, semester);
  if (week == null || week < 1) return null;
  final week1Start = parseDateOnly(semester.week1StartDate);
  final start = addCalendarDays(week1Start, (week - 1) * 7);
  return (start: start, end: addCalendarDays(start, 7));
}

/// R-001～R-004：解析统计周期（end 为开区间）。使用设备本地日历日，与其它 Flutter 模块一致。
ResolvedPeriodBounds resolvePeriodBounds({
  required StatsPeriod period,
  Semester? semester,
}) {
  final anchor = period.anchor;
  late final DateTime start;
  late final DateTime end;

  switch (period.kind) {
    case StatsPeriodKind.day:
      final bounds = dayBounds(anchor);
      start = bounds.start;
      end = bounds.end;
    case StatsPeriodKind.week:
      if (!period.useTeachingWeek) {
        final bounds = isoWeekBounds(anchor);
        start = bounds.start;
        end = bounds.end;
      } else {
        final teaching = teachingWeekBounds(anchor, semester);
        final bounds = teaching ?? isoWeekBounds(anchor);
        start = bounds.start;
        end = bounds.end;
      }
    case StatsPeriodKind.month:
      final bounds = monthBounds(anchor);
      start = bounds.start;
      end = bounds.end;
    case StatsPeriodKind.semester:
      if (semester == null) {
        start = DateTime(anchor.year, anchor.month, anchor.day);
        end = start;
      } else {
        start = parseDateOnly(semester.startDate);
        end = addCalendarDays(parseDateOnly(semester.endDate), 1);
      }
    case StatsPeriodKind.year:
      start = DateTime(anchor.year, 1, 1);
      end = DateTime(anchor.year + 1, 1, 1);
    case StatsPeriodKind.all:
      start = DateTime(1970, 1, 1);
      end = addCalendarDays(
        DateTime(anchor.year, anchor.month, anchor.day),
        1,
      );
  }

  return ResolvedPeriodBounds(kind: period.kind, start: start, end: end);
}

int periodDayCount(ResolvedPeriodBounds bounds) {
  final minutes = bounds.end.difference(bounds.start).inMinutes;
  final days = (minutes / (24 * 60)).ceil();
  return days < 1 ? 1 : days;
}
