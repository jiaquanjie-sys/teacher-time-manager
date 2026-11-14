import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/data/repositories/stats_source_repository.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/domain/models/semester.dart';
import 'package:teacher_time_manager/domain/models/stats.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';
import 'package:teacher_time_manager/domain/services/institution_salary.dart';
import 'package:teacher_time_manager/domain/services/period_resolver.dart';
import 'package:teacher_time_manager/domain/services/teaching_week.dart';
import 'package:teacher_time_manager/domain/services/trial_helpers.dart';
import 'package:teacher_time_manager/domain/services/tutoring_stats_period.dart';

/// ST-010：< 15 分钟不计入有效学习。
int effectiveStudyDuration(int rawMinutes) => rawMinutes >= 15 ? rawMinutes : 0;

/// F-021：完成时长 ≥ 目标 50% 计为有效。
int creditedFitnessDuration(int durationMinutes, int targetMinutesPerSession) {
  return durationMinutes >= targetMinutesPerSession * 0.5 ? durationMinutes : 0;
}

class StatsReportService {
  StatsReportService({
    required this.agenda,
    required this.settings,
    required this.source,
  });

  final AgendaRepository agenda;
  final UserSettingsRepository settings;
  final StatsSourceRepository source;

  /// 按辅导统计所选自然月/自然年导出（对照 Vue `exportTutoringStatsReport`）。
  TutoringSalaryReport buildTutoringSalaryReportForStatsPeriod(
    TutoringStatsPeriod period,
  ) {
    final bounds = resolveTutoringStatsBounds(period);
    return _buildTutoringSalaryReport(
      start: bounds.start,
      end: bounds.end,
      includeConversionReward: true,
    );
  }

  /// R-024：辅导薪资固定按自然月，不受详情页周期选择影响。
  TutoringSalaryReport buildTutoringSalaryReport(DateTime anchor) {
    final bounds = monthBounds(anchor);
    return _buildTutoringSalaryReport(
      start: bounds.start,
      end: bounds.end,
      includeConversionReward: false,
    );
  }

  TutoringSalaryReport _buildTutoringSalaryReport({
    required DateTime start,
    required DateTime end,
    required bool includeConversionReward,
  }) {
    final startIso = start.toUtc().toIso8601String();
    final endIso = end.toUtc().toIso8601String();
    final classes = agenda.listClasses();
    final classById = {for (final item in classes) item.id: item};
    final institutions = agenda.listSalaryInstitutions();
    final institutionMap = institutionById(institutions);
    final sessions = agenda.listSessions(fromIso: startIso, toIso: endIso);
    final records =
        RulesFramework.withRulesRecords(agenda.db, agenda.listSalaryRecords());
    final recordBySession = {for (final item in records) item.sessionId: item};

    final completed = sessions.where((session) {
      if (session.status != TutoringSessionStatus.completed) return false;
      if (session.durationMinutes == null) return false;
      if (!includeConversionReward &&
          isConversionRewardSession(
            lessonType: lessonTypeToSql(session.lessonType),
            notes: session.notes,
          )) {
        return false;
      }
      final stamp =
          DateTime.tryParse(session.actualStart ?? session.scheduledAt);
      if (stamp == null) return false;
      final local = stamp.toLocal();
      return !local.isBefore(start) && local.isBefore(end);
    }).toList();

    final byClass = <String,
        ({int sessions, double hours, double calculated, double adjusted})>{};
    final rows = <TutoringSalarySessionRow>[];
    var calculatedTotal = 0.0;
    var adjustedTotal = 0.0;
    var settledTotal = 0.0;
    var unsettledTotal = 0.0;
    var totalHours = 0.0;

    for (final session in completed) {
      final record = recordBySession[session.id];
      final durationMinutes = session.durationMinutes ?? 0;
      final tutoringClass = classById[session.classId];
      final bonusRule = tutoringClass == null
          ? null
          : institutionMap[tutoringClass.institutionId ?? defaultInstitutionId]
              ?.studentHourBonusRule;
      final countedHours = session.isNoShow
          ? 0.0
          : session.lessonType == LessonType.trial
              ? (bonusRule?.hasTrialFlat == true
                  ? 0.0
                  : trialCountedHours(durationMinutes))
              : durationMinutes / 60;
      final calculatedAmount = record?.calculatedAmount ?? 0;
      final adjustedAmount = record == null
          ? calculatedAmount
          : effectiveRecordAmount(
              record.calculatedAmount, record.adjustedAmount);
      final isSettled = record?.isSettled ?? false;
      final className = session.lessonType == LessonType.trial
          ? trialSessionTitle(notes: session.notes)
          : (classById[session.classId]?.name ?? session.classId);
      final stamp =
          DateTime.tryParse(session.actualStart ?? session.scheduledAt);
      rows.add(
        TutoringSalarySessionRow(
          sessionId: session.id,
          date: stamp == null ? '' : toLocalDateString(stamp),
          className: session.isNoShow ? '$className · 鸽子课' : className,
          durationMinutes: durationMinutes,
          calculatedAmount: roundMoney(calculatedAmount),
          adjustedAmount: roundMoney(adjustedAmount),
          isSettled: isSettled,
          notes: session.notes,
        ),
      );
      totalHours += countedHours;
      calculatedTotal += calculatedAmount;
      adjustedTotal += adjustedAmount;
      if (isSettled) {
        settledTotal += adjustedAmount;
      } else {
        unsettledTotal += adjustedAmount;
      }
      final bucket = byClass[session.classId] ??
          (sessions: 0, hours: 0.0, calculated: 0.0, adjusted: 0.0);
      byClass[session.classId] = (
        sessions: bucket.sessions + 1,
        hours: bucket.hours + countedHours,
        calculated: bucket.calculated + calculatedAmount,
        adjusted: bucket.adjusted + adjustedAmount,
      );
    }

    rows.sort((a, b) => a.date.compareTo(b.date));

    return TutoringSalaryReport(
      totalSessions: completed.length,
      totalHours: roundMoney(totalHours),
      calculatedSalary: roundMoney(calculatedTotal),
      adjustedSalary: roundMoney(adjustedTotal),
      settledSalary: roundMoney(settledTotal),
      unsettledSalary: roundMoney(unsettledTotal),
      currency: 'CNY',
      byClass: [
        for (final entry in byClass.entries)
          TutoringSalaryClassRow(
            classId: entry.key,
            className: classById[entry.key]?.name ?? entry.key,
            sessions: entry.value.sessions,
            hours: roundMoney(entry.value.hours),
            calculated: roundMoney(entry.value.calculated),
            adjusted: roundMoney(entry.value.adjusted),
          ),
      ],
      sessions: rows,
      period: ResolvedPeriodBounds(
        kind: StatsPeriodKind.month,
        start: start,
        end: end,
      ),
    );
  }

  StudyReport buildStudyReport(StatsPeriod period) {
    final bounds = resolvePeriodBounds(
      period: period,
      semester: settings.activeSemester(),
    );
    final today = toLocalDateString(DateTime.now());
    final projects = source.listStudyProjects();
    final projectById = {for (final item in projects) item.id: item};
    final sessions = source.listStudySessions(
      fromIso: bounds.start.toUtc().toIso8601String(),
      toIso: bounds.end.toUtc().toIso8601String(),
    );
    final byCategory = <String, ({int minutes, int sessions})>{};
    var totalMinutes = 0;
    for (final session in sessions) {
      if (session.status != 'completed') continue;
      final credited = effectiveStudyDuration(session.durationMinutes ?? 0);
      if (credited <= 0) continue;
      totalMinutes += credited;
      final category = projectById[session.projectId]?.category ?? 'other';
      final bucket = byCategory[category] ?? (minutes: 0, sessions: 0);
      byCategory[category] = (
        minutes: bucket.minutes + credited,
        sessions: bucket.sessions + 1,
      );
    }
    return StudyReport(
      totalMinutes: totalMinutes,
      averageDailyMinutes: (totalMinutes / periodDayCount(bounds)).round(),
      byCategory: [
        for (final entry in byCategory.entries)
          StudyCategoryRow(
            category: entry.key,
            minutes: entry.value.minutes,
            sessions: entry.value.sessions,
          ),
      ],
      projectsCompleted:
          projects.where((item) => item.status == 'completed').length,
      projectsOverdue: projects.where((item) {
        if (item.status == 'completed') return false;
        final deadline = item.deadline;
        return deadline != null && deadline.compareTo(today) < 0;
      }).length,
      period: bounds,
    );
  }

  FitnessReport buildFitnessReport(StatsPeriod period) {
    final semester = settings.activeSemester();
    final bounds = resolvePeriodBounds(period: period, semester: semester);
    if (period.kind == StatsPeriodKind.week && semester != null) {
      final week = computeTeachingWeek(period.anchor, semester);
      if (week != null) {
        return _weekFitness(bounds, week, semester);
      }
    }
    if (period.kind == StatsPeriodKind.semester && semester != null) {
      return _semesterFitness(bounds, semester);
    }
    return _rangeFitness(bounds);
  }

  int get _weeklyTarget => source
      .listFitnessGoals()
      .where((item) => item.isActive)
      .fold<int>(0, (sum, item) => sum + item.targetSessionsPerWeek);

  FitnessReport _weekFitness(
    ResolvedPeriodBounds _,
    int week,
    Semester semester,
  ) {
    final start = addCalendarDays(
      parseDateOnly(semester.week1StartDate),
      (week - 1) * 7,
    );
    return _rangeFitness(
      ResolvedPeriodBounds(
        kind: StatsPeriodKind.week,
        start: start,
        end: addCalendarDays(start, 7),
      ),
      targetOverride: _weeklyTarget,
    );
  }

  FitnessReport _semesterFitness(
      ResolvedPeriodBounds bounds, Semester semester) {
    final totalWeeks = semester.totalTeachingWeeks;
    var rateSum = 0.0;
    var weeksCounted = 0;
    var done = 0;
    var target = 0;
    var doneMinutes = 0;
    for (var week = 1; week <= totalWeeks; week++) {
      final start = addCalendarDays(
        parseDateOnly(semester.week1StartDate),
        (week - 1) * 7,
      );
      final report = _rangeFitness(
        ResolvedPeriodBounds(
          kind: StatsPeriodKind.week,
          start: start,
          end: addCalendarDays(start, 7),
        ),
        targetOverride: source
            .listFitnessGoals()
            .where((item) => item.isActive)
            .fold<int>(0, (sum, item) => sum + item.targetSessionsPerWeek),
      );
      rateSum += report.achievementRate;
      weeksCounted += 1;
      done += report.sessionsCompleted;
      target += report.targetSessions;
      doneMinutes += report.totalMinutes;
    }
    return FitnessReport(
      sessionsCompleted: done,
      targetSessions: target,
      totalMinutes: doneMinutes,
      achievementRate: weeksCounted > 0 ? rateSum / weeksCounted : 0,
      period: bounds,
    );
  }

  FitnessReport _rangeFitness(
    ResolvedPeriodBounds bounds, {
    int? targetOverride,
  }) {
    final goals =
        source.listFitnessGoals().where((item) => item.isActive).toList();
    final goalById = {for (final item in goals) item.id: item};
    final plans = source.listFitnessPlans();
    final planById = {for (final item in plans) item.id: item};
    final logs = source.listFitnessLogs(
      fromIso: bounds.start.toUtc().toIso8601String(),
      toIso: bounds.end.toUtc().toIso8601String(),
    );
    var totalMinutes = 0;
    var sessionsCompleted = 0;
    for (final log in logs) {
      final started = DateTime.tryParse(log.startedAt);
      if (started == null) continue;
      final local = started.toLocal();
      if (local.isBefore(bounds.start) || !local.isBefore(bounds.end)) continue;
      final plan = log.planId == null ? null : planById[log.planId];
      final goal = plan == null ? null : goalById[plan.goalId];
      final credited = creditedFitnessDuration(
        log.durationMinutes,
        goal?.targetMinutesPerSession ?? 45,
      );
      if (credited <= 0) continue;
      sessionsCompleted += 1;
      totalMinutes += credited;
    }
    final targetSessions = targetOverride ??
        goals.fold<int>(0, (sum, item) => sum + item.targetSessionsPerWeek);
    return FitnessReport(
      sessionsCompleted: sessionsCompleted,
      targetSessions: targetSessions,
      totalMinutes: totalMinutes,
      achievementRate:
          targetSessions > 0 ? sessionsCompleted / targetSessions : 0,
      period: bounds,
    );
  }
}
