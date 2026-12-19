import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';
import 'package:teacher_time_manager/domain/salary_framework/client_payroll.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_compute_coordinator.dart';
import 'package:teacher_time_manager/domain/services/pending_rules_salary.dart';

import 'pending_estimate_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => applyWorkaroundToOpenSqlite3OnOldAndroidVersions());

  test('same session duration change invalidates cached estimate', () async {
    final env = await openPendingEstimateEnv();
    addTearDown(env.dispose);
    final lesson = env.seedPending(name: '改时长');
    ClientPayroll.bind(env.db);
    final coord = SalaryComputeCoordinator.of(env.db);
    final week =
        env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
    final firstInput = classifySalaryEstimateInput(
      env.db,
      week.days.map((day) => day.blocks),
    );
    final first = await coord.estimatePending(
      env.db,
      firstInput,
      SalaryEstimateViewToken(
        workspaceKey: 'cache',
        viewKey: 'week:${week.weekStart}',
        viewSerial: 1,
      ),
    );
    expect(first.items[lesson.id]!.amountFen, 18000);

    env.db.execute(
      'UPDATE tutoring_sessions SET duration_minutes = 60 WHERE id = ?',
      [lesson.id],
    );
    final afterWeek =
        env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
    final secondInput = classifySalaryEstimateInput(
      env.db,
      afterWeek.days.map((day) => day.blocks),
    );
    final second = await coord.estimatePending(
      env.db,
      secondInput,
      SalaryEstimateViewToken(
        workspaceKey: 'cache',
        viewKey: 'week:${week.weekStart}',
        viewSerial: 2,
      ),
    );
    expect(second.items[lesson.id]!.state, SalaryEstimateItemState.latest);
    expect(second.items[lesson.id]!.amountFen, isNot(18000));
    expect(second.identity.inputIdentity, isNot(first.identity.inputIdentity));
  });

  test('cached B this week is not relabeled after editing A and estimating next week',
      () async {
    final env = await openPendingEstimateEnv();
    addTearDown(env.dispose);
    final a = env.seedPending(name: '学生A');
    final b = env.seedPending(
      name: '学生B',
      scheduledAt: '2026-11-21T04:00:00.000Z',
    );
    ClientPayroll.bind(env.db);
    final coord = SalaryComputeCoordinator.of(env.db);
    final week =
        env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
    final firstInput = classifySalaryEstimateInput(
      env.db,
      week.days.map((day) => day.blocks),
    );
    final first = await coord.estimatePending(
      env.db,
      firstInput,
      SalaryEstimateViewToken(
        workspaceKey: 'cache',
        viewKey: 'week:${week.weekStart}',
        viewSerial: 1,
      ),
    );
    expect(first.items[b.id]!.amountFen, 18000);

    env.db.execute(
      'UPDATE tutoring_sessions SET duration_minutes = 60 WHERE id = ?',
      [a.id],
    );
    final nextWeek = env.home.loadWeek(
      anchor: env.clock.now().add(const Duration(days: 7)),
      computeSalary: false,
    );
    final nextInput = classifySalaryEstimateInput(
      env.db,
      nextWeek.days.map((day) => day.blocks),
    );
    final next = await coord.estimatePending(
      env.db,
      nextInput,
      SalaryEstimateViewToken(
        workspaceKey: 'cache',
        viewKey: 'week:${nextWeek.weekStart}',
        viewSerial: 2,
      ),
    );
    expect(next.identity.viewKey, 'week:${nextWeek.weekStart}');
    expect(next.identity.inputIdentity, isNot(first.identity.inputIdentity));
    if (next.expectedIds.contains(b.id)) {
      expect(next.items[b.id]!.state, SalaryEstimateItemState.latest);
      expect(next.items[b.id]!.amountFen, 18000);
    }
  });

  test('week and month estimates stay equivalent for the same pending set',
      () async {
    final env = await openPendingEstimateEnv();
    addTearDown(env.dispose);
    final lesson = env.seedPending();
    ClientPayroll.bind(env.db);
    final coord = SalaryComputeCoordinator.of(env.db);
    final week =
        env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
    final month =
        env.home.loadMonth(yearMonth: '2026-11', computeSalary: false);
    final weekInput = classifySalaryEstimateInput(
      env.db,
      week.days.map((day) => day.blocks),
    );
    final monthInput = classifySalaryEstimateInput(
      env.db,
      month.days.map((day) => day.blocks),
    );
    final weekResult = await coord.estimatePending(
      env.db,
      weekInput,
      SalaryEstimateViewToken(
        workspaceKey: 'cache',
        viewKey: 'week:${week.weekStart}',
        viewSerial: 1,
      ),
    );
    final monthResult = await coord.estimatePending(
      env.db,
      monthInput,
      SalaryEstimateViewToken(
        workspaceKey: 'cache',
        viewKey: 'month:${month.yearMonth}',
        viewSerial: 2,
      ),
    );
    expect(weekResult.items[lesson.id]!.amountFen, 18000);
    expect(
      monthResult.items[lesson.id]!.amountFen,
      weekResult.items[lesson.id]!.amountFen,
    );
  });

  test('projection hit requires matching identity and does not reuse after rule availability changes',
      () async {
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
    await SalaryComputeCoordinator.of(env.db).estimatePending(
      env.db,
      input,
      SalaryEstimateViewToken(
        workspaceKey: 'cache',
        viewKey: 'week:${week.weekStart}',
        viewSerial: 1,
      ),
    );
    final rules = RulesFramework(env.db);
    late SalaryProjection first;
    await SalaryComputeCoordinator.of(env.db).withDeferredReads(env.db, () {
      first = rules.projectSalary(
        input.computableOverlays,
        {for (final row in input.computableOverlays) row['id'] as String},
        '2026-11-16',
        '2026-11-23',
      );
    });
    if (!first.complete) {
      await SalaryComputeCoordinator.of(env.db).waitIdle();
      first = runZoned(
        () => rules.projectSalary(
          input.computableOverlays,
          {for (final row in input.computableOverlays) row['id'] as String},
          '2026-11-16',
          '2026-11-23',
        ),
        zoneValues: {salaryDeferZoneKey: true},
      );
    }
    expect(first.complete, isTrue);

    officialRuleCache = MemoryOfficialRuleCache({'probe': 'changed'});
    addTearDown(() => officialRuleCache = null);
    final second = runZoned(
      () => rules.projectSalary(
        input.computableOverlays,
        {for (final row in input.computableOverlays) row['id'] as String},
        '2026-11-16',
        '2026-11-23',
      ),
      zoneValues: {salaryDeferZoneKey: true},
    );
    expect(
      second.complete && second.outcome == 'complete',
      isFalse,
      reason: '规则可用性变化后不得仅因无待处理变更而命中旧投影',
    );
  });
}
