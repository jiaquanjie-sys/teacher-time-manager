import 'package:teacher_time_manager/domain/services/agenda_edit_service.dart';
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/custom_task.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';
import 'package:teacher_time_manager/domain/services/agenda_conflict.dart';
import 'package:teacher_time_manager/domain/services/conversion_reward_service.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';
import 'package:teacher_time_manager/domain/services/institution_deletion.dart';
import 'package:teacher_time_manager/domain/services/institution_salary.dart';
import 'package:teacher_time_manager/domain/services/institution_salary_rule_kind.dart';
import 'package:teacher_time_manager/domain/services/lesson_duration_presets.dart';
import 'package:teacher_time_manager/domain/services/occurrence_helpers.dart';
import 'package:teacher_time_manager/domain/services/school_schedule_service.dart';
import 'package:teacher_time_manager/domain/services/semester_calendar.dart';
import 'package:teacher_time_manager/domain/services/session_agenda_display.dart';
import 'package:teacher_time_manager/domain/services/session_salary_sync.dart';
import 'package:teacher_time_manager/domain/services/student_hour_bonus.dart';
import 'package:teacher_time_manager/domain/services/time_slot_utils.dart';
import 'package:teacher_time_manager/domain/services/trial_helpers.dart';
import 'package:teacher_time_manager/domain/services/tutoring_commands.dart';
import 'package:teacher_time_manager/domain/services/week_agenda_aggregator.dart';

class MonthSalarySummary {
  const MonthSalarySummary({
    required this.yearMonth,
    required this.completedHours,
    required this.sessionCount,
    required this.earnedSalary,
    required this.projectedSalary,
    required this.overtimeBonus,
    required this.records,
    this.rulesStatus = const {},
    this.rewards = const [],
    this.taskSalaries = const [],
    this.coverageNotices = const [],
  });

  final String yearMonth;
  final double completedHours;
  final int sessionCount;
  final double earnedSalary;
  final double projectedSalary;
  final double overtimeBonus;
  final List<({SalaryRecord record, TutoringSession session, String className})>
      records;

  /// 按规则计薪的课次：课次 ID → 确认状态（例如「待同步确认」）。
  final Map<String, RulesSessionSalary> rulesStatus;

  /// 本月课次触发的延迟权益兑现（例如转化奖励课），金额已计入 [earnedSalary]；
  /// 规则包声明 per_lesson 的可以像单节课一样单独标记结算。
  final List<({RulesRedemptionSalary salary, TutoringSession session, String className})> rewards;

  /// 计划日期落在本月、金额大于 0 的任务。已完成的计入 [earnedSalary]，未完成只计入预计。
  final List<({String id, String title, double amount, bool earned})> taskSalaries;

  /// 查询范围盖不住的期间总额，或不能分到单个机构的共同总额。不计入 [earnedSalary]。
  final List<String> coverageNotices;
}

class InstitutionComplexSalaryTrial {
  const InstitutionComplexSalaryTrial({
    required this.institution,
    required this.breakdown,
  });

  final SalaryInstitution institution;
  final ComplexSalaryBreakdown breakdown;
}

class TutoringService {
  TutoringService(this.repo, {this.clock = const SystemAppClock()})
      : commands = TutoringCommands(repo, clock: clock);

  final AgendaRepository repo;
  final AppClock clock;
  final TutoringCommands commands;

  String get _nowIso => clock.now().toUtc().toIso8601String();

  List<TutoringClass> listActiveStudents() {
    return [
      for (final item in repo.listClasses())
        if (item.isActive &&
            !isTrialPoolClass(name: item.name, subject: item.subject))
          item,
    ]..sort((a, b) => a.name.compareTo(b.name));
  }

  bool isStudentNameDuplicate(String name, {String? excludeId}) {
    final normalized = name.trim();
    if (normalized.isEmpty) return false;
    return repo.listClasses().any(
          (item) =>
              item.isActive &&
              item.name.trim() == normalized &&
              item.id != excludeId &&
              !isTrialPoolClass(name: item.name, subject: item.subject),
        );
  }

  TutoringClass upsertStudent({
    String? id,
    required String name,
    String subject = '',
    required String gradeLevel,
    double? customHourlyRate,
    String? institutionId,
    int defaultDurationMinutes = 60,
    String defaultLocation = '',
    String province = '',
    String city = '',
    String textbookVersionPreset = '',
    String textbookVersionCustom = '',
    String academicPerformance = '',
    String schoolProgress = '',
    bool isActive = true,
  }) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const AppException('学生姓名不能为空');
    }
    if (isStudentNameDuplicate(trimmed, excludeId: id)) {
      throw AppException('学生姓名「$trimmed」已存在，请使用不同姓名');
    }
    double? rate;
    if (customHourlyRate != null) {
      if (!hasCustomHourlyRate(customHourlyRate)) {
        throw const AppException(invalidCustomHourlyRateMessage);
      }
      rate = customHourlyRate;
    }
    final previous = id == null ? null : repo.listClasses().where((c) => c.id == id).firstOrNull;
    // 新学生必须走规则机构，或仅凭有效自定义时薪不选机构。
    // 探测未安装或不支持规则框架时明确拒绝，不回退旧机构，也不把空归属改挂到默认机构。
    final String? resolvedInstitution;
    if (previous == null) {
      final requested = institutionId?.trim() ?? '';
      resolvedInstitution = requested.isEmpty && hasCustomHourlyRate(rate)
          ? null
          : RulesInstitutionService.requireForNewStudent(repo, institutionId);
    } else {
      final requested = institutionId?.trim();
      resolvedInstitution = (requested == null || requested.isEmpty)
          ? previous.institutionId
          : requested;
      if (resolvedInstitution != null &&
          resolvedInstitution.isNotEmpty &&
          resolvedInstitution != previous.institutionId) {
        final target = repo
            .listSalaryInstitutions()
            .where((item) => item.id == resolvedInstitution)
            .firstOrNull;
        if (target == null || !target.rulesMode) {
          throw const AppException('不能把学生改挂到旧机构');
        }
      }
    }
    if (resolvedInstitution != null && (previous == null ||
        previous.institutionId != resolvedInstitution || previous.gradeLevel != gradeLevel)) {
      RulesInstitutionService(repo.db, now: clock.now).validateAssignedGrade(resolvedInstitution, gradeLevel);
    }
    return repo.upsertClass(
      id: id,
      name: trimmed,
      subject: subject.trim(),
      gradeLevel: gradeLevel,
      customHourlyRate: rate,
      institutionId: resolvedInstitution,
      defaultDurationMinutes: defaultDurationMinutes,
      defaultLocation: defaultLocation,
      province: province,
      city: city,
      textbookVersionPreset: textbookVersionPreset,
      textbookVersionCustom: textbookVersionCustom,
      academicPerformance: academicPerformance,
      schoolProgress: schoolProgress,
      isActive: isActive,
      nowIso: _nowIso,
    );
  }

  void deleteStudent(String id) {
    repo.deleteClass(id);
    // 已记课课程及其金额仍保留。若删完后已没有这类课程，未结算转化奖励失去依据，随薪资一起撤回。
    withSalaryConsistency(repo, _nowIso, () {
      commands.dropConversionRewardWithoutCourseBasis(id);
    });
  }

  String? _institutionOfClass(String classId) =>
      repo.classById(classId)?.institutionId;

  void _requireAssignedInstitution(String classId) {
    final student = repo.classById(classId);
    final institutionId = student?.institutionId?.trim() ?? '';
    final institution = institutionId.isEmpty
        ? null
        : repo.listSalaryInstitutions().where((item) => item.id == institutionId).firstOrNull;
    requireLessonStudentReady(
      student,
      institutionRulesMode: institution?.rulesMode,
    );
  }

  TutoringSchedule upsertSchedule({
    String? id,
    required String classId,
    required String startTime,
    required String endTime,
    required String effectiveFrom,
    String? effectiveTo,
    required TutoringRecurrence recurrence,
    List<String> selectedDates = const [],
    bool skipSchoolCheck = false,
  }) {
    if (id == null || id.trim().isEmpty) {
      _requireAssignedInstitution(classId);
      InstitutionDeletion.assertCanCreateSchedule(
          repo.db, _institutionOfClass(classId));
    }
    var from = effectiveFrom.trim();
    var dayOfWeek = 1;
    var dates = <String>[];

    if (recurrence == TutoringRecurrence.dates) {
      dates = [
        for (final item in {
          for (final raw in selectedDates) requireValidDateOnly(raw),
        })
          if (item.isNotEmpty) item,
      ]..sort();
      if (dates.isEmpty) {
        throw const AppException('请至少选择一个上课日期');
      }
      from = dates.first;
      dayOfWeek = jsDateToDayOfWeek(parseDateOnly(from));
    } else {
      from = requireValidDateOnly(from);
      dayOfWeek = jsDateToDayOfWeek(parseDateOnly(from));
    }
    if (effectiveTo != null && effectiveTo.trim().isNotEmpty) {
      requireValidDateOnly(effectiveTo);
    }

    final start = requireValidHhmm(startTime);
    final end = requireValidHhmm(endTime);
    if (diffMinutesHhmm(start, end) <= 0) {
      throw const AppException('结束时间须晚于开始时间');
    }

    _assertNoSameClassOverlap(
      classId: classId,
      excludeId: id,
      dayOfWeek: dayOfWeek,
      startTime: start,
      endTime: end,
      effectiveFrom: from,
      effectiveTo:
          effectiveTo?.trim().isEmpty == true ? null : effectiveTo?.trim(),
      recurrence: recurrence,
    );

    if (!skipSchoolCheck) {
      final school = SchoolScheduleService(repo, clock: clock);
      final to =
          effectiveTo?.trim().isEmpty == true ? null : effectiveTo?.trim();
      final conflict = checkProposedScheduleAgainstAgenda(
        effectiveFrom: from,
        dayOfWeek: dayOfWeek,
        startTime: start,
        endTime: end,
        recurrence: recurrence,
        selectedDates: dates,
        effectiveTo: to,
        semester: school.activeSemester,
        schoolEntries: school.loadActiveEntries(),
        schoolOverrides: AgendaEditService(repo).activeSchoolBlocks(),
        hiddenSchoolKeys: AgendaEditService(repo).hiddenSchoolKeys(),
        tutoringSchedules: repo.listSchedules(),
        sessions: repo.listSessions(),
        customTasks: repo.listCustomTasks(),
        tutoringClasses: repo.listClasses(),
        excludeScheduleId: id,
      );
      if (conflict.hasHardConflict) {
        throw AppException(
          conflict.message ?? '与已有课程或辅导时间冲突',
          code: 'T-003',
        );
      }
    }

    return repo.upsertSchedule(
      id: id,
      classId: classId,
      dayOfWeek: dayOfWeek,
      startTime: start,
      endTime: end,
      effectiveFrom: from,
      effectiveTo:
          effectiveTo?.trim().isEmpty == true ? null : effectiveTo?.trim(),
      recurrence: recurrence,
      selectedDates: dates,
      nowIso: _nowIso,
    );
  }

  void deleteSchedule(String id) => repo.deleteSchedule(id);

  TutoringSession recordSession({
    String? id,
    required String classId,
    required String scheduledAt,
    String? actualStart,
    String? actualEnd,
    required TutoringSessionStatus status,
    int? durationMinutes,
    LessonType lessonType = LessonType.regular,
    String notes = '',
    String? linkedScheduleId,
    String? occurrenceKey,
    String? trialKind,
    bool noShow = false,
  }) {
    if (id == null || id.trim().isEmpty) {
      _requireAssignedInstitution(classId);
      InstitutionDeletion.assertCanCreateSession(
        repo.db,
        institutionId: _institutionOfClass(classId),
        occurrenceKey: occurrenceKey,
      );
    }
    return withSalaryConsistency(repo, _nowIso, () {
      // 规则模式机构的任何课型都可以是鸽子课，怎么计薪由规则包决定（D41）。
      if (noShow &&
          (status != TutoringSessionStatus.completed ||
              (lessonType != LessonType.regular &&
                  !RulesScope.of(repo.db).classIds.contains(classId)))) {
        throw const AppException('只有正式课可以记为鸽子课');
      }
      if (id != null) {
        if (repo.sessionById(id)?.isNoShow == true)
          throw const AppException('鸽子课已记课，请先取消记课后再修改');
        final settled = repo.listSalaryRecords().any(
              (item) => item.sessionId == id && item.isSettled,
            );
        if (settled) {
          throw const AppException('该课时薪资已结算，无法修改或取消记课');
        }
      }
      if (status == TutoringSessionStatus.rescheduled &&
          (linkedScheduleId == null || linkedScheduleId.trim().isEmpty)) {
        throw const AppException('补课须关联原排课');
      }

      var minutes = durationMinutes;
      if (status == TutoringSessionStatus.completed) {
        final startIso = actualStart?.trim();
        if (startIso == null || startIso.isEmpty) {
          throw const AppException('已完成课时须提供实际开始时间');
        }
        if (actualEnd != null && actualEnd.trim().isNotEmpty) {
          final computed = durationMinutesFromRange(startIso, actualEnd);
          if (minutes == null) {
            minutes = computed;
          } else if (minutes != computed && notes.trim().isEmpty) {
            throw const AppException('手动覆盖时长时请填写备注');
          }
        }
        if (minutes != null && minutes > 180) {
          throw const AppException('单次时长超过 180 分钟，请确认后拆分或备注说明');
        }
      }

      final tutoringClass = repo.classById(classId);
      final saved = repo.upsertSession(
        id: id,
        classId: classId,
        scheduledAt: scheduledAt,
        actualStart: actualStart,
        actualEnd: actualEnd,
        status: status,
        durationMinutes: minutes,
        lessonType: lessonType,
        occurrenceKey: occurrenceKey,
        notes: notes,
        linkedScheduleId: linkedScheduleId,
        completionSnapshot: tutoringClass == null
            ? null
            : buildCompletionSnapshotJson(tutoringClass, noShow: noShow),
        trialKind: lessonType == LessonType.trial
            ? normalizeTrialKind(trialKind)
            : null,
        nowIso: _nowIso,
      );
      if (tutoringClass != null) {
        _syncSalary(saved, tutoringClass);
      }
      if (!noShow &&
          status == TutoringSessionStatus.completed &&
          lessonType == LessonType.regular) {
        tryGrantPendingConversionReward(classId, scheduledAt);
      }
      return saved;
    });
  }

  TutoringSession recordTrialSession({
    required String studentName,
    required String gradeLevel,
    required String scheduledAt,
    String? notes,
    String? institutionId,
    String? gradeLabel,
    String trialKind = trialKindNewSign,
  }) {
    final name = studentName.trim();
    if (name.isEmpty) {
      throw const AppException('请填写试听学生姓名');
    }
    final start = DateTime.tryParse(scheduledAt);
    if (start == null) {
      throw const AppException('试听时间无效');
    }
    // 新建试听一律待上，不因时间已过自动记课；记课须显式操作。
    // 试听是独立课次，不创建隐藏班级。
    final institution = institutionId?.trim() ?? '';
    if (institution.isEmpty) throw const AppException('试听必须选择机构');
    final assigned = repo
        .listSalaryInstitutions()
        .where((item) => item.id == institution)
        .firstOrNull;
    if (assigned != null && !assigned.rulesMode) {
      throw const AppException(legacyInstitutionLessonMessage);
    }
    final session = repo.upsertSession(
      classId: '',
      institutionId: institution,
      scheduledAt: start.toUtc().toIso8601String(),
      status: TutoringSessionStatus.scheduled,
      durationMinutes: trialDurationMinutes,
      lessonType: LessonType.trial,
      notes: formatTrialSessionNotes(name, notes),
      trialKind: normalizeTrialKind(trialKind),
      nowIso: _nowIso,
    );
    _insertTrialLesson(
      sessionId: session.id,
      studentName: name,
      gradeLevel: gradeLevel,
      scheduledAt: session.scheduledAt,
      institutionId: institutionId,
      notes: notes ?? '',
    );
    return session;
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
        final settled = repo.listSalaryRecords().any(
              (item) => item.sessionId == sessionId && item.isSettled,
            );
        if (settled) {
          throw const AppException('该课时薪资已结算，无法修改试听类型');
        }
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
      reconcileExpandConversionRewards(repo, _nowIso);
      return repo.sessionById(saved.id)!;
    });
  }

  TutoringClass convertTrialToStudent({
    required String trialSessionId,
    required String studentName,
    required String gradeLevel,
    String subject = '',
    double? customHourlyRate,
    String? institutionId,

    /// 新签默认发奖励，可显式禁用；扩科始终不发奖励。
    bool? grantConversionReward,
    String textbookVersionPreset = '',
    String textbookVersionCustom = '',
    String academicPerformance = '',
    String schoolProgress = '',
  }) {
    return withSalaryConsistency(repo, _nowIso, () {
      final session = repo.sessionById(trialSessionId);
      if (session == null || session.lessonType != LessonType.trial) {
        throw const AppException('试听课时不存在');
      }
      if (isTrialSessionConverted(session.notes)) {
        throw const AppException('该试听课已转化');
      }
      final saved = upsertStudent(
        name: studentName,
        subject: subject,
        gradeLevel: gradeLevel,
        customHourlyRate: customHourlyRate,
        institutionId: institutionId,
        textbookVersionPreset: textbookVersionPreset,
        textbookVersionCustom: textbookVersionCustom,
        academicPerformance: academicPerformance,
        schoolProgress: schoolProgress,
      );
      // 扩科不发奖励。新签默认发，调用方也可以显式关掉。
      final grant = normalizeTrialKind(session.trialKind) == trialKindNewSign &&
          (grantConversionReward ?? true);
      if (RulesScope.of(repo.db).classIds.contains(saved.id)) {
        _recordRulesConversion(session, saved, grant);
        return saved;
      }
      final rewardHours = grant
          ? resolveConversionRewardHours(
              saved.institutionId,
              saved.gradeLevel,
              repo.listSalaryInstitutions(),
            )
          : 0.0;
      var notes = appendTrialConversionMarker(
        session.notes,
        saved.id,
        pendingRewardHours: rewardHours > 0 ? rewardHours : null,
      );
      if (grantConversionReward == false) notes += '｜奖励禁用';
      repo.updateSessionNotes(id: session.id, notes: notes, nowIso: _nowIso);
      final refreshed = repo.sessionById(session.id);
      final pool = repo.classById(session.classId);
      if (refreshed != null && pool != null) {
        _syncSalary(refreshed, pool);
      }
      return saved;
    });
  }

  /// 取消试听转化：去掉转化标记、撤回转化奖励课时（若有）、停用转化出的学生。
  void cancelTrialConversion(String trialSessionId) {
    return withSalaryConsistency(repo, _nowIso, () {
      final session = repo.sessionById(trialSessionId);
      if (session == null || session.lessonType != LessonType.trial) {
        throw const AppException('试听课时不存在');
      }
      if (!isTrialSessionConverted(session.notes)) {
        throw const AppException('该试听课尚未转化');
      }
      final classId = extractConvertedClassId(session.notes);
      if (classId != null && classId.isNotEmpty) {
        for (final reward in repo.listSessions(classId: classId)) {
          if (reward.lessonType != LessonType.regular ||
              !isConversionRewardSession(
                lessonType: 'regular',
                notes: reward.notes,
              )) {
            continue;
          }
          final settled = repo.listSalaryRecords().any(
                (item) => item.sessionId == reward.id && item.isSettled,
              );
          if (settled) {
            throw const AppException('转化奖励已结算，无法取消转化');
          }
          repo.deleteSessionPermanently(reward.id);
        }
        final tutoringClass = repo.classById(classId);
        if (tutoringClass != null && tutoringClass.isActive) {
          upsertStudent(
            id: tutoringClass.id,
            name: tutoringClass.name,
            subject: tutoringClass.subject,
            gradeLevel: tutoringClass.gradeLevel,
            customHourlyRate: tutoringClass.customHourlyRate,
            institutionId: tutoringClass.institutionId,
            defaultDurationMinutes: tutoringClass.defaultDurationMinutes,
            defaultLocation: tutoringClass.defaultLocation,
            province: tutoringClass.province,
            city: tutoringClass.city,
            textbookVersionPreset: tutoringClass.textbookVersionPreset,
            textbookVersionCustom: tutoringClass.textbookVersionCustom,
            academicPerformance: tutoringClass.academicPerformance,
            schoolProgress: tutoringClass.schoolProgress,
            isActive: false,
          );
        }
      }
      repo.updateSessionNotes(
        id: session.id,
        notes: removeTrialConversionMarkers(session.notes),
        nowIso: _nowIso,
      );
      final withoutConversion = withoutTrialConversion(session.completionSnapshot);
      if (withoutConversion != session.completionSnapshot) {
        repo.db.execute(
            'UPDATE tutoring_sessions SET completion_snapshot = ?, updated_at = ? WHERE id = ?',
            [withoutConversion, _nowIso, session.id]);
      }
      final refreshed = repo.sessionById(session.id);
      final pool = repo.classById(session.classId);
      if (refreshed != null && pool != null) {
        _syncSalary(refreshed, pool);
      }
    });
  }

  /// 规则模式：转化事实写成试听课快照中的结构化记录，奖励由规则包的延迟权益决定；
  /// 备注只保留「转化→」显示标记，不再写待发奖励标记。
  void _recordRulesConversion(
      TutoringSession trial, TutoringClass student, bool rewardEnabled) {
    final rules = RulesFramework(repo.db);
    rules.assertEditable(
        classId: student.id, utcTimes: [trial.actualStart ?? trial.scheduledAt]);
    final now = clock.now().toUtc();
    final at = DateTime.fromMillisecondsSinceEpoch(now.millisecondsSinceEpoch,
            isUtc: true)
        .toIso8601String();
    final zone = rules.accountTimezone;
    repo.db.execute(
        'UPDATE tutoring_sessions SET notes = ?, completion_snapshot = ?, updated_at = ? WHERE id = ?',
        [
          appendTrialConversionMarker(trial.notes, student.id),
          withTrialConversion(trial.completionSnapshot,
              toClassId: student.id,
              at: at,
              localDate: salaryLocalParts(at, zone).date,
              timezone: zone,
              rewardEnabled: rewardEnabled),
          _nowIso,
          trial.id,
        ]);
  }

  bool tryGrantPendingConversionReward(String classId, String anchorAt) {
    return grantOnePendingConversionReward(
      repo: repo,
      clock: clock,
      classId: classId,
      anchorAt: anchorAt,
    );
  }

  SalaryInstitution upsertInstitution({
    String? id,
    required String name,
    String teacherName = '',
    InstitutionSalaryRuleKind salaryRuleKind =
        InstitutionSalaryRuleKind.gradeHourly,
    bool overtimeBonusEnabled = false,
    double overtimeBonusPerHour = 0,
    String overtimeBonusScope = 'excess_only',
    double? monthlyHourQuota,
    ComplexSalaryRule? complexSalaryRule,
    StudentHourBonusRule? studentHourBonusRule,
    List<int> lessonDurationPresets = const [],
    required List<InstitutionGradeRate> gradeRates,
  }) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const AppException('机构名称不能为空');
    }
    throw const AppException('旧机构已停止新增和配置修改，请使用规则机构');
    final sanitized = sanitizeInstitutionSalaryPayload(
      ruleKind: salaryRuleKind,
      overtimeBonusEnabled: overtimeBonusEnabled,
      overtimeBonusPerHour: overtimeBonusPerHour,
      overtimeBonusScope: overtimeBonusScope,
      monthlyHourQuota: monthlyHourQuota,
      complexSalaryRule: complexSalaryRule,
      studentHourBonusRule: studentHourBonusRule,
      gradeRates: gradeRates,
    );
    final caps = salaryRuleKind.capabilities;
    if (sanitized.gradeRates.isEmpty && !caps.allowEmptyGradeRates) {
      throw const AppException('须至少配置一个年级的时薪');
    }
    if (sanitized.overtimeBonusScope != 'excess_only' &&
        sanitized.overtimeBonusScope != 'all_hours') {
      throw const AppException('超课时范围无效');
    }
    final presets = normalizeLessonDurationPresets(lessonDurationPresets);
    final fulltimeLabel = fulltimeSalaryDisplayName;
    if (salaryRuleKind == InstitutionSalaryRuleKind.parttimeFulltime) {
      final rule = sanitized.complexSalaryRule;
      if (rule != null && rule.enabled) {
        if (rule.taskHours < 0) {
          throw AppException('$fulltimeLabel的任务课时不能为负');
        }
        if (rule.baseTiers.isEmpty) {
          throw AppException('$fulltimeLabel至少需要一档底薪占比');
        }
        for (final tier in rule.baseTiers) {
          if (tier.ratioMin < 0 ||
              tier.ratioMax <= tier.ratioMin ||
              tier.baseSalary < 0) {
            throw const AppException('底薪占比档配置无效');
          }
        }
        for (final tier in rule.ladderTiers) {
          if (tier.fromHour < 0 ||
              (tier.toHour != null && tier.toHour! <= tier.fromHour) ||
              tier.hourlyRate < 0) {
            throw const AppException('超额阶梯档配置无效');
          }
        }
        for (final row in rule.gradeRates) {
          if (row.gradeLevel.trim().isEmpty || row.gradeLabel.trim().isEmpty) {
            throw AppException('$fulltimeLabel年级代号与标签不能为空');
          }
          if (row.rates.any((item) => item < 0)) {
            throw AppException('$fulltimeLabel年级单价不能为负');
          }
        }
      }
    }
    if (salaryRuleKind == InstitutionSalaryRuleKind.studentHourBonus) {
      final bonus = sanitized.studentHourBonusRule;
      if (bonus == null || !bonus.enabled) {
        throw const AppException('须配置并启用累计课时加价规则');
      }
      for (final tier in bonus.tiers) {
        if (tier.afterHours < 0 || tier.addPerHour < 0) {
          throw const AppException('累计课时加价档配置无效');
        }
      }
      final flat = bonus.trialFlat;
      if (flat != null &&
          (flat.newSignConverted < 0 ||
              flat.newSignUnconverted < 0 ||
              flat.expandConverted < 0 ||
              flat.expandUnconverted < 0)) {
        throw const AppException('试听一口价不能为负');
      }
    }
    for (final rate in sanitized.gradeRates) {
      if (rate.gradeLevel.trim().isEmpty || rate.gradeLabel.trim().isEmpty) {
        throw const AppException('年级代号与标签不能为空');
      }
      if (rate.hourlyRate < 0 ||
          rate.trialRate < 0 ||
          rate.conversionRewardHours < 0) {
        throw const AppException('单价与转化奖励课时不能为负');
      }
    }
    return withSalaryConsistency(
        repo,
        _nowIso,
        () => repo.upsertSalaryInstitution(
              id: id,
              name: trimmed,
              teacherName: teacherName.trim(),
              salaryRuleKind: salaryRuleKind.storageValue,
              overtimeBonusEnabled: sanitized.overtimeBonusEnabled,
              overtimeBonusPerHour: sanitized.overtimeBonusPerHour,
              overtimeBonusScope: sanitized.overtimeBonusScope,
              monthlyHourQuota: sanitized.monthlyHourQuota,
              complexSalaryRule: sanitized.complexSalaryRule,
              studentHourBonusRule: sanitized.studentHourBonusRule,
              lessonDurationPresets: presets,
              gradeRates: sanitized.gradeRates,
              nowIso: _nowIso,
            ));
  }

  SalaryInstitution setComplexSalaryEnabled(String id, bool enabled) {
    final current = repo
        .listSalaryInstitutions()
        .where((item) => item.id == id)
        .firstOrNull;
    if (current == null) {
      throw const AppException('机构不存在');
    }
    ComplexSalaryRule? rule = current.complexSalaryRule;
    if (enabled) {
      rule = (rule ?? defaultComplexSalaryRule()).copyWith(enabled: true);
    } else if (rule != null) {
      rule = rule.copyWith(enabled: false);
    }
    return upsertInstitution(
      id: current.id,
      name: current.name,
      teacherName: current.teacherName,
      salaryRuleKind: parseInstitutionSalaryRuleKind(current.salaryRuleKind),
      overtimeBonusEnabled: current.overtimeBonusEnabled,
      overtimeBonusPerHour: current.overtimeBonusPerHour,
      overtimeBonusScope: current.overtimeBonusScope,
      monthlyHourQuota: current.monthlyHourQuota,
      complexSalaryRule: rule,
      studentHourBonusRule: current.studentHourBonusRule,
      lessonDurationPresets: current.lessonDurationPresets,
      gradeRates: current.gradeRates,
    );
  }

  List<InstitutionComplexSalaryTrial> loadInstitutionComplexSalaryTrials([
    String? yearMonth,
  ]) {
    final now = clock.now();
    final ym =
        yearMonth ?? '${now.year}-${now.month.toString().padLeft(2, '0')}';
    final parts = ym.split('-').map(int.parse).toList();
    final start = DateTime(parts[0], parts[1], 1);
    final end = DateTime(parts[0], parts[1] + 1, 1).subtract(
      const Duration(milliseconds: 1),
    );
    final sessions = repo.listSessions(
      fromIso: start.toUtc().toIso8601String(),
      toIso: end.toUtc().toIso8601String(),
    );
    final classes = {for (final item in repo.listClasses()) item.id: item};
    final institutionsForTrial = {
      for (final item in repo.listSalaryInstitutions()) item.id: item
    };
    final summaries = <String,
        ({
      double completedHours,
      double seniorHours,
      int sessionCount,
      Map<String, double> hoursByGrade,
    })>{};
    for (final session in sessions) {
      if (session.status != TutoringSessionStatus.completed ||
          !isRegularFormalTutoringSession(session)) {
        continue;
      }
      final tutoringClass = classes[session.classId];
      if (tutoringClass == null) continue;
      final institutionId = tutoringClass.institutionId?.trim() ?? '';
      if (institutionId.isEmpty) continue;
      final hours = (session.durationMinutes ?? 0) / 60;
      final current = summaries[institutionId] ??
          (
            completedHours: 0.0,
            seniorHours: 0.0,
            sessionCount: 0,
            hoursByGrade: <String, double>{},
          );
      final hoursByGrade = Map<String, double>.from(current.hoursByGrade);
      // 将自定义年级 key 归一化为规则中的标准 key
      final _instForNorm = institutionsForTrial[institutionId];
      final _ruleForNorm = _instForNorm?.complexSalaryRule;
      final normalizedGradeForTrial = _ruleForNorm != null
          ? normalizeComplexSalaryGradeLevel(
              tutoringClass.gradeLevel,
              _ruleForNorm,
              institutionGradeRates: _instForNorm?.gradeRates ?? [],
            )
          : tutoringClass.gradeLevel;
      hoursByGrade[normalizedGradeForTrial] =
          (hoursByGrade[normalizedGradeForTrial] ?? 0) + hours;
      summaries[institutionId] = (
        completedHours: current.completedHours + hours,
        seniorHours: current.seniorHours +
            (isSeniorGradeLevel(tutoringClass.gradeLevel) ? hours : 0),
        sessionCount: current.sessionCount + 1,
        hoursByGrade: hoursByGrade,
      );
    }
    final results = <InstitutionComplexSalaryTrial>[];
    for (final institution in repo.listSalaryInstitutions()) {
      final rule = institution.complexSalaryRule;
      if (rule == null || !rule.isUsable) continue;
      final summary = summaries[institution.id] ??
          (
            completedHours: 0.0,
            seniorHours: 0.0,
            sessionCount: 0,
            hoursByGrade: <String, double>{},
          );
      final breakdown = computeComplexSalaryBreakdown(
        institution: institution,
        input: ComplexSalaryMonthInput(
          yearMonth: ym,
          completedHours: summary.completedHours,
          seniorHours: summary.seniorHours,
          sessionCount: summary.sessionCount,
          hoursByGrade: summary.hoursByGrade,
        ),
      );
      if (breakdown == null) continue;
      results.add(
        InstitutionComplexSalaryTrial(
          institution: institution,
          breakdown: breakdown,
        ),
      );
    }
    return results
      ..sort((a, b) => a.institution.name.compareTo(b.institution.name));
  }

  void deleteInstitution(String id) => repo.deleteSalaryInstitution(id);

  SalaryRecord settleSalary(String recordId) {
    if (recordId.startsWith('rules:')) {
      throw const AppException('按规则计薪的课次由服务器复算后结算，请联网后再结算');
    }
    return repo.settleSalaryRecord(recordId, nowIso: _nowIso);
  }

  MonthSalarySummary loadMonthSummary([String? yearMonth]) {
    final now = clock.now();
    final ym =
        yearMonth ?? '${now.year}-${now.month.toString().padLeft(2, '0')}';
    final parts = ym.split('-').map(int.parse).toList();
    final start = DateTime(parts[0], parts[1], 1);
    final end = DateTime(parts[0], parts[1] + 1, 1)
        .subtract(const Duration(milliseconds: 1));
    final startIso = start.toUtc().toIso8601String();
    final endIso = end.toUtc().toIso8601String();

    final classes = repo.listClasses();
    final classById = {for (final item in classes) item.id: item};
    final institutions = repo.listSalaryInstitutions();
    final sessions = repo.listSessions(fromIso: startIso, toIso: endIso);
    final allSessions = repo.listSessions();
    final records = repo.listSalaryRecords();
    final recordBySession = {for (final item in records) item.sessionId: item};
    final rulesScope = RulesScope.of(repo.db);
    final rules = rulesScope.isEmpty ? null : RulesFramework(repo.db);
    final rulesStatus = rules?.sessionSalaries() ?? const {};
    for (final record in rules?.salaryRecords() ?? const <SalaryRecord>[]) {
      recordBySession[record.sessionId] = record;
    }
    bool rulesPriced(TutoringSession s) =>
        rulesStatus[s.id] != null && rulesStatus[s.id]!.status != 'frozen';

    final completed = sessions.where((item) {
      if (item.status != TutoringSessionStatus.completed) return false;
      final stamp = DateTime.tryParse(item.actualStart ?? item.scheduledAt);
      if (stamp == null) return false;
      final local = stamp.toLocal();
      return !local.isBefore(start) && !local.isAfter(end);
    }).toList();

    var completedHours = 0.0;
    var earned = 0.0;
    for (final session in completed) {
      final minutes = session.durationMinutes ??
          (session.lessonType == LessonType.trial ? trialDurationMinutes : 0);
      completedHours += session.isNoShow
          ? 0
          : session.lessonType == LessonType.trial
              ? trialCountedHours(minutes)
              : minutes / 60;
      final record = recordBySession[session.id];
      final replaced = rulesStatus[session.id]?.status == 'replaced';
      if (record != null && !replaced) {
        earned += effectiveRecordAmount(
            record.calculatedAmount, record.adjustedAmount);
      }
    }
    final legacyCompleted = rules == null
        ? completed
        : [for (final s in completed) if (!rulesPriced(s)) s];
    earned +=
        computeInstitutionOvertimeBonus(institutions, classes, legacyCompleted);
    if (rules != null) {
      final first = '${parts[0].toString().padLeft(4, '0')}-${parts[1].toString().padLeft(2, '0')}-01';
      final next = DateTime(parts[0], parts[1] + 1, 1);
      final after = '${next.year.toString().padLeft(4, '0')}-${next.month.toString().padLeft(2, '0')}-01';
      earned += rules.periodAndRewardTotal(first, after,
          sessionIdsInRange: {for (final s in completed) s.id});
    }
    // 部分回退时保留的兑现原账：机构已回到旧算法，旧算法不再另记这笔奖励课（D18）。
    final kept = RulesFramework.keptRedemptions(repo.db);
    earned += RulesFramework.keptRedemptionTotal(repo.db, {for (final s in completed) s.id});

    final lookup = buildInstitutionRateLookup(institutions);
    final trialLookup = buildInstitutionTrialRateLookup(institutions);
    var projected = earned;
    var unpricedTrials = 0;
    final pendingRules = <Map<String, Object?>>[];

    final blocks = repo.getTutoringBlocks(start: start, end: end);
    for (final block in blocks) {
      final blockStart = DateTime.tryParse(block.start);
      if (blockStart == null) continue;
      final occurrenceDate = toLocalDateString(blockStart);
      final occurrenceKey =
          buildOccurrenceKey(block.sourceEntityId, occurrenceDate);
      if (isOccurrenceSkipped(
            allSessions,
            occurrenceKey,
            block.sourceEntityId,
            occurrenceDate,
          ) ||
          isOccurrenceRelocated(
              allSessions, block.sourceEntityId, occurrenceDate) ||
          sessionCoversScheduleOccurrence(
            allSessions,
            block.sourceEntityId,
            occurrenceDate,
            occurrenceKey,
          )) {
        continue;
      }
      final schedule =
          repo.listSchedules().where((item) => item.id == block.sourceEntityId);
      if (schedule.isEmpty) continue;
      if (isOccurrenceCompleted(
        sessions,
        occurrenceKey,
        block.sourceEntityId,
        occurrenceDate,
      )) {
        continue;
      }
      final tutoringClass = classById[schedule.first.classId];
      if (tutoringClass == null) continue;
      // 规则模式待上正式课不走旧算法，改由规则投影计入预计，不计入已得。
      if (rulesScope.classIds.contains(tutoringClass.id)) {
        final minutes = durationMinutesFromRange(block.start, block.end);
        pendingRules.add({
          'id': occurrenceKey,
          'class_id': tutoringClass.id,
          'scheduled_at': block.start,
          'duration_minutes': minutes <= 0 ? 60 : minutes,
          'lesson_type': 'regular',
          'status': 'scheduled',
          'institution_id': tutoringClass.institutionId,
        });
        continue;
      }
      final minutes = durationMinutesFromRange(block.start, block.end);
      final durationMinutes = minutes <= 0 ? 60 : minutes;
      final institution =
          institutionById(institutions)[tutoringClass.institutionId];
      final bonusRule = institution?.studentHourBonusRule;
      final phantom = TutoringSession(
        id: 'pending:$occurrenceKey',
        classId: tutoringClass.id,
        scheduledAt: block.start,
        actualStart: null,
        actualEnd: null,
        status: TutoringSessionStatus.scheduled,
        durationMinutes: durationMinutes,
        lessonType: LessonType.regular,
        occurrenceKey: occurrenceKey,
        notes: '',
        linkedScheduleId: block.sourceEntityId,
        completionSnapshot: null,
      );
      projected += calculateSessionSalary(
        gradeLevel: tutoringClass.gradeLevel,
        lessonType: 'regular',
        durationMinutes: durationMinutes,
        customHourlyRate: tutoringClass.customHourlyRate,
        institutionHourlyRate:
            hasCustomHourlyRate(tutoringClass.customHourlyRate)
                ? null
                : resolveInstitutionHourlyRate(
                    tutoringClass.gradeLevel,
                    tutoringClass.institutionId,
                    lookup,
                  ),
        institutionTrialRate:
            hasCustomHourlyRate(tutoringClass.customHourlyRate)
                ? null
                : resolveInstitutionTrialRate(
                    tutoringClass.gradeLevel,
                    tutoringClass.institutionId,
                    trialLookup,
                  ),
        studentHourBonusRule: bonusRule,
        priorCompletedHours: bonusRule != null && bonusRule.isUsable
            ? priorCompletedRegularHoursFromList(
                sessions: allSessions,
                current: phantom,
              )
            : 0,
      );
    }

    for (final session in sessions) {
      if (session.lessonType != LessonType.trial) continue;
      if (session.status == TutoringSessionStatus.cancelled) continue;
      if (session.status == TutoringSessionStatus.completed) continue;
      final tutoringClass = classById[session.classId];
      if (tutoringClass == null) {
        final rows = repo.db.select(
          "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'trial_lessons'",
        );
        if (rows.isEmpty) {
          unpricedTrials += 1;
          continue;
        }
        final detail = repo.db.select(
          'SELECT institution_id, grade_level FROM trial_lessons WHERE session_id = ?',
          [session.id],
        );
        final grade = detail.isEmpty ? '' : (detail.first['grade_level'] as String? ?? '').trim();
        final instId = detail.isEmpty ? null : detail.first['institution_id'] as String?;
        if (grade.isEmpty || instId == null || instId.trim().isEmpty) {
          unpricedTrials += 1;
          continue;
        }
        final institution = institutionById(institutions)[instId];
        projected += calculateSessionSalary(
          gradeLevel: grade,
          lessonType: 'trial',
          durationMinutes: session.durationMinutes ?? trialDurationMinutes,
          customHourlyRate: null,
          institutionHourlyRate: resolveInstitutionHourlyRate(grade, instId, lookup),
          institutionTrialRate: resolveInstitutionTrialRate(grade, instId, trialLookup),
          studentHourBonusRule: institution?.studentHourBonusRule,
          trialKind: session.trialKind,
          trialConverted: isTrialSessionConverted(session.notes),
        );
        continue;
      }
      if (rulesScope.classIds.contains(tutoringClass.id)) continue;
      final institution =
          institutionById(institutions)[tutoringClass.institutionId];
      projected += calculateSessionSalary(
        gradeLevel: tutoringClass.gradeLevel,
        lessonType: 'trial',
        durationMinutes: session.durationMinutes ?? trialDurationMinutes,
        customHourlyRate: tutoringClass.customHourlyRate,
        institutionHourlyRate:
            hasCustomHourlyRate(tutoringClass.customHourlyRate)
                ? null
                : resolveInstitutionHourlyRate(
                    tutoringClass.gradeLevel,
                    tutoringClass.institutionId,
                    lookup,
                  ),
        institutionTrialRate:
            hasCustomHourlyRate(tutoringClass.customHourlyRate)
                ? null
                : resolveInstitutionTrialRate(
                    tutoringClass.gradeLevel,
                    tutoringClass.institutionId,
                    trialLookup,
                  ),
        studentHourBonusRule: institution?.studentHourBonusRule,
        trialKind: session.trialKind,
        trialConverted: isTrialSessionConverted(session.notes),
      );
    }

    final rows = [
      for (final session in completed)
        if (recordBySession[session.id] != null)
          (
            record: recordBySession[session.id]!,
            session: session,
            className: session.lessonType == LessonType.trial
                ? trialSessionTitle(notes: session.notes)
                : (classById[session.classId]?.name ?? session.classId),
          ),
    ]..sort((a, b) => b.session.scheduledAt.compareTo(a.session.scheduledAt));
    final completedById = {for (final s in completed) s.id: s};
    String nameOf(TutoringSession s) => classById[s.classId]?.name ?? s.classId;
    final rewards = [
      for (final r in rules?.redemptionSalaries() ?? const <RulesRedemptionSalary>[])
        if (completedById[r.sessionId] case final session?) (salary: r, session: session, className: nameOf(session)),
      for (final e in kept.entries)
        if (completedById[e.value.sessionId] case final session?)
          (
            salary: RulesRedemptionSalary(
                sourceId: e.key,
                sessionId: session.id,
                settlement: 'per_lesson',
                status: 'kept',
                title: '奖励兑现',
                confirmedFen: e.value.fen,
                settled: true),
            session: session,
            className: nameOf(session),
          ),
    ]..sort((a, b) => b.session.scheduledAt.compareTo(a.session.scheduledAt));

    final taskPay = _taskSalaryInMonth(parts[0], parts[1]);
    earned += taskPay.earned;
    projected += taskPay.projected;

    final hasRewardTable = repo.db
        .select(
            "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'salary_rewards'")
        .isNotEmpty;
    if (hasRewardTable) {
      final counted = {for (final r in rewards) r.session.id};
      for (final session in completed) {
        if (session.lessonType != LessonType.trial) continue;
        if (counted.contains(session.id)) continue;
        for (final row in repo.db.select(
          'SELECT amount FROM salary_rewards WHERE source_session_id = ?',
          [session.id],
        )) {
          earned += (row['amount'] as num?)?.toDouble() ?? 0;
        }
      }
    }

    if (rules != null && pendingRules.isNotEmpty) {
      final projection = rules.projectSalary(
        pendingRules,
        {for (final item in pendingRules) item['id'] as String},
        toLocalDateString(start),
        toLocalDateString(end),
      );
      for (final fen in projection.deltas.values) {
        projected += fen / 100;
      }
    }
    final notices = [
      ...?rules?.coverageNotices,
      if (unpricedTrials > 0) '待核算 $unpricedTrials 节试听（缺年级、机构或价格）',
    ];

    return MonthSalarySummary(
      yearMonth: ym,
      completedHours: roundMoney(completedHours),
      sessionCount: completed.length,
      earnedSalary: roundMoney(earned),
      projectedSalary: roundMoney(projected < earned ? earned : projected),
      overtimeBonus: computeInstitutionOvertimeBonus(
          institutions, classes, legacyCompleted),
      records: rows,
      rulesStatus: rulesStatus,
      rewards: rewards,
      taskSalaries: taskPay.lines,
      coverageNotices: notices,
    );
  }

  ({double earned, double projected, List<({String id, String title, double amount, bool earned})> lines})
      _taskSalaryInMonth(int year, int month) {
    var earned = 0.0;
    var projected = 0.0;
    final lines = <({String id, String title, double amount, bool earned})>[];
    for (final task in repo.listCustomTasks()) {
      final amount = task.payableSalary;
      if (amount <= 0 || task.status == CustomTaskStatus.skipped) continue;
      final at = DateTime.tryParse(task.scheduledAt)?.toLocal();
      if (at == null || at.year != year || at.month != month) continue;
      final done = task.status == CustomTaskStatus.done;
      projected += amount;
      if (done) earned += amount;
      lines.add((id: task.id, title: task.title, amount: amount, earned: done));
    }
    lines.sort((a, b) => a.title.compareTo(b.title));
    return (earned: earned, projected: projected, lines: lines);
  }

  void _insertTrialLesson({
    required String sessionId,
    required String studentName,
    required String gradeLevel,
    required String scheduledAt,
    required String? institutionId,
    required String notes,
  }) {
    final exists = repo.db.select(
        "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'trial_lessons'");
    if (exists.isEmpty) return;
    repo.db.execute(
        'INSERT INTO trial_lessons(id, student_name, grade_level, scheduled_at, institution_id, '
        'session_id, notes, status, created_at, updated_at) VALUES (?,?,?,?,?,?,?,?,?,?)',
        [
          sessionId,
          studentName,
          gradeLevel,
          scheduledAt,
          institutionId,
          sessionId,
          notes,
          'scheduled',
          _nowIso,
          _nowIso,
        ]);
  }

  void _assertNoSameClassOverlap({
    required String classId,
    String? excludeId,
    required int dayOfWeek,
    required String startTime,
    required String endTime,
    required String effectiveFrom,
    String? effectiveTo,
    required TutoringRecurrence recurrence,
  }) {
    if (recurrence == TutoringRecurrence.once ||
        recurrence == TutoringRecurrence.dates) {
      return;
    }
    final startMin = _hhmmToMinutes(startTime);
    final endMin = _hhmmToMinutes(endTime);
    for (final other in repo.listSchedules(classId: classId)) {
      if (other.id == excludeId) continue;
      if (other.recurrence == TutoringRecurrence.once ||
          other.recurrence == TutoringRecurrence.dates) {
        continue;
      }
      if (other.dayOfWeek != dayOfWeek) continue;
      if (!_dateRangesOverlap(
        effectiveFrom,
        effectiveTo,
        other.effectiveFrom,
        other.effectiveTo,
      )) {
        continue;
      }
      final otherStart = _hhmmToMinutes(other.startTime);
      final otherEnd = _hhmmToMinutes(other.endTime);
      if (startMin < otherEnd && otherStart < endMin) {
        throw const AppException('同一班级在该星期与时间段已有排课重叠');
      }
    }
  }

  bool _dateRangesOverlap(
      String fromA, String? toA, String fromB, String? toB) {
    final startA = parseDateOnly(fromA);
    final endA = toA == null || toA.isEmpty ? null : parseDateOnly(toA);
    final startB = parseDateOnly(fromB);
    final endB = toB == null || toB.isEmpty ? null : parseDateOnly(toB);
    if (endA != null && endA.isBefore(startB)) return false;
    if (endB != null && endB.isBefore(startA)) return false;
    return true;
  }

  int _hhmmToMinutes(String hhmm) {
    final parts = normalizeHhmm(hhmm).split(':').map(int.parse).toList();
    return parts[0] * 60 + parts[1];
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
