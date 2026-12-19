import 'package:teacher_time_manager/official/salary/official_salary_operations.dart';
import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/agenda.dart';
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
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';
import 'package:teacher_time_manager/domain/services/week_agenda_layout.dart';

SalaryState _state(String hash) => SalaryState({
      'sessions': <Map<String, Object?>>[],
      'periods': <Map<String, Object?>>[],
      'redemptions': <Map<String, Object?>>[],
      'obligations': <Map<String, Object?>>[],
      'obligationEvents': <Map<String, Object?>>[],
      'blocked': <Map<String, Object?>>[],
      'problems': <Map<String, Object?>>[],
      'frozen': <String>[],
      'resultHash': hash,
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async => applyWorkaroundToOpenSqlite3OnOldAndroidVersions());

  test('a later input with a smaller stamp is newer than a larger stamp',
      () async {
    final gate = Completer<void>();
    var applies = 0;
    final coord = SalaryComputeCoordinator(
      compute: (request) async {
        if (request.sourceVersion == 100) await gate.future;
        return SalaryComputeOutput(_state('h${request.sourceVersion}'));
      },
      applyLedger: (request, state) {
        applies++;
        return request.sourceVersion;
      },
    );
    final first = coord.submit(SalaryComputeRequest(
      purpose: SalaryPurpose.ledger,
      sourceVersion: 100,
      taskKey: 'baseline',
      writes: true,
      payload: const {'serial': 1},
    ));
    final second = coord.submit(SalaryComputeRequest(
      purpose: SalaryPurpose.ledger,
      sourceVersion: 50,
      taskKey: 'baseline',
      writes: true,
      payload: const {'serial': 2},
    ));
    gate.complete();
    expect((await first).superseded, isTrue);
    expect((await second).applied, isTrue);
    expect(applies, 1);
    expect(coord.published?.resultHash, 'h50');
  });

  test('cancelling a page waiter does not cancel the shared ledger write',
      () async {
    final gate = Completer<void>();
    var applies = 0;
    final coord = SalaryComputeCoordinator(
      compute: (request) async {
        await gate.future;
        return SalaryComputeOutput(_state('shared'));
      },
      applyLedger: (request, state) {
        applies++;
        return request.sourceVersion;
      },
    );
    final page = coord.submit(SalaryComputeRequest(
      purpose: SalaryPurpose.ledger,
      sourceVersion: 3,
      taskKey: 'baseline',
      writes: true,
    ));
    coord.detachWaiter(page);
    gate.complete();
    await coord.waitIdle();
    expect(applies, 1);
    expect(coord.published?.resultHash, 'shared');
  });

  test('duplicate ledger writes do not add a second income row', () async {
    final env = await _openRulesEnv();
    addTearDown(env.dispose);
    env.seedPendingLesson();
    env.completeLesson();
    ClientPayroll.bind(env.db);
    await SalaryComputeCoordinator.of(env.db).ensureBaseline(env.db);
    final first = env.count('salary_ledger_entries');
    expect(first, greaterThan(0));
    await SalaryComputeCoordinator.of(env.db).ensureBaseline(env.db);
    ClientPayroll.applyComputed(
      env.db,
      RulesFramework(env.db).preview(),
    );
    expect(env.count('salary_ledger_entries'), first);
  });

  test('pending estimates never enter the actual ledger', () async {
    final env = await _openRulesEnv();
    addTearDown(env.dispose);
    final pending = env.seedPendingLesson();
    final before = env.count('salary_ledger_entries');
    final week =
        env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
    final blocks = week.days.map((day) => day.blocks);
    final overlays = pendingSalaryOverlays(env.db, blocks);
    await SalaryComputeCoordinator.of(env.db).pendingAmounts(
      env.db,
      overlays,
      'week:${week.weekStart}',
    );
    expect(env.count('salary_ledger_entries'), before);
    expect(RulesFramework(env.db).sessionSalaries().containsKey(pending.id),
        isFalse);
  });

  test(
      'cache-miss estimate reuses the actual baseline instead of recomputing it',
      () async {
    final env = await _openRulesEnv();
    addTearDown(env.dispose);
    env.seedPendingLesson();
    final coord = SalaryComputeCoordinator.of(env.db);
    coord.engineCalls = 0;
    ClientPayroll.bind(env.db);
    await coord.ensureBaseline(env.db);
    final afterLedger = coord.engineCalls;
    expect(afterLedger, 1);
    final week =
        env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
    final overlays = pendingSalaryOverlays(
      env.db,
      week.days.map((day) => day.blocks),
    );
    await SalaryComputeCoordinator.of(env.db).pendingAmounts(
      env.db,
      overlays,
      'week:${week.weekStart}',
    );
    expect(coord.engineCalls, afterLedger + 1);
  });

  test('an estimate superseded by a newer input continues with the latest task',
      () async {
    final db = _stampDb();
    addTearDown(db.dispose);
    final started = Completer<void>();
    final gate = Completer<void>();
    var estimates = 0;
    final coord = SalaryComputeCoordinator(
      compute: (request) async {
        estimates++;
        if (estimates == 1) {
          started.complete();
          await gate.future;
        }
        return _projectedFromPending(request);
      },
    );
    final pending = coord.pendingAmounts(
        db,
        [
          {'id': 'lesson', 'fen': 18000},
        ],
        'week:current');
    await started.future;
    db.execute(
      "UPDATE tutoring_sessions SET status = 'completed', duration_minutes = 90, updated_at = 't1' WHERE id = 'row'",
    );
    gate.complete();
    expect(await pending, {'lesson': 18000});
    expect(estimates, 2);
  });

  test('a failed estimate keeps the last successful amounts and can retry',
      () async {
    final db = _stampDb();
    addTearDown(db.dispose);
    var fail = false;
    final coord = SalaryComputeCoordinator(
      compute: (request) async {
        if (fail) throw StateError('worker down');
        return _projectedFromPending(request);
      },
    );
    final overlays = [
      {'id': 'lesson', 'fen': 18000},
    ];
    expect(await coord.pendingAmounts(db, overlays, 'week:current'), {
      'lesson': 18000,
    });
    db.execute(
      "UPDATE tutoring_sessions SET status = 'completed', duration_minutes = 90, updated_at = 't1' WHERE id = 'row'",
    );
    fail = true;
    await expectLater(
      coord.pendingAmounts(db, overlays, 'week:current'),
      throwsA(isA<StateError>()),
    );
    final stale = coord.estimateSnapshot('week:current');
    expect(stale.status, SalaryEstimateStatus.failedWithHistory);
    expect(stale.amounts, {'lesson': 18000});
    fail = false;
    expect(await coord.retryEstimate(db, 'week:current'), {'lesson': 18000});
    expect(coord.estimateSnapshot('week:current').status,
        SalaryEstimateStatus.latest);
  });

  test('never computed, zero income and missing rules stay distinct', () async {
    final days = [
      [
        AgendaBlock(
          id: 'tutoring:missing',
          category: AgendaCategory.tutoring,
          title: '未算',
          start: '2026-11-20T04:00:00.000Z',
          end: '2026-11-20T06:00:00.000Z',
          meta: const AgendaBlockMeta(
            completionStatus: 'pending',
            sessionId: 'missing',
          ),
        ),
        AgendaBlock(
          id: 'tutoring:zero',
          category: AgendaCategory.tutoring,
          title: '零收入',
          start: '2026-11-20T06:00:00.000Z',
          end: '2026-11-20T08:00:00.000Z',
          meta: const AgendaBlockMeta(
            completionStatus: 'pending',
            sessionId: 'zero',
            salaryAmount: 0,
            salaryDisplay: 'latest',
          ),
        ),
        AgendaBlock(
          id: 'tutoring:norule',
          category: AgendaCategory.tutoring,
          title: '缺规则',
          start: '2026-11-20T08:00:00.000Z',
          end: '2026-11-20T10:00:00.000Z',
          meta: const AgendaBlockMeta(
            completionStatus: 'pending',
            sessionId: 'norule',
            salaryDisplay: 'missingRules',
          ),
        ),
      ],
    ];
    expect(blockSalaryLabel(days[0][0]), '待核算');
    expect(blockSalaryLabel(days[0][1]), '¥0.00');
    expect(blockSalaryLabel(days[0][2]), '缺规则');
  });

  test('legacy pending amounts are not treated as a rule estimate', () {
    final days = [
      [
        AgendaBlock(
          id: 'tutoring:lesson',
          category: AgendaCategory.tutoring,
          title: '待上学生',
          start: '2026-11-20T04:00:00.000Z',
          end: '2026-11-20T06:00:00.000Z',
          meta: const AgendaBlockMeta(
            completionStatus: 'pending',
            sessionId: 'lesson',
            salaryAmount: 90,
          ),
        ),
      ],
    ];
    retainRuleEstimates(
      days,
      [
        {'id': 'lesson'},
      ],
      previous: const {},
    );
    expect(days.single.single.meta?.salaryAmount, isNull);
    expect(blockSalaryLabel(days.single.single), '待核算');
  });

  test('historical rule estimates stay visible while a refresh is running', () {
    final days = [
      [
        AgendaBlock(
          id: 'tutoring:lesson',
          category: AgendaCategory.tutoring,
          title: '待上学生',
          start: '2026-11-20T04:00:00.000Z',
          end: '2026-11-20T06:00:00.000Z',
          meta: const AgendaBlockMeta(
            completionStatus: 'pending',
            sessionId: 'lesson',
            salaryAmount: 90,
          ),
        ),
      ],
    ];
    retainRuleEstimates(
      days,
      [
        {'id': 'lesson'},
      ],
      previous: const {'lesson': 18000},
      status: SalaryEstimateStatus.updatingWithHistory,
    );
    expect(days.single.single.meta?.salaryAmount, 180);
    expect(blockSalaryLabel(days.single.single), '¥180.00 更新中');
  });

  test('file database week and month estimates do not reuse each other',
      () async {
    final env = await _openRulesEnv(fileDb: true);
    addTearDown(env.dispose);
    env.seedPendingLesson();
    env.seedPendingLesson(
      scheduledAt: '2026-11-27T04:00:00.000Z',
      name: '下周学生',
    );
    final week =
        env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
    final month =
        env.home.loadMonth(yearMonth: '2026-11', computeSalary: false);
    final weekOverlays = pendingSalaryOverlays(
      env.db,
      week.days.map((day) => day.blocks),
    );
    final monthOverlays = pendingSalaryOverlays(
      env.db,
      month.days.map((day) => day.blocks),
    );
    expect(weekOverlays.length, lessThan(monthOverlays.length));
    ClientPayroll.bind(env.db);
    final coord = SalaryComputeCoordinator.of(env.db);
    await coord.ensureBaseline(env.db);
    final weekFirst = await coord.pendingAmounts(
      env.db,
      weekOverlays,
      'week:${week.weekStart}',
    );
    final monthAfterWeek = await coord.pendingAmounts(
      env.db,
      monthOverlays,
      'month:2026-11',
    );
    expect(monthAfterWeek.keys.toSet(), {
      for (final row in monthOverlays) row['id'],
    });
    expect(weekFirst.keys.toSet(), {
      for (final row in weekOverlays) row['id'],
    });

    final monthFirst = await coord.pendingAmounts(
      env.db,
      monthOverlays,
      'month:2026-11-again',
    );
    final weekAfterMonth = await coord.pendingAmounts(
      env.db,
      weekOverlays,
      'week:${week.weekStart}-again',
    );
    expect(monthFirst.keys.toSet(), monthAfterWeek.keys.toSet());
    expect(weekAfterMonth.keys.toSet(), weekFirst.keys.toSet());
    expect(
      coord.estimateSnapshot('month:2026-11').status,
      isNot(SalaryEstimateStatus.zero),
    );
  });

  test('week and month estimate caches do not share amounts', () async {
    final env = await _openRulesEnv();
    addTearDown(env.dispose);
    env.seedPendingLesson();
    env.seedPendingLesson(
      scheduledAt: '2026-11-27T04:00:00.000Z',
      name: '下周学生',
    );
    final week =
        env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
    final month =
        env.home.loadMonth(yearMonth: '2026-11', computeSalary: false);
    final weekOverlays = pendingSalaryOverlays(
      env.db,
      week.days.map((day) => day.blocks),
    );
    final monthOverlays = pendingSalaryOverlays(
      env.db,
      month.days.map((day) => day.blocks),
    );
    expect(weekOverlays.length, isNot(monthOverlays.length));
    final coord = SalaryComputeCoordinator.of(env.db);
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
    expect(weekAmounts.keys.toSet(), isNot(monthAmounts.keys.toSet()));
    expect(
      coord.estimateSnapshot('week:${week.weekStart}').amounts.keys.toSet(),
      weekAmounts.keys.toSet(),
    );
  });

  test(
      'recording a lesson does not wait for salary and keeps the completed status',
      () async {
    final env = await _openRulesEnv();
    addTearDown(env.dispose);
    final pending = env.seedPendingLesson();
    final started = Completer<void>();
    final gate = Completer<void>();
    final coord = SalaryComputeCoordinator(
      compute: (request) async {
        if (!started.isCompleted) started.complete();
        await gate.future;
        return SalaryComputeOutput(
          computeSalaryState(
            RulesFramework(env.db).loadState(),
            packageText: RulesFramework(env.db).packageText,
            asOf: RulesFramework(env.db).today,
          ),
        );
      },
      applyLedger: (request, state) {
        ClientPayroll.applyComputed(env.db, state);
        return salarySourceStamp(env.db);
      },
    );
    env.completeLesson(pending);
    ClientPayroll.bind(env.db);
    coord.requestLedger(env.db);
    expect(env.sessionStatus(pending.id), 'completed');
    expect(coord.ledgerReady(env.db), isFalse);
    gate.complete();
    await started.future;
    await coord.ensureBaseline(env.db);
    expect(coord.ledgerReady(env.db), isTrue);
    expect(env.sessionStatus(pending.id), 'completed');
  });

  test(
      'salary failure after a recorded lesson leaves the lesson completed and recoverable',
      () async {
    final env = await _openRulesEnv();
    addTearDown(env.dispose);
    final pending = env.seedPendingLesson();
    env.completeLesson(pending);
    var calls = 0;
    final coord = SalaryComputeCoordinator(
      compute: (request) async {
        calls++;
        throw StateError('worker down');
      },
      applyLedger: (request, state) => salarySourceStamp(env.db),
    );
    await coord.ensureBaseline(env.db);
    expect(env.sessionStatus(pending.id), 'completed');
    expect(coord.ledgerReady(env.db), isFalse);
    expect(coord.lastLedgerError, isNotNull);
    expect(calls, 2);
    final recovered = SalaryComputeCoordinator(
      compute: (request) async => SalaryComputeOutput(
        computeSalaryState(
          RulesFramework(env.db).loadState(),
          packageText: RulesFramework(env.db).packageText,
          asOf: RulesFramework(env.db).today,
        ),
      ),
      applyLedger: (request, state) {
        ClientPayroll.applyComputed(env.db, state);
        return salarySourceStamp(env.db);
      },
    );
    expect(recovered.needsRecovery(env.db), isTrue);
    await recovered.ensureBaseline(env.db);
    expect(recovered.ledgerReady(env.db), isTrue);
    expect(env.count('salary_ledger_entries'), greaterThan(0));
  });

  test('settlement waits for the ledger of the current input', () async {
    final env = await _openRulesEnv();
    addTearDown(env.dispose);
    final pending = env.seedPendingLesson();
    env.completeLesson(pending);
    ClientPayroll.bind(env.db);
    env.db.execute(
      "UPDATE sync_meta SET payroll_primary = 1 WHERE id = 1",
    );
    await ClientPayroll.settleWhenReady(env.db, pending.id);
    final settled = env.db.select(
      "SELECT status FROM salary_ledger_entries WHERE source_id = ? AND entry_kind != 'reversal'",
      [pending.id],
    );
    expect(settled, isNotEmpty);
    expect(settled.every((row) => row['status'] == 'settled'), isTrue);
  });

  test('optimized worker results match the full engine item by item', () async {
    final env = await _openRulesEnv();
    addTearDown(env.dispose);
    env.seedPendingLesson();
    env.completeLesson(env.seedPendingLesson(
      scheduledAt: '2026-11-21T04:00:00.000Z',
      name: '已上学生',
    ));
    final rules = RulesFramework(env.db);
    final payload = captureSalaryPayload(env.db);
    final direct = computeSalaryState(
      rules.loadState(),
      packageText: rules.packageText,
      asOf: rules.today,
    );
    final worker = runSalaryCompute(payload);
    expect(worker['ok'], isTrue);
    expect(worker['hash'], direct.resultHash);
    final baseline =
        SalaryState(Map<String, Object?>.from(worker['baseline'] as Map));
    expect(
      [for (final row in baseline.sessions) row['sessionId']],
      [for (final row in direct.sessions) row['sessionId']],
    );
    expect(
      [for (final row in baseline.sessions) row['outputHash']],
      [for (final row in direct.sessions) row['outputHash']],
    );
    final overlays = pendingSalaryOverlays(
      env.db,
      env.home
          .loadWeek(anchor: env.clock.now(), computeSalary: false)
          .days
          .map((d) => d.blocks),
    );
    final reused = runSalaryCompute({
      ...payload,
      'pending': overlays,
      'baseline': direct.raw,
    });
    final projectedDirect = computeSalaryState(
      _overlay(rules.loadState(), overlays),
      packageText: rules.packageText,
      asOf: rules.today,
    );
    expect(reused['ok'], isTrue);
    expect(
      (reused['projected'] as Map)['resultHash'],
      projectedDirect.resultHash,
    );
    expect(reused['reusedBaseline'], isTrue);
  });

  test('consecutive recordings keep only the latest ledger demand', () async {
    final db = _stampDb();
    addTearDown(db.dispose);
    final gate = Completer<void>();
    final started = Completer<void>();
    final versions = <int>[];
    var applies = 0;
    final coord = SalaryComputeCoordinator(
      compute: (request) async {
        versions.add(request.sourceVersion);
        if (!started.isCompleted) {
          started.complete();
          await gate.future;
        }
        return SalaryComputeOutput(_state('v${request.sourceVersion}'));
      },
      applyLedger: (request, state) {
        applies++;
        return request.sourceVersion;
      },
    );
    final first = coord.ensureBaseline(db);
    await started.future;
    db.execute(
        "UPDATE tutoring_sessions SET status = 'completed', updated_at = 't1' WHERE id = 'row'");
    final secondStamp = salarySourceStamp(db);
    final second = coord.ensureBaseline(db);
    db.execute(
      "INSERT INTO tutoring_sessions (id, status, updated_at) VALUES ('b', 'completed', 't2')",
    );
    final thirdStamp = salarySourceStamp(db);
    final third = coord.ensureBaseline(db);
    gate.complete();
    await Future.wait([first, second, third]);
    expect(applies, 1);
    expect(coord.publishedSource, thirdStamp);
    expect(versions.last, thirdStamp);
    expect(versions, isNot(contains(secondStamp)));
  });

  test('repeating the same conversion compute keeps four rewards once',
      () async {
    final env = await _openRulesEnv();
    addTearDown(env.dispose);
    env.seedRedeemedRewards(4);
    ClientPayroll.bind(env.db);
    final coord = SalaryComputeCoordinator.of(env.db);
    await coord.ensureBaseline(env.db);
    final first = coord.published!;
    expect(first.redemptions.length, 4);
    final firstFen = [
      for (final row in first.redemptions) row['totalFen'],
    ].fold<int>(0, (sum, fen) => sum + (fen as int));
    expect(firstFen, greaterThan(0));

    await coord.ensureBaseline(env.db);
    expect(coord.published!.redemptions.length, 4);
    expect(
      [
        for (final row in coord.published!.redemptions) row['totalFen'],
      ].fold<int>(0, (sum, fen) => sum + (fen as int)),
      firstFen,
    );

    final payload = captureSalaryPayload(env.db);
    final merged = runSalaryCompute({
      ...payload,
      'mergeBaseline': first.raw,
      'impact': {
        'sessionIds': [
          for (final row in first.sessions) row['sessionId'],
        ],
        'studentIds': const <String>[],
        'institutionIds': const ['inst-r'],
        'periodMonths': const ['2026-11'],
        'needsPeriod': true,
        'needsHistory': true,
        'needsGroup': false,
        'needsConversion': true,
        'independentSessions': false,
        'fullRebuild': false,
      },
    });
    expect(merged['ok'], isTrue);
    final mergedState = SalaryState(
      Map<String, Object?>.from(merged['baseline'] as Map),
    );
    expect(mergedState.redemptions.length, 4);
    expect(
      {for (final row in mergedState.redemptions) row['sourceId']}.length,
      4,
    );
  });

  test(
      'cancelled conversion removes the old reward instead of keeping it by id',
      () async {
    final env = await _openRulesEnv();
    addTearDown(env.dispose);
    final trials = env.seedRedeemedRewards(2);
    ClientPayroll.bind(env.db);
    final coord = SalaryComputeCoordinator.of(env.db);
    await coord.ensureBaseline(env.db);
    expect(coord.published!.redemptions.length, 2);

    env.service.cancelTrialConversion(trials.first);
    await coord.ensureBaseline(env.db);
    expect(coord.published!.redemptions.length, 1);
    final rules = RulesFramework(env.db);
    final full = computeSalaryState(
      rules.loadState(),
      packageText: rules.packageText,
      asOf: rules.today,
    );
    expect(coord.published!.redemptions.length, full.redemptions.length);
    expect(
      {for (final row in coord.published!.redemptions) row['sourceId']},
      {for (final row in full.redemptions) row['sourceId']},
    );
  });

  test('scope merge does not count the same reward source twice', () {
    final reward = {
      'id': 'signup_reward:trial-1@lesson:s1',
      'sourceId': 'signup_reward:trial-1',
      'sessionId': 's1',
      'institutionId': 'inst-r',
      'totalFen': 18000,
    };
    final part = SalaryState({
      'sessions': <Map<String, Object?>>[],
      'periods': <Map<String, Object?>>[],
      'redemptions': [reward],
      'obligations': <Map<String, Object?>>[],
      'obligationEvents': <Map<String, Object?>>[],
      'blocked': <Map<String, Object?>>[],
      'problems': <Map<String, Object?>>[],
      'frozen': <String>[],
      'resultHash': 'h1',
    });
    final merged = mergeSalaryStates([part, part]);
    expect(merged.redemptions.length, 1);
    expect(merged.redemptions.single['totalFen'], 18000);
  });

  test(
      'repeating requestLedger on unchanged input does not leave the ledger dirty',
      () async {
    final env = await _openRulesEnv();
    addTearDown(env.dispose);
    env.seedPendingLesson();
    env.completeLesson();
    ClientPayroll.bind(env.db);
    final coord = SalaryComputeCoordinator.of(env.db);
    await coord.ensureBaseline(env.db);
    expect(coord.ledgerReady(env.db), isTrue);
    expect(readPayrollState(env.db).dirty, isFalse);
    final writes = env.count('salary_ledger_entries');
    coord.engineCalls = 0;
    for (var i = 0; i < 100; i++) {
      coord.requestLedger(env.db);
    }
    await Future<void>.delayed(Duration.zero);
    await coord.waitIdle();
    await coord.ensureBaseline(env.db);
    expect(readPayrollState(env.db).dirty, isFalse);
    expect(coord.ledgerReady(env.db), isTrue);
    expect(env.count('salary_ledger_entries'), writes);
    expect(coord.engineCalls, 0);
  });

  test('cache hit after a redundant ledger request still becomes ready',
      () async {
    final env = await _openRulesEnv();
    addTearDown(env.dispose);
    env.seedPendingLesson();
    env.completeLesson();
    ClientPayroll.bind(env.db);
    final coord = SalaryComputeCoordinator.of(env.db);
    await coord.ensureBaseline(env.db);
    coord.requestLedger(env.db);
    await Future<void>.delayed(Duration.zero);
    await coord.ensureBaseline(env.db);
    expect(coord.ledgerReady(env.db), isTrue);
    expect(readPayrollState(env.db).dirty, isFalse);
  });

  test('a non-primary skip is not reported as a completed local write',
      () async {
    final env = await _openRulesEnv();
    addTearDown(env.dispose);
    env.seedPendingLesson();
    env.completeLesson();
    env.db.execute('UPDATE sync_meta SET payroll_primary = 0 WHERE id = 1');
    ClientPayroll.bind(env.db);
    final coord = SalaryComputeCoordinator.of(env.db);
    await coord.ensureBaseline(env.db);
    expect(env.count('salary_ledger_entries'), 0);
    expect(coord.writtenStamp, isNull);
    expect(readPayrollState(env.db).dirty, isTrue);
  });

  test('readonly skip is not reported as a completed local write', () async {
    final env = await _openRulesEnv();
    addTearDown(env.dispose);
    env.seedPendingLesson();
    env.completeLesson();
    ClientPayroll.bind(env.db);
    env.db.execute('PRAGMA query_only = ON');
    final coord = SalaryComputeCoordinator.of(env.db);
    await coord.ensureBaseline(env.db);
    env.db.execute('PRAGMA query_only = OFF');
    expect(env.count('salary_ledger_entries'), 0);
    expect(coord.writtenStamp, isNull);
    expect(readPayrollState(env.db).dirty, isTrue);
  });

  test('stale applying flag is recovered without suppressing later input',
      () async {
    final env = await _openRulesEnv(fileDb: true);
    addTearDown(env.dispose);
    env.seedPendingLesson();
    env.completeLesson();
    ClientPayroll.bind(env.db);
    await SalaryComputeCoordinator.of(env.db).ensureBaseline(env.db);
    env.db.execute('UPDATE salary_payroll_state SET applying = 1 WHERE id = 1');
    recoverPayrollApplying(env.db);
    expect(
      env.db
          .select('SELECT applying FROM salary_payroll_state WHERE id = 1')
          .first['applying'],
      0,
    );
    env.seedPendingLesson(
      scheduledAt: '2026-11-21T04:00:00.000Z',
      name: '恢复后学生',
    );
    env.completeLesson();
    expect(payrollHasPendingChanges(env.db), isTrue);
    await SalaryComputeCoordinator.of(env.db).ensureBaseline(env.db);
    expect(SalaryComputeCoordinator.of(env.db).ledgerReady(env.db), isTrue);
  });

  test('unready ledger refresh stops when baseline makes no progress', () async {
    final env = await _openRulesEnv();
    addTearDown(env.dispose);
    env.seedPendingLesson();
    env.completeLesson();
    ClientPayroll.bind(env.db);
    final coord = SalaryComputeCoordinator.of(env.db);
    await coord.ensureBaseline(env.db);
    expect(coord.ledgerReady(env.db), isTrue);
    var reloads = 0;
    Future<void> reload() async {
      reloads++;
      if (reloads > 8) {
        fail('page refresh looped without ledger progress');
      }
      if (!coord.ledgerReady(env.db)) {
        coord.requestLedger(env.db);
      }
      await Future<void>.delayed(Duration.zero);
      if (!coord.ledgerReady(env.db)) {
        await coord.ensureBaseline(env.db);
        await reload();
      }
    }

    coord.requestLedger(env.db);
    await reload().timeout(const Duration(seconds: 5));
    expect(reloads, lessThanOrEqualTo(3));
    expect(coord.ledgerReady(env.db), isTrue);
  });
}

class _RulesEnv {
  _RulesEnv(
    this.db,
    this.repo,
    this.service,
    this.home,
    this.clock,
    this.package, {
    this.tempDir,
  });

  final Database db;
  final AgendaRepository repo;
  final TutoringService service;
  final HomeDashboardService home;
  final FixedAppClock clock;
  final String package;
  final Directory? tempDir;

  void dispose() {
    db.dispose();
    tempDir?.deleteSync(recursive: true);
  }

  int count(String table) =>
      db.select('SELECT COUNT(*) AS n FROM $table').single['n'] as int;

  String sessionStatus(String id) => db.select(
      'SELECT status FROM tutoring_sessions WHERE id = ?',
      [id]).single['status'] as String;

  TutoringSession seedPendingLesson({
    String scheduledAt = '2026-11-20T04:00:00.000Z',
    String name = '待上学生',
  }) {
    final student = service.upsertStudent(
      name: name,
      subject: '数学',
      gradeLevel: 'senior_1',
      institutionId: 'inst-r',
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

  List<String> seedRedeemedRewards(int count) {
    final commands = TutoringCommands(
      repo,
      salary: OfficialSalaryOperations(repo),
      clock: clock,
    );
    final trials = <String>[];
    for (var i = 0; i < count; i++) {
      final trial = service.recordTrialSession(
        studentName: '转化$i',
        gradeLevel: 'senior_1',
        scheduledAt: '2026-11-0${i + 3}T02:00:00.000Z',
        institutionId: 'inst-r',
      );
      commands.markTrialCompleted(trial.id);
      final converted = service.convertTrialToStudent(
        trialSessionId: trial.id,
        studentName: '转化$i',
        gradeLevel: 'senior_1',
        institutionId: 'inst-r',
      );
      final lesson = repo.upsertSession(
        classId: converted.id,
        scheduledAt: '2026-11-2${i + 5}T04:00:00.000Z',
        status: TutoringSessionStatus.scheduled,
        durationMinutes: 60,
        lessonType: LessonType.regular,
        nowIso: clock.now().toIso8601String(),
      );
      completeLesson(lesson);
      trials.add(trial.id);
    }
    return trials;
  }

  void completeLesson([TutoringSession? session]) {
    final target = session ??
        repo.listSessions().firstWhere(
              (item) => item.status == TutoringSessionStatus.scheduled,
            );
    TutoringCommands(repo, salary: OfficialSalaryOperations(repo), clock: clock)
        .recordOrphanCompleted(
      sessionId: target.id,
      classId: target.classId,
      startIso: target.scheduledAt,
      endIso: DateTime.parse(target.scheduledAt)
          .add(Duration(minutes: target.durationMinutes ?? 120))
          .toUtc()
          .toIso8601String(),
    );
  }
}

Future<_RulesEnv> _openRulesEnv({bool fileDb = false}) =>
    _openRulesEnvWithPackage(
      'cumulative.ttmrule',
      'fixture.ledger.cumulative',
      fileDb: fileDb,
    );

Future<_RulesEnv> _openRulesEnvWithPackage(
  String fileName,
  String pkg, {
  bool fileDb = false,
}) async {
  final root = findRepoRoot()!;
  final package = File(p.join(
    root.path,
    'server',
    'test',
    'fixtures',
    'salary-ledger',
    fileName,
  )).readAsStringSync();
  Directory? tempDir;
  late final Database db;
  if (fileDb) {
    tempDir = await Directory.systemTemp.createTemp('ttm-estimate-');
    db = sqlite3.open(p.join(tempDir.path, 'data.db'));
  } else {
    db = sqlite3.openInMemory();
  }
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
  const t = '2026-11-01T00:00:00.000Z';
  db.execute(
    "INSERT INTO user_rule_packages VALUES(?, '1.0.0', ?, 'authored', NULL, ?, 0, ?, ?)",
    [pkg, hashOf(package), package, t, t],
  );
  db.execute(
    "INSERT INTO salary_institutions(id, name, created_at, updated_at, calc_mode) VALUES('inst-r', '规则机构', ?, ?, 'rules')",
    [t, t],
  );
  db.execute(
    "INSERT INTO salary_institution_grade_rates(institution_id, grade_level, hourly_rate, grade_label) VALUES('inst-r', 'senior_1', 0, '高一')",
  );
  db.execute(
    "INSERT INTO institution_rule_revisions VALUES('r1', 'inst-r', ?, '1.0.0', 'user', ?, '{}', '', ?)",
    [pkg, hashOf(package), t],
  );
  for (final stage in ['session', 'obligation', 'period']) {
    db.execute(
      "INSERT INTO institution_rule_effective_events(id, institution_id, stage, revision_id, effective_from, created_at) VALUES(?, 'inst-r', ?, 'r1', '2026-11-01', ?)",
      ['e-$stage', stage, t],
    );
  }
  return _RulesEnv(
    db,
    repo,
    service,
    HomeDashboardService(repo,
        salary: OfficialSalaryOperations(repo), clock: clock),
    clock,
    package,
    tempDir: tempDir,
  );
}

Database _stampDb() {
  final db = sqlite3.openInMemory();
  for (final sql in [
    'CREATE TABLE user_preferences (timezone TEXT)',
    'CREATE TABLE salary_institutions (id TEXT, calc_mode TEXT, calculation_group_id TEXT, updated_at TEXT)',
    'CREATE TABLE tutoring_classes (id TEXT, institution_id TEXT, grade_level TEXT, custom_hourly_rate REAL, updated_at TEXT)',
    'CREATE TABLE salary_institution_grade_rates (institution_id TEXT, grade_level TEXT, grade_label TEXT)',
    'CREATE TABLE tutoring_sessions (id TEXT PRIMARY KEY, class_id TEXT, scheduled_at TEXT, actual_start TEXT, status TEXT, duration_minutes INTEGER, lesson_type TEXT, notes TEXT, completion_snapshot TEXT, trial_kind TEXT, institution_id TEXT, pricing_order_key TEXT, occurrence_timezone TEXT, occurrence_local_date TEXT, occurrence_local_time TEXT, updated_at TEXT)',
    'CREATE TABLE institution_rule_revisions (id TEXT)',
    'CREATE TABLE institution_rule_effective_events (id TEXT)',
    'CREATE TABLE custom_field_values (id TEXT)',
    'CREATE TABLE salary_obligations (id TEXT, updated_at TEXT)',
    'CREATE TABLE rule_migration_state (id TEXT, scope_type TEXT, scope_id TEXT, details TEXT)',
    'CREATE TABLE salary_group_rule_revisions (id TEXT)',
    'CREATE TABLE salary_group_rule_effective_events (id TEXT)',
    'CREATE TABLE salary_group_membership_events (id TEXT)',
    'CREATE TABLE salary_obligation_events (id TEXT)',
    'CREATE TABLE salary_calculation_groups (id TEXT)',
    'CREATE TABLE user_rule_packages (id TEXT)',
    'CREATE TABLE trial_lessons (id TEXT)',
  ]) {
    db.execute(sql);
  }
  db.execute(
    "INSERT INTO tutoring_sessions (id, status, updated_at) VALUES ('row', 'scheduled', 't0')",
  );
  return db;
}

SalaryComputeOutput _projectedFromPending(SalaryComputeRequest request) {
  final pending = request.payload['pending'];
  final sessions = <Map<String, Object?>>[];
  if (pending is List) {
    for (final row in pending) {
      if (row is! Map || row['fen'] is! int) continue;
      sessions.add({
        'sessionId': row['id'],
        'lines': [
          {'replaced': false, 'amountFen': row['fen']},
        ],
      });
    }
  }
  return SalaryComputeOutput(
    _state('base'),
    SalaryState({
      ..._state('projected').raw,
      'sessions': sessions,
    }),
  );
}

Map<String, Object?> _overlay(
  Map<String, Object?> state,
  List<Map<String, Object?>> pending,
) {
  final copy = {
    for (final entry in state.entries) entry.key: entry.value,
  };
  final sessions = <Object?, Map<String, Object?>>{
    for (final row in (copy['sessions'] as List? ?? const []))
      if (row is Map) row['id']: Map<String, Object?>.from(row),
  };
  for (final overlay in pending) {
    final id = overlay['id'];
    sessions[id] = {...?sessions[id], ...overlay};
  }
  copy['sessions'] = sessions.values.toList();
  return copy;
}
