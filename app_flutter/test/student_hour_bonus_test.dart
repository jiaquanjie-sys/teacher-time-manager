import 'package:flutter_test/flutter_test.dart';

import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';
import 'package:teacher_time_manager/domain/services/student_hour_bonus.dart';

void main() {
  final rule = defaultRuixueStudentHourBonusRule();

  test('parse and encode round-trip for ruixue rule', () {
    final encoded = encodeStudentHourBonusRule(rule);
    final parsed = parseStudentHourBonusRule(encoded);
    expect(parsed, isNotNull);
    expect(parsed!.enabled, isTrue);
    expect(parsed.tiers, hasLength(2));
    expect(parsed.tiers.first.afterHours, 20);
    expect(parsed.tiers.first.addPerHour, 15);
    expect(parsed.tiers.last.afterHours, 40);
    expect(parsed.tiers.last.addPerHour, 5);
    expect(parsed.trialFlat!.newSignConverted, 80);
    expect(parsed.trialFlat!.expandConverted, 50);
  });

  test('formal salary segments across 20 and 40 hour thresholds', () {
    // 高一 90：0→50 课时 = 20×90 + 20×105 + 10×110 = 5000
    final month1 = calculateStudentHourBonusSalary(
      baseHourlyRate: 90,
      durationMinutes: 50 * 60,
      priorCompletedHours: 0,
      rule: rule,
    );
    expect(month1, 5000);

    // 累计已 50，再上 10 → 全段 110
    final month2 = calculateStudentHourBonusSalary(
      baseHourlyRate: 90,
      durationMinutes: 10 * 60,
      priorCompletedHours: 50,
      rule: rule,
    );
    expect(month2, 1100);
  });

  test('trial flat prices by kind and conversion', () {
    expect(
      calculateSessionSalary(
        gradeLevel: 'senior_1',
        lessonType: 'trial',
        durationMinutes: 50,
        studentHourBonusRule: rule,
        trialKind: trialKindNewSign,
        trialConverted: true,
      ),
      80,
    );
    expect(
      calculateSessionSalary(
        gradeLevel: 'senior_1',
        lessonType: 'trial',
        durationMinutes: 50,
        studentHourBonusRule: rule,
        trialKind: trialKindNewSign,
        trialConverted: false,
      ),
      30,
    );
    expect(
      calculateSessionSalary(
        gradeLevel: 'senior_1',
        lessonType: 'trial',
        durationMinutes: 40,
        studentHourBonusRule: rule,
        trialKind: trialKindExpand,
        trialConverted: true,
      ),
      50,
    );
    expect(
      calculateSessionSalary(
        gradeLevel: 'senior_1',
        lessonType: 'trial',
        durationMinutes: 40,
        studentHourBonusRule: rule,
        trialKind: trialKindExpand,
        trialConverted: false,
      ),
      30,
    );
  });

  test('disabled bonus falls back to plain hourly for regular lessons', () {
    final disabled = StudentHourBonusRule(
      enabled: false,
      tiers: rule.tiers,
      trialFlat: rule.trialFlat,
    );
    expect(
      calculateSessionSalary(
        gradeLevel: 'senior_1',
        lessonType: 'regular',
        durationMinutes: 60,
        institutionHourlyRate: 90,
        studentHourBonusRule: disabled,
        priorCompletedHours: 50,
      ),
      90,
    );
  });

  test('normalizeTrialKind defaults unknown to new_sign', () {
    expect(normalizeTrialKind(null), trialKindNewSign);
    expect(normalizeTrialKind('expand'), trialKindExpand);
    expect(normalizeTrialKind('bogus'), trialKindNewSign);
  });
}
