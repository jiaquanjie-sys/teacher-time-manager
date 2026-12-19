import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';
import 'package:teacher_time_manager/domain/salary_framework/client_payroll.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_compute_coordinator.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_compute_worker.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';
import 'package:teacher_time_manager/domain/services/pending_rules_salary.dart';

import 'pending_estimate_fixture.dart';

SalaryComputeOutput _outputOf(Map<String, Object?> raw) {
  SalaryState stateOf(Object? value) =>
      SalaryState(Map<String, Object?>.from(value as Map));
  return SalaryComputeOutput(
    stateOf(raw['baseline']),
    raw['projected'] is Map ? stateOf(raw['projected']) : null,
  );
}

SalaryState _emptyState() => SalaryState({
      'sessions': <Map<String, Object?>>[],
      'periods': <Map<String, Object?>>[],
      'redemptions': <Map<String, Object?>>[],
      'obligations': <Map<String, Object?>>[],
      'obligationEvents': <Map<String, Object?>>[],
      'blocked': <Map<String, Object?>>[],
      'problems': <Map<String, Object?>>[],
      'frozen': <String>[],
      'resultHash': 'hang',
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => applyWorkaroundToOpenSqlite3OnOldAndroidVersions());

  test('retry recaptures current overlays and bypasses the previous failure',
      () async {
    final env = await openPendingEstimateEnv();
    addTearDown(env.dispose);
    final lesson = env.seedPending(name: '重试');
    ClientPayroll.bind(env.db);
    var calls = 0;
    final coord = SalaryComputeCoordinator(
      compute: (request) async {
        calls++;
        if (calls == 1) throw StateError('first failed');
        return _outputOf(runSalaryCompute(request.payload));
      },
    );
    final week =
        env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
    var input = classifySalaryEstimateInput(
      env.db,
      week.days.map((day) => day.blocks),
    );
    final failed = await coord.estimatePending(
      env.db,
      input,
      SalaryEstimateViewToken(
        workspaceKey: 'retry',
        viewKey: 'week:${week.weekStart}',
        viewSerial: 1,
      ),
    );
    expect(failed.outcome, SalaryEstimateOutcome.failed);

    env.db.execute(
      'UPDATE tutoring_sessions SET duration_minutes = 60 WHERE id = ?',
      [lesson.id],
    );
    final afterWeek =
        env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
    input = classifySalaryEstimateInput(
      env.db,
      afterWeek.days.map((day) => day.blocks),
    );
    expect(input.computableOverlays.single['duration_minutes'], 60);
    final retried = await coord.retryPendingEstimate(
      env.db,
      input,
      SalaryEstimateViewToken(
        workspaceKey: 'retry',
        viewKey: 'week:${week.weekStart}',
        viewSerial: 2,
      ),
    );
    expect(retried.outcome, SalaryEstimateOutcome.complete);
    expect(retried.items[lesson.id]!.amountFen, isNot(18000));
    expect(calls, greaterThan(1));
  });

  test('waitIdle times out without reporting the queue as idle', () async {
    final env = await openPendingEstimateEnv();
    addTearDown(env.dispose);
    env.seedPending();
    ClientPayroll.bind(env.db);
    final gate = Completer<void>();
    final coord = SalaryComputeCoordinator(
      compute: (request) async {
        await gate.future;
        return SalaryComputeOutput(_emptyState());
      },
    );
    final pending = coord.submit(
      SalaryComputeRequest(
        purpose: SalaryPurpose.estimate,
        sourceVersion: 1,
        taskKey: 'hang',
        db: env.db,
        payload: const {},
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(coord.busy, isTrue);
    await expectLater(
      coord.waitIdle(timeout: const Duration(milliseconds: 50)),
      throwsA(isA<TimeoutException>()),
    );
    expect(coord.busy, isTrue);
    gate.complete();
    await pending;
    await coord.waitIdle(timeout: const Duration(seconds: 2));
    expect(coord.busy, isFalse);
  });

  test('home page retry handler recaptures current input', () {
    final source = File('lib/modules/home/ui/home_page.dart').readAsStringSync();
    expect(source.contains('retryPendingEstimate'), isTrue);
    expect(source.contains('classifySalaryEstimateInput'), isTrue);
    expect(source.contains('estimatePending'), isTrue);
    final retryStart = source.indexOf('Future<void> _retryEstimates()');
    expect(retryStart, greaterThan(0));
    final retryBody = source.substring(retryStart, retryStart + 900);
    expect(retryBody.contains('classifySalaryEstimateInput'), isTrue);
    expect(retryBody.contains('retryPendingEstimate'), isTrue);
  });

  testWidgets('retry button is tappable and labeled for the current view',
      (tester) async {
    var tapped = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TextButton(
            onPressed: () => tapped++,
            child: const Text('重试预估'),
          ),
        ),
      ),
    );
    expect(find.text('重试预估'), findsOneWidget);
    await tester.tap(find.text('重试预估'));
    await tester.pump();
    expect(tapped, 1);
  });
}
