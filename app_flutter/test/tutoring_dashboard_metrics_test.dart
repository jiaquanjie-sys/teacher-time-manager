import 'package:teacher_time_manager/official/salary/official_salary_operations.dart';
import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'package:teacher_time_manager/domain/services/institution_salary_rule_kind.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';

import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/models/tutoring_dashboard_metrics.dart';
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
    repo =
        AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db));
    service = TutoringService(repo, salary: OfficialSalaryOperations(repo));
  });

  tearDown(() => db.dispose());

  test('conversion reward details identify student and match summary amount',
      () {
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
    const t = '2026-08-01T00:00:00.000Z';
    db.execute(
      "INSERT INTO salary_institutions(id, name, created_at, updated_at, calc_mode, user_visible) VALUES('inst-hist', '测试机构', ?, ?, 'legacy', 1)",
      [t, t],
    );
    db.execute(
      "INSERT INTO salary_institution_grade_rates(institution_id, grade_level, hourly_rate, grade_label) VALUES('inst-hist', 'senior_1', 120, '高一')",
    );
    final student = repo.upsertClass(
      name: '张三',
      subject: '数学',
      gradeLevel: 'senior_1',
      institutionId: 'inst-hist',
      nowIso: t,
    );
    final start = DateTime(2026, 8, 10, 10);
    final end = start.add(const Duration(hours: 1));
    final session = repo.upsertSession(
      classId: student.id,
      scheduledAt: start.toUtc().toIso8601String(),
      actualStart: start.toUtc().toIso8601String(),
      actualEnd: end.toUtc().toIso8601String(),
      status: TutoringSessionStatus.completed,
      durationMinutes: 60,
      lessonType: LessonType.regular,
      institutionId: 'inst-hist',
      nowIso: start.toUtc().toIso8601String(),
    );
    repo.upsertUnsettledSalaryRecord(
      sessionId: session.id,
      calculatedAmount: 120,
      nowIso: start.toUtc().toIso8601String(),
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
    final projectedBreakdown = metrics.projectedSalaryBreakdown.fold<double>(
      0,
      (sum, row) =>
          sum +
          row.formal.salary +
          row.trial.salary +
          row.conversionReward.salary +
          row.noShow.salary,
    );
    expect(metrics.projectedSalary, projectedBreakdown);
    expect(metrics.projectedSalary, 120);
    expect(metrics.earnedSalaryBreakdownByInstitution, isNotEmpty);
    expect(
      metrics.earnedSalaryBreakdownByInstitution.first.institutionName,
      '测试机构（旧算法）',
    );
  });

  test('home salary uses complex base plus ladder lines when enabled', () {
    expect(
      () => service.upsertInstitution(
        name: '复杂计费机构',
        gradeRates: const [],
      ),
      throwsA(anything),
    );
    const t = '2026-08-01T00:00:00.000Z';
    db.execute(
      "INSERT INTO salary_institutions(id, name, created_at, updated_at, calc_mode, user_visible) VALUES('inst-complex', '复杂计费机构', ?, ?, 'legacy', 1)",
      [t, t],
    );
    final student = repo.upsertClass(
      name: '李四',
      subject: '数学',
      gradeLevel: 'senior_1',
      institutionId: 'inst-complex',
      nowIso: t,
    );
    final start = DateTime(2026, 8, 10, 10);
    expect(
      () => service.recordSession(
        classId: student.id,
        scheduledAt: start.toUtc().toIso8601String(),
        actualStart: start.toUtc().toIso8601String(),
        actualEnd:
            start.add(const Duration(hours: 1)).toUtc().toIso8601String(),
        status: TutoringSessionStatus.completed,
        durationMinutes: 60,
      ),
      throwsA(anything),
    );
    final session = repo.upsertSession(
      classId: student.id,
      scheduledAt: start.toUtc().toIso8601String(),
      actualStart: start.toUtc().toIso8601String(),
      actualEnd: start.add(const Duration(hours: 1)).toUtc().toIso8601String(),
      status: TutoringSessionStatus.completed,
      durationMinutes: 60,
      lessonType: LessonType.regular,
      institutionId: 'inst-complex',
      nowIso: start.toUtc().toIso8601String(),
    );
    repo.upsertUnsettledSalaryRecord(
      sessionId: session.id,
      calculatedAmount: 4000,
      nowIso: start.toUtc().toIso8601String(),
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
  });

  test('home salary uses hourly rates after complex salary is turned off', () {
    expect(
      () => service.upsertInstitution(
        name: '关闭复杂计费机构',
        gradeRates: const [],
      ),
      throwsA(anything),
    );
    const t = '2026-08-01T00:00:00.000Z';
    db.execute(
      "INSERT INTO salary_institutions(id, name, created_at, updated_at, calc_mode, user_visible) VALUES('inst-hourly', '关闭复杂计费机构', ?, ?, 'legacy', 1)",
      [t, t],
    );
    db.execute(
      "INSERT INTO salary_institution_grade_rates(institution_id, grade_level, hourly_rate, grade_label) VALUES('inst-hourly', 'senior_1', 120, '高一')",
    );
    final student = repo.upsertClass(
      name: '王五',
      subject: '数学',
      gradeLevel: 'senior_1',
      institutionId: 'inst-hourly',
      nowIso: t,
    );
    final start = DateTime(2026, 8, 10, 10);
    final session = repo.upsertSession(
      classId: student.id,
      scheduledAt: start.toUtc().toIso8601String(),
      actualStart: start.toUtc().toIso8601String(),
      actualEnd: start.add(const Duration(hours: 1)).toUtc().toIso8601String(),
      status: TutoringSessionStatus.completed,
      durationMinutes: 60,
      lessonType: LessonType.regular,
      institutionId: 'inst-hourly',
      nowIso: start.toUtc().toIso8601String(),
    );
    repo.upsertUnsettledSalaryRecord(
      sessionId: session.id,
      calculatedAmount: 120,
      nowIso: start.toUtc().toIso8601String(),
    );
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
  });

  double _salaryBreakdownTotal(List<TutoringGradeBreakdownRow> rows) {
    return rows.fold<double>(
      0,
      (sum, row) =>
          sum +
          row.formal.salary +
          row.trial.salary +
          row.conversionReward.salary +
          row.noShow.salary,
    );
  }

  double _institutionSalaryTotal(
      List<TutoringInstitutionBreakdownGroup> groups) {
    return groups.fold<double>(0, (sum, group) {
      var total = group.overtimeBonusSalary ?? 0;
      for (final row in group.grades) {
        total += row.formal.salary +
            row.trial.salary +
            row.conversionReward.salary +
            row.noShow.salary;
      }
      return sum + total;
    });
  }

  test('projected total follows breakdown even when it is below earned', () {
    const t = '2026-08-01T00:00:00.000Z';
    db.execute(
      "INSERT INTO salary_institutions(id, name, created_at, updated_at, calc_mode, user_visible) VALUES('inst-gap', '差额机构', ?, ?, 'legacy', 1)",
      [t, t],
    );
    db.execute(
      "INSERT INTO salary_institution_grade_rates(institution_id, grade_level, hourly_rate, grade_label) VALUES('inst-gap', 'senior_1', 120, '高一')",
    );
    db.execute(
      "UPDATE salary_institutions SET overtime_bonus_enabled=1, overtime_bonus_per_hour=10, monthly_hour_quota=1, overtime_bonus_scope='excess_only' WHERE id='inst-gap'",
    );
    final student = repo.upsertClass(
      name: '差额学生',
      subject: '数学',
      gradeLevel: 'senior_1',
      institutionId: 'inst-gap',
      nowIso: t,
    );
    final start = DateTime(2026, 8, 10, 10);
    final session = repo.upsertSession(
      classId: student.id,
      scheduledAt: start.toUtc().toIso8601String(),
      actualStart: start.toUtc().toIso8601String(),
      actualEnd: start.add(const Duration(hours: 2)).toUtc().toIso8601String(),
      status: TutoringSessionStatus.completed,
      durationMinutes: 120,
      lessonType: LessonType.regular,
      institutionId: 'inst-gap',
      nowIso: start.toUtc().toIso8601String(),
    );
    repo.upsertUnsettledSalaryRecord(
      sessionId: session.id,
      calculatedAmount: 240,
      nowIso: start.toUtc().toIso8601String(),
    );
    final metrics = buildTutoringDashboardMetrics(
      repo: repo,
      period: const TutoringStatsPeriod(
        scope: TutoringStatsScope.month,
        value: '2026-08',
      ),
    );
    final projectedBreakdown =
        _salaryBreakdownTotal(metrics.projectedSalaryBreakdown);
    expect(metrics.earnedSalary, 250);
    expect(projectedBreakdown, 240);
    expect(metrics.projectedSalary, projectedBreakdown);
    expect(metrics.projectedSalary, lessThan(metrics.earnedSalary));
    expect(
      _institutionSalaryTotal(metrics.projectedSalaryBreakdownByInstitution),
      metrics.projectedSalary,
    );
  });

  test('negative salary adjustment stays in earned and projected totals', () {
    const t = '2026-08-01T00:00:00.000Z';
    db.execute(
      "INSERT INTO salary_institutions(id, name, created_at, updated_at, calc_mode, user_visible) VALUES('inst-adj', '调整机构', ?, ?, 'legacy', 1)",
      [t, t],
    );
    db.execute(
      "INSERT INTO salary_institution_grade_rates(institution_id, grade_level, hourly_rate, grade_label) VALUES('inst-adj', 'senior_1', 120, '高一')",
    );
    final student = repo.upsertClass(
      name: '调整学生',
      subject: '数学',
      gradeLevel: 'senior_1',
      institutionId: 'inst-adj',
      nowIso: t,
    );
    final start = DateTime(2026, 8, 10, 10);
    final session = repo.upsertSession(
      classId: student.id,
      scheduledAt: start.toUtc().toIso8601String(),
      actualStart: start.toUtc().toIso8601String(),
      actualEnd: start.add(const Duration(hours: 1)).toUtc().toIso8601String(),
      status: TutoringSessionStatus.completed,
      durationMinutes: 60,
      lessonType: LessonType.regular,
      institutionId: 'inst-adj',
      nowIso: start.toUtc().toIso8601String(),
    );
    repo.upsertUnsettledSalaryRecord(
      sessionId: session.id,
      calculatedAmount: 120,
      nowIso: start.toUtc().toIso8601String(),
    );
    db.execute(
      "UPDATE salary_records SET adjusted_amount=80, adjustment_reason='测试下调' WHERE session_id=?",
      [session.id],
    );
    final metrics = buildTutoringDashboardMetrics(
      repo: repo,
      period: const TutoringStatsPeriod(
        scope: TutoringStatsScope.month,
        value: '2026-08',
      ),
    );
    expect(metrics.earnedSalary, 80);
    expect(metrics.projectedSalary, 80);
    expect(
      _salaryBreakdownTotal(metrics.projectedSalaryBreakdown),
      metrics.projectedSalary,
    );
  });
}
