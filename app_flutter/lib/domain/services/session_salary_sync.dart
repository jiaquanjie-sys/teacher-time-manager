import 'basic_salary_write_policy.dart';
import 'package:teacher_time_manager/domain/services/conversion_reward_service.dart';
import 'dart:convert';

import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/transaction.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';
import 'package:teacher_time_manager/domain/services/institution_salary.dart';
import 'package:teacher_time_manager/domain/services/student_hour_bonus.dart';
import 'package:teacher_time_manager/domain/services/trial_helpers.dart';
import 'package:teacher_time_manager/domain/services/session_agenda_display.dart';

/// Capture the original pricing before changing lifetime completed hours.
/// For old records without a pricing snapshot, derive the base from the amount
/// already booked, so a later institution price edit cannot change that base.
void _captureBonusPricing(AgendaRepository repo) {
  final institutions = repo.listSalaryInstitutions();
  final records = {for (final r in repo.listSalaryRecords()) r.sessionId: r};
  final classes = {for (final c in repo.listClasses()) c.id: c};
  final sessions = _legacySessions(repo);
  final priorHours = _pricingPriorHours(sessions);
  for (final session in sessions) {
    if (FixedSalaryGuard(repo.db).isFixedSession(session.id)) continue;
    if (session.isNoShow ||
        session.status != TutoringSessionStatus.completed ||
        session.lessonType != LessonType.regular ||
        isConversionRewardSession(
            lessonType: 'regular', notes: session.notes)) {
      continue;
    }
    final snapshot = parseCompletionSnapshot(session.completionSnapshot) ??
        <String, dynamic>{};
    if (snapshot['salaryPricing'] is Map) continue;
    final klass = classes[session.classId];
    if (klass == null) continue;
    final rule = institutionOfClass(klass, institutions)?.studentHourBonusRule;
    final record = records[session.id];
    final minutes = session.durationMinutes ?? 0;
    if (rule == null || !rule.isUsable || record == null || minutes <= 0) {
      continue;
    }
    final prior = priorHours[session.id] ?? 0;
    final bonus = calculateStudentHourBonusSalary(
        baseHourlyRate: 0,
        durationMinutes: minutes,
        priorCompletedHours: prior,
        rule: rule);
    final base = (record.calculatedAmount - bonus) / (minutes / 60);
    if (base < 0 || !base.isFinite) {
      throw const AppException('历史计薪资料需要核对，已取消本次修改');
    }
    snapshot['salaryPricing'] = {
      'baseHourlyRate': base,
      'bonusRule': studentHourBonusRuleToJsonMap(rule)
    };
    repo.db.execute(
        'UPDATE tutoring_sessions SET completion_snapshot=? WHERE id=?',
        [jsonEncode(snapshot), session.id]);
  }
}

void _recalculateBonusPricing(AgendaRepository repo, String nowIso) {
  _captureBonusPricing(repo);
  final records = {for (final r in repo.listSalaryRecords()) r.sessionId: r};
  final sessions = _legacySessions(repo);
  final priorHours = _pricingPriorHours(sessions);
  for (final session in sessions) {
    if (FixedSalaryGuard(repo.db).isFixedSession(session.id)) continue;
    if (session.isNoShow || session.status != TutoringSessionStatus.completed)
      continue;
    if (repo.isLegacyFrozenSalaryRecord(session.id)) continue;
    final pricing =
        parseCompletionSnapshot(session.completionSnapshot)?['salaryPricing'];
    if (pricing is! Map) continue;
    final rule = parseStudentHourBonusRule(jsonEncode(pricing['bonusRule']));
    if (rule == null) continue;
    final amount = calculateStudentHourBonusSalary(
        baseHourlyRate: (pricing['baseHourlyRate'] as num).toDouble(),
        durationMinutes: session.durationMinutes ?? 0,
        priorCompletedHours: priorHours[session.id] ?? 0,
        rule: rule);
    final record = records[session.id];
    if (record != null && (record.calculatedAmount - amount).abs() < 0.005) {
      continue;
    }
    if (record?.isSettled == true &&
        (record!.calculatedAmount - amount).abs() > 0.005) {
      throw const AppException('本次修改会改变后续已结算薪资，已取消操作，请先核对账目');
    }
    repo.upsertUnsettledSalaryRecord(
        sessionId: session.id, calculatedAmount: amount, nowIso: nowIso);
  }
}

/// 规则模式机构的课次由规则框架计价（生效日前的课冻结为旧金额），旧算法不再改写它们。
List<TutoringSession> _legacySessions(AgendaRepository repo) {
  if (!RulesScope.hasLegacyPayroll(repo.db)) return const [];
  return repo.listLegacyPayrollSessions();
}

/// Compute lifetime hours once, including ties without counting simultaneous
/// lessons as preceding one another. Avoid repeatedly querying all sessions.
Map<String, double> _pricingPriorHours(List<TutoringSession> sessions) {
  final groups = <String, List<({TutoringSession session, DateTime at})>>{};
  for (final session in sessions) {
    if (session.isNoShow ||
        session.status != TutoringSessionStatus.completed ||
        session.lessonType != LessonType.regular ||
        isConversionRewardSession(
            lessonType: 'regular', notes: session.notes)) {
      continue;
    }
    final at = DateTime.tryParse(session.actualStart ?? session.scheduledAt);
    if (at == null) continue;
    groups
        .putIfAbsent(session.classId, () => [])
        .add((session: session, at: at));
  }
  final result = <String, double>{};
  for (final group in groups.values) {
    group.sort((a, b) => a.at.compareTo(b.at));
    var minutes = 0;
    var i = 0;
    while (i < group.length) {
      var j = i;
      var added = 0;
      while (j < group.length && group[j].at.isAtSameMomentAs(group[i].at)) {
        result[group[j].session.id] = minutes / 60;
        added += group[j].session.durationMinutes ?? 0;
        j++;
      }
      minutes += added;
      i = j;
    }
  }
  return result;
}

T withSalaryConsistency<T>(
    AgendaRepository repo, String nowIso, T Function() action) {
  return inTransaction(repo.db, () {
    final legacy = RulesScope.hasLegacyPayroll(repo.db);
    if (legacy) _captureBonusPricing(repo);
    final result = action();
    if (legacy) {
      reconcileExpandConversionRewards(repo, nowIso);
      repairMissingConversionRewards(repo, nowIso);
      _recalculateBonusPricing(repo, nowIso);
    }
    return result;
  });
}

SalaryInstitution? institutionOfClass(
  TutoringClass tutoringClass,
  List<SalaryInstitution> institutions,
) {
  final id = tutoringClass.institutionId;
  if (id == null || id.isEmpty) return null;
  for (final item in institutions) {
    if (item.id == id) return item;
  }
  return null;
}

/// 该生在本课之前已完成的正式课时（小时）；不含试听、不含转化奖励课时。
double priorCompletedRegularHoursForSession({
  required AgendaRepository repo,
  required TutoringSession session,
}) {
  return repo.sumCompletedRegularHoursBefore(
    classId: session.classId,
    beforeIso: session.actualStart ?? session.scheduledAt,
    excludeSessionId: session.id,
  );
}

double calculateAmountForSession({
  required TutoringSession session,
  required TutoringClass tutoringClass,
  required List<SalaryInstitution> institutions,
  required AgendaRepository repo,
}) {
  if (session.isNoShow) {
    final saved =
        parseCompletionSnapshot(session.completionSnapshot)?['noShowAmount'];
    if (saved is num) return saved.toDouble();
  }
  final institution = institutionOfClass(tutoringClass, institutions);
  final bonusRule = institution?.studentHourBonusRule;
  final lookup = buildInstitutionRateLookup(institutions);
  final trialLookup = buildInstitutionTrialRateLookup(institutions);
  final priorHours = session.lessonType == LessonType.regular &&
          bonusRule != null &&
          bonusRule.isUsable
      ? priorCompletedRegularHoursForSession(repo: repo, session: session)
      : 0.0;
  final amount = calculateSessionSalary(
    gradeLevel: tutoringClass.gradeLevel,
    lessonType: lessonTypeToSql(session.lessonType),
    durationMinutes: session.durationMinutes ?? 0,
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
    studentHourBonusRule: bonusRule,
    priorCompletedHours: priorHours,
    trialKind: session.trialKind,
    trialConverted: isTrialSessionConverted(session.notes),
  );
  return session.isNoShow ? (amount * 50).round() / 100 : amount;
}

void syncSessionSalaryRecord({
  required AgendaRepository repo,
  required TutoringSession session,
  required TutoringClass tutoringClass,
  required String nowIso,
}) {
  if (FixedSalaryGuard(repo.db).isFixedSession(session.id)) return;
  if (RulesScope.sessionUsesRules(repo.db, session.id)) return;
  if (repo.isLegacyFrozenSalaryRecord(session.id)) return;
  if (session.status != TutoringSessionStatus.completed) {
    if (!repo.isManualSalaryRecord(session.id)) {
      repo.deleteSalaryRecordForSession(session.id);
    }
    return;
  }
  if (isConversionRewardSession(
    lessonType: lessonTypeToSql(session.lessonType),
    notes: session.notes,
  )) {
    // 转化奖励由 conversion_reward_service 单独写薪资。
    return;
  }
  final amount = calculateAmountForSession(
    session: session,
    tutoringClass: tutoringClass,
    institutions: repo.listSalaryInstitutions(),
    repo: repo,
  );
  if (session.isNoShow) {
    final snapshot = parseCompletionSnapshot(session.completionSnapshot)!;
    snapshot['noShowAmount'] = amount;
    repo.db.execute(
        'UPDATE tutoring_sessions SET completion_snapshot=? WHERE id=?',
        [jsonEncode(snapshot), session.id]);
  }
  repo.upsertUnsettledSalaryRecord(
    sessionId: session.id,
    calculatedAmount: amount,
    nowIso: nowIso,
  );
  repo.markCompletedSalarySettled(sessionId: session.id, nowIso: nowIso);
}
