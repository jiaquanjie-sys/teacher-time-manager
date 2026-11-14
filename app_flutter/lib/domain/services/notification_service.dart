import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/data/repositories/notification_repository.dart';
import 'package:teacher_time_manager/data/repositories/stats_source_repository.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/domain/models/notification.dart';
import 'package:teacher_time_manager/domain/models/school_schedule.dart';
import 'package:teacher_time_manager/domain/models/semester.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/entry_date_time.dart';
import 'package:teacher_time_manager/domain/services/school_schedule_service.dart';

String formatNotificationStartTime(DateTime startAt) {
  final local = startAt.isUtc ? startAt.toLocal() : startAt;
  final hours = local.hour.toString().padLeft(2, '0');
  final minutes = local.minute.toString().padLeft(2, '0');
  return '$hours:$minutes';
}

/// N-011
String buildClassBeforeBody({
  required ScheduleEntryWithCourse entry,
  required DateTime startAt,
  required int leadMinutes,
}) {
  return '${entry.courseName} · ${entry.className} · ${entry.location} · '
      '${formatNotificationStartTime(startAt)}，还有 $leadMinutes 分钟';
}

String buildTutoringBeforeBody({
  required String className,
  required String location,
  required DateTime startAt,
  required int leadMinutes,
}) {
  final place = location.trim().isEmpty ? '—' : location.trim();
  return '辅导 · $className · $place · '
      '${formatNotificationStartTime(startAt)}，还有 $leadMinutes 分钟';
}

String buildStudyBeforeBody({
  required String projectTitle,
  required DateTime startAt,
  required int leadMinutes,
}) {
  return '学习 · $projectTitle · '
      '${formatNotificationStartTime(startAt)}，还有 $leadMinutes 分钟';
}

String buildFitnessBeforeBody({
  required String activityType,
  required DateTime startAt,
  required int leadMinutes,
}) {
  return '运动 · $activityType · '
      '${formatNotificationStartTime(startAt)}，还有 $leadMinutes 分钟';
}

class NotificationMuteController {
  DateTime? _muteUntil;

  void muteAllFor24Hours(DateTime now) {
    _muteUntil = now.add(const Duration(hours: 24));
  }

  bool isGloballyMuted(DateTime now) {
    final until = _muteUntil;
    if (until == null) return false;
    if (!now.isBefore(until)) {
      _muteUntil = null;
      return false;
    }
    return true;
  }

  DateTime? muteExpiresAt(DateTime now) =>
      isGloballyMuted(now) ? _muteUntil : null;
}

class NotificationService {
  NotificationService({
    required this.jobs,
    required this.agenda,
    required this.settings,
    required this.source,
    NotificationMuteController? mute,
  }) : mute = mute ?? NotificationMuteController();

  final NotificationRepository jobs;
  final AgendaRepository agenda;
  final UserSettingsRepository settings;
  final StatsSourceRepository source;
  final NotificationMuteController mute;

  List<NotificationJob> listVisibleJobs({
    required DateTime from,
    required DateTime to,
  }) {
    return jobs
        .listJobs(
            fromIso: from.toUtc().toIso8601String(),
            toIso: to.toUtc().toIso8601String())
        .where((job) => job.status == 'pending' || job.status == 'sent')
        .toList()
      ..sort((a, b) => a.fireAt.compareTo(b.fireAt));
  }

  /// 重建 [from, to] 内课前/辅导/学习/运动提醒。N-001：通知关闭时不创建。
  void scheduleJobs({
    required DateTime from,
    required DateTime to,
    required DateTime now,
  }) {
    final prefs = settings.getPreferences();
    if (!prefs.enableNotifications) return;
    final semester = settings.activeSemester();
    if (semester == null) return;
    final lead = prefs.defaultReminderMinutes;
    final planned = <UpsertNotificationJobInput>[
      ..._planClassBefore(semester, from, to, now, lead),
      ..._planTutoringBefore(from, to, now, lead),
      ..._planStudyBefore(from, to, now, lead),
      ..._planFitnessBefore(from, to, now, lead),
    ];
    const rebuildTypes = {
      classBeforeEvent,
      tutoringBeforeEvent,
      studyBeforeEvent,
      fitnessBeforeEvent,
    };
    final existing = jobs
        .listJobs(
          fromIso: from.toUtc().toIso8601String(),
          toIso: to.toUtc().toIso8601String(),
        )
        .where((job) => rebuildTypes.contains(job.eventType))
        .toList();
    final expected = {
      for (final item in planned)
        notificationJobDedupKey(
          eventType: item.eventType,
          fireAtIso: item.fireAt,
          sourceEntityId: item.payload.sourceEntityId,
        ),
    };
    final nowIso = now.toUtc().toIso8601String();
    for (final job in existing) {
      if (job.status != 'pending') continue;
      final key = notificationJobDedupKey(
        eventType: job.eventType,
        fireAtIso: job.fireAt,
        sourceEntityId: job.payload.sourceEntityId,
      );
      if (!expected.contains(key)) {
        jobs.upsertJob(
          UpsertNotificationJobInput(
            id: job.id,
            ruleId: job.ruleId ?? classBeforeRuleId,
            eventType: job.eventType,
            fireAt: job.fireAt,
            payload: job.payload,
            status: 'cancelled',
          ),
          nowIso: nowIso,
        );
      }
    }
    final existingByKey = {
      for (final job in existing)
        notificationJobDedupKey(
          eventType: job.eventType,
          fireAtIso: job.fireAt,
          sourceEntityId: job.payload.sourceEntityId,
        ): job,
    };
    for (final item in planned) {
      final key = notificationJobDedupKey(
        eventType: item.eventType,
        fireAtIso: item.fireAt,
        sourceEntityId: item.payload.sourceEntityId,
      );
      final current = existingByKey[key];
      if (current?.status == 'sent') continue;
      jobs.upsertJob(item, nowIso: nowIso);
    }
  }

  List<NotificationJob> duePendingJobs(DateTime now) {
    final lookback = now.subtract(const Duration(days: 7));
    return jobs.listJobs(
      status: 'pending',
      fromIso: lookback.toUtc().toIso8601String(),
      toIso: now.toUtc().toIso8601String(),
    );
  }

  List<UpsertNotificationJobInput> _planClassBefore(
    Semester semester,
    DateTime from,
    DateTime to,
    DateTime now,
    int leadMinutes,
  ) {
    final school = SchoolScheduleService(agenda);
    final planned = <UpsertNotificationJobInput>[];
    var cursor = DateTime(from.year, from.month, from.day);
    final last = DateTime(to.year, to.month, to.day);
    while (!cursor.isAfter(last)) {
      for (final entry in school.getScheduleForDate(cursor)) {
        if (entry.isCancelled) continue;
        final startAt = entryStartAt(
          semester,
          teachingWeek: entry.teachingWeek,
          dayOfWeek: entry.dayOfWeek,
          startTime: entry.startTime,
        );
        final fireAt = startAt.subtract(Duration(minutes: leadMinutes));
        if (fireAt.isBefore(from) ||
            fireAt.isAfter(to) ||
            !fireAt.isAfter(now)) {
          continue;
        }
        final fireAtIso = fireAt.toUtc().toIso8601String();
        planned.add(
          UpsertNotificationJobInput(
            id: 'class-before-${entry.id}-${fireAt.millisecondsSinceEpoch}',
            ruleId: classBeforeRuleId,
            eventType: classBeforeEvent,
            fireAt: fireAtIso,
            payload: NotificationPayload(
              title: '课前提醒',
              body: buildClassBeforeBody(
                entry: entry,
                startAt: startAt,
                leadMinutes: leadMinutes,
              ),
              deepLink: '/schedule',
              sourceModule: 'school-schedule',
              sourceEntityId: entry.id,
            ),
          ),
        );
      }
      cursor = addCalendarDays(cursor, 1);
    }
    return planned;
  }

  List<UpsertNotificationJobInput> _planTutoringBefore(
    DateTime from,
    DateTime to,
    DateTime now,
    int leadMinutes,
  ) {
    final blocks = agenda.getTutoringBlocks(start: from, end: to);
    final classes = {for (final item in agenda.listClasses()) item.id: item};
    final schedules = {
      for (final item in agenda.listSchedules()) item.id: item
    };
    final planned = <UpsertNotificationJobInput>[];
    for (final block in blocks) {
      final startAt = DateTime.tryParse(block.start);
      if (startAt == null) continue;
      final fireAt = startAt.subtract(Duration(minutes: leadMinutes));
      if (fireAt.isBefore(from) || fireAt.isAfter(to) || !fireAt.isAfter(now)) {
        continue;
      }
      final schedule = schedules[block.sourceEntityId];
      final tutoringClass = schedule == null ? null : classes[schedule.classId];
      final className = tutoringClass?.name ?? '辅导班';
      final location = tutoringClass?.defaultLocation ?? '';
      planned.add(
        UpsertNotificationJobInput(
          id: 'tutoring-before-${block.id}-${fireAt.millisecondsSinceEpoch}',
          ruleId: tutoringBeforeRuleId,
          eventType: tutoringBeforeEvent,
          fireAt: fireAt.toUtc().toIso8601String(),
          payload: NotificationPayload(
            title: '辅导课前提醒',
            body: buildTutoringBeforeBody(
              className: className,
              location: location,
              startAt: startAt,
              leadMinutes: leadMinutes,
            ),
            deepLink: '/tutoring',
            sourceModule: 'tutoring',
            sourceEntityId: block.id,
          ),
        ),
      );
    }
    return planned;
  }

  List<UpsertNotificationJobInput> _planStudyBefore(
    DateTime from,
    DateTime to,
    DateTime now,
    int leadMinutes,
  ) {
    final projects = {
      for (final item in source.listStudyProjects()) item.id: item
    };
    final planned = <UpsertNotificationJobInput>[];
    for (final session in source.listStudySessions(
      fromIso: from.toUtc().toIso8601String(),
      toIso: to.toUtc().toIso8601String(),
    )) {
      if (session.status != 'planned' || session.scheduledStart == null)
        continue;
      final startAt = DateTime.tryParse(session.scheduledStart!);
      if (startAt == null) continue;
      final fireAt = startAt.subtract(Duration(minutes: leadMinutes));
      if (fireAt.isBefore(from) || fireAt.isAfter(to) || !fireAt.isAfter(now)) {
        continue;
      }
      planned.add(
        UpsertNotificationJobInput(
          id: 'study-before-${session.id}-${fireAt.millisecondsSinceEpoch}',
          ruleId: studyBeforeRuleId,
          eventType: studyBeforeEvent,
          fireAt: fireAt.toUtc().toIso8601String(),
          payload: NotificationPayload(
            title: '学习提醒',
            body: buildStudyBeforeBody(
              projectTitle: projects[session.projectId]?.title ?? '学习项目',
              startAt: startAt,
              leadMinutes: leadMinutes,
            ),
            deepLink: '/study',
            sourceModule: 'study-time',
            sourceEntityId: session.id,
          ),
        ),
      );
    }
    return planned;
  }

  List<UpsertNotificationJobInput> _planFitnessBefore(
    DateTime from,
    DateTime to,
    DateTime now,
    int leadMinutes,
  ) {
    final goals = {
      for (final item in source.listFitnessGoals())
        if (item.isActive) item.id: item.activityType,
    };
    final planned = <UpsertNotificationJobInput>[];
    for (final plan in source.listFitnessPlans()) {
      if (plan.status != 'planned') continue;
      final startAt = DateTime.tryParse(plan.scheduledAt);
      if (startAt == null) continue;
      final fireAt = startAt.subtract(Duration(minutes: leadMinutes));
      if (fireAt.isBefore(from) || fireAt.isAfter(to) || !fireAt.isAfter(now)) {
        continue;
      }
      planned.add(
        UpsertNotificationJobInput(
          id: 'fitness-before-${plan.id}-${fireAt.millisecondsSinceEpoch}',
          ruleId: fitnessBeforeRuleId,
          eventType: fitnessBeforeEvent,
          fireAt: fireAt.toUtc().toIso8601String(),
          payload: NotificationPayload(
            title: '运动提醒',
            body: buildFitnessBeforeBody(
              activityType: goals[plan.goalId] ?? '运动',
              startAt: startAt,
              leadMinutes: leadMinutes,
            ),
            deepLink: '/fitness',
            sourceModule: 'fitness',
            sourceEntityId: plan.id,
          ),
        ),
      );
    }
    return planned;
  }
}
