


import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/custom_task.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';




import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';

import 'package:teacher_time_manager/domain/services/institution_salary.dart';


import 'package:teacher_time_manager/domain/services/occurrence_helpers.dart';



import 'package:teacher_time_manager/domain/services/session_salary_sync.dart';


import 'package:teacher_time_manager/domain/services/trial_helpers.dart';

import 'package:teacher_time_manager/domain/services/week_agenda_aggregator.dart';
import '../../domain/ports/salary_operations.dart';
import '../../domain/models/salary_summary.dart';

class OfficialSalaryOperations implements SalaryOperations {
  const OfficialSalaryOperations(this.repo);
  final AgendaRepository repo;
  @override
  T runConsistent<T>(String nowIso, T Function() action) => withSalaryConsistency(repo, nowIso, action);
  @override
  void syncSession({required TutoringSession session, required TutoringClass tutoringClass, required String nowIso}) =>
    syncSessionSalaryRecord(repo: repo, session: session, tutoringClass: tutoringClass, nowIso: nowIso);
  @override
  MonthSalarySummary loadMonthSummary(String yearMonth) {
    final ym = yearMonth;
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

    var projectionIncomplete = false;
    if (rules != null && pendingRules.isNotEmpty) {
      final projection = rules.projectSalary(
        pendingRules,
        {for (final item in pendingRules) item['id'] as String},
        toLocalDateString(start),
        toLocalDateString(end),
      );
      projectionIncomplete = !projection.complete;
      if (projection.complete) {
        for (final fen in projection.deltas.values) {
          projected += fen / 100;
        }
      }
    }
    final notices = [
      ...?rules?.coverageNotices,
      if (unpricedTrials > 0) '待核算 $unpricedTrials 节试听（缺年级、机构或价格）',
      if (projectionIncomplete) '规则预估尚未完成',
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

}
