import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';
import 'package:teacher_time_manager/domain/salary_framework/client_payroll.dart';
import 'package:teacher_time_manager/domain/salary_framework/estimate_file_cache.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_compute_coordinator.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_history_migration.dart';
import 'package:teacher_time_manager/domain/services/pending_rules_salary.dart';
import 'package:teacher_time_manager/domain/services/tutoring_dashboard_metrics.dart';
import 'package:teacher_time_manager/domain/services/tutoring_stats_period.dart';

import 'pending_estimate_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => applyWorkaroundToOpenSqlite3OnOldAndroidVersions());

  test('four salary metrics share the same earned and projected totals',
      () async {
    final env = await openPendingEstimateEnv();
    addTearDown(env.dispose);
    ClientPayroll.bind(env.db);
    final done = env.seedPending(name: '已上', durationMinutes: 120);
    env.complete(done, minutes: 120);
    env.seedPending(
      name: '待上',
      scheduledAt: '2026-11-21T04:00:00.000Z',
      durationMinutes: 120,
    );
    await SalaryComputeCoordinator.of(env.db).ensureBaseline(env.db);
    final metrics = buildTutoringDashboardMetrics(
      repo: env.repo,
      period: const TutoringStatsPeriod(
        scope: TutoringStatsScope.month,
        value: '2026-11',
      ),
    );
    expect(metrics.earnedSalary, greaterThan(0));
    expect(metrics.pendingEstimateSalary, greaterThan(0));
    expect(
      metrics.expectedTotalSalary,
      closeTo(
        metrics.earnedSalary +
            metrics.pendingEstimateSalary +
            metrics.expectedRewardSalary,
        0.001,
      ),
    );
    expect(metrics.expectedTotalSalary, closeTo(metrics.projectedSalary, 0.05));
  });

  test('same input estimate hits file cache after memory is cleared', () async {
    final env = await openPendingEstimateEnv(fileDb: true);
    addTearDown(env.dispose);
    final cacheDir = Directory(p.join(env.tempDir!.path, 'cache-root'))
      ..createSync();
    EstimateFileCache.bind(cacheDir.path);
    addTearDown(() => EstimateFileCache.current = null);
    final lesson = env.seedPending(name: '缓存课');
    ClientPayroll.bind(env.db);
    final coord = SalaryComputeCoordinator.of(env.db);
    final week =
        env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
    final input = classifySalaryEstimateInput(
      env.db,
      week.days.map((day) => day.blocks),
    );
    final first = await coord.estimatePending(
      env.db,
      input,
      SalaryEstimateViewToken(
        workspaceKey: 'file',
        viewKey: 'week:${week.weekStart}',
        viewSerial: 1,
      ),
    );
    expect(first.items[lesson.id]!.amountFen, greaterThan(0));
    final calls = coord.engineCalls;
    coord.forgetEstimateMemory();
    final second = await coord.estimatePending(
      env.db,
      input,
      SalaryEstimateViewToken(
        workspaceKey: 'file',
        viewKey: 'week:${week.weekStart}',
        viewSerial: 2,
      ),
    );
    expect(second.items[lesson.id]!.amountFen, first.items[lesson.id]!.amountFen);
    expect(coord.engineCalls, calls);
    expect(coord.estimateHits, greaterThan(0));
  });

  test('corrupt estimate cache does not change official ledger amounts',
      () async {
    final env = await openPendingEstimateEnv(fileDb: true);
    addTearDown(env.dispose);
    final cacheDir = Directory(p.join(env.tempDir!.path, 'cache-root'))
      ..createSync();
    EstimateFileCache.bind(cacheDir.path);
    addTearDown(() => EstimateFileCache.current = null);
    ClientPayroll.bind(env.db);
    final done = env.seedPending(name: '正式金额', durationMinutes: 120);
    env.complete(done, minutes: 120);
    await SalaryComputeCoordinator.of(env.db).ensureBaseline(env.db);
    final fen = env.ledgerFen(done.id);
    Directory(p.join(cacheDir.path, 'salary-estimate-cache'))
        .createSync(recursive: true);
    File(p.join(cacheDir.path, 'salary-estimate-cache', 'broken.json'))
        .writeAsStringSync('{not-json');
    expect(env.ledgerFen(done.id), fen);
  });

  test('primary period catch-up is recorded once per month', () async {
    final env = await openPendingEstimateEnv();
    addTearDown(env.dispose);
    ClientPayroll.bind(env.db);
    ClientPayroll.catchUpDuePeriods(env.db);
    final first = env.db
        .select('SELECT last_month FROM salary_period_catchup WHERE id=1')
        .single['last_month'];
    ClientPayroll.catchUpDuePeriods(env.db);
    expect(
      env.db
          .select('SELECT last_month FROM salary_period_catchup WHERE id=1')
          .single['last_month'],
      first,
    );
  });

  test('history migration keeps corrected net and is repeatable', () async {
    final env = await openPendingEstimateEnv();
    addTearDown(env.dispose);
    ClientPayroll.bind(env.db);
    final done = env.seedPending(name: '历史课', durationMinutes: 120);
    env.complete(done, minutes: 120);
    await SalaryComputeCoordinator.of(env.db).ensureBaseline(env.db);
    final original = env.ledgerFen(done.id);
    env.db.execute(
        "DELETE FROM salary_session_snapshots WHERE session_id=?", [done.id]);
    env.db.execute(
      "INSERT INTO salary_ledger_entries(id, source_type, source_id, calculation_scope, scope_id, period_key, line_id, entry_kind, amount_fen, revision_id, status, reverses_entry_id, reason, calculation_hash, output_hash, server_revision, confirmed_at, settled_at, created_at) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
      [
        'hist-adj',
        'adjustment',
        done.id,
        'institution',
        'inst-r',
        null,
        'manual',
        'adjustment',
        1500,
        null,
        'confirmed',
        null,
        '历史更正',
        '',
        '',
        null,
        '2026-11-20T04:00:00.000Z',
        null,
        '2026-11-20T04:00:00.000Z',
      ],
    );
    expect(migrateSalaryHistorySnapshots(env.db), 1);
    expect(migrateSalaryHistorySnapshots(env.db), 0);
    final rows = reconcileSalaryHistory(env.db)
        .where((row) => row.sessionId == done.id)
        .toList();
    expect(rows, isNotEmpty);
    expect(rows.first.ledgerFen, original + 1500);
    expect(rows.first.snapshotFen, original + 1500);
  });
}
