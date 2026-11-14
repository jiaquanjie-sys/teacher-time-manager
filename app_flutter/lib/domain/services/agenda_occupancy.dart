import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/services/trial_helpers.dart';
import 'package:teacher_time_manager/domain/models/custom_task.dart';
import 'package:teacher_time_manager/domain/models/school_schedule.dart';
import 'package:teacher_time_manager/domain/models/semester.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/entry_date_time.dart';
import 'package:teacher_time_manager/domain/services/occurrence_helpers.dart';
import 'package:teacher_time_manager/domain/services/schedule_occurrences.dart';

/// 周视图实际占用的一段时间（已 skip 的课次不会进入此列表）。
class AgendaBusyInterval {
  const AgendaBusyInterval({
    required this.start,
    required this.end,
    required this.label,
  });

  final DateTime start;
  final DateTime end;
  final String label;
}

/// 收集与周视图一致的忙碌时段：学校课 + 未取消的辅导课次 + 未跳过的自定义任务。
List<AgendaBusyInterval> collectAgendaBusyIntervals({
  required DateTime rangeStart,
  required DateTime rangeEnd,
  Semester? semester,
  List<ScheduleEntryWithCourse> schoolEntries = const [],
  List<TutoringSchedule> tutoringSchedules = const [],
  List<TutoringSession> sessions = const [],
  List<CustomTask> customTasks = const [],
  List<TutoringClass> tutoringClasses = const [],
  String? excludeScheduleId,
  List<AgendaBlock> schoolOverrides = const [],
  Set<String> hiddenSchoolKeys = const {},
}) {
  final busy = <AgendaBusyInterval>[];
  final classById = {for (final item in tutoringClasses) item.id: item};

  if (semester != null) {
    for (final entry in schoolEntries) {
      if (entry.isCancelled) continue;
      final start = entryStartAt(
        semester,
        teachingWeek: entry.teachingWeek,
        dayOfWeek: entry.dayOfWeek,
        startTime: entry.startTime,
      );
      final end = entryEndAt(
        semester,
        teachingWeek: entry.teachingWeek,
        dayOfWeek: entry.dayOfWeek,
        endTime: entry.endTime,
      );
      if (hiddenSchoolKeys.contains(
          'school:${entry.id}|${start.toUtc().toIso8601String()}')) continue;
      if (!end.isAfter(rangeStart) || !start.isBefore(rangeEnd)) continue;
      final place = [
        if (entry.className.isNotEmpty) entry.className,
        if (entry.location.isNotEmpty) entry.location,
      ].join(' · ');
      busy.add(
        AgendaBusyInterval(
          start: start,
          end: end,
          label: place.isEmpty
              ? '学校课「${entry.courseName}」'
              : '学校课「${entry.courseName}」· $place',
        ),
      );
    }
  }

  void add(DateTime start, DateTime end, String label) {
    if (end.isAfter(start) &&
        end.isAfter(rangeStart) &&
        start.isBefore(rangeEnd)) {
      busy.add(AgendaBusyInterval(
          start: start.toLocal(), end: end.toLocal(), label: label));
    }
  }

  for (final block in schoolOverrides) {
    add(DateTime.parse(block.start), DateTime.parse(block.end),
        '学校课 ${block.title}');
  }
  final seen = <String>{};
  final occurrences = expandSchedulesInRange([
    for (final s in tutoringSchedules)
      if (s.id != excludeScheduleId) s
  ], start: rangeStart, end: rangeEnd);
  for (final occ in occurrences) {
    final klass = classById[occ.schedule.classId];
    if (klass != null && !klass.isActive) continue;
    if (isOccurrenceSkipped(
            sessions, occ.occurrenceKey, occ.schedule.id, occ.dateOnly) ||
        isOccurrenceRelocated(sessions, occ.schedule.id, occ.dateOnly))
      continue;
    final session = resolveOccurrenceSession(
        sessions, occ.occurrenceKey, occ.schedule.id, occ.dateOnly);
    final range = session == null
        ? (start: occ.start.toIso8601String(), end: occ.end.toIso8601String())
        : occurrenceTimeRange(
            session, occ.start.toIso8601String(), occ.end.toIso8601String());
    if (session != null) seen.add(session.id);
    add(DateTime.parse(range.start), DateTime.parse(range.end),
        '辅导 ${klass?.name ?? occ.schedule.classId}');
  }
  for (final session in sessions) {
    if (seen.contains(session.id) ||
        session.status == TutoringSessionStatus.cancelled ||
        (excludeScheduleId != null &&
            sessionBelongsToScheduleOccurrence(session, excludeScheduleId)) ||
        isConversionRewardSession(
            lessonType: lessonTypeToSql(session.lessonType),
            notes: session.notes)) continue;
    final klass = classById[session.classId];
    if (klass != null && !klass.isActive) continue;
    final start = DateTime.tryParse(session.actualStart ?? session.scheduledAt);
    if (start == null) continue;
    final end = DateTime.tryParse(session.actualEnd ?? '') ??
        start.add(Duration(minutes: session.durationMinutes ?? 60));
    add(start, end, '辅导 ${klass?.name ?? session.classId}');
  }

  for (final task in customTasks) {
    if (task.status == CustomTaskStatus.skipped) continue;
    final start = DateTime.tryParse(task.scheduledAt)?.toLocal();
    if (start == null) continue;
    final minutes = task.durationMinutes <= 0 ? 60 : task.durationMinutes;
    final end = start.add(Duration(minutes: minutes));
    if (!end.isAfter(rangeStart) || !start.isBefore(rangeEnd)) continue;
    final title =
        task.title.trim().isEmpty ? task.typeLabel.trim() : task.title.trim();
    busy.add(
      AgendaBusyInterval(
        start: start,
        end: end,
        label: '自定义任务「${title.isEmpty ? '未命名' : title}」',
      ),
    );
  }

  busy.sort((a, b) => a.start.compareTo(b.start));
  return busy;
}
