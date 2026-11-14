import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/services/agenda_occupancy.dart';
export 'package:teacher_time_manager/domain/services/agenda_occupancy.dart';
import 'package:teacher_time_manager/domain/models/custom_task.dart';
import 'package:teacher_time_manager/domain/models/school_schedule.dart';
import 'package:teacher_time_manager/domain/models/semester.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/schedule_conflict.dart';
import 'package:teacher_time_manager/domain/services/schedule_occurrences.dart';
import 'package:teacher_time_manager/domain/services/semester_calendar.dart';

ConflictResult checkAgainstAgendaBusy({
  required DateTime proposedStart,
  required DateTime proposedEnd,
  required List<AgendaBusyInterval> busy,
}) {
  final proposedStartMs = proposedStart.millisecondsSinceEpoch;
  final proposedEndMs = proposedEnd.millisecondsSinceEpoch;
  var hasHardConflict = false;
  var hasSoftConflict = false;
  final messages = <String>[];

  for (final item in busy) {
    final result = checkIntervalConflict(
      proposedStartMs: proposedStartMs,
      proposedEndMs: proposedEndMs,
      entryStartMs: item.start.millisecondsSinceEpoch,
      entryEndMs: item.end.millisecondsSinceEpoch,
    );
    final y = item.start.year.toString().padLeft(4, '0');
    final m = item.start.month.toString().padLeft(2, '0');
    final d = item.start.day.toString().padLeft(2, '0');
    final weekday = dayOfWeekLabel(jsDateToDayOfWeek(item.start));
    final startHm =
        '${item.start.hour.toString().padLeft(2, '0')}:${item.start.minute.toString().padLeft(2, '0')}';
    final endHm =
        '${item.end.hour.toString().padLeft(2, '0')}:${item.end.minute.toString().padLeft(2, '0')}';
    final when = '$y-$m-$d $weekday $startHm–$endHm';
    if (result.hard) {
      hasHardConflict = true;
      messages.add('与${item.label}（$when）时间重叠');
    } else if (result.soft) {
      hasSoftConflict = true;
      messages.add('与${item.label}（$when）间隔不足 15 分钟');
    }
  }

  return ConflictResult(
    hasHardConflict: hasHardConflict,
    hasSoftConflict: hasSoftConflict,
    message: messages.isEmpty ? null : messages.join('；'),
  );
}

/// 将拟保存的排课展开为课次，再与周视图实际忙碌时段做冲突检测。
ConflictResult checkProposedScheduleAgainstAgenda({
  required String effectiveFrom,
  required int dayOfWeek,
  required String startTime,
  required String endTime,
  required TutoringRecurrence recurrence,
  List<String> selectedDates = const [],
  String? effectiveTo,
  required Semester? semester,
  required List<ScheduleEntryWithCourse> schoolEntries,
  required List<TutoringSchedule> tutoringSchedules,
  required List<TutoringSession> sessions,
  required List<CustomTask> customTasks,
  required List<TutoringClass> tutoringClasses,
  String? excludeScheduleId,
  List<AgendaBlock> schoolOverrides = const [],
  Set<String> hiddenSchoolKeys = const {},
  int horizonWeeks = 20,
}) {
  final proposed = _proposedOccurrences(
    effectiveFrom: effectiveFrom,
    dayOfWeek: dayOfWeek,
    startTime: startTime,
    endTime: endTime,
    recurrence: recurrence,
    selectedDates: selectedDates,
    effectiveTo: effectiveTo,
    horizonWeeks: horizonWeeks,
  );
  if (proposed.isEmpty) return ConflictResult.none;

  final rangeStart = proposed.first.$1;
  final rangeEnd = proposed.last.$2;
  final busy = collectAgendaBusyIntervals(
    rangeStart: rangeStart,
    rangeEnd: rangeEnd,
    semester: semester,
    schoolEntries: schoolEntries,
    schoolOverrides: schoolOverrides,
    hiddenSchoolKeys: hiddenSchoolKeys,
    tutoringSchedules: tutoringSchedules,
    sessions: sessions,
    customTasks: customTasks,
    tutoringClasses: tutoringClasses,
    excludeScheduleId: excludeScheduleId,
  );

  var merged = ConflictResult.none;
  for (final item in proposed) {
    merged = mergeConflictResults(
      merged,
      checkAgainstAgendaBusy(
        proposedStart: item.$1,
        proposedEnd: item.$2,
        busy: busy,
      ),
    );
  }
  return merged;
}

List<(DateTime, DateTime)> _proposedOccurrences({
  required String effectiveFrom,
  required int dayOfWeek,
  required String startTime,
  required String endTime,
  required TutoringRecurrence recurrence,
  required List<String> selectedDates,
  String? effectiveTo,
  required int horizonWeeks,
}) {
  final temp = TutoringSchedule(
    id: '__proposed__',
    classId: '',
    dayOfWeek: dayOfWeek,
    startTime: startTime,
    endTime: endTime,
    effectiveFrom: effectiveFrom,
    effectiveTo: effectiveTo,
    recurrence: recurrence,
    selectedDates: selectedDates,
  );

  DateTime rangeStart;
  DateTime rangeEnd;
  switch (recurrence) {
    case TutoringRecurrence.dates:
      final dates = [...selectedDates]..sort();
      if (dates.isEmpty) return const [];
      rangeStart = parseDateOnly(dates.first);
      rangeEnd = addCalendarDays(parseDateOnly(dates.last), 1);
    case TutoringRecurrence.once:
      final date = firstMatchingDateOnOrAfter(effectiveFrom, dayOfWeek);
      rangeStart = parseDateOnly(date);
      rangeEnd = addCalendarDays(rangeStart, 1);
    case TutoringRecurrence.weekly:
    case TutoringRecurrence.biweekly:
      rangeStart = parseDateOnly(effectiveFrom);
      final to = effectiveTo?.trim() ?? '';
      rangeEnd = to.isEmpty
          ? addCalendarDays(rangeStart, horizonWeeks * 7)
          : addCalendarDays(parseDateOnly(to), 1);
  }

  return [
    for (final occ in expandSchedulesInRange(
      [temp],
      start: rangeStart,
      end: rangeEnd,
    ))
      (occ.start, occ.end),
  ];
}
