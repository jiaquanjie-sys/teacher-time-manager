import 'package:flutter_test/flutter_test.dart';

import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/institution_salary.dart';

void main() {
  SalaryInstitution institutionWith(ComplexSalaryRule rule) {
    return SalaryInstitution(
      id: 'inst-a',
      name: '机构A',
      teacherName: '',
      isDefault: false,
      gradeRates: const [],
      complexSalaryRule: rule,
    );
  }

  final sample = institutionWith(defaultComplexSalaryRule());

  test('pays base salary even below task hours', () {
    final result = computeComplexSalaryBreakdown(
      institution: sample,
      input: const ComplexSalaryMonthInput(
        yearMonth: '2026-08',
        completedHours: 40,
        seniorHours: 10,
        sessionCount: 8,
        hoursByGrade: {
          'junior_high': 30,
          'senior_1': 10,
        },
      ),
    );
    expect(result, isNotNull);
    expect(result!.reachedTaskHours, isFalse);
    expect(result.baseSalary, 3500);
    expect(result.ladderPay, 0);
    expect(result.totalSalary, 3500);
  });

  test('uses high-school base salary when senior ratio reaches the configured tier', () {
    final result = computeComplexSalaryBreakdown(
      institution: sample,
      input: const ComplexSalaryMonthInput(
        yearMonth: '2026-08',
        completedHours: 40,
        seniorHours: 20,
        sessionCount: 8,
        hoursByGrade: {
          'junior_high': 20,
          'senior_1': 20,
        },
      ),
    );
    expect(result, isNotNull);
    expect(result!.seniorRatio, 0.5);
    expect(result.baseSalary, 4000);
    expect(result.totalSalary, 4000);
  });

  test('applies grade-specific ladder only to hours above task hours', () {
    final result = computeComplexSalaryBreakdown(
      institution: sample,
      input: const ComplexSalaryMonthInput(
        yearMonth: '2026-08',
        completedHours: 90,
        seniorHours: 90,
        sessionCount: 16,
        hoursByGrade: {'senior_1': 90},
      ),
    );
    expect(result, isNotNull);
    expect(result!.baseSalary, 4000);
    expect(result.excessHours, 40);
    expect(result.ladderSteps, hasLength(2));
    expect(result.ladderSteps.first.hours, 30);
    expect(result.ladderSteps.first.hourlyRate, 100);
    expect(result.ladderSteps.first.amount, 3000);
    expect(result.ladderSteps.last.hours, 10);
    expect(result.ladderSteps.last.hourlyRate, 105);
    expect(result.ladderSteps.last.amount, 1050);
    expect(result.ladderPay, 4050);
    expect(result.totalSalary, 8050);
  });

  test('fills task hours with cheapest regular grades first', () {
    final result = computeComplexSalaryBreakdown(
      institution: sample,
      input: const ComplexSalaryMonthInput(
        yearMonth: '2026-08',
        completedHours: 90,
        seniorHours: 40,
        sessionCount: 16,
        hoursByGrade: {
          'elementary': 30,
          'junior_high': 20,
          'senior_1': 40,
        },
      ),
    );
    expect(result, isNotNull);
    expect(result!.taskCoveredByGrade['elementary'], 30);
    expect(result.taskCoveredByGrade['junior_high'], 20);
    expect(result.leftoverByGrade['senior_1'], 40);
    expect(result.ladderSteps, hasLength(2));
    expect(result.ladderSteps.first.gradeLabel, '高一');
    expect(result.ladderSteps.first.hours, 30);
    expect(result.ladderSteps.first.hourlyRate, 100);
    expect(result.ladderSteps.last.hours, 10);
    expect(result.ladderSteps.last.hourlyRate, 105);
    expect(result.ladderPay, 4050);
    expect(result.totalSalary, 8050);
    expect(
      complexSalaryDisplayLines(result).map((item) => item.label).toList(),
      [
        '底薪（高中占比 44.4%）',
        '50–80h · 高一 30.00h × ¥100',
        '80–100h · 高一 10.00h × ¥105',
      ],
    );
  });

  test('leftover cheapest hours fill lower ladder bands first', () {
    final result = computeComplexSalaryBreakdown(
      institution: sample,
      input: const ComplexSalaryMonthInput(
        yearMonth: '2026-08',
        completedHours: 100,
        seniorHours: 40,
        sessionCount: 20,
        hoursByGrade: {
          'elementary': 60,
          'senior_3': 40,
        },
      ),
    );
    expect(result, isNotNull);
    expect(result!.taskCoveredByGrade['elementary'], 50);
    expect(result.leftoverByGrade['elementary'], 10);
    expect(result.leftoverByGrade['senior_3'], 40);
    expect(result.ladderSteps.map((item) => '${item.gradeLabel}:${item.hours}:${item.hourlyRate}').toList(), [
      '小学:10.0:65.0',
      '高三:20.0:115.0',
      '高三:20.0:120.0',
    ]);
  });

  test('pays nothing when the month has no completed hours', () {
    final result = computeComplexSalaryBreakdown(
      institution: sample,
      input: const ComplexSalaryMonthInput(
        yearMonth: '2026-08',
        completedHours: 0,
        seniorHours: 0,
        sessionCount: 0,
      ),
    );
    expect(result, isNotNull);
    expect(result!.baseSalary, 0);
    expect(result.totalSalary, 0);
  });

  test('keeps numbers configurable without changing the calculation logic', () {
    final custom = institutionWith(
      const ComplexSalaryRule(
        enabled: true,
        taskHours: 20,
        baseTiers: [
          ComplexSalaryBaseTier(ratioMin: 0, ratioMax: 1, baseSalary: 1000),
        ],
        ladderTiers: [
          ComplexSalaryLadderTier(fromHour: 20, toHour: null, hourlyRate: 50),
        ],
      ),
    );
    final below = computeComplexSalaryBreakdown(
      institution: custom,
      input: const ComplexSalaryMonthInput(
        yearMonth: '2026-08',
        completedHours: 12,
        seniorHours: 0,
        sessionCount: 3,
      ),
    );
    final above = computeComplexSalaryBreakdown(
      institution: custom,
      input: const ComplexSalaryMonthInput(
        yearMonth: '2026-08',
        completedHours: 24,
        seniorHours: 0,
        sessionCount: 5,
      ),
    );
    expect(below!.baseSalary, 1000);
    expect(below.ladderPay, 0);
    expect(below.totalSalary, 1000);
    expect(above!.baseSalary, 1000);
    expect(above.excessHours, 4);
    expect(above.ladderPay, 200);
    expect(above.totalSalary, 1200);
  });
}
