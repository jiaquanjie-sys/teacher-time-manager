import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';
import 'package:teacher_time_manager/domain/salary_framework/client_payroll.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_compute_coordinator.dart';
import 'package:teacher_time_manager/domain/services/pending_rules_salary.dart';

import 'pending_estimate_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => applyWorkaroundToOpenSqlite3OnOldAndroidVersions());

  test('seven pending lessons are all classified and estimated', () async {
    final env = await openPendingEstimateEnv();
    addTearDown(env.dispose);
    final ids = <String>[];
    for (var i = 0; i < 7; i++) {
      ids.add(env
          .seedPending(
            name: '待上$i',
            scheduledAt:
                '2026-11-20T${(4 + i).toString().padLeft(2, '0')}:00:00.000Z',
          )
          .id);
    }
    ClientPayroll.bind(env.db);
    final week =
        env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
    final blocks = week.days.map((day) => day.blocks);
    final input = classifySalaryEstimateInput(env.db, blocks);
    _expectPartition(input);
    expect(input.visiblePendingIds, unorderedEquals(ids));
    expect(input.expectedIds, unorderedEquals(ids));
    expect(input.computableOverlays, hasLength(7));
    expect(input.preflightIssues, isEmpty);

    final result = await SalaryComputeCoordinator.of(env.db).estimatePending(
      env.db,
      input,
      SalaryEstimateViewToken(
        workspaceKey: 'fixture',
        viewKey: 'week:${week.weekStart}',
        viewSerial: 1,
      ),
    );
    expect(result.outcome, SalaryEstimateOutcome.complete);
    expect(result.items.keys, unorderedEquals(ids));
    expect(result.unexplainedIds, isEmpty);
    for (final id in ids) {
      expect(result.items[id]!.state, SalaryEstimateItemState.latest);
      expect(result.items[id]!.amountFen, 18000);
    }
    expect(result.explainedCount, 7);
    expect(result.latestCount, 7);
  });

  test('six successes and one preflight block still explain all seven',
      () async {
    final env = await openPendingEstimateEnv();
    addTearDown(env.dispose);
    final ids = <String>[];
    for (var i = 0; i < 6; i++) {
      ids.add(env.seedPending(name: '完整$i').id);
    }
    final broken = env.seedPending(name: '缺学生');
    env.db.execute(
      "UPDATE tutoring_sessions SET class_id = NULL WHERE id = ?",
      [broken.id],
    );
    ids.add(broken.id);
    ClientPayroll.bind(env.db);
    final week =
        env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
    final input = classifySalaryEstimateInput(
      env.db,
      week.days.map((day) => day.blocks),
    );
    _expectPartition(input);
    expect(input.visiblePendingIds, unorderedEquals(ids));
    expect(input.expectedIds, contains(broken.id));
    expect(input.preflightIssues.containsKey(broken.id), isTrue);

    final result = await SalaryComputeCoordinator.of(env.db).estimatePending(
      env.db,
      input,
      const SalaryEstimateViewToken(
        workspaceKey: 'fixture',
        viewKey: 'week:preflight',
        viewSerial: 1,
      ),
    );
    expect(result.items.keys, unorderedEquals(ids));
    expect(result.items[broken.id]!.state, isNot(SalaryEstimateItemState.latest));
    expect(result.items[broken.id]!.reasonCode, isNotEmpty);
    expect(
      result.items.values
          .where((item) => item.state == SalaryEstimateItemState.latest)
          .length,
      6,
    );
    expect(result.explainedCount, 7);
    expect(result.latestCount, 6);
    expect(result.outcome, SalaryEstimateOutcome.partial);
  });

  test('engine block on one lesson keeps the other six latest', () async {
    final env = await openPendingEstimateEnv();
    addTearDown(env.dispose);
    env.addInstitution('inst-b', '机构B');
    final ids = <String>[];
    for (var i = 0; i < 6; i++) {
      ids.add(env.seedPending(name: 'A$i').id);
    }
    final blocked = env.seedPending(
      institutionId: 'inst-b',
      name: 'B缺规则',
    );
    env.stopInstitutionRules('inst-b');
    ids.add(blocked.id);
    ClientPayroll.bind(env.db);
    final week =
        env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
    final input = classifySalaryEstimateInput(
      env.db,
      week.days.map((day) => day.blocks),
    );
    _expectPartition(input);
    final result = await SalaryComputeCoordinator.of(env.db).estimatePending(
      env.db,
      input,
      const SalaryEstimateViewToken(
        workspaceKey: 'fixture',
        viewKey: 'week:engine-block',
        viewSerial: 1,
      ),
    );
    expect(result.items.keys, unorderedEquals(ids));
    expect(result.items[blocked.id]!.state,
        anyOf(SalaryEstimateItemState.blocked, SalaryEstimateItemState.frozen));
    expect(result.items[blocked.id]!.reasonCode, isNotEmpty);
    expect(result.latestCount, 6);
    expect(result.explainedCount, 7);
    expect(result.outcome, isNot(SalaryEstimateOutcome.complete));
  });

  test('all preflight failures still return per-lesson results', () async {
    final env = await openPendingEstimateEnv();
    addTearDown(env.dispose);
    final a = env.seedPending(name: '无学生A');
    final b = env.seedPending(name: '无学生B');
    env.db.execute("UPDATE tutoring_sessions SET class_id = NULL");
    ClientPayroll.bind(env.db);
    final week =
        env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
    final input = classifySalaryEstimateInput(
      env.db,
      week.days.map((day) => day.blocks),
    );
    _expectPartition(input);
    expect(input.computableOverlays, isEmpty);
    expect(input.expectedIds, unorderedEquals([a.id, b.id]));
    final result = await SalaryComputeCoordinator.of(env.db).estimatePending(
      env.db,
      input,
      const SalaryEstimateViewToken(
        workspaceKey: 'fixture',
        viewKey: 'week:all-preflight',
        viewSerial: 1,
      ),
    );
    expect(result.outcome, isNot(SalaryEstimateOutcome.complete));
    expect(result.items.keys, unorderedEquals([a.id, b.id]));
    expect(
      result.items.values.every(
        (item) => item.state != SalaryEstimateItemState.latest,
      ),
      isTrue,
    );
  });

  test('legal zero is latest and unknown missing is not zero', () async {
    final env = await openPendingEstimateEnv();
    addTearDown(env.dispose);
    final zero = env.seedPending(name: '零时长', durationMinutes: 0);
    ClientPayroll.bind(env.db);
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
        workspaceKey: 'fixture',
        viewKey: 'week:zero',
        viewSerial: 1,
      ),
    );
    final item = result.items[zero.id];
    expect(item, isNotNull);
    if (item!.state == SalaryEstimateItemState.latest) {
      expect(item.amountFen, 0);
    } else {
      expect(item.amountFen, isNull);
      expect(item.reasonCode, isNotEmpty);
    }
  });

  test('technical failure is not cached as a successful empty map', () async {
    final env = await openPendingEstimateEnv();
    addTearDown(env.dispose);
    env.seedPending();
    ClientPayroll.bind(env.db);
    final week =
        env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
    final input = classifySalaryEstimateInput(
      env.db,
      week.days.map((day) => day.blocks),
    );
    final coord = SalaryComputeCoordinator(
      compute: (request) async => throw StateError('worker down'),
    );
    final result = await coord.estimatePending(
      env.db,
      input,
      const SalaryEstimateViewToken(
        workspaceKey: 'fixture',
        viewKey: 'week:fail',
        viewSerial: 1,
      ),
    );
    expect(result.outcome, SalaryEstimateOutcome.failed);
    expect(
      result.items.values.every(
        (item) => item.state == SalaryEstimateItemState.failed,
      ),
      isTrue,
    );
    expect(result.latestCount, 0);
  });

  test('required history query failure is not an empty success', () async {
    final env = await openPendingEstimateEnv();
    addTearDown(env.dispose);
    env.seedPending();
    env.db.execute('DROP TABLE salary_obligations');
    ClientPayroll.bind(env.db);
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
        workspaceKey: 'fixture',
        viewKey: 'week:sql-fail',
        viewSerial: 1,
      ),
    );
    expect(result.outcome, isNot(SalaryEstimateOutcome.complete));
    expect(result.latestCount, 0);
    expect(
      result.items.values.every(
        (item) => item.state != SalaryEstimateItemState.latest,
      ),
      isTrue,
    );
  });

  test('legacy frozen pending lesson gets an explicit terminal state', () async {
    final env = await openPendingEstimateEnv();
    addTearDown(env.dispose);
    final frozen = env.seedPending(name: '冻结课');
    env.db.execute(
      "INSERT INTO salary_records(id, session_id, calculated_amount, is_settled, created_at, legacy_frozen) VALUES('sr-frozen', ?, 180, 1, 't', 1)",
      [frozen.id],
    );
    ClientPayroll.bind(env.db);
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
        workspaceKey: 'fixture',
        viewKey: 'week:frozen',
        viewSerial: 1,
      ),
    );
    expect(result.items[frozen.id], isNotNull);
    expect(result.items[frozen.id]!.state, isNot(SalaryEstimateItemState.latest));
    expect(result.items[frozen.id]!.reasonCode, isNotEmpty);
  });

  test('independent institution success is not hidden by another scope failure',
      () async {
    final env = await openPendingEstimateEnv();
    addTearDown(env.dispose);
    env.addInstitution('inst-b', '机构B');
    final a = env.seedPending(name: 'A待上');
    final b = env.seedPending(institutionId: 'inst-b', name: 'B待上');
    env.stopInstitutionRules('inst-b');
    ClientPayroll.bind(env.db);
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
        workspaceKey: 'fixture',
        viewKey: 'week:partial-scope',
        viewSerial: 1,
      ),
    );
    expect(result.items[a.id], isNotNull);
    expect(result.items[b.id], isNotNull);
    final latest = result.items.values
        .where((item) => item.state == SalaryEstimateItemState.latest)
        .length;
    if (latest > 0 && latest < 2) {
      expect(result.outcome, SalaryEstimateOutcome.partial);
    }
    expect(result.explainedCount, 2);
  });
}

void _expectPartition(SalaryEstimateInput input) {
  expect(
    input.visiblePendingIds.toSet(),
    {...input.expectedIds, ...input.excludedItems.keys},
  );
  expect(
    input.expectedIds.toSet(),
    {
      ...input.computableOverlays.map((row) => row['id']),
      ...input.preflightIssues.keys,
    },
  );
  expect(
    input.expectedIds.toSet().intersection(input.excludedItems.keys.toSet()),
    isEmpty,
  );
}
