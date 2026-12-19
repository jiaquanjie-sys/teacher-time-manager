import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/models/custom_task.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/services/conversion_reward_service.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';
import 'package:teacher_time_manager/domain/services/occurrence_helpers.dart';
import 'package:teacher_time_manager/domain/services/session_agenda_display.dart';
import 'package:teacher_time_manager/domain/services/session_salary_sync.dart';
import 'package:teacher_time_manager/domain/services/student_hour_bonus.dart';
import 'package:teacher_time_manager/domain/services/trial_helpers.dart';
import 'package:teacher_time_manager/domain/services/week_agenda_layout.dart';

class TutoringCommands {
  TutoringCommands(this.repo, {this.clock = const SystemAppClock()});

  final AgendaRepository repo;
  final AppClock clock;

  String get _nowIso => clock.now().toUtc().toIso8601String();

  List<TutoringSession> _sessionsForSchedule(
    String scheduleId, {
    String? occurrenceKey,
  }) {
    final byId = <String, TutoringSession>{};
    if (scheduleId.trim().isNotEmpty) {
      for (final session in repo.listSessions(linkedScheduleId: scheduleId)) {
        byId[session.id] = session;
      }
    }
    if (occurrenceKey != null && occurrenceKey.trim().isNotEmpty) {
      for (final session in repo.listSessions(occurrenceKey: occurrenceKey)) {
        byId[session.id] = session;
      }
    }
    return byId.values.toList();
  }

  bool? _institutionRulesMode(String? institutionId) {
    final id = institutionId?.trim() ?? '';
    if (id.isEmpty) return null;
    for (final item in repo.listSalaryInstitutions()) {
      if (item.id == id) return item.rulesMode;
    }
    return false;
  }

  void _assertSessionUnsettled(String sessionId, String message) {
    final settled = repo.db.select(
      'SELECT 1 FROM salary_records WHERE session_id = ? AND is_settled = 1 LIMIT 1',
      [sessionId],
    );
    if (settled.isNotEmpty) throw AppException(message);
  }

  TutoringSession? _findCompletedOccurrence(
    String occurrenceKey,
    String scheduleId,
    String occurrenceDate,
  ) {
    final sessions = repo.listSessions(occurrenceKey: occurrenceKey);
    return resolveCompletedSession(
      sessions,
      occurrenceKey,
      scheduleId,
      occurrenceDate,
    );
  }

  TutoringSession? _findScheduledOccurrence(String occurrenceKey) {
    final sessions = repo.listSessions(occurrenceKey: occurrenceKey);
    for (final session in sessions) {
      if (session.status == TutoringSessionStatus.scheduled ||
          session.status == TutoringSessionStatus.rescheduled) {
        return session;
      }
    }
    return null;
  }

  TutoringSession markOccurrenceCompleted({
    required String scheduleId,
    required String occurrenceDate,
    required String startIso,
    required String endIso,
    bool noShow = false,
    String? sessionId,
    String? occurrenceKey,
  }) {
    return withSalaryConsistency(repo, _nowIso, () {
      final displayKey = buildOccurrenceKey(scheduleId, occurrenceDate);
      final preferredKey = occurrenceKey?.trim();
      final preferredTemplate = occurrenceKeyTemplateDate(preferredKey);
      final existing =
          _findCompletedOccurrence(displayKey, scheduleId, occurrenceDate) ??
              (preferredKey != null &&
                      preferredKey.isNotEmpty &&
                      preferredKey != displayKey
                  ? _findCompletedOccurrence(
                      preferredKey,
                      scheduleId,
                      preferredTemplate ?? occurrenceDate,
                    )
                  : null);
      if (existing != null) {
        _cancelPendingOccurrenceDuplicates(
          scheduleId: scheduleId,
          displayDate: occurrenceDate,
          occurrenceKey: existing.occurrenceKey ?? displayKey,
          keepSessionId: existing.id,
        );
        return existing;
      }

      final schedule =
          repo.listSchedules().where((item) => item.id == scheduleId);
      if (schedule.isEmpty) {
        throw const AppException('排课不存在，无法记课');
      }
      final tutoringClass = repo.classById(schedule.first.classId);
      if (tutoringClass == null) {
        throw const AppException('班级不存在，无法记课');
      }
      requireLessonStudentReady(
        tutoringClass,
        institutionRulesMode: _institutionRulesMode(tutoringClass.institutionId),
      );
      final durationMinutes = durationMinutesFromRange(startIso, endIso);
      TutoringSession? pending;
      final preferredId = sessionId?.trim();
      if (preferredId != null && preferredId.isNotEmpty) {
        final byId = repo.sessionById(preferredId);
        if (byId != null &&
            (byId.status == TutoringSessionStatus.scheduled ||
                byId.status == TutoringSessionStatus.rescheduled)) {
          pending = byId;
        }
      }
      if (preferredKey != null && preferredKey.isNotEmpty) {
        pending ??= _findScheduledOccurrence(preferredKey);
      }
      pending ??= _findScheduledOccurrence(displayKey);
      pending ??= findPendingSessionOnDisplayDate(
        _sessionsForSchedule(scheduleId, occurrenceKey: displayKey),
        scheduleId,
        occurrenceDate,
      );

      final keyToStore = resolveOccurrenceKeyToStore(
        scheduleId: scheduleId,
        displayDate: occurrenceDate,
        preferredKey: preferredKey,
        sessionKey: pending?.occurrenceKey,
      );

      final session = repo.upsertSession(
        id: pending?.id,
        classId: schedule.first.classId,
        scheduledAt: startIso,
        actualStart: startIso,
        actualEnd: endIso,
        status: TutoringSessionStatus.completed,
        durationMinutes: durationMinutes <= 0 ? 60 : durationMinutes,
        lessonType: LessonType.regular,
        occurrenceKey: keyToStore,
        linkedScheduleId: scheduleId,
        notes: pending?.notes ?? '',
        completionSnapshot:
            buildCompletionSnapshotJson(tutoringClass, noShow: noShow),
        nowIso: _nowIso,
      );
      _cancelPendingOccurrenceDuplicates(
        scheduleId: scheduleId,
        displayDate: occurrenceDate,
        occurrenceKey: keyToStore,
        keepSessionId: session.id,
      );
      if (displayKey != keyToStore) {
        _cancelPendingOccurrenceDuplicates(
          scheduleId: scheduleId,
          displayDate: occurrenceDate,
          occurrenceKey: displayKey,
          keepSessionId: session.id,
        );
      }
      _syncSalary(session, tutoringClass);
      if (!noShow)
        grantOnePendingConversionReward(
          repo: repo,
          clock: clock,
          classId: session.classId,
          anchorAt: session.scheduledAt,
        );
      return session;
    });
  }

  void _cancelPendingOccurrenceDuplicates({
    required String scheduleId,
    required String displayDate,
    required String occurrenceKey,
    required String keepSessionId,
  }) {
    for (final session in _sessionsForSchedule(
      scheduleId,
      occurrenceKey: occurrenceKey,
    )) {
      if (session.id == keepSessionId) continue;
      if (session.status != TutoringSessionStatus.scheduled &&
          session.status != TutoringSessionStatus.rescheduled) {
        continue;
      }
      if (session.lessonType != LessonType.regular) continue;
      final sameKey = session.occurrenceKey == occurrenceKey;
      final sameDisplay = session.linkedScheduleId == scheduleId &&
          sessionActualDate(session) == displayDate;
      if (!sameKey && !sameDisplay) continue;
      repo.upsertSession(
        id: session.id,
        classId: session.classId,
        scheduledAt: session.scheduledAt,
        actualStart: session.actualStart,
        actualEnd: session.actualEnd,
        status: TutoringSessionStatus.cancelled,
        durationMinutes: session.durationMinutes,
        lessonType: session.lessonType,
        occurrenceKey: session.occurrenceKey,
        notes: session.notes,
        linkedScheduleId: session.linkedScheduleId,
        nowIso: _nowIso,
      );
    }
  }

  TutoringSession? cancelOccurrenceCompleted({
    required String scheduleId,
    required String occurrenceDate,
    String? sessionId,
    String? occurrenceKey,
  }) {
    return withSalaryConsistency(repo, _nowIso, () {
      TutoringSession? existing;
      final preferredId = sessionId?.trim();
      if (preferredId != null && preferredId.isNotEmpty) {
        final byId = repo.sessionById(preferredId);
        if (byId != null && byId.status == TutoringSessionStatus.completed) {
          existing = byId;
        }
      }
      final preferredKey = occurrenceKey?.trim();
      final displayKey = buildOccurrenceKey(scheduleId, occurrenceDate);
      existing ??=
          _findCompletedOccurrence(displayKey, scheduleId, occurrenceDate);
      if (existing == null &&
          preferredKey != null &&
          preferredKey.isNotEmpty &&
          preferredKey != displayKey) {
        existing = _findCompletedOccurrence(
          preferredKey,
          scheduleId,
          occurrenceKeyTemplateDate(preferredKey) ?? occurrenceDate,
        );
      }
      if (existing == null) return null;

      final templateDate = occurrenceKeyTemplateDate(existing.occurrenceKey);
      final actualDate = sessionActualDate(existing);
      final restoreStatus = templateDate != null && templateDate != actualDate
          ? TutoringSessionStatus.rescheduled
          : TutoringSessionStatus.scheduled;
      final restored = repo.upsertSession(
        id: existing.id,
        classId: existing.classId,
        scheduledAt: existing.scheduledAt,
        actualStart: null,
        actualEnd: null,
        status: restoreStatus,
        durationMinutes: existing.durationMinutes,
        lessonType: existing.lessonType,
        occurrenceKey: existing.occurrenceKey,
        notes: existing.notes,
        linkedScheduleId: existing.linkedScheduleId,
        nowIso: _nowIso,
      );
      repo.deleteSalaryRecordForSession(restored.id);
      return restored;
    });
  }

  /// [noShow]：规则模式机构的试听课也可以记为鸽子课（D41），旧算法机构仍只允许正式课。
  TutoringSession markTrialCompleted(String sessionId, {bool noShow = false}) {
    return withSalaryConsistency(repo, _nowIso, () {
      final session = repo.sessionById(sessionId);
      if (session == null) {
        throw const AppException('试听课不存在');
      }
      if (noShow &&
          !RulesScope.classUsesRules(repo.db, session.classId) &&
          !RulesScope.sessionUsesRules(repo.db, session.id)) {
        throw const AppException('只有正式课可以记为鸽子课');
      }
      final tutoringClass = repo.classById(session.classId) ?? _trialPricingClass(session.id);
      final start = session.actualStart ?? session.scheduledAt;
      final minutes = session.durationMinutes ?? trialDurationMinutes;
      final end = session.actualEnd ??
          DateTime.parse(start)
              .add(Duration(minutes: minutes))
              .toUtc()
              .toIso8601String();
      final saved = repo.upsertSession(
        id: session.id,
        classId: session.classId,
        scheduledAt: session.scheduledAt,
        actualStart: start,
        actualEnd: end,
        status: TutoringSessionStatus.completed,
        durationMinutes: minutes,
        lessonType: LessonType.trial,
        occurrenceKey: session.occurrenceKey,
        notes: session.notes,
        linkedScheduleId: session.linkedScheduleId,
        completionSnapshot: tutoringClass == null
            ? null
            : buildCompletionSnapshotJson(tutoringClass, noShow: noShow),
        nowIso: _nowIso,
      );
      if (tutoringClass != null) {
        _syncSalary(saved, tutoringClass);
      }
      return saved;
    });
  }

  /// 无班级试听仍按试听记录上的机构和年级计价，不回退到默认机构。
  TutoringClass? _trialPricingClass(String sessionId) {
    final lesson = repo.db.select(
        'SELECT student_name, grade_level, institution_id FROM trial_lessons WHERE session_id = ?',
        [sessionId]);
    final stored = repo.db.select(
        'SELECT institution_id FROM tutoring_sessions WHERE id = ?', [sessionId]);
    final institution = ((stored.isEmpty
                ? null
                : stored.first['institution_id'] as String?) ??
            (lesson.isEmpty ? null : lesson.first['institution_id'] as String?))
        ?.trim();
    final grade =
        lesson.isEmpty ? '' : (lesson.first['grade_level'] as String? ?? '').trim();
    if (institution == null || institution.isEmpty || grade.isEmpty) return null;
    final name = lesson.isEmpty
        ? '试听'
        : ((lesson.first['student_name'] as String?)?.trim().isNotEmpty == true
            ? (lesson.first['student_name'] as String).trim()
            : '试听');
    return TutoringClass(
      id: '',
      name: name,
      subject: '',
      gradeLevel: grade,
      customHourlyRate: null,
      institutionId: institution,
      defaultDurationMinutes: trialDurationMinutes,
      defaultLocation: '',
      province: '',
      city: '',
      textbookVersionPreset: '',
      textbookVersionCustom: '',
      academicPerformance: '',
      schoolProgress: '',
      isActive: false,
    );
  }

  TutoringSession cancelTrialCompleted(String sessionId) {
    return withSalaryConsistency(repo, _nowIso, () {
      final session = repo.sessionById(sessionId);
      if (session == null) {
        throw const AppException('试听课不存在');
      }
      final restored = repo.upsertSession(
        id: session.id,
        classId: session.classId,
        scheduledAt: session.scheduledAt,
        actualStart: null,
        actualEnd: null,
        status: TutoringSessionStatus.scheduled,
        durationMinutes: session.durationMinutes,
        lessonType: session.lessonType,
        occurrenceKey: session.occurrenceKey,
        notes: session.notes,
        linkedScheduleId: session.linkedScheduleId,
        nowIso: _nowIso,
      );
      repo.deleteSalaryRecordForSession(restored.id);
      return restored;
    });
  }

  TutoringSession recordOrphanCompleted({
    required String sessionId,
    required String classId,
    required String startIso,
    required String endIso,
    bool noShow = false,
  }) {
    return withSalaryConsistency(repo, _nowIso, () {
      final existing = repo.sessionById(sessionId);
      if (existing == null) {
        throw const AppException('课时记录不存在');
      }
      if (existing.classId != classId) throw const AppException('课次与学生不匹配');
      if (existing.status == TutoringSessionStatus.completed) return existing;
      final student = repo.classById(classId);
      requireLessonStudentReady(
        student,
        institutionRulesMode: _institutionRulesMode(student?.institutionId),
      );
      if (noShow &&
          existing.lessonType != LessonType.regular &&
          !RulesScope.classUsesRules(repo.db, classId))
        throw const AppException('只有正式课可以记为鸽子课');
      _assertSessionUnsettled(sessionId, '该课时薪资已结算，无法修改课时参数');
      final tutoringClass = repo.classById(classId);
      final durationMinutes = durationMinutesFromRange(startIso, endIso);
      final saved = repo.upsertSession(
        id: sessionId,
        classId: classId,
        scheduledAt: startIso,
        actualStart: startIso,
        actualEnd: endIso,
        status: TutoringSessionStatus.completed,
        durationMinutes: durationMinutes <= 0 ? 60 : durationMinutes,
        lessonType: existing.lessonType,
        occurrenceKey: existing.occurrenceKey,
        notes: existing.notes,
        linkedScheduleId: existing.linkedScheduleId,
        completionSnapshot: tutoringClass == null
            ? null
            : buildCompletionSnapshotJson(tutoringClass, noShow: noShow),
        nowIso: _nowIso,
      );
      if (tutoringClass != null) {
        _syncSalary(saved, tutoringClass);
      }
      if (!noShow &&
          saved.lessonType == LessonType.regular &&
          !isConversionRewardSession(
            lessonType: lessonTypeToSql(saved.lessonType),
            notes: saved.notes,
          )) {
        grantOnePendingConversionReward(
          repo: repo,
          clock: clock,
          classId: saved.classId,
          anchorAt: saved.scheduledAt,
        );
      }
      return saved;
    });
  }

  TutoringSession cancelOrphanCompleted(String sessionId) {
    return withSalaryConsistency(repo, _nowIso, () {
      final existing = repo.sessionById(sessionId);
      if (existing == null) {
        throw const AppException('课时记录不存在');
      }
      final restored = repo.upsertSession(
        id: existing.id,
        classId: existing.classId,
        scheduledAt: existing.scheduledAt,
        actualStart: null,
        actualEnd: null,
        status: TutoringSessionStatus.scheduled,
        durationMinutes: existing.durationMinutes,
        lessonType: existing.lessonType,
        occurrenceKey: existing.occurrenceKey,
        notes: existing.notes,
        linkedScheduleId: existing.linkedScheduleId,
        nowIso: _nowIso,
      );
      repo.deleteSalaryRecordForSession(restored.id);
      return restored;
    });
  }

  /// 学生是否已删除（软停用或不存在）。已记课仍可显示在课表上。
  bool isStudentDeleted(String? classId) {
    final id = classId?.trim() ?? '';
    if (id.isEmpty) return true;
    final tutoringClass = repo.classById(id);
    return tutoringClass == null || !tutoringClass.isActive;
  }

  /// 取消记课时若学生已删：彻底移除该课次信息（含薪资）。
  /// 这节删掉后若已没有其他已记课课程，未结算的转化奖励一并撤回。
  void purgeCompletedLessonForDeletedStudent(String sessionId) {
    return withSalaryConsistency(repo, _nowIso, () {
      final session = repo.sessionById(sessionId);
      if (session == null) {
        throw const AppException('课时记录不存在');
      }
      if (session.status == TutoringSessionStatus.completed) {
        final settled = repo.listSalaryRecords().any(
              (item) => item.sessionId == sessionId && item.isSettled,
            );
        if (settled) {
          throw const AppException('该课时薪资已结算，无法删除');
        }
      }
      final classId = session.classId;
      repo.deleteSessionPermanently(sessionId);
      dropConversionRewardWithoutCourseBasis(classId);
    });
  }

  /// 学生已删除，且除转化奖励外已没有未取消的课程：奖励依据没了，撤回未结算奖励。
  void dropConversionRewardWithoutCourseBasis(String classId) {
    if (classId.trim().isEmpty || !isStudentDeleted(classId)) return;
    dropUnsettledConversionRewardsWithoutCourses(repo);
  }

  /// 从课块解析出可取消的记课 sessionId。
  String? completedSessionIdOf(AgendaBlock block) {
    final direct = block.meta?.sessionId?.trim();
    if (direct != null && direct.isNotEmpty) {
      final session = repo.sessionById(direct);
      if (session != null &&
          session.status == TutoringSessionStatus.completed) {
        return session.id;
      }
    }
    final scheduleId = block.meta?.scheduleId;
    final occurrenceDate = block.meta?.occurrenceDate;
    if (scheduleId == null || occurrenceDate == null) return null;
    final preferredKey = block.meta?.occurrenceKey?.trim();
    final displayKey = buildOccurrenceKey(scheduleId, occurrenceDate);
    return _findCompletedOccurrence(displayKey, scheduleId, occurrenceDate)
            ?.id ??
        (preferredKey != null &&
                preferredKey.isNotEmpty &&
                preferredKey != displayKey
            ? _findCompletedOccurrence(
                preferredKey,
                scheduleId,
                occurrenceKeyTemplateDate(preferredKey) ?? occurrenceDate,
              )?.id
            : null);
  }

  TutoringSession updateOccurrenceTime({
    required String scheduleId,
    required String occurrenceDate,
    required String startIso,
    required String endIso,
    String? sessionId,
    String? occurrenceKey,
  }) {
    return withSalaryConsistency(repo, _nowIso, () {
      final start = DateTime.tryParse(startIso);
      final end = DateTime.tryParse(endIso);
      if (start == null || end == null || !end.isAfter(start)) {
        throw const AppException('结束时间须晚于开始时间');
      }
      final durationMinutes = durationMinutesFromRange(startIso, endIso);
      final targetDate = toLocalDateString(start);
      final dateChanged = targetDate != occurrenceDate;
      final schedules =
          repo.listSchedules().where((item) => item.id == scheduleId);
      if (schedules.isEmpty) {
        throw const AppException('排课不存在');
      }
      var schedule = schedules.first;

      TutoringSession? existing;
      final preferredId = sessionId?.trim();
      if (preferredId != null && preferredId.isNotEmpty) {
        existing = repo.sessionById(preferredId);
      }

      // 周循环调课后块上的 occurrenceDate 已是显示日；必须优先保留原模板 key。
      var keyToStore = resolveOccurrenceKeyToStore(
        scheduleId: scheduleId,
        displayDate: occurrenceDate,
        preferredKey: occurrenceKey,
        sessionKey: existing?.occurrenceKey,
      );
      var lookupDate = occurrenceKeyTemplateDate(keyToStore) ?? occurrenceDate;

      existing ??= resolveOccurrenceSession(
        _sessionsForSchedule(scheduleId, occurrenceKey: keyToStore),
        keyToStore,
        scheduleId,
        lookupDate,
      );
      existing ??= findPendingSessionOnDisplayDate(
        _sessionsForSchedule(scheduleId, occurrenceKey: keyToStore),
        scheduleId,
        occurrenceDate,
      );
      if (existing != null) {
        keyToStore = resolveOccurrenceKeyToStore(
          scheduleId: scheduleId,
          displayDate: targetDate,
          preferredKey: keyToStore,
          sessionKey: existing.occurrenceKey,
        );
      }

      if (existing?.isNoShow == true) throw const AppException('鸽子课已记课，不能修改时间');
      if (existing?.status == TutoringSessionStatus.completed) {
        final record = repo
            .listSalaryRecords()
            .where((item) => item.sessionId == existing!.id);
        if (record.isNotEmpty && record.first.isSettled) {
          throw const AppException('该课时薪资已结算，无法修改时间或金额');
        }
        final tutoringClass = repo.classById(existing!.classId);
        final saved = repo.upsertSession(
          id: existing.id,
          classId: existing.classId,
          scheduledAt: startIso,
          actualStart: startIso,
          actualEnd: endIso,
          status: TutoringSessionStatus.completed,
          durationMinutes: durationMinutes,
          lessonType: existing.lessonType,
          occurrenceKey: keyToStore,
          linkedScheduleId: scheduleId,
          notes: existing.notes,
          nowIso: _nowIso,
        );
        if (tutoringClass != null) {
          _syncSalary(saved, tutoringClass);
        }
        return saved;
      }

      if (existing?.status == TutoringSessionStatus.scheduled ||
          existing?.status == TutoringSessionStatus.rescheduled) {
        final nextStatus =
            dateChanged && schedule.recurrence != TutoringRecurrence.once
                ? TutoringSessionStatus.rescheduled
                : existing!.status;
        return repo.upsertSession(
          id: existing!.id,
          classId: schedule.classId,
          scheduledAt: startIso,
          actualStart: null,
          actualEnd: null,
          status: nextStatus,
          durationMinutes: durationMinutes,
          lessonType: LessonType.regular,
          occurrenceKey: keyToStore,
          linkedScheduleId: scheduleId,
          notes: existing.notes,
          nowIso: _nowIso,
        );
      }

      return repo.upsertSession(
        classId: schedule.classId,
        scheduledAt: startIso,
        actualStart: null,
        actualEnd: null,
        status: dateChanged && schedule.recurrence != TutoringRecurrence.once
            ? TutoringSessionStatus.rescheduled
            : TutoringSessionStatus.scheduled,
        durationMinutes: durationMinutes,
        lessonType: LessonType.regular,
        occurrenceKey: keyToStore,
        linkedScheduleId: scheduleId,
        notes: '单次调时',
        nowIso: _nowIso,
      );
    });
  }

  /// 只改这一节的金额，不改学生时薪，也不把未完成课记成已上。
  String setLessonSalary(AgendaBlock block, double amount) {
    if (amount.isNaN || amount.isInfinite || amount < 0) {
      throw const AppException('金额不能为负数');
    }
    final money = roundMoney(amount);
    return withSalaryConsistency(repo, _nowIso, () {
      final session = _sessionForSalaryEdit(block);
      if (session.status == TutoringSessionStatus.cancelled) {
        throw const AppException('已取消的课不能改薪资');
      }
      _assertSessionUnsettled(session.id, '该课时薪资已结算，不能改金额');
      repo.setManualSalaryAmount(
        sessionId: session.id,
        amount: money,
        nowIso: _nowIso,
      );
      return session.id;
    });
  }

  void clearManualLessonSalary(String sessionId) {
    withSalaryConsistency(repo, _nowIso, () {
      if (!repo.isManualSalaryRecord(sessionId)) return;
      _assertSessionUnsettled(sessionId, '该课时薪资已结算，不能改金额');
      repo.deleteSalaryRecordForSession(sessionId);
    });
  }

  TutoringSession _sessionForSalaryEdit(AgendaBlock block) {
    final classId = block.meta?.classId?.trim() ?? '';
    if (classId.isEmpty) throw const AppException('找不到这节课的学生');
    final student = repo.classById(classId);
    if (student == null || !hasCustomHourlyRate(student.customHourlyRate)) {
      throw const AppException('只有自定义时薪的课程可以改本节金额');
    }
    final preferredId = block.meta?.sessionId?.trim();
    if (preferredId != null && preferredId.isNotEmpty) {
      final existing = repo.sessionById(preferredId);
      if (existing != null) return existing;
    }
    final scheduleId = block.meta?.scheduleId?.trim() ?? '';
    final occurrenceDate = block.meta?.occurrenceDate?.trim() ?? '';
    if (scheduleId.isEmpty || occurrenceDate.isEmpty) {
      throw const AppException('这节课还没有课次，不能单独改金额');
    }
    final schedules = repo.listSchedules().where((item) => item.id == scheduleId);
    if (schedules.isEmpty) throw const AppException('排课不存在');
    final keyToStore = resolveOccurrenceKeyToStore(
      scheduleId: scheduleId,
      displayDate: occurrenceDate,
      preferredKey: block.meta?.occurrenceKey,
    );
    final lookupDate = occurrenceKeyTemplateDate(keyToStore) ?? occurrenceDate;
    final existing = resolveOccurrenceSession(
          _sessionsForSchedule(scheduleId, occurrenceKey: keyToStore),
          keyToStore,
          scheduleId,
          lookupDate,
        ) ??
        findPendingSessionOnDisplayDate(
          _sessionsForSchedule(scheduleId, occurrenceKey: keyToStore),
          scheduleId,
          occurrenceDate,
        );
    if (existing != null) return existing;
    final start = DateTime.tryParse(block.start);
    final end = DateTime.tryParse(block.end);
    if (start == null || end == null || !end.isAfter(start)) {
      throw const AppException('这节课的时间无效');
    }
    return repo.upsertSession(
      classId: schedules.first.classId,
      scheduledAt: block.start,
      actualStart: null,
      actualEnd: null,
      status: TutoringSessionStatus.scheduled,
      durationMinutes: durationMinutesFromRange(block.start, block.end),
      lessonType: block.meta?.lessonType == 'trial'
          ? LessonType.trial
          : LessonType.regular,
      occurrenceKey: keyToStore,
      linkedScheduleId: scheduleId,
      notes: '',
      nowIso: _nowIso,
    );
  }

  TutoringSession updateTrialKind({
    required String sessionId,
    required String trialKind,
  }) {
    return withSalaryConsistency(repo, _nowIso, () {
      final session = repo.sessionById(sessionId);
      if (session == null || session.lessonType != LessonType.trial) {
        throw const AppException('试听课不存在');
      }
      if (session.status == TutoringSessionStatus.completed) {
        _assertSessionUnsettled(session.id, '该课时薪资已结算，无法修改试听类型');
      }
      final kind = normalizeTrialKind(trialKind);
      final saved = repo.upsertSession(
        id: session.id,
        classId: session.classId,
        scheduledAt: session.scheduledAt,
        actualStart: session.actualStart,
        actualEnd: session.actualEnd,
        status: session.status,
        durationMinutes: session.durationMinutes,
        lessonType: LessonType.trial,
        occurrenceKey: session.occurrenceKey,
        notes: session.notes,
        linkedScheduleId: session.linkedScheduleId,
        completionSnapshot: session.completionSnapshot,
        trialKind: kind,
        nowIso: _nowIso,
      );
      final tutoringClass = repo.classById(session.classId);
      if (tutoringClass != null) {
        _syncSalary(saved, tutoringClass);
      }
      return repo.sessionById(saved.id)!;
    });
  }

  TutoringSession updateTrialTime({
    required String sessionId,
    required String startIso,
    required String endIso,
  }) {
    final session = repo.sessionById(sessionId);
    if (session == null) {
      throw const AppException('试听课不存在');
    }
    final start = DateTime.tryParse(startIso);
    final end = DateTime.tryParse(endIso);
    if (start == null || end == null || !end.isAfter(start)) {
      throw const AppException('结束时间须晚于开始时间');
    }
    if (session.isNoShow) throw const AppException('鸽子课已记课，不能修改时间');
    final completed = session.status == TutoringSessionStatus.completed;
    if (completed) {
      _assertSessionUnsettled(
        session.id,
        '该课时薪资已结算，无法修改时间或金额',
      );
    }
    final saved = repo.upsertSession(
      id: session.id,
      classId: session.classId,
      scheduledAt: startIso,
      actualStart: completed ? startIso : null,
      actualEnd: completed ? endIso : null,
      status: session.status,
      durationMinutes: durationMinutesFromRange(startIso, endIso),
      lessonType: LessonType.trial,
      occurrenceKey: session.occurrenceKey,
      notes: session.notes,
      linkedScheduleId: session.linkedScheduleId,
      nowIso: _nowIso,
    );
    if (completed) {
      final tutoringClass = repo.classById(session.classId);
      if (tutoringClass != null) {
        _syncSalary(saved, tutoringClass);
      }
    }
    return saved;
  }

  /// 游离课时（无排课 occurrence）改时：直接改 session 的 scheduledAt。
  TutoringSession updateOrphanSessionTime({
    required String sessionId,
    required String startIso,
    required String endIso,
  }) {
    final session = repo.sessionById(sessionId);
    if (session == null) {
      throw const AppException('课时记录不存在');
    }
    final start = DateTime.tryParse(startIso);
    final end = DateTime.tryParse(endIso);
    if (start == null || end == null || !end.isAfter(start)) {
      throw const AppException('结束时间须晚于开始时间');
    }
    if (session.status == TutoringSessionStatus.completed) {
      final records = repo
          .listSalaryRecords()
          .where((item) => item.sessionId == session.id);
      if (records.isNotEmpty && records.first.isSettled) {
        throw const AppException('该课时薪资已结算，无法修改时间或金额');
      }
    }
    if (session.isNoShow) throw const AppException('鸽子课已记课，不能修改时间');
    final completed = session.status == TutoringSessionStatus.completed;
    final saved = repo.upsertSession(
      id: session.id,
      classId: session.classId,
      scheduledAt: startIso,
      actualStart: completed ? startIso : null,
      actualEnd: completed ? endIso : null,
      status: session.status,
      durationMinutes: durationMinutesFromRange(startIso, endIso),
      lessonType: session.lessonType,
      occurrenceKey: session.occurrenceKey,
      notes: session.notes,
      linkedScheduleId: session.linkedScheduleId,
      nowIso: _nowIso,
    );
    if (completed) {
      final tutoringClass = repo.classById(session.classId);
      if (tutoringClass != null) {
        _syncSalary(saved, tutoringClass);
      }
    }
    return saved;
  }

  void skipTutoringOccurrence({
    required String scheduleId,
    required String occurrenceDate,
    required String startIso,
    required String endIso,
    String? occurrenceKey,
    String? sessionId,
  }) {
    final preferredKey = occurrenceKey?.trim();
    final keyToStore = resolveOccurrenceKeyToStore(
      scheduleId: scheduleId,
      displayDate: occurrenceDate,
      preferredKey: preferredKey,
    );
    final templateDate =
        occurrenceKeyTemplateDate(keyToStore) ?? occurrenceDate;
    if (_findCompletedOccurrence(keyToStore, scheduleId, templateDate) !=
            null ||
        _findCompletedOccurrence(
              buildOccurrenceKey(scheduleId, occurrenceDate),
              scheduleId,
              occurrenceDate,
            ) !=
            null) {
      throw const AppException('已记课课时请使用「取消记课」，不可取消排课');
    }
    final schedules =
        repo.listSchedules().where((item) => item.id == scheduleId);
    if (schedules.isEmpty) {
      throw const AppException('排课不存在');
    }
    final sessions = _sessionsForSchedule(
      scheduleId,
      occurrenceKey: keyToStore,
    );
    if (isOccurrenceSkipped(sessions, keyToStore, scheduleId, templateDate) ||
        isOccurrenceSkipped(
          sessions,
          buildOccurrenceKey(scheduleId, occurrenceDate),
          scheduleId,
          occurrenceDate,
        )) {
      return;
    }
    TutoringSession? scheduled;
    final preferredId = sessionId?.trim();
    if (preferredId != null && preferredId.isNotEmpty) {
      final byId = repo.sessionById(preferredId);
      if (byId != null &&
          (byId.status == TutoringSessionStatus.scheduled ||
              byId.status == TutoringSessionStatus.rescheduled)) {
        scheduled = byId;
      }
    }
    scheduled ??= _findScheduledOccurrence(keyToStore);
    scheduled ??= findPendingSessionOnDisplayDate(
      sessions,
      scheduleId,
      occurrenceDate,
    );
    final durationMinutes = durationMinutesFromRange(startIso, endIso);
    repo.upsertSession(
      id: scheduled?.id,
      classId: schedules.first.classId,
      scheduledAt: startIso,
      actualStart: startIso,
      actualEnd: endIso,
      status: TutoringSessionStatus.cancelled,
      durationMinutes: durationMinutes <= 0 ? 60 : durationMinutes,
      lessonType: LessonType.regular,
      occurrenceKey: scheduled?.occurrenceKey ?? keyToStore,
      linkedScheduleId: scheduleId,
      notes: occurrenceSkipNote,
      nowIso: _nowIso,
    );
  }

  void cancelTutoringSessionRecord(String sessionId) {
    return withSalaryConsistency(repo, _nowIso, () {
      final session = repo.sessionById(sessionId);
      if (session == null ||
          session.status == TutoringSessionStatus.cancelled) {
        return;
      }
      final wasCompleted = session.status == TutoringSessionStatus.completed;
      if (wasCompleted) {
        _assertSessionUnsettled(sessionId, '该课时薪资已结算，无法删除');
      }
      repo.upsertSession(
        id: session.id,
        classId: session.classId,
        scheduledAt: session.scheduledAt,
        actualStart: session.actualStart,
        actualEnd: session.actualEnd,
        status: TutoringSessionStatus.cancelled,
        durationMinutes: session.durationMinutes,
        lessonType: session.lessonType,
        occurrenceKey: session.occurrenceKey,
        notes: session.notes,
        linkedScheduleId: session.linkedScheduleId,
        nowIso: _nowIso,
      );
      if (wasCompleted) {
        repo.deleteSalaryRecordForSession(sessionId);
      }
    });
  }

  void deleteTrialSession(String sessionId) {
    return withSalaryConsistency(repo, _nowIso, () {
      final session = repo.sessionById(sessionId);
      if (session == null) {
        throw const AppException('试听课不存在');
      }
      final wasCompleted = session.status == TutoringSessionStatus.completed;
      if (wasCompleted) {
        _assertSessionUnsettled(sessionId, '该课时薪资已结算，无法删除');
      }
      repo.upsertSession(
        id: session.id,
        classId: session.classId,
        scheduledAt: session.scheduledAt,
        actualStart: session.actualStart,
        actualEnd: session.actualEnd,
        status: TutoringSessionStatus.cancelled,
        durationMinutes: session.durationMinutes,
        lessonType: LessonType.trial,
        occurrenceKey: session.occurrenceKey,
        notes: session.notes,
        linkedScheduleId: session.linkedScheduleId,
        nowIso: _nowIso,
      );
      if (wasCompleted) {
        repo.deleteSalaryRecordForSession(sessionId);
      }
    });
  }

  void deleteAgendaOccurrence({
    required String scheduleId,
    required String occurrenceDate,
    required String startIso,
    required String endIso,
    String? sessionId,
    String? occurrenceKey,
  }) {
    final schedules =
        repo.listSchedules().where((item) => item.id == scheduleId);
    if (schedules.isEmpty) {
      throw const AppException('排课不存在');
    }
    final schedule = schedules.first;
    final templateDate =
        occurrenceKeyTemplateDate(occurrenceKey) ?? occurrenceDate;
    if (schedule.recurrence != TutoringRecurrence.weekly &&
        schedule.recurrence != TutoringRecurrence.biweekly &&
        sessionId != null &&
        sessionId.trim().isNotEmpty) {
      cancelTutoringSessionRecord(sessionId);
    }
    switch (schedule.recurrence) {
      case TutoringRecurrence.dates:
        final next = [
          for (final date in schedule.selectedDates)
            if (date != occurrenceDate && date != templateDate) date,
        ];
        if (next.isEmpty) {
          repo.deleteSchedule(scheduleId);
        } else {
          repo.upsertSchedule(
            id: scheduleId,
            classId: schedule.classId,
            dayOfWeek: schedule.dayOfWeek,
            startTime: schedule.startTime,
            endTime: schedule.endTime,
            effectiveFrom: next.first,
            effectiveTo: schedule.effectiveTo,
            recurrence: TutoringRecurrence.dates,
            selectedDates: next,
            nowIso: _nowIso,
          );
        }
      case TutoringRecurrence.once:
        repo.deleteSchedule(scheduleId);
      case TutoringRecurrence.weekly:
      case TutoringRecurrence.biweekly:
        skipTutoringOccurrence(
          scheduleId: scheduleId,
          occurrenceDate: templateDate,
          startIso: startIso,
          endIso: endIso,
          occurrenceKey:
              occurrenceKey ?? buildOccurrenceKey(scheduleId, templateDate),
          sessionId: sessionId,
        );
    }
  }

  void deletePendingLesson(AgendaBlock block) {
    if (!canDeleteLesson(block)) {
      throw const AppException('无法删除该课程');
    }
    if (block.meta?.lessonType == 'trial' && block.meta?.sessionId != null) {
      deleteTrialSession(block.meta!.sessionId!);
      return;
    }
    if (block.meta?.scheduleId != null &&
        block.meta?.occurrenceDate != null &&
        block.meta?.scheduleMissing != true) {
      deleteAgendaOccurrence(
        scheduleId: block.meta!.scheduleId!,
        occurrenceDate: block.meta!.occurrenceDate!,
        startIso: block.start,
        endIso: block.end,
        sessionId: block.meta?.sessionId,
        occurrenceKey: block.meta?.occurrenceKey,
      );
      return;
    }
    if (block.meta?.orphanSession == true && block.meta?.sessionId != null) {
      cancelTutoringSessionRecord(block.meta!.sessionId!);
      return;
    }
    throw const AppException('无法删除该课程');
  }

  void toggleCustomTask({required String id, required bool completed}) {
    repo.updateCustomTaskStatus(
      id: id,
      status: completed ? CustomTaskStatus.done : CustomTaskStatus.planned,
      nowIso: _nowIso,
    );
  }

  void _syncSalary(TutoringSession session, TutoringClass tutoringClass) {
    syncSessionSalaryRecord(
      repo: repo,
      session: session,
      tutoringClass: tutoringClass,
      nowIso: _nowIso,
    );
  }
}

bool canMarkComplete(AgendaBlock block) {
  if (block.category != AgendaCategory.tutoring ||
      block.meta?.toggleable != true) {
    return false;
  }
  if (block.meta?.completionStatus != 'pending') return false;
  if (block.meta?.lessonType == 'trial') return block.meta?.sessionId != null;
  if (block.meta?.sessionId != null) return true;
  return block.meta?.scheduleId != null &&
      block.meta?.occurrenceDate != null &&
      block.meta?.scheduleMissing != true;
}

bool canWriteFeedback(AgendaBlock block) {
  if (block.meta?.sessionStatus == 'no_show') return false;
  if (block.category != AgendaCategory.tutoring) return false;
  if (block.meta?.completionStatus != 'completed') return false;
  final sessionId = block.meta?.sessionId?.trim() ?? '';
  return sessionId.isNotEmpty;
}

bool canCancelComplete(AgendaBlock block) {
  if (block.category != AgendaCategory.tutoring ||
      block.meta?.toggleable != true) {
    return false;
  }
  if (block.meta?.completionStatus != 'completed') return false;
  if (block.meta?.lessonType == 'trial') return block.meta?.sessionId != null;
  if (block.meta?.scheduleId != null &&
      block.meta?.occurrenceDate != null &&
      block.meta?.scheduleMissing != true) {
    return true;
  }
  return block.meta?.orphanSession == true && block.meta?.sessionId != null;
}

bool canConvertTrial(AgendaBlock block) {
  if (block.category != AgendaCategory.tutoring) return false;
  if (block.meta?.lessonType != 'trial') return false;
  if (block.meta?.completionStatus != 'completed') return false;
  if (block.meta?.trialConverted == true) return false;
  return (block.meta?.sessionId?.trim().isNotEmpty ?? false);
}

bool canCancelTrialConversion(AgendaBlock block) {
  if (block.category != AgendaCategory.tutoring) return false;
  if (block.meta?.lessonType != 'trial') return false;
  if (block.meta?.trialConverted != true) return false;
  return (block.meta?.sessionId?.trim().isNotEmpty ?? false);
}

bool canEditOccurrenceTime(AgendaBlock block) {
  if (block.meta?.salarySettled == true) return false;
  if (block.meta?.completionStatus == 'completed') return false;
  if (block.category != AgendaCategory.tutoring ||
      block.meta?.toggleable != true) {
    return false;
  }
  if (block.meta?.lessonType == 'trial') return block.meta?.sessionId != null;
  if (block.meta?.sessionId != null) return true;
  return block.meta?.scheduleId != null &&
      block.meta?.occurrenceDate != null &&
      block.meta?.scheduleMissing != true;
}

bool canMarkCustomComplete(AgendaBlock block) {
  return block.category == AgendaCategory.custom &&
      block.meta?.toggleable == true &&
      block.meta?.completionStatus == 'pending' &&
      block.meta?.customTaskId != null;
}

bool canCancelCustomComplete(AgendaBlock block) {
  return block.category == AgendaCategory.custom &&
      block.meta?.toggleable == true &&
      block.meta?.completionStatus == 'completed' &&
      block.meta?.customTaskId != null;
}

bool canDeleteCustomTask(AgendaBlock block) {
  return block.category == AgendaCategory.custom &&
      block.meta?.customTaskId != null;
}

bool canEditStudentColor(AgendaBlock block) {
  return block.category == AgendaCategory.tutoring &&
      (block.meta?.classId?.trim().isNotEmpty ?? false);
}

bool canEditBlockColor(AgendaBlock block) {
  if (canEditStudentColor(block)) return true;
  if (block.category == AgendaCategory.school &&
      (block.meta?.courseId?.trim().isNotEmpty ?? false)) {
    return true;
  }
  return block.category == AgendaCategory.custom &&
      (block.meta?.customTaskId?.trim().isNotEmpty ?? false);
}

bool canDeleteLesson(AgendaBlock block) {
  if (block.meta?.salarySettled == true) return false;
  if (block.category != AgendaCategory.tutoring ||
      block.meta?.toggleable != true) {
    return false;
  }
  if (block.meta?.completionStatus != 'pending') return false;
  if (block.meta?.lessonType == 'trial') {
    return block.meta?.sessionId != null;
  }
  if (block.meta?.scheduleId != null &&
      block.meta?.occurrenceDate != null &&
      block.meta?.scheduleMissing != true) {
    return true;
  }
  return block.meta?.orphanSession == true && block.meta?.sessionId != null;
}

String blockDetailLine(AgendaBlock block) {
  if (block.category == AgendaCategory.tutoring) {
    return tutoringMetaLine(block);
  }
  final time = '${formatAgendaTime(block.start)}–${formatAgendaTime(block.end)}';
  final pay = block.meta?.salaryAmount;
  if (block.category == AgendaCategory.custom && pay != null && pay > 0) {
    return '$time · 任务薪资 ¥${pay.toStringAsFixed(2)}';
  }
  return time;
}
