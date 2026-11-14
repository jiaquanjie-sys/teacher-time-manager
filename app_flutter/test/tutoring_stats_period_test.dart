import 'package:flutter_test/flutter_test.dart';

import 'package:teacher_time_manager/domain/services/tutoring_breakdown_format.dart';
import 'package:teacher_time_manager/domain/models/tutoring_dashboard_metrics.dart';
import 'package:teacher_time_manager/domain/services/tutoring_stats_period.dart';

void main() {
  test('resolveTutoringStatsBounds uses half-open local month and year', () {
    final month = resolveTutoringStatsBounds(
      const TutoringStatsPeriod(scope: TutoringStatsScope.month, value: '2026-08'),
    );
    expect(month.start, DateTime(2026, 8, 1));
    expect(month.end, DateTime(2026, 9, 1));

    final year = resolveTutoringStatsBounds(
      const TutoringStatsPeriod(scope: TutoringStatsScope.year, value: '2026'),
    );
    expect(year.start, DateTime(2026, 1, 1));
    expect(year.end, DateTime(2027, 1, 1));
  });

  test('tutoringStatsPeriodLabel and year options match Vue', () {
    expect(
      tutoringStatsPeriodLabel(
        const TutoringStatsPeriod(scope: TutoringStatsScope.month, value: '2026-08'),
      ),
      '2026 年 8 月',
    );
    expect(
      tutoringStatsPeriodLabel(
        const TutoringStatsPeriod(scope: TutoringStatsScope.year, value: '2026'),
      ),
      '2026 年',
    );
    expect(buildTutoringYearOptions(DateTime(2026, 8, 16)), [2022, 2023, 2024, 2025, 2026, 2027]);
  });

  test('institution breakdown views expand grade and overtime lines', () {
    const groups = [
      TutoringInstitutionBreakdownGroup(
        institutionId: 'inst-a',
        institutionName: '文小星',
        overtimeBonusSalary: 50,
        grades: [
          TutoringGradeBreakdownRow(
            gradeLevel: 'senior_1',
            label: '高一',
            rateKind: 'standard',
            formal: TutoringGradeCellStats(sessionCount: 1, hours: 2, salary: 180),
            trial: TutoringGradeCellStats.empty,
            conversionReward: TutoringGradeCellStats.empty,
          ),
        ],
      ),
    ];
    final views = buildInstitutionBreakdownViews(
      groups,
      TutoringBreakdownMode.salary,
      'CNY',
    );
    expect(views, hasLength(1));
    expect(views.first.totalValue, '¥230.00');
    expect(views.first.gradeLines.map((item) => item.label).toList(), [
      '高一 · 正式课 · 统一单价',
      '超课时奖励',
    ]);
  });
}
