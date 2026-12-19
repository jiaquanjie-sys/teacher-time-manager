import 'basic_salary_write_policy.dart';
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
  // 待定转化奖励尚未形成确定金额，退出旧机构前不自动发放。
  return false;
  return inTransaction(repo.db, () {
    // 规则模式学生的转化奖励是结构化延迟权益，由规则框架兑现。
    if (RulesScope.classUsesRules(repo.db, classId)) return false;
    reconcileExpandConversionRewards(
        repo, clock.now().toUtc().toIso8601String());
    final trials = repo.listLegacyPayrollSessions().where(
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

    final nowIso = DateTime.tryParse(anchorAt)?.toUtc().toIso8601String() ??
        clock.now().toUtc().toIso8601String();
    final durationMinutes = (hours * 60).round();
    final institutions = repo.listSalaryInstitutions();
    final lookup = buildInstitutionRateLookup(institutions);
    final trialLookup = buildInstitutionTrialRateLookup(institutions);
    final amount = calculateSessionSalary(
      gradeLevel: tutoringClass.gradeLevel,
      lessonType: 'regular',
      durationMinutes: durationMinutes,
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
    final rewardTable = repo.db.select(
        "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'salary_rewards'");
    if (rewardTable.isEmpty) return false;
    final already = repo.db.select(
        'SELECT 1 FROM salary_rewards WHERE source_session_id = ?', [trial.id]);
    if (already.isNotEmpty) {
      repo.updateSessionNotes(
        id: trial.id,
        notes: markTrialConversionRewardGranted(trial.notes),
        nowIso: nowIso,
      );
      return true;
    }
    repo.db.execute(
        'INSERT INTO salary_rewards(id, institution_id, student_name, amount, hours, source_session_id, created_at, updated_at) '
        'VALUES (?,?,?,?,?,?,?,?)',
        [
          'reward-$classId-${trial.id}',
          tutoringClass.institutionId,
          tutoringClass.name,
          amount,
          hours,
          trial.id,
          nowIso,
          nowIso,
        ]);
    repo.updateSessionNotes(
      id: trial.id,
      notes: markTrialConversionRewardGranted(trial.notes),
      nowIso: nowIso,
    );
    return true;
  });
}

/// 学生已删除，且除转化奖励外没有未取消的课程：未结算奖励失去依据，从课表和薪资中去掉。
/// 已结算的不动。打开课表时也会跑一遍，清掉以前删课留下的奖励。
void dropUnsettledConversionRewardsWithoutCourses(AgendaRepository repo) {
  if (repo.db.select('PRAGMA query_only').first.values.first == 1) return;
  final classes = {for (final item in repo.listClasses()) item.id: item};
  final inactiveIds = [
    for (final item in classes.values)
      if (!item.isActive) item.id,
  ];
  final orphanClassIds = [
    for (final row in repo.db.select(
      'SELECT DISTINCT class_id FROM tutoring_sessions WHERE class_id IS NOT NULL AND class_id NOT IN (SELECT id FROM tutoring_classes)',
    ))
      if (row['class_id'] is String) row['class_id'] as String,
  ];
  if (inactiveIds.isEmpty && orphanClassIds.isEmpty) return;
  final byClass = <String, List<TutoringSession>>{};
  for (final classId in {
    ...inactiveIds,
    ...orphanClassIds,
  }) {
    for (final session in repo.listSessions(classId: classId)) {
      byClass.putIfAbsent(session.classId, () => []).add(session);
    }
  }
  final settled = {
    for (final record in repo.listSalaryRecords())
      if (record.isSettled) record.sessionId,
  };
  for (final entry in byClass.entries) {
    final tutoringClass = classes[entry.key];
    if (tutoringClass != null && tutoringClass.isActive) continue;
    final hasCourse = entry.value.any((session) =>
        session.status != TutoringSessionStatus.cancelled &&
        !isConversionRewardSession(
          lessonType: lessonTypeToSql(session.lessonType),
          notes: session.notes,
        ));
    if (hasCourse) continue;
    for (final session in entry.value) {
      if (session.status == TutoringSessionStatus.cancelled) continue;
      if (!isConversionRewardSession(
        lessonType: lessonTypeToSql(session.lessonType),
        notes: session.notes,
      )) {
        continue;
      }
      if (settled.contains(session.id) || FixedSalaryGuard(repo.db).isFixedSession(session.id)) continue;
      repo.deleteSessionPermanently(session.id);
    }
    if (tutoringClass == null) continue;
    if (repo.listSessions(classId: entry.key).isNotEmpty) continue;
    repo.db.execute('DELETE FROM tutoring_classes WHERE id = ?', [entry.key]);
  }
}

/// Recover missing eligibility metadata, without reissuing an existing reward.
/// Normal pending rewards retain the one-per-completion behavior.
void repairMissingConversionRewards(AgendaRepository repo, String nowIso) {
  if (repo.db.select('PRAGMA query_only').first.values.first == 1) return;
  if (!RulesScope.hasLegacyPayroll(repo.db)) return;
  inTransaction(repo.db, () {
    dropUnsettledConversionRewardsWithoutCourses(repo);
    reconcileExpandConversionRewards(repo, nowIso);
    final institutions = repo.listSalaryInstitutions();
    final rules = RulesScope.of(repo.db);
    final all = repo.listLegacyPayrollSessions();
    final byClass = <String, List<TutoringSession>>{};
    for (final session in all) {
      byClass.putIfAbsent(session.classId, () => []).add(session);
    }
    for (final trial in all) {
      if (FixedSalaryGuard(repo.db).isFixedSession(trial.id)) continue;
      final classId = extractConvertedClassId(trial.notes);
      if (trial.lessonType != LessonType.trial ||
          classId == null ||
          rules.classIds.contains(classId) ||
          trial.status == TutoringSessionStatus.cancelled ||
          normalizeTrialKind(trial.trialKind) != trialKindNewSign ||
          trial.notes.contains('｜奖励禁用') ||
          isTrialConversionRewardPending(trial.notes) ||
          isTrialConversionRewardGranted(trial.notes)) continue;
      final sessions = byClass[classId] ?? const <TutoringSession>[];
      // Legacy rewards lack a source trial ID. Do not guess ownership where
      // several trials point at one student, or issue another financial record.
      final sources = all.where((s) =>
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
      // 未标记的转化奖励保持原样，不自动补待发课时。
      continue;
    }
  });
}

/// Remove unearned pending rewards and revoke unpaid rewards for classes
/// whose conversion sources are exclusively expansion trials.
void reconcileExpandConversionRewards(AgendaRepository repo, String nowIso) {
  if (!RulesScope.hasLegacyPayroll(repo.db)) return;
  final rules = RulesScope.of(repo.db);
  final sessions = repo.listLegacyPayrollSessions();
  final sources = <String, List<TutoringSession>>{};
  for (final trial in sessions) {
    if (trial.lessonType != LessonType.trial) continue;
    final classId = extractConvertedClassId(trial.notes);
    if (classId == null || rules.classIds.contains(classId)) continue;
    sources.putIfAbsent(classId, () => []).add(trial);
      if (normalizeTrialKind(trial.trialKind) == trialKindExpand &&
          isTrialConversionRewardPending(trial.notes)) {
        // 待定奖励留给用户决定，不自动清零。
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
    if (settled.contains(reward.id) || FixedSalaryGuard(repo.db).isFixedSession(reward.id)) continue;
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
      if (FixedSalaryGuard(repo.db).isFixedSession(trial.id)) continue;
      repo.updateSessionNotes(
          id: trial.id,
          notes: trial.notes
              .replaceAll('｜奖励已发', '')
              .replaceAll(RegExp(r'｜奖励待:[^｜]*'), ''),
          nowIso: nowIso);
    }
  }
}
