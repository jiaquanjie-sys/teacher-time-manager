import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';
import 'package:teacher_time_manager/domain/services/trial_helpers.dart';

const occurrenceSkipNote = '单次取消';

String sessionActualDate(TutoringSession session) {
  return toLocalDateString(
    DateTime.parse(session.actualStart ?? session.scheduledAt),
  );
}

/// occurrence_key 形如 `scheduleId:YYYY-MM-DD`，取出模板日。
String? occurrenceKeyTemplateDate(String? occurrenceKey) {
  final key = occurrenceKey?.trim() ?? '';
  if (key.isEmpty || !key.contains(':')) return null;
  final date = key.split(':').skip(1).join(':').trim();
  return date.isEmpty ? null : date;
}

/// 调课后仍应保留原模板日 key；仅在没有可用 key 时才按显示日新建。
String resolveOccurrenceKeyToStore({
  required String scheduleId,
  required String displayDate,
  String? preferredKey,
  String? sessionKey,
}) {
  final fromSession = sessionKey?.trim();
  if (fromSession != null && fromSession.isNotEmpty) return fromSession;
  final preferred = preferredKey?.trim();
  if (preferred != null && preferred.isNotEmpty) return preferred;
  return buildOccurrenceKey(scheduleId, displayDate);
}

bool sessionBelongsToScheduleOccurrence(
    TutoringSession session, String scheduleId) {
  return session.linkedScheduleId == scheduleId ||
      (session.occurrenceKey?.startsWith('$scheduleId:') ?? false);
}

bool isOccurrenceSkipped(
  List<TutoringSession> sessions,
  String occurrenceKey,
  String scheduleId,
  String occurrenceDate,
) {
  return sessions.any((session) {
    if (session.status != TutoringSessionStatus.cancelled) return false;
    if (!session.notes.contains(occurrenceSkipNote)) return false;
    return session.occurrenceKey == occurrenceKey ||
        (session.linkedScheduleId == scheduleId &&
            (toLocalDateString(DateTime.parse(session.scheduledAt)) ==
                    occurrenceDate ||
                sessionActualDate(session) == occurrenceDate));
  });
}

bool isOccurrenceRelocated(
  List<TutoringSession> sessions,
  String scheduleId,
  String occurrenceDate,
) {
  final occurrenceKey = buildOccurrenceKey(scheduleId, occurrenceDate);
  // 同 key 多条时优先 completed，避免残留 rescheduled 干扰判断。
  TutoringSession? bound;
  for (final session in sessions) {
    if (session.status == TutoringSessionStatus.completed &&
        session.lessonType == LessonType.regular &&
        session.occurrenceKey == occurrenceKey) {
      bound = session;
      break;
    }
  }
  bound ??= () {
    for (final session in sessions) {
      if (session.status != TutoringSessionStatus.cancelled &&
          session.lessonType == LessonType.regular &&
          session.occurrenceKey == occurrenceKey) {
        return session;
      }
    }
    return null;
  }();
  if (bound != null) {
    return sessionActualDate(bound) != occurrenceDate;
  }

  final occupiedOnTemplateDate = sessions.any(
    (session) =>
        session.status != TutoringSessionStatus.cancelled &&
        session.lessonType == LessonType.regular &&
        sessionBelongsToScheduleOccurrence(session, scheduleId) &&
        sessionActualDate(session) == occurrenceDate,
  );
  if (occupiedOnTemplateDate) {
    return false;
  }

  return sessions.any(
    (session) =>
        session.status != TutoringSessionStatus.cancelled &&
        session.lessonType == LessonType.regular &&
        sessionBelongsToScheduleOccurrence(session, scheduleId) &&
        toLocalDateString(DateTime.parse(session.scheduledAt)) ==
            occurrenceDate &&
        sessionActualDate(session) != occurrenceDate,
  );
}

bool sessionMatchesScheduleOccurrenceDate(
  TutoringSession session,
  String scheduleId,
  String occurrenceDate,
  String occurrenceKey,
) {
  if (session.occurrenceKey == occurrenceKey) return true;
  if (!sessionBelongsToScheduleOccurrence(session, scheduleId)) return false;
  return toLocalDateString(DateTime.parse(session.scheduledAt)) ==
          occurrenceDate ||
      sessionActualDate(session) == occurrenceDate;
}

bool sessionCoversScheduleOccurrence(
  List<TutoringSession> sessions,
  String scheduleId,
  String occurrenceDate,
  String occurrenceKey,
) {
  return sessions.any(
    (session) =>
        session.status != TutoringSessionStatus.cancelled &&
        session.lessonType == LessonType.regular &&
        !isConversionRewardSession(
          lessonType: lessonTypeToSql(session.lessonType),
          notes: session.notes,
        ) &&
        sessionMatchesScheduleOccurrenceDate(
          session,
          scheduleId,
          occurrenceDate,
          occurrenceKey,
        ),
  );
}

/// 同一 occurrence 可能同时残留 rescheduled / scheduled 与 completed。
/// 调课后 key 仍是原模板日、completed 可能按显示日建 key，两边都要对上。
TutoringSession? resolveCompletedSession(
  List<TutoringSession> sessions,
  String occurrenceKey,
  String scheduleId,
  String occurrenceDate,
) {
  for (final session in sessions) {
    if (session.status == TutoringSessionStatus.completed &&
        session.occurrenceKey == occurrenceKey) {
      return session;
    }
  }
  for (final session in sessions) {
    if (session.status != TutoringSessionStatus.completed) continue;
    if (session.linkedScheduleId != scheduleId) continue;
    if (toLocalDateString(DateTime.parse(session.scheduledAt)) ==
            occurrenceDate ||
        sessionActualDate(session) == occurrenceDate) {
      return session;
    }
  }
  return null;
}

bool isOccurrenceCompleted(
  List<TutoringSession> sessions,
  String occurrenceKey,
  String scheduleId,
  String occurrenceDate,
) {
  return resolveCompletedSession(
        sessions,
        occurrenceKey,
        scheduleId,
        occurrenceDate,
      ) !=
      null;
}

/// 未完成课次旁边是否已有完成记录（key 或显示日任一命中）。
bool hasCompletedSiblingSession(
  List<TutoringSession> sessions,
  TutoringSession session,
) {
  if (session.status == TutoringSessionStatus.completed) return false;
  final scheduleId = session.linkedScheduleId;
  if (scheduleId == null || scheduleId.isEmpty) return false;
  final templateDate = occurrenceKeyTemplateDate(session.occurrenceKey) ??
      toLocalDateString(DateTime.parse(session.scheduledAt));
  final key =
      session.occurrenceKey ?? buildOccurrenceKey(scheduleId, templateDate);
  final displayDate = sessionActualDate(session);
  return resolveCompletedSession(sessions, key, scheduleId, templateDate) !=
          null ||
      resolveCompletedSession(sessions, key, scheduleId, displayDate) != null;
}

TutoringSession? resolveOccurrenceSession(
  List<TutoringSession> sessions,
  String occurrenceKey,
  String scheduleId,
  String occurrenceDate,
) {
  final completed = resolveCompletedSession(
    sessions,
    occurrenceKey,
    scheduleId,
    occurrenceDate,
  );
  if (completed != null) return completed;

  for (final session in sessions) {
    if (session.status != TutoringSessionStatus.cancelled &&
        session.occurrenceKey == occurrenceKey) {
      return session;
    }
  }
  for (final session in sessions) {
    if (session.status != TutoringSessionStatus.cancelled &&
        session.linkedScheduleId == scheduleId &&
        (toLocalDateString(DateTime.parse(session.scheduledAt)) ==
                occurrenceDate ||
            sessionActualDate(session) == occurrenceDate)) {
      return session;
    }
  }
  return null;
}

TutoringSession? findPendingSessionOnDisplayDate(
  List<TutoringSession> sessions,
  String scheduleId,
  String displayDate,
) {
  for (final session in sessions) {
    if (session.linkedScheduleId != scheduleId) continue;
    if (session.status != TutoringSessionStatus.scheduled &&
        session.status != TutoringSessionStatus.rescheduled) {
      continue;
    }
    if (session.lessonType != LessonType.regular) continue;
    if (sessionActualDate(session) == displayDate) return session;
  }
  return null;
}

({String start, String end}) occurrenceTimeRange(
  TutoringSession session,
  String fallbackStart,
  String fallbackEnd,
) {
  final startIso = session.actualStart ?? session.scheduledAt;
  final start = DateTime.tryParse(startIso);
  if (start == null) {
    return (start: fallbackStart, end: fallbackEnd);
  }
  if (session.actualEnd != null) {
    final end = DateTime.tryParse(session.actualEnd!);
    if (end != null) {
      return (
        start: start.toUtc().toIso8601String(),
        end: end.toUtc().toIso8601String(),
      );
    }
  }
  final minutes = session.durationMinutes ?? 60;
  return (
    start: start.toUtc().toIso8601String(),
    end: start.add(Duration(minutes: minutes)).toUtc().toIso8601String(),
  );
}
