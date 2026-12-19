import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/institution_salary.dart';
import 'package:teacher_time_manager/domain/services/student_hour_bonus.dart';

import 'salary_rule_kind.dart';
export 'salary_rule_kind.dart';

/// 旧库无列时的推断：仅用于迁移前兼容，新数据必须写显式 kind。
InstitutionSalaryRuleKind inferInstitutionSalaryRuleKind({
  required String id,
  ComplexSalaryRule? complexSalaryRule,
  StudentHourBonusRule? studentHourBonusRule,
}) {
  if (id == ruixueInstitutionId ||
      (studentHourBonusRule != null && studentHourBonusRule.enabled)) {
    return InstitutionSalaryRuleKind.studentHourBonus;
  }
  // 文小星默认机构：兼职/全职切换型（不论当前是否开着全职）。
  if (id == defaultInstitutionId || complexSalaryRule != null) {
    return InstitutionSalaryRuleKind.parttimeFulltime;
  }
  return InstitutionSalaryRuleKind.gradeHourly;
}

/// 按规则类型整理保存载荷，避免 A 机构字段写进 B 机构。
({
  bool overtimeBonusEnabled,
  double overtimeBonusPerHour,
  String overtimeBonusScope,
  double? monthlyHourQuota,
  ComplexSalaryRule? complexSalaryRule,
  StudentHourBonusRule? studentHourBonusRule,
  List<InstitutionGradeRate> gradeRates,
}) sanitizeInstitutionSalaryPayload({
  required InstitutionSalaryRuleKind ruleKind,
  required bool overtimeBonusEnabled,
  required double overtimeBonusPerHour,
  required String overtimeBonusScope,
  required double? monthlyHourQuota,
  required ComplexSalaryRule? complexSalaryRule,
  required StudentHourBonusRule? studentHourBonusRule,
  required List<InstitutionGradeRate> gradeRates,
}) {
  final caps = ruleKind.capabilities;
  final rates = [
    for (final rate in gradeRates)
      InstitutionGradeRate(
        gradeLevel: rate.gradeLevel,
        gradeLabel: rate.gradeLabel,
        hourlyRate: rate.hourlyRate,
        trialRate: caps.showGradeTrialRate ? rate.trialRate : 0,
        conversionRewardHours:
            caps.showGradeConversionReward ? rate.conversionRewardHours : 0,
        sortOrder: rate.sortOrder,
        billingGradeLevel: rate.billingGradeLevel,
      ),
  ];

  switch (ruleKind) {
    case InstitutionSalaryRuleKind.gradeHourly:
      return (
        overtimeBonusEnabled: overtimeBonusEnabled,
        overtimeBonusPerHour: overtimeBonusPerHour,
        overtimeBonusScope: overtimeBonusScope,
        monthlyHourQuota: monthlyHourQuota,
        complexSalaryRule: null,
        studentHourBonusRule: null,
        gradeRates: rates,
      );
    case InstitutionSalaryRuleKind.parttimeFulltime:
      // 保留兼职字段 + 全职规则（enabled 可为 false）。
      final rule = complexSalaryRule ??
          defaultComplexSalaryRule().copyWith(enabled: false);
      return (
        overtimeBonusEnabled: overtimeBonusEnabled,
        overtimeBonusPerHour: overtimeBonusPerHour,
        overtimeBonusScope: overtimeBonusScope,
        monthlyHourQuota: monthlyHourQuota,
        complexSalaryRule: rule,
        studentHourBonusRule: null,
        gradeRates: rates,
      );
    case InstitutionSalaryRuleKind.studentHourBonus:
      return (
        overtimeBonusEnabled: false,
        overtimeBonusPerHour: 0,
        overtimeBonusScope: 'excess_only',
        monthlyHourQuota: null,
        complexSalaryRule: null,
        studentHourBonusRule:
            studentHourBonusRule ?? defaultRuixueStudentHourBonusRule(),
        gradeRates: rates,
      );
  }
}
