import 'package:teacher_time_manager/official/salary/official_salary_operations.dart';
import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/tutoring_dashboard_metrics.dart';
import 'package:teacher_time_manager/domain/services/session_salary_sync.dart';
import 'package:teacher_time_manager/domain/services/tutoring_dashboard_metrics.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';
import 'package:teacher_time_manager/domain/services/tutoring_stats_period.dart';

/// 旧算法回归：在实库副本上运行旧计薪路径，输出或比对全部旧金额。
///
/// `TTM_LEGACY_REGRESSION_DB` 指向实库副本（测试会再复制一份，原副本不被写入）；
/// `TTM_LEGACY_REGRESSION_OUT` 写出结果；`TTM_LEGACY_REGRESSION_EXPECT` 与已有结果逐项比对。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final source = Platform.environment['TTM_LEGACY_REGRESSION_DB'];

  test('legacy salary amounts on a live database copy are unchanged', () async {
    final temp = await Directory.systemTemp.createTemp('ttm-legacy-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final copy = p.join(temp.path, 'data.db');
    File(source!).copySync(copy);
    final db = sqlite3.open(copy);
    addTearDown(db.dispose);
    final scripts = await FilesystemMigrationSource(findRepoRoot()!).loadAll();
    const MigrationRunner().run(db, scripts);
    final repo = AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db));
    final clock = FixedAppClock(DateTime.utc(2026, 11, 5, 7));
    final service = TutoringService(repo, salary: OfficialSalaryOperations(repo), clock: clock);
    final nowIso = clock.now().toUtc().toIso8601String();
    withSalaryConsistency(repo, nowIso, () {});

    Map<String, Object?> metrics(TutoringStatsPeriod period) {
      final m = buildTutoringDashboardMetrics(repo: repo, period: period);
      List<Object?> groups(List<TutoringInstitutionBreakdownGroup> list) => [
            for (final g in list)
              {
                'institution': g.institutionId,
                'overtime': g.overtimeBonusSalary,
                'grades': [
                  for (final r in g.grades)
                    [
                      r.gradeLevel,
                      r.label,
                      r.formal.sessionCount,
                      r.formal.hours,
                      r.formal.salary,
                      r.trial.sessionCount,
                      r.trial.salary,
                      r.conversionReward.sessionCount,
                      r.conversionReward.salary,
                      r.noShow.sessionCount,
                      r.noShow.salary,
                      r.rewardDetails,
                    ]
                ],
              }
          ];
      return {
        'projectedSalary': m.projectedSalary,
        'projectedHours': m.projectedHours,
        'earnedSalary': m.earnedSalary,
        'earnedHours': m.earnedHours,
        'earnedByInstitution': groups(m.earnedSalaryBreakdownByInstitution),
        'projectedByInstitution':
            groups(m.projectedSalaryBreakdownByInstitution),
      };
    }

    const months = [
      '2026-06', '2026-07', '2026-08', '2026-09', '2026-10', '2026-11', //
      '2026-12',
    ];
    final result = <String, Object?>{
      'dashboard': {
        for (final month in months)
          month: metrics(TutoringStatsPeriod(
              scope: TutoringStatsScope.month, value: month)),
        '2026': metrics(const TutoringStatsPeriod(
            scope: TutoringStatsScope.year, value: '2026')),
      },
      'monthSummary': {
        for (final month in months)
          month: () {
            final s = service.loadMonthSummary(month);
            return {
              'completedHours': s.completedHours,
              'sessionCount': s.sessionCount,
              'earnedSalary': s.earnedSalary,
              'projectedSalary': s.projectedSalary,
              'overtimeBonus': s.overtimeBonus,
              'records': [
                for (final r in s.records)
                  [r.record.sessionId, r.record.calculatedAmount, r.className]
              ],
            };
          }(),
      },
      'salaryRecords': [
        for (final row in db.select(
            'SELECT session_id, calculated_amount, adjusted_amount, is_settled '
            'FROM salary_records ORDER BY session_id'))
          [
            row['session_id'],
            row['calculated_amount'],
            row['adjusted_amount'],
            row['is_settled']
          ]
      ],
      'sessions': [
        for (final row in db.select(
            'SELECT id, status, lesson_type, duration_minutes, notes, '
            'completion_snapshot, trial_kind FROM tutoring_sessions ORDER BY id'))
          row.values,
      ],
    };
    final text = const JsonEncoder.withIndent(' ').convert(result);
    final out = Platform.environment['TTM_LEGACY_REGRESSION_OUT'];
    if (out != null) File(out).writeAsStringSync(text);
    final expected = Platform.environment['TTM_LEGACY_REGRESSION_EXPECT'];
    if (expected != null) {
      expect(text, File(expected).readAsStringSync());
    }
    expect(result['salaryRecords'], isNotEmpty);
  },
      skip: source == null
          ? '设置 TTM_LEGACY_REGRESSION_DB=<实库副本路径> 后运行'
          : false);
}
