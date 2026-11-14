import 'package:teacher_time_manager/domain/services/student_hour_bonus.dart';
import 'package:teacher_time_manager/data/db/transaction.dart';
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';
import 'package:teacher_time_manager/domain/services/institution_salary.dart';
import 'package:teacher_time_manager/domain/services/trial_helpers.dart';

/// 发放一笔待处理的试听转化奖励。
///
/// 产品规则是每次正式课记课最多兑现一笔，不在这里循环发清。
bool grantOnePendingConversionReward({
  required AgendaRepository repo,
  required AppClock clock,
  required String classId,
  required String anchorAt,
  String? trialSessionId,
}) {
  return inTransaction(repo.db, () {
    // 规则模式学生的转化奖励是结构化延迟权益，由规则框架兑现。
    if (RulesScope.of(repo.db).classIds.contains(classId)) return false;
    reconcileExpandConversionRewards(
        repo, clock.now().toUtc().toIso8601String());
    final trials = repo.listSessions().where(
          (item) =>
              item.lessonType == LessonType.trial &&
              (trialSessionId == null || item.id == trialSessionId) &&
              normalizeTrialKind(item.trialKind) == trialKindNewSign &&
              extractConvertedClassId(item.notes) == classId &&
              isTrialConversionRewardPending(item.notes),
        );
    if (trials.isEmpty) return false;
    final trial = trials.first;
    final hours = extractTrialConversionRewardPendingHours(trial.notes);
    if (hours == null || hours <= 0) return false;

    final tutoringClass = repo.classById(classId);
    if (tutoringClass == null) return false;

    final nowIso = clock.now().toUtc().toIso8601String();
    final durationMinutes = (hours * 60).round();
    final start = DateTime.tryParse(anchorAt) ?? clock.now();
    final end = start.add(Duration(minutes: durationMinutes));
    final reward = repo.upsertSession(
      classId: classId,
      scheduledAt: start.toUtc().toIso8601String(),
      actualStart: start.toUtc().toIso8601String(),
      actualEnd: end.toUtc().toIso8601String(),
      status: TutoringSessionStatus.completed,
      durationMinutes: durationMinutes,
      lessonType: LessonType.regular,
      notes: formatConversionRewardNote(hours),
      nowIso: nowIso,
    );

    final institutions = repo.listSalaryInstitutions();
    final lookup = buildInstitutionRateLookup(institutions);
    final trialLookup = buildInstitutionTrialRateLookup(institutions);
    final amount = calculateSessionSalary(
      gradeLevel: tutoringClass.gradeLevel,
      lessonType: lessonTypeToSql(reward.lessonType),
      durationMinutes: reward.durationMinutes ?? 0,
      customHourlyRate: tutoringClass.customHourlyRate,
      institutionHourlyRate: hasCustomHourlyRate(tutoringClass.customHourlyRate)
          ? null
          : resolveInstitutionHourlyRate(
              tutoringClass.gradeLevel,
              tutoringClass.institutionId,
              lookup,
            ),
      institutionTrialRate: hasCustomHourlyRate(tutoringClass.customHourlyRate)
          ? null
          : resolveInstitutionTrialRate(
              tutoringClass.gradeLevel,
              tutoringClass.institutionId,
              trialLookup,
            ),
    );
    repo.upsertUnsettledSalaryRecord(
      sessionId: reward.id,
      calculatedAmount: amount,
      nowIso: nowIso,
    );
    repo.updateSessionNotes(
      id: trial.id,
      notes: markTrialConversionRewardGranted(trial.notes),
      nowIso: nowIso,
    );
    return true;
  });
}

/// Recover missing eligibility metadata, without reissuing an existing reward.
/// Normal pending rewards retain the one-per-completion behavior.
void repairMissingConversionRewards(AgendaRepository repo, String nowIso) {
  if (repo.db.select('PRAGMA query_only').first.values.first == 1) return;
  inTransaction(repo.db, () {
    reconcileExpandConversionRewards(repo, nowIso);
    final institutions = repo.listSalaryInstitutions();
    final rules = RulesScope.of(repo.db);
    for (final trial in repo.listSessions()) {
      final classId = extractConvertedClassId(trial.notes);
      if (trial.lessonType != LessonType.trial ||
          classId == null ||
          rules.sessionIds.contains(trial.id) ||
          rules.classIds.contains(classId) ||
          trial.status == TutoringSessionStatus.cancelled ||
          normalizeTrialKind(trial.trialKind) != trialKindNewSign ||
          trial.notes.contains('｜奖励禁用') ||
          isTrialConversionRewardPending(trial.notes) ||
          isTrialConversionRewardGranted(trial.notes)) continue;
      final sessions = repo.listSessions(classId: classId);
      // Legacy rewards lack a source trial ID. Do not guess ownership where
      // several trials point at one student, or issue another financial record.
      final sources = repo.listSessions().where((s) =>
          s.lessonType == LessonType.trial &&
          extractConvertedClassId(s.notes) == classId);
      if (sources.length != 1) continue;
      if (sessions.any((s) =>
          s.status != TutoringSessionStatus.cancelled &&
          isConversionRewardSession(
              lessonType: lessonTypeToSql(s.lessonType), notes: s.notes))) {
        repo.updateSessionNotes(
            id: trial.id,
            notes: markTrialConversionRewardGranted(trial.notes),
            nowIso: nowIso);
        continue;
      }
      final student = repo.classById(classId);
      if (student == null) continue;
      final hours = resolveConversionRewardHours(
          student.institutionId, student.gradeLevel, institutions);
      if (!hours.isFinite || hours <= 0) continue;
      repo.updateSessionNotes(
          id: trial.id,
          notes: '${trial.notes}｜${trialRewardPendingPrefix}$hours',
          nowIso: nowIso);
      final completed = sessions
          .where((s) =>
              s.lessonType == LessonType.regular &&
              s.status == TutoringSessionStatus.completed &&
              !s.isNoShow &&
              (s.durationMinutes ?? 0) > 0 &&
              !isConversionRewardSession(lessonType: 'regular', notes: s.notes))
          .toList()
        ..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
      if (completed.isNotEmpty) {
        grantOnePendingConversionReward(
            repo: repo,
            clock: FixedAppClock(DateTime.parse(nowIso)),
            classId: classId,
            anchorAt: completed.first.scheduledAt,
            trialSessionId: trial.id);
      }
    }
  });
}

/// Remove unearned pending rewards and revoke unpaid rewards for classes
/// whose conversion sources are exclusively expansion trials.
void reconcileExpandConversionRewards(AgendaRepository repo, String nowIso) {
  final rules = RulesScope.of(repo.db);
  final sessions = rules.isEmpty
      ? repo.listSessions()
      : [
          for (final s in repo.listSessions())
            if (!rules.sessionIds.contains(s.id)) s
        ];
  final sources = <String, List<TutoringSession>>{};
  for (final trial in sessions) {
    if (trial.lessonType != LessonType.trial) continue;
    final classId = extractConvertedClassId(trial.notes);
    if (classId == null || rules.classIds.contains(classId)) continue;
    sources.putIfAbsent(classId, () => []).add(trial);
    if (normalizeTrialKind(trial.trialKind) == trialKindExpand &&
        isTrialConversionRewardPending(trial.notes)) {
      repo.updateSessionNotes(
          id: trial.id,
          notes: trial.notes.replaceAll(RegExp(r'｜奖励待:[^｜]*'), ''),
          nowIso: nowIso);
    }
  }
  final settled = {
    for (final r in repo.listSalaryRecords())
      if (r.isSettled) r.sessionId
  };
  for (final reward in sessions) {
    if (!isConversionRewardSession(
        lessonType: lessonTypeToSql(reward.lessonType),
        notes: reward.notes)) continue;
    final trials = sources[reward.classId];
    if (trials == null ||
        trials.any((t) => normalizeTrialKind(t.trialKind) != trialKindExpand))
      continue;
    if (settled.contains(reward.id)) continue;
    // Retain the record for traceability; cancelled sessions do not count as salary or hours.
    repo.upsertSession(
        id: reward.id,
        classId: reward.classId,
        scheduledAt: reward.scheduledAt,
        actualStart: reward.actualStart,
        actualEnd: reward.actualEnd,
        status: TutoringSessionStatus.cancelled,
        durationMinutes: reward.durationMinutes,
        lessonType: reward.lessonType,
        notes: reward.notes,
        nowIso: nowIso);
    repo.deleteSalaryRecordForSession(reward.id);
    for (final trial in trials) {
      repo.updateSessionNotes(
          id: trial.id,
          notes: trial.notes
              .replaceAll('｜奖励已发', '')
              .replaceAll(RegExp(r'｜奖励待:[^｜]*'), ''),
          nowIso: nowIso);
    }
  }
}
