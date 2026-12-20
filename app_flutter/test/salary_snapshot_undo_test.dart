import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';
import 'package:teacher_time_manager/domain/salary_framework/client_payroll.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_compute_coordinator.dart';
import 'package:teacher_time_manager/domain/services/tutoring_commands.dart';
import 'package:teacher_time_manager/official/salary/official_salary_operations.dart';

import 'pending_estimate_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => applyWorkaroundToOpenSqlite3OnOldAndroidVersions());

  test('completed snapshot is reused after restart without rewriting amount',
      () async {
    final env = await openPendingEstimateEnv();
    addTearDown(env.dispose);
    ClientPayroll.bind(env.db);
    final done = env.seedPending(name: '快照课', durationMinutes: 120);
    env.complete(done, minutes: 120);
    await SalaryComputeCoordinator.of(env.db).ensureBaseline(env.db);
    final fen = env.ledgerFen(done.id);
    expect(fen, greaterThan(0));
    final snap = env.db.select(
        "SELECT amount_fen, completion_version, engine_version, status FROM salary_session_snapshots WHERE session_id=? AND status='active'",
        [done.id]);
    expect(snap, isNotEmpty);
    expect(snap.single['amount_fen'], fen);
    expect(snap.single['completion_version'], 1);
    expect(snap.single['engine_version'], isNotEmpty);

    SalaryComputeCoordinator.of(env.db).published = null;
    final week =
        env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
    final block = [
      for (final day in week.days)
        for (final item in day.blocks)
          if (item.meta?.sessionId == done.id) item
    ].single;
    expect(block.meta?.salaryAmount, fen / 100);
    expect(
        env.db
            .select(
                "SELECT amount_fen FROM salary_session_snapshots WHERE session_id=? AND status='active'",
                [done.id])
            .single['amount_fen'],
        fen);
  });

  test('undo keeps original snapshot and nets session income to zero', () async {
    final env = await openPendingEstimateEnv();
    addTearDown(env.dispose);
    ClientPayroll.bind(env.db);
    final done = env.seedPending(name: '撤销课', durationMinutes: 120);
    env.complete(done, minutes: 120);
    await SalaryComputeCoordinator.of(env.db).ensureBaseline(env.db);
    final original = env.ledgerFen(done.id);
    expect(original, greaterThan(0));

    env.db.execute(
      "INSERT INTO salary_ledger_entries(id, source_type, source_id, calculation_scope, scope_id, period_key, line_id, entry_kind, amount_fen, revision_id, status, reverses_entry_id, reason, calculation_hash, output_hash, server_revision, confirmed_at, settled_at, created_at) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
      [
        'adj-1',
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
        '补计',
        '',
        '',
        null,
        '2026-11-20T04:00:00.000Z',
        null,
        '2026-11-20T04:00:00.000Z',
      ],
    );

    TutoringCommands(env.repo,
            salary: OfficialSalaryOperations(env.repo), clock: env.clock)
        .cancelOrphanCompleted(done.id);
    await SalaryComputeCoordinator.of(env.db).ensureBaseline(env.db);

    expect(env.ledgerFen(done.id), 0);
    expect(
        env.db
            .select(
                "SELECT IFNULL(SUM(amount_fen),0) AS n FROM salary_ledger_entries WHERE source_id=?",
                [done.id])
            .single['n'],
        0);
    expect(
        env.db
            .select(
                "SELECT status, amount_fen FROM salary_session_snapshots WHERE session_id=? ORDER BY completion_version",
                [done.id])
            .first['status'],
        'void');
    expect(
        env.db
            .select(
                "SELECT amount_fen FROM salary_session_snapshots WHERE session_id=?",
                [done.id])
            .first['amount_fen'],
        original);

    env.complete(done, minutes: 120);
    await SalaryComputeCoordinator.of(env.db).ensureBaseline(env.db);
    expect(env.ledgerFen(done.id), original);
    expect(
        env.db
            .select(
                "SELECT completion_version FROM salary_session_snapshots WHERE session_id=? AND status='active'",
                [done.id])
            .single['completion_version'],
        2);
    expect(
        env.db
            .select(
                "SELECT IFNULL(SUM(amount_fen),0) AS n FROM salary_ledger_entries WHERE source_id=? AND source_type='adjustment' AND entry_kind!='reversal' AND NOT EXISTS (SELECT 1 FROM salary_ledger_entries r WHERE r.reverses_entry_id=salary_ledger_entries.id)",
                [done.id])
            .single['n'],
        0);
  });
}
