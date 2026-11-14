import 'package:flutter_test/flutter_test.dart';

import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/institution_salary.dart';
import 'package:teacher_time_manager/domain/services/institution_salary_rule_kind.dart';
import 'package:teacher_time_manager/domain/services/student_hour_bonus.dart';

void main() {
  group('parseInstitutionSalaryRuleKind', () {
    test('maps known storage values', () {
      expect(
        parseInstitutionSalaryRuleKind('grade_hourly'),
        InstitutionSalaryRuleKind.gradeHourly,
      );
      expect(
        parseInstitutionSalaryRuleKind('parttime_fulltime'),
        InstitutionSalaryRuleKind.parttimeFulltime,
      );
      expect(
        parseInstitutionSalaryRuleKind('fulltime'),
        InstitutionSalaryRuleKind.parttimeFulltime,
      );
      expect(
        parseInstitutionSalaryRuleKind('student_hour_bonus'),
        InstitutionSalaryRuleKind.studentHourBonus,
      );
    });

    test('unknown or empty falls back to grade hourly', () {
      expect(
        parseInstitutionSalaryRuleKind(null),
        InstitutionSalaryRuleKind.gradeHourly,
      );
      expect(
        parseInstitutionSalaryRuleKind(''),
        InstitutionSalaryRuleKind.gradeHourly,
      );
    });
  });

  group('capabilities', () {
    test('grade hourly shows overtime only', () {
      final caps = InstitutionSalaryRuleKind.gradeHourly.capabilities;
      expect(caps.showOvertimeBonus, isTrue);
      expect(caps.showFulltimeToggle, isFalse);
      expect(caps.forceFulltimeEnabled, isFalse);
    });

    test('parttime/fulltime keeps overtime and optional fulltime toggle', () {
      final kind = InstitutionSalaryRuleKind.parttimeFulltime;
      expect(kind.displayName, '兼职/全职');
      expect(fulltimeSalaryDisplayName, '全职薪资计算');
      final caps = kind.capabilities;
      expect(caps.showOvertimeBonus, isTrue);
      expect(caps.showFulltimeToggle, isTrue);
      expect(caps.showGradeTrialRate, isTrue);
      expect(caps.forceFulltimeEnabled, isFalse);
    });

    test('student hour bonus hides overtime/fulltime and trial columns', () {
      final caps = InstitutionSalaryRuleKind.studentHourBonus.capabilities;
      expect(caps.showOvertimeBonus, isFalse);
      expect(caps.showFulltimeToggle, isFalse);
      expect(caps.showStudentHourBonusSummary, isTrue);
      expect(caps.showGradeTrialRate, isFalse);
      expect(caps.allowEmptyGradeRates, isTrue);
    });
  });

  group('sanitizeInstitutionSalaryPayload', () {
    final sampleRates = [
      const InstitutionGradeRate(
        gradeLevel: 'senior_1',
        gradeLabel: '高一',
        hourlyRate: 90,
        trialRate: 30,
        conversionRewardHours: 2,
        sortOrder: 1,
      ),
    ];

    test('grade hourly clears other rule payloads', () {
      final out = sanitizeInstitutionSalaryPayload(
        ruleKind: InstitutionSalaryRuleKind.gradeHourly,
        overtimeBonusEnabled: true,
        overtimeBonusPerHour: 10,
        overtimeBonusScope: 'all_hours',
        monthlyHourQuota: 40,
        complexSalaryRule: defaultComplexSalaryRule(),
        studentHourBonusRule: defaultRuixueStudentHourBonusRule(),
        gradeRates: sampleRates,
      );
      expect(out.overtimeBonusEnabled, isTrue);
      expect(out.complexSalaryRule, isNull);
      expect(out.studentHourBonusRule, isNull);
    });

    test('parttime/fulltime keeps overtime and may leave fulltime off', () {
      final out = sanitizeInstitutionSalaryPayload(
        ruleKind: InstitutionSalaryRuleKind.parttimeFulltime,
        overtimeBonusEnabled: true,
        overtimeBonusPerHour: 10,
        overtimeBonusScope: 'all_hours',
        monthlyHourQuota: 40,
        complexSalaryRule: defaultComplexSalaryRule().copyWith(enabled: false),
        studentHourBonusRule: defaultRuixueStudentHourBonusRule(),
        gradeRates: sampleRates,
      );
      expect(out.overtimeBonusEnabled, isTrue);
      expect(out.overtimeBonusPerHour, 10);
      expect(out.monthlyHourQuota, 40);
      expect(out.studentHourBonusRule, isNull);
      expect(out.complexSalaryRule?.enabled, isFalse);
      expect(out.gradeRates.single.trialRate, 30);
    });

    test('student hour bonus zeros trial/conversion and clears others', () {
      final out = sanitizeInstitutionSalaryPayload(
        ruleKind: InstitutionSalaryRuleKind.studentHourBonus,
        overtimeBonusEnabled: true,
        overtimeBonusPerHour: 10,
        overtimeBonusScope: 'all_hours',
        monthlyHourQuota: 40,
        complexSalaryRule: defaultComplexSalaryRule(),
        studentHourBonusRule: null,
        gradeRates: sampleRates,
      );
      expect(out.overtimeBonusEnabled, isFalse);
      expect(out.complexSalaryRule, isNull);
      expect(out.studentHourBonusRule?.enabled, isTrue);
      expect(out.gradeRates.single.trialRate, 0);
    });
  });

  group('inferInstitutionSalaryRuleKind', () {
    test('prefers ruixue id', () {
      expect(
        inferInstitutionSalaryRuleKind(
          id: ruixueInstitutionId,
          complexSalaryRule: null,
          studentHourBonusRule: null,
        ),
        InstitutionSalaryRuleKind.studentHourBonus,
      );
    });

    test('default institution is parttime/fulltime even if fulltime off', () {
      expect(
        inferInstitutionSalaryRuleKind(
          id: defaultInstitutionId,
          complexSalaryRule: defaultComplexSalaryRule().copyWith(enabled: false),
          studentHourBonusRule: null,
        ),
        InstitutionSalaryRuleKind.parttimeFulltime,
      );
    });
  });
}
