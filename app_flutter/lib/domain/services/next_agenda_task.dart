import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/models/custom_task.dart';
import 'package:teacher_time_manager/domain/models/school_schedule.dart';
import 'package:teacher_time_manager/domain/models/semester.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';
import 'package:teacher_time_manager/domain/services/occurrence_helpers.dart';
import 'package:teacher_time_manager/domain/services/trial_helpers.dart';
import 'package:teacher_time_manager/domain/services/week_agenda_aggregator.dart';

class NextAgendaSnapshot {
  const NextAgendaSnapshot({
    required this.semester,
    required this.schoolEntriesByWeek,
    required this.tutoringBlocks,
    required this.classes,
    required this.schedules,
    required this.sessions,
    required this.customTasks,
    this.schoolOverrides = const [],
    this.hiddenSchoolKeys = const {},
  });

  final Semester? semester;
  final Map<int, List<ScheduleEntryWithCourse>> schoolEntriesByWeek;
  final List<TimeBlock> tutoringBlocks;
  final List<TutoringClass> classes;
  final List<TutoringSchedule> schedules;
  final List<TutoringSession> sessions;
  final List<CustomTask> customTasks;
  final List<AgendaBlock> schoolOverrides;
  final Set<String> hiddenSchoolKeys;
}

class _Candidate {
  const _Candidate({
    required this.kind,
    required this.title,
    this.subtitle,
    required this.startAt,
    required this.endAt,
  });

  final NextAgendaTaskKind kind;
  final String title;
  final String? subtitle;
  final String startAt;
  final String endAt;
}

int _minutesUntil(DateTime from, String startAt) {
  final start = DateTime.tryParse(startAt);
  if (start == null) return 0;
  final delta = start.difference(from).inMinutes;
  return delta < 0 ? 0 : delta;
}

bool _inProgress(DateTime now, String startAt, String endAt) {
  final start = DateTime.tryParse(startAt);
  final end = DateTime.tryParse(endAt);
  if (start == null || end == null) return false;
  return !start.isAfter(now) && now.isBefore(end);
}

AgendaTaskFocus buildAgendaTaskFocus({
  required NextAgendaSnapshot snapshot,
  required DateTime now,
}) {
  final candidates = <_Candidate>[];
  final semester = snapshot.semester;
  if (semester != null) {
    final week1Start = parseDateOnly(semester.week1StartDate);
    snapshot.schoolEntriesByWeek.forEach((week, entries) {
      for (final entry in entries) {
        if (entry.isCancelled) continue;
        final calendarDate = addCalendarDays(
          week1Start,
          (week - 1) * 7 + (entry.dayOfWeek - 1),
        );
        final start = parseTimeOnDate(calendarDate, entry.startTime);
        final end = parseTimeOnDate(calendarDate, entry.endTime);
        if (snapshot.hiddenSchoolKeys
            .contains('school:${entry.id}|${start.toUtc().toIso8601String()}'))
          continue;
        candidates.add(
          _Candidate(
            kind: NextAgendaTaskKind.school,
            title: entry.courseName,
            subtitle: [
              if (entry.location.trim().isNotEmpty) entry.location.trim(),
              if (entry.className.trim().isNotEmpty) entry.className.trim(),
            ].join(' · '),
            startAt: start.toUtc().toIso8601String(),
            endAt: end.toUtc().toIso8601String(),
          ),
        );
      }
    });
  }

  for (final block in snapshot.schoolOverrides) {
    candidates.add(_Candidate(
        kind: NextAgendaTaskKind.school,
        title: block.title,
        subtitle: block.meta?.location,
        startAt: block.start,
        endAt: block.end));
  }
  final classById = {for (final item in snapshot.classes) item.id: item};
  final scheduleById = {for (final item in snapshot.schedules) item.id: item};

  for (final session in snapshot.sessions) {
    if (session.lessonType != LessonType.trial ||
        session.status == TutoringSessionStatus.cancelled) {
      continue;
    }
    final startIso = session.actualStart ?? session.scheduledAt;
    final start = DateTime.tryParse(startIso);
    if (start == null) continue;
    final endIso = session.actualEnd ??
        start
            .add(
              Duration(
                minutes: session.durationMinutes ?? trialDurationMinutes,
              ),
            )
            .toUtc()
            .toIso8601String();
    if (!DateTime.parse(endIso).isAfter(now)) continue;
    final studentName = extractTrialStudentName(session.notes);
    candidates.add(
      _Candidate(
        kind: NextAgendaTaskKind.tutoring,
        title: studentName.isEmpty ? '试听课' : studentName,
        subtitle: '试听课',
        startAt: startIso,
        endAt: endIso,
      ),
    );
  }

  final renderedSessionIds = <String>{};
  for (final block in snapshot.tutoringBlocks) {
    final blockStart = DateTime.parse(block.start);
    final occurrenceDate = toLocalDateString(blockStart);
    final occurrenceKey =
        buildOccurrenceKey(block.sourceEntityId, occurrenceDate);
    if (isOccurrenceSkipped(
      snapshot.sessions,
      occurrenceKey,
      block.sourceEntityId,
      occurrenceDate,
    )) {
      continue;
    }
    if (isOccurrenceRelocated(
      snapshot.sessions,
      block.sourceEntityId,
      occurrenceDate,
    )) {
      continue;
    }
    final occurrenceSession = resolveOccurrenceSession(
      snapshot.sessions,
      occurrenceKey,
      block.sourceEntityId,
      occurrenceDate,
    );
    if (occurrenceSession != null) {
      renderedSessionIds.add(occurrenceSession.id);
    }
    if (isOccurrenceCompleted(
      snapshot.sessions,
      occurrenceKey,
      block.sourceEntityId,
      occurrenceDate,
    )) {
      continue;
    }
    final times = occurrenceSession == null
        ? (start: block.start, end: block.end)
        : occurrenceTimeRange(occurrenceSession, block.start, block.end);
    if (!DateTime.parse(times.end).isAfter(now)) continue;
    final schedule = scheduleById[block.sourceEntityId];
    final tutoringClass = schedule == null ? null : classById[schedule.classId];
    candidates.add(
      _Candidate(
        kind: NextAgendaTaskKind.tutoring,
        title: tutoringClass?.name ?? '辅导课',
        subtitle: (tutoringClass?.defaultLocation.isNotEmpty == true)
            ? tutoringClass!.defaultLocation
            : tutoringClass?.subject,
        startAt: times.start,
        endAt: times.end,
      ),
    );
  }

  for (final session in snapshot.sessions) {
    if (renderedSessionIds.contains(session.id) ||
        !isWeekAgendaScheduleSession(session)) {
      continue;
    }
    if (session.status != TutoringSessionStatus.completed &&
        hasCompletedSiblingSession(snapshot.sessions, session)) {
      continue;
    }
    final start = DateTime.tryParse(session.actualStart ?? session.scheduledAt);
    if (start == null) continue;
    final fallbackEnd = start.add(
      Duration(minutes: session.durationMinutes ?? 60),
    );
    final times = occurrenceTimeRange(
      session,
      session.scheduledAt,
      fallbackEnd.toUtc().toIso8601String(),
    );
    if (!DateTime.parse(times.end).isAfter(now)) continue;
    final tutoringClass = classById[session.classId];
    candidates.add(
      _Candidate(
        kind: NextAgendaTaskKind.tutoring,
        title: tutoringClass?.name ?? '辅导课',
        subtitle: (tutoringClass?.defaultLocation.isNotEmpty == true)
            ? tutoringClass!.defaultLocation
            : tutoringClass?.subject,
        startAt: times.start,
        endAt: times.end,
      ),
    );
  }

  for (final task in snapshot.customTasks) {
    if (task.status != CustomTaskStatus.planned) continue;
    final start = DateTime.tryParse(task.scheduledAt);
    if (start == null) continue;
    final end = start.add(Duration(minutes: task.durationMinutes));
    if (!end.isAfter(now)) continue;
    final typePrefix = task.typeLabel.trim();
    candidates.add(
      _Candidate(
        kind: NextAgendaTaskKind.custom,
        title: typePrefix.isEmpty ? task.title : '$typePrefix · ${task.title}',
        subtitle: task.notes.isEmpty ? null : task.notes,
        startAt: task.scheduledAt,
        endAt: end.toUtc().toIso8601String(),
      ),
    );
  }

  final inProgress = candidates
      .where((item) => _inProgress(now, item.startAt, item.endAt))
      .toList()
    ..sort((a, b) =>
        DateTime.parse(b.startAt).compareTo(DateTime.parse(a.startAt)));
  final current = inProgress.isEmpty ? null : inProgress.first;
  final upcoming = candidates.where((item) {
    final start = DateTime.tryParse(item.startAt);
    if (start == null || !start.isAfter(now)) return false;
    if (current != null &&
        item.startAt == current.startAt &&
        item.endAt == current.endAt &&
        item.title == current.title) {
      return false;
    }
    return true;
  }).toList()
    ..sort((a, b) =>
        DateTime.parse(a.startAt).compareTo(DateTime.parse(b.startAt)));
  final next = upcoming.isEmpty ? null : upcoming.first;

  NextAgendaTask toTask(_Candidate candidate) {
    return NextAgendaTask(
      kind: candidate.kind,
      title: candidate.title,
      subtitle: candidate.subtitle,
      startAt: candidate.startAt,
      endAt: candidate.endAt,
      minutesUntilStart: _minutesUntil(now, candidate.startAt),
    );
  }

  return AgendaTaskFocus(
    current: current == null ? null : toTask(current),
    next: next == null ? null : toTask(next),
  );
}

const nextTaskKindLabels = {
  NextAgendaTaskKind.school: '学校',
  NextAgendaTaskKind.tutoring: '辅导',
  NextAgendaTaskKind.custom: '任务',
};
