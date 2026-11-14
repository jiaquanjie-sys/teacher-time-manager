import 'package:teacher_time_manager/domain/models/semester.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';

DateTime entryCalendarDate(
  Semester semester,
  int teachingWeek,
  int dayOfWeek,
) {
  final week1Start = parseDateOnly(semester.week1StartDate);
  final dayOffset = (teachingWeek - 1) * 7 + (dayOfWeek - 1);
  return addCalendarDays(week1Start, dayOffset);
}

DateTime entryStartAt(
  Semester semester, {
  required int teachingWeek,
  required int dayOfWeek,
  required String startTime,
}) {
  final date = entryCalendarDate(semester, teachingWeek, dayOfWeek);
  return parseTimeOnDate(date, startTime);
}

DateTime entryEndAt(
  Semester semester, {
  required int teachingWeek,
  required int dayOfWeek,
  required String endTime,
}) {
  final date = entryCalendarDate(semester, teachingWeek, dayOfWeek);
  return parseTimeOnDate(date, endTime);
}
