import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';
import 'package:teacher_time_manager/domain/salary_framework/client_payroll.dart';
import 'package:teacher_time_manager/domain/salary_framework/payroll_scope.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_compute_coordinator.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';
import 'package:teacher_time_manager/domain/services/pending_rules_salary.dart';
import 'package:teacher_time_manager/domain/services/tutoring_dashboard_metrics.dart';
import 'package:teacher_time_manager/domain/services/tutoring_stats_period.dart';

import 'pending_estimate_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => applyWorkaroundToOpenSqlite3OnOldAndroidVersions());

  test('file db estimate keeps the other student dependencies after editing A',
      () async {
    final env = await openPendingEstimateEnv(fileDb: true);
    addTearDown(env.dispose);
    final a = env.seedPending(name: '学生A');
    final b = env.seedPending(
      name: '学生B',
      scheduledAt: '2026-11-21T04:00:00.000Z',
    );
    env.db.execute(
      "UPDATE tutoring_classes SET custom_hourly_rate = 80 WHERE id = ?",
      [b.classId],
    );
    env.db.execute(
      "UPDATE tutoring_sessions SET duration_minutes = 90 WHERE id = ?",
      [a.id],
    );
    ClientPayroll.bind(env.db);
    final week =
        env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
    final input = classifySalaryEstimateInput(
      env.db,
      week.days.map((day) => day.blocks),
    );
    final loaded = loadScopedSalaryState(
      env.db,
      {'inst-r'},
      strict: true,
    );
    final students = (loaded['students'] as List).cast<Map<String, Object?>>();
    expect(students.any((row) => row['id'] == b.classId), isTrue);
    expect(
      students.firstWhere((row) => row['id'] == b.classId)['custom_hourly_rate'],
      80,
    );
    final result = await SalaryComputeCoordinator.of(env.db).estimatePending(
      env.db,
      input,
      SalaryEstimateViewToken(
        workspaceKey: 'file',
        viewKey: 'week:${week.weekStart}',
        viewSerial: 1,
      ),
    );
    expect(result.items[a.id]?.state, SalaryEstimateItemState.latest);
    expect(result.items[b.id]?.state, SalaryEstimateItemState.latest);
    final full = _fullProjection(env, input.computableOverlays);
    expect(result.items[a.id]!.amountFen, full[a.id]);
    expect(result.items[b.id]!.amountFen, full[b.id]);
  });

  test('two institutions keep B baseline when only A has pending lessons',
      () async {
    for (final fileDb in [false, true]) {
      final env = await openPendingEstimateEnv(fileDb: fileDb);
      addTearDown(env.dispose);
      env.addInstitution('inst-b', '机构B');
      final aDone = env.seedPending(name: 'A已上', durationMinutes: 120);
      final bDone = env.seedPending(
        institutionId: 'inst-b',
        name: 'B已上',
        durationMinutes: 120,
      );
      final aPending = env.seedPending(
        name: 'A待上',
        scheduledAt: '2026-11-21T04:00:00.000Z',
        durationMinutes: 60,
      );
      env.complete(aDone);
      env.complete(bDone);
      ClientPayroll.bind(env.db);
      final coord = SalaryComputeCoordinator.of(env.db);
      await coord.ensureBaseline(env.db);
      final earned = env.ledgerFen(aDone.id) + env.ledgerFen(bDone.id);
      expect(earned, greaterThan(0));

      Future<void> estimateAndAssert(String key) async {
        final week =
            env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
        final input = classifySalaryEstimateInput(
          env.db,
          week.days.map((day) => day.blocks),
        );
        final result = await coord.estimatePending(
          env.db,
          input,
          SalaryEstimateViewToken(
            workspaceKey: fileDb ? 'file' : 'memory',
            viewKey: key,
            viewSerial: 1,
          ),
        );
        expect(result.items[aPending.id]?.state, SalaryEstimateItemState.latest);
        final pendingFen = result.items[aPending.id]!.amountFen!;
        expect(pendingFen, greaterThan(0));

        final rules = RulesFramework(env.db);
        final projection = rules.projectSalary(
          input.computableOverlays,
          {
            aDone.id,
            bDone.id,
            aPending.id,
          },
          '2026-11-16',
          '2026-11-23',
        );
        final delta = projection.deltas.values.fold<int>(0, (s, v) => s + v);
        expect(delta, pendingFen);
        expect(earned + delta, earned + pendingFen);
        expect(earned + delta, isNot(pendingFen + env.ledgerFen(aDone.id)));
        expect(projection.deltas['inst-b'] ?? 0, 0);
      }

      await estimateAndAssert('week:cold');
      await estimateAndAssert('week:hot');
      env.db.execute(
        "UPDATE tutoring_classes SET grade_level = 'senior_1' WHERE id = ?",
        [aPending.classId],
      );
      await coord.ensureBaseline(env.db);
      await estimateAndAssert('week:incremental');

      final metrics = buildTutoringDashboardMetrics(
        repo: env.repo,
        period: const TutoringStatsPeriod(
          scope: TutoringStatsScope.month,
          value: '2026-11',
        ),
      );
      expect(metrics.projectedSalary, greaterThan(metrics.earnedSalary));
    }
  });

  test('shared payroll group does not treat B with no pending as zero delta',
      () async {
    final env = await openPendingEstimateEnv();
    addTearDown(env.dispose);
    env.addInstitution('inst-b', '机构B');
    env.joinGroup('inst-r', 'inst-b', 'group-ab');
    final aDone = env.seedPending(name: '组A已上');
    final bDone = env.seedPending(institutionId: 'inst-b', name: '组B已上');
    final aPending = env.seedPending(
      name: '组A待上',
      scheduledAt: '2026-11-21T06:00:00.000Z',
    );
    env.complete(aDone);
    env.complete(bDone);
    ClientPayroll.bind(env.db);
    await SalaryComputeCoordinator.of(env.db).ensureBaseline(env.db);
    final week =
        env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
    final input = classifySalaryEstimateInput(
      env.db,
      week.days.map((day) => day.blocks),
    );
    final result = await SalaryComputeCoordinator.of(env.db).estimatePending(
      env.db,
      input,
      const SalaryEstimateViewToken(
        workspaceKey: 'group',
        viewKey: 'week:group',
        viewSerial: 1,
      ),
    );
    expect(result.items[aPending.id]?.state, SalaryEstimateItemState.latest);
    final full = _fullProjection(env, input.computableOverlays);
    expect(result.items[aPending.id]!.amountFen, full[aPending.id]);
  });

  test('file db lock query failure is not treated as unlocked', () async {
    final env = await openPendingEstimateEnv(fileDb: true);
    addTearDown(env.dispose);
    env.seedPending();
    env.db.execute('ALTER TABLE salary_period_records RENAME TO salary_period_records_bak');
    env.db.execute('CREATE TABLE salary_period_records (id TEXT)');
    expect(() => lockedSalaryPeriods(env.db), throwsA(isA<SalaryReadException>()));
  });
}

Map<String, int> _fullProjection(
  PendingEstimateEnv env,
  List<Map<String, Object?>> overlays,
) {
  final rules = RulesFramework(env.db);
  final state = rules.loadState();
  final sessions = {
    for (final row in (state['sessions'] as List).cast<Map<String, Object?>>())
      row['id']: row,
  };
  for (final overlay in overlays) {
    final id = overlay['id'];
    sessions[id] = {...?sessions[id], ...overlay};
  }
  state['sessions'] = sessions.values.toList();
  return pendingSessionAmounts(
    computeSalaryState(
      state,
      packageText: rules.packageText,
      asOf: rules.today,
    ),
  );
}
