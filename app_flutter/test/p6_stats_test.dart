import 'package:flutter_test/flutter_test.dart';

import 'package:teacher_time_manager/domain/models/semester.dart';
import 'package:teacher_time_manager/domain/models/stats.dart';
import 'package:teacher_time_manager/domain/services/csv_export.dart';
import 'package:teacher_time_manager/domain/services/period_resolver.dart';
import 'package:teacher_time_manager/domain/services/stats_report_service.dart';
import 'package:teacher_time_manager/domain/services/tutoring_salary_csv.dart';

void main() {
  test('R-001 day bounds are local calendar day half-open', () {
    final bounds = resolvePeriodBounds(
      period: StatsPeriod(kind: StatsPeriodKind.day, anchor: DateTime(2026, 8, 15, 22)),
    );
    expect(bounds.start, DateTime(2026, 8, 15));
    expect(bounds.end, DateTime(2026, 8, 16));
  });

  test('R-004 semester uses active semester dates', () {
    const semester = Semester(
      id: 's1',
      name: '秋',
      startDate: '2026-08-31',
      endDate: '2027-01-17',
      totalTeachingWeeks: 18,
      week1StartDate: '2026-08-31',
      isActive: true,
    );
    final bounds = resolvePeriodBounds(
      period: StatsPeriod(kind: StatsPeriodKind.semester, anchor: DateTime(2026, 10, 1)),
      semester: semester,
    );
    expect(bounds.start, DateTime(2026, 8, 31));
    expect(bounds.end, DateTime(2027, 1, 18));
  });

  test('R-024 tutoring salary month bounds ignore other period kinds', () {
    final month = monthBounds(DateTime(2026, 8, 15));
    expect(month.start, DateTime(2026, 8, 1));
    expect(month.end, DateTime(2026, 9, 1));
  });

  test('ST-010 study sessions under 15 minutes are zero', () {
    expect(effectiveStudyDuration(14), 0);
    expect(effectiveStudyDuration(15), 15);
  });

  test('F-021 fitness duration must reach half of target', () {
    expect(creditedFitnessDuration(20, 45), 0);
    expect(creditedFitnessDuration(23, 45), 23);
  });

  test('R-050 csv has UTF-8 BOM and escaped cells', () {
    final csv = rowsToCsv([
      ['班级', '备注'],
      ['张三', '含,逗号'],
    ]);
    expect(csv.startsWith(csvUtf8Bom), isTrue);
    expect(csv.contains('"含,逗号"'), isTrue);
  });

  test('tutoring salary csv includes required columns', () {
    final csv = tutoringSalaryToCsv(
      TutoringSalaryReport(
        totalSessions: 1,
        totalHours: 1,
        calculatedSalary: 80,
        adjustedSalary: 80,
        settledSalary: 0,
        unsettledSalary: 80,
        currency: 'CNY',
        byClass: const [],
        sessions: const [
          TutoringSalarySessionRow(
            sessionId: 's1',
            date: '2026-08-01',
            className: '张三',
            durationMinutes: 60,
            calculatedAmount: 80,
            adjustedAmount: 80,
            isSettled: false,
            notes: '',
          ),
        ],
        period: ResolvedPeriodBounds(
          kind: StatsPeriodKind.month,
          start: DateTime(2026, 8, 1),
          end: DateTime(2026, 9, 1),
        ),
      ),
    );
    expect(csv.contains('日期'), isTrue);
    expect(csv.contains('张三'), isTrue);
    expect(csv.contains('计算薪资'), isTrue);
  });
}
