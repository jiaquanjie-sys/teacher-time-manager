import '../ports/salary_operations.dart';
import '../models/salary_summary.dart';
export '../models/salary_summary.dart';
import 'package:teacher_time_manager/domain/services/agenda_edit_service.dart';
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';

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

import 'package:teacher_time_manager/domain/services/school_schedule_service.dart';
import 'package:teacher_time_manager/domain/services/semester_calendar.dart';
import 'package:teacher_time_manager/domain/services/session_agenda_display.dart';

import 'package:teacher_time_manager/domain/services/student_hour_bonus.dart';
import 'package:teacher_time_manager/domain/services/time_slot_utils.dart';
import 'package:teacher_time_manager/domain/services/trial_helpers.dart';
import 'package:teacher_time_manager/domain/services/tutoring_commands.dart';


class InstitutionComplexSalaryTrial {
  const InstitutionComplexSalaryTrial({
    required this.institution,
    required this.breakdown,
  });

  final SalaryInstitution institution;
  final ComplexSalaryBreakdown breakdown;
}

class TutoringService {
  TutoringService(this.repo, {required this.salary, this.clock = const SystemAppClock()})
      : commands = TutoringCommands(repo, salary: salary, clock: clock);

  final AgendaRepository repo;
  final SalaryOperations salary;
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
      // 未传机构时保留原归属。自定义时薪学生显式传空字符串，表示改为不选机构。
      final explicitUnassign = institutionId != null &&
          (requested == null || requested.isEmpty) &&
          hasCustomHourlyRate(rate);
      resolvedInstitution = explicitUnassign
          ? null
          : ((requested == null || requested.isEmpty)
              ? previous.institutionId
              : requested);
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
    salary.runConsistent(_nowIso, () {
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
        schoolOverrides: AgendaEditService(repo, salary: salary).activeSchoolBlocks(),
        hiddenSchoolKeys: AgendaEditService(repo, salary: salary).hiddenSchoolKeys(),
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
    return salary.runConsistent(_nowIso, () {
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
    return salary.runConsistent(_nowIso, () {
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
    return salary.runConsistent(_nowIso, () {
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
    return salary.runConsistent(_nowIso, () {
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
    return salary.runConsistent(_nowIso,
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
    return salary.loadMonthSummary(yearMonth ?? '${now.year}-${now.month.toString().padLeft(2, '0')}');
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
    salary.syncSession(
      session: session,
      tutoringClass: tutoringClass,
      nowIso: _nowIso,
    );
  }
}
