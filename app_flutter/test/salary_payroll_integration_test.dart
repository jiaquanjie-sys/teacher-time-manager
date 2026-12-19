import 'package:teacher_time_manager/official/salary/official_salary_operations.dart';
import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/salary_framework/client_payroll.dart';
import 'package:teacher_time_manager/domain/salary_framework/payroll_incremental.dart';
import 'package:teacher_time_manager/domain/salary_framework/payroll_scope.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_compute_coordinator.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_compute_worker.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';
import 'package:teacher_time_manager/domain/services/home_dashboard_service.dart';
import 'package:teacher_time_manager/domain/services/pending_rules_salary.dart';
import 'package:teacher_time_manager/domain/services/tutoring_commands.dart';
import 'package:teacher_time_manager/domain/services/tutoring_dashboard_metrics.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';
import 'package:teacher_time_manager/domain/services/tutoring_stats_period.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => applyWorkaroundToOpenSqlite3OnOldAndroidVersions());

  test(
      'missing rules restore then two institution changes keep week month and totals aligned',
      () async {
    final env = await _openIntegrationEnv();
    addTearDown(env.dispose);

    env.addInstitution('inst-b', '机构B');
    final aDone = env.seedPending(institutionId: 'inst-a', name: 'A已上');
    final bDone = env.seedPending(institutionId: 'inst-b', name: 'B已上');
    final aWeek = env.seedPending(
      institutionId: 'inst-a',
      name: 'A本周待上',
      scheduledAt: '2026-11-21T04:00:00.000Z',
    );
    final bMonth = env.seedPending(
      institutionId: 'inst-b',
      name: 'B下周待上',
      scheduledAt: '2026-11-27T04:00:00.000Z',
    );
    env.complete(aDone);
    env.complete(bDone);

    env.dropOfficialPackages();
    expect(buildPayrollScopeGraph(env.db).fallbackGlobal, isTrue);

    ClientPayroll.bind(env.db);
    var coord = SalaryComputeCoordinator.of(env.db);
    await coord.ensureBaseline(env.db);
    expect(coord.published, isNotNull);

    env.bindOfficialPackages();
    final split = buildPayrollScopeGraph(env.db);
    expect(split.fallbackGlobal, isFalse);
    expect(split.slices.map((slice) => slice.id),
        containsAll(['scope:inst-a', 'scope:inst-b']));

    final aNext = env.seedPending(institutionId: 'inst-a', name: 'A再记');
    env.complete(aNext);
    await coord.ensureBaseline(env.db);
    expect(env.ledgerFen(bDone.id), greaterThan(0));
    expect(
      {
        for (final row in coord.published!.sessions)
          if ((row['institutionId'] ?? row['institution_id']) == 'inst-b')
            row['sessionId'],
      },
      {bDone.id},
    );

    final bNext = env.seedPending(institutionId: 'inst-b', name: 'B再记');
    env.complete(bNext);
    await coord.ensureBaseline(env.db);
    await coord.ensureBaseline(env.db);

    final week =
        env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
    final month = env.home.loadMonth(yearMonth: '2026-11', computeSalary: false);
    final weekOverlays = pendingSalaryOverlays(
      env.db,
      week.days.map((day) => day.blocks),
    );
    final monthOverlays = pendingSalaryOverlays(
      env.db,
      month.days.map((day) => day.blocks),
    );
    expect(weekOverlays.length, lessThan(monthOverlays.length));

    final weekAmounts = await coord.pendingAmounts(
      env.db,
      weekOverlays,
      'week:${week.weekStart}',
    );
    final monthAmounts = await coord.pendingAmounts(
      env.db,
      monthOverlays,
      'month:2026-11',
    );
    expect(weekAmounts[aWeek.id], isNotNull);
    expect(monthAmounts[aWeek.id], weekAmounts[aWeek.id]);
    expect(monthAmounts[bMonth.id], isNotNull);
    expect(weekAmounts.containsKey(bMonth.id), isFalse);

    final metrics = buildTutoringDashboardMetrics(
      repo: env.repo,
      period: const TutoringStatsPeriod(
        scope: TutoringStatsScope.month,
        value: '2026-11',
      ),
    );
    final projectedBreakdown = metrics.projectedSalaryBreakdown.fold<double>(
      0,
      (sum, row) =>
          sum +
          row.formal.salary +
          row.trial.salary +
          row.conversionReward.salary +
          row.noShow.salary,
    );
    expect(metrics.projectionWarnings, isEmpty);
    expect(metrics.projectedSalary, projectedBreakdown);
    expect(
      metrics.projectedSalaryBreakdownByInstitution.fold<double>(
        0,
        (sum, group) {
          var total = group.overtimeBonusSalary ?? 0;
          for (final row in group.grades) {
            total += row.formal.salary +
                row.trial.salary +
                row.conversionReward.salary +
                row.noShow.salary;
          }
          return sum + total;
        },
      ),
      metrics.projectedSalary,
    );

    final incremental = coord.published!;
    final fullMessage = captureSalaryPayload(env.db);
    final fullOutput = runSalaryCompute(fullMessage);
    expect(fullOutput['ok'], isTrue);
    final full = SalaryState(
      Map<String, Object?>.from(fullOutput['baseline'] as Map),
    );
    expect(
      {for (final row in incremental.sessions) row['sessionId']},
      {for (final row in full.sessions) row['sessionId']},
    );
    expect(
      {for (final row in incremental.redemptions) row['sourceId'] ?? row['id']},
      {for (final row in full.redemptions) row['sourceId'] ?? row['id']},
    );
    expect(incremental.redemptions.length, full.redemptions.length);

    final earnedBeforeCancel = metrics.earnedSalary;
    env.commands.cancelTutoringSessionRecord(aNext.id);
    await coord.ensureBaseline(env.db);
    env.complete(aNext);
    await coord.ensureBaseline(env.db);
    final afterRewrite = buildTutoringDashboardMetrics(
      repo: env.repo,
      period: const TutoringStatsPeriod(
        scope: TutoringStatsScope.month,
        value: '2026-11',
      ),
    );
    expect(afterRewrite.earnedSalary, earnedBeforeCancel);
    expect(env.ledgerFen(aNext.id), greaterThan(0));

    coord = SalaryComputeCoordinator.of(env.db);
    await coord.ensureBaseline(env.db);
    final restartedMonth = await coord.pendingAmounts(
      env.db,
      monthOverlays,
      'month:2026-11-restart',
    );
    expect(restartedMonth.keys.toSet(), monthAmounts.keys.toSet());
    expect(restartedMonth[bMonth.id], monthAmounts[bMonth.id]);
  });
}

class _IntegrationEnv {
  _IntegrationEnv(
    this.db,
    this.repo,
    this.service,
    this.commands,
    this.home,
    this.clock,
    this.package,
    this.tempDir,
  );

  final Database db;
  final AgendaRepository repo;
  final TutoringService service;
  final TutoringCommands commands;
  final HomeDashboardService home;
  final FixedAppClock clock;
  final String package;
  final Directory tempDir;

  void dispose() {
    officialRuleCache = null;
    db.dispose();
    tempDir.deleteSync(recursive: true);
  }

  String get _packageHash =>
      (localSalaryEngine({'op': 'canonical', 'package': package})['result']
          as Map)['contentHash'] as String;

  void bindOfficialPackages() {
    officialRuleCache = MemoryOfficialRuleCache({
      MemoryOfficialRuleCache.key(
        'fixture.ledger.cumulative',
        '1.0.0',
        _packageHash,
      ): package,
    });
    invalidatePayrollGraphCache(db);
    db.execute(
      'UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1, graph_key = NULL WHERE id = 1',
    );
  }

  void dropOfficialPackages() {
    officialRuleCache = MemoryOfficialRuleCache({});
    invalidatePayrollGraphCache(db);
    db.execute(
      'UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1, graph_key = NULL WHERE id = 1',
    );
  }

  int ledgerFen(String sessionId) {
    final rows = db.select(
      "SELECT IFNULL(SUM(amount_fen), 0) AS n FROM salary_ledger_entries e "
      "WHERE source_id = ? AND entry_kind != 'reversal' "
      "AND NOT EXISTS (SELECT 1 FROM salary_ledger_entries r WHERE r.reverses_entry_id = e.id)",
      [sessionId],
    );
    return rows.single['n'] as int;
  }

  void addInstitution(String id, String name) {
    const t = '2026-11-01T00:00:00.000Z';
    db.execute(
      "INSERT INTO salary_institutions(id, name, created_at, updated_at, calc_mode) VALUES(?, ?, ?, ?, 'rules')",
      [id, name, t, t],
    );
    db.execute(
      "INSERT INTO salary_institution_grade_rates(institution_id, grade_level, hourly_rate, grade_label) VALUES(?, 'senior_1', 0, '高一')",
      [id],
    );
    db.execute(
      "INSERT INTO institution_rule_revisions VALUES(?, ?, 'fixture.ledger.cumulative', '1.0.0', 'official', ?, '{}', '', ?)",
      ['r-$id', id, _packageHash, t],
    );
    for (final stage in ['session', 'obligation', 'period']) {
      db.execute(
        "INSERT INTO institution_rule_effective_events(id, institution_id, stage, revision_id, effective_from, created_at) VALUES(?, ?, ?, ?, '2026-11-01', ?)",
        ['e-$id-$stage', id, stage, 'r-$id', t],
      );
    }
  }

  TutoringSession seedPending({
    required String institutionId,
    required String name,
    String scheduledAt = '2026-11-20T04:00:00.000Z',
  }) {
    final student = service.upsertStudent(
      name: name,
      subject: '数学',
      gradeLevel: 'senior_1',
      institutionId: institutionId,
    );
    return repo.upsertSession(
      classId: student.id,
      scheduledAt: scheduledAt,
      status: TutoringSessionStatus.scheduled,
      durationMinutes: 120,
      lessonType: LessonType.regular,
      nowIso: clock.now().toIso8601String(),
    );
  }

  void complete(TutoringSession session, {int minutes = 120}) {
    commands.recordOrphanCompleted(
      sessionId: session.id,
      classId: session.classId,
      startIso: session.scheduledAt,
      endIso: DateTime.parse(session.scheduledAt)
          .add(Duration(minutes: minutes))
          .toUtc()
          .toIso8601String(),
    );
  }
}

Future<_IntegrationEnv> _openIntegrationEnv() async {
  final root = findRepoRoot()!;
  final package = File(p.join(
    root.path,
    'server',
    'test',
    'fixtures',
    'salary-ledger',
    'cumulative.ttmrule',
  )).readAsStringSync();
  final tempDir = await Directory.systemTemp.createTemp('ttm-payroll-int-');
  final db = sqlite3.open(p.join(tempDir.path, 'data.db'));
  const MigrationRunner()
      .run(db, await FilesystemMigrationSource(root).loadAll());
  rulesFrameworkProbe = () => true;
  db.execute('''
    CREATE TABLE IF NOT EXISTS sync_meta(
      id INTEGER PRIMARY KEY CHECK(id=1),
      generation TEXT,
      cursor INTEGER NOT NULL DEFAULT 0,
      capture INTEGER NOT NULL DEFAULT 1,
      payroll_primary INTEGER NOT NULL DEFAULT 1
    )
  ''');
  db.execute(
      'INSERT OR IGNORE INTO sync_meta(id, payroll_primary) VALUES(1, 1)');
  final clock = FixedAppClock(DateTime.utc(2026, 11, 20, 4));
  final repo =
      AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db));
  final service = TutoringService(repo,
      salary: OfficialSalaryOperations(repo), clock: clock);
  String hashOf(String text) =>
      (localSalaryEngine({'op': 'canonical', 'package': text})['result']
          as Map)['contentHash'] as String;
  const pkg = 'fixture.ledger.cumulative';
  const t = '2026-11-01T00:00:00.000Z';
  officialRuleCache = MemoryOfficialRuleCache({
    MemoryOfficialRuleCache.key(pkg, '1.0.0', hashOf(package)): package,
  });
  db.execute(
    "INSERT INTO salary_institutions(id, name, created_at, updated_at, calc_mode) VALUES('inst-a', '机构A', ?, ?, 'rules')",
    [t, t],
  );
  db.execute(
    "INSERT INTO salary_institution_grade_rates(institution_id, grade_level, hourly_rate, grade_label) VALUES('inst-a', 'senior_1', 0, '高一')",
  );
  db.execute(
    "INSERT INTO institution_rule_revisions VALUES('r-a', 'inst-a', ?, '1.0.0', 'official', ?, '{}', '', ?)",
    [pkg, hashOf(package), t],
  );
  for (final stage in ['session', 'obligation', 'period']) {
    db.execute(
      "INSERT INTO institution_rule_effective_events(id, institution_id, stage, revision_id, effective_from, created_at) VALUES(?, 'inst-a', ?, 'r-a', '2026-11-01', ?)",
      ['e-a-$stage', stage, t],
    );
  }
  return _IntegrationEnv(
    db,
    repo,
    service,
    TutoringCommands(repo, salary: OfficialSalaryOperations(repo), clock: clock),
    HomeDashboardService(repo,
        salary: OfficialSalaryOperations(repo), clock: clock),
    clock,
    package,
    tempDir,
  );
}
