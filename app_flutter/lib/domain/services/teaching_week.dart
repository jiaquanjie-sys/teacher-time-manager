import 'package:teacher_time_manager/domain/models/semester.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';

/// U-004～U-006 / 学校课表教学周：与旧 `computeTeachingWeek` 一致。
int? computeTeachingWeek(DateTime date, Semester semester) {
  final dateOnly = toLocalDateString(date);
  if (dateOnly.compareTo(semester.week1StartDate) < 0) {
    return null;
  }
  if (dateOnly.compareTo(semester.endDate) > 0) {
    return null;
  }

  final week1Start = parseDateOnly(semester.week1StartDate);
  final dayOffset = calendarDaysBetween(week1Start, date);
  final week = dayOffset ~/ 7 + 1;
  if (week > semester.totalTeachingWeeks) {
    return semester.totalTeachingWeeks;
  }
  return week;
}
