import 'package:teacher_time_manager/domain/services/institution_salary_rule_kind.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';

import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/institution_salary.dart';
import 'package:teacher_time_manager/domain/services/tutoring_dashboard_metrics.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';
import 'package:teacher_time_manager/domain/services/tutoring_stats_period.dart';

import 'package:teacher_time_manager/domain/services/trial_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database db;
  late AgendaRepository repo;
  late TutoringService service;

  setUpAll(() async {
    await applyWorkaroundToOpenSqlite3OnOldAndroidVersions();
  });

  setUp(() async {
    final repoRoot = findRepoRoot();
    expect(repoRoot, isNotNull);
    final scripts = await FilesystemMigrationSource(repoRoot!).loadAll();
    db = sqlite3.openInMemory();
    const MigrationRunner().run(db, scripts);
    repo = AgendaRepository(db);
    service = TutoringService(repo);
  });

  tearDown(() => db.dispose());

  test('conversion reward details identify student and match summary amount', () {
    final student = service.upsertStudent(
        name: '奖励学生',
        subject: '数学',
        gradeLevel: 'senior_1',
        customHourlyRate: 120);
    final at = DateTime(2026, 8, 10, 10).toUtc().toIso8601String();
    final reward = repo.upsertSession(
        classId: student.id,
        scheduledAt: at,
        actualStart: at,
        actualEnd: DateTime(2026, 8, 10, 11).toUtc().toIso8601String(),
        status: TutoringSessionStatus.completed,
        durationMinutes: 60,
        lessonType: LessonType.regular,
        notes: formatConversionRewardNote(1),
        nowIso: at);
    repo.upsertUnsettledSalaryRecord(
        sessionId: reward.id, calculatedAmount: 120, nowIso: at);
    final metrics = buildTutoringDashboardMetrics(
        repo: repo,
        period: const TutoringStatsPeriod(
            scope: TutoringStatsScope.month, value: '2026-08'));
    final row = metrics.earnedSalaryBreakdown.single;
    expect(row.conversionReward.salary, 120);
    expect(row.rewardDetails.single, contains('奖励学生 · 数学'));
    expect(row.rewardDetails.single, contains('¥120.00'));
    expect(row.rewardDetails.single, contains('2026-08-10'));
    expect(metrics.projectedSalaryBreakdown.single.rewardDetails,
        row.rewardDetails);
    expect(metrics.earnedHoursBreakdown.single.rewardDetails.single,
        contains('1.00 小时'));
  });

  test('month metrics count completed salary and hours with institution group',
      () {
    final institution = service.upsertInstitution(
      name: '测试机构',
      gradeRates: const [
        InstitutionGradeRate(
          gradeLevel: 'senior_1',
          gradeLabel: '高一',
          hourlyRate: 120,
          trialRate: 40,
          conversionRewardHours: 0,
          sortOrder: 1,
        ),
      ],
    );
    final student = service.upsertStudent(
      name: '张三',
      subject: '数学',
      gradeLevel: 'senior_1',
      institutionId: institution.id,
    );
    final start = DateTime(2026, 8, 10, 10);
    final end = start.add(const Duration(hours: 1));
    service.recordSession(
      classId: student.id,
      scheduledAt: start.toUtc().toIso8601String(),
      actualStart: start.toUtc().toIso8601String(),
      actualEnd: end.toUtc().toIso8601String(),
      status: TutoringSessionStatus.completed,
      durationMinutes: 60,
    );

    final metrics = buildTutoringDashboardMetrics(
      repo: repo,
      period: const TutoringStatsPeriod(
        scope: TutoringStatsScope.month,
        value: '2026-08',
      ),
    );
    expect(metrics.earnedSalary, 120);
    expect(metrics.earnedHours, 1);
    expect(metrics.projectedSalary, greaterThanOrEqualTo(120));
    expect(metrics.earnedSalaryBreakdownByInstitution, isNotEmpty);
    expect(
      metrics.earnedSalaryBreakdownByInstitution.first.institutionName,
      '测试机构（旧算法）',
    );
  });

  test('home salary uses complex base plus ladder lines when enabled', () {
    final institution = service.upsertInstitution(
      name: '复杂计费机构',
      gradeRates: const [
        InstitutionGradeRate(
          gradeLevel: 'senior_1',
          gradeLabel: '高一',
          hourlyRate: 120,
          trialRate: 40,
          conversionRewardHours: 0,
          sortOrder: 1,
        ),
      ],
      salaryRuleKind: InstitutionSalaryRuleKind.parttimeFulltime,
      complexSalaryRule: defaultComplexSalaryRule(),
    );
    final student = service.upsertStudent(
      name: '李四',
      subject: '数学',
      gradeLevel: 'senior_1',
      institutionId: institution.id,
    );
    final start = DateTime(2026, 8, 10, 10);
    final end = start.add(const Duration(hours: 1));
    service.recordSession(
      classId: student.id,
      scheduledAt: start.toUtc().toIso8601String(),
      actualStart: start.toUtc().toIso8601String(),
      actualEnd: end.toUtc().toIso8601String(),
      status: TutoringSessionStatus.completed,
      durationMinutes: 60,
    );

    final metrics = buildTutoringDashboardMetrics(
      repo: repo,
      period: const TutoringStatsPeriod(
        scope: TutoringStatsScope.month,
        value: '2026-08',
      ),
    );
    expect(metrics.earnedSalary, 4000);
    expect(metrics.earnedHours, 1);
    final labels =
        metrics.earnedSalaryBreakdown.map((item) => item.label).toList();
    expect(labels.any((item) => item.contains('底薪')), isTrue);
    expect(labels.any((item) => item.contains('正式课')), isFalse);
  });

  test('home salary uses hourly rates after complex salary is turned off', () {
    final institution = service.upsertInstitution(
      name: '关闭复杂计费机构',
      gradeRates: const [
        InstitutionGradeRate(
          gradeLevel: 'senior_1',
          gradeLabel: '高一',
          hourlyRate: 120,
          trialRate: 40,
          conversionRewardHours: 0,
          sortOrder: 1,
        ),
      ],
      salaryRuleKind: InstitutionSalaryRuleKind.parttimeFulltime,
      complexSalaryRule: defaultComplexSalaryRule(),
    );
    final student = service.upsertStudent(
      name: '王五',
      subject: '数学',
      gradeLevel: 'senior_1',
      institutionId: institution.id,
    );
    final start = DateTime(2026, 8, 10, 10);
    final end = start.add(const Duration(hours: 1));
    service.recordSession(
      classId: student.id,
      scheduledAt: start.toUtc().toIso8601String(),
      actualStart: start.toUtc().toIso8601String(),
      actualEnd: end.toUtc().toIso8601String(),
      status: TutoringSessionStatus.completed,
      durationMinutes: 60,
    );

    service.setComplexSalaryEnabled(institution.id, false);
    final metrics = buildTutoringDashboardMetrics(
      repo: repo,
      period: const TutoringStatsPeriod(
        scope: TutoringStatsScope.month,
        value: '2026-08',
      ),
    );
    expect(metrics.earnedSalary, 120);
    expect(
      metrics.earnedSalaryBreakdown.any((item) => item.label.contains('底薪')),
      isFalse,
    );
    expect(
      metrics.earnedSalaryBreakdown.any((item) => item.label.contains('高一')),
      isTrue,
    );
  });
}
