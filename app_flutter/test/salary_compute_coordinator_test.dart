import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_compute_coordinator.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_compute_worker.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';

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

SalaryComputeRequest _request({
  required SalaryPurpose purpose,
  required int source,
  String key = 'baseline',
  bool writes = false,
  int serial = 0,
  Map<String, Object?>? baseline,
}) {
  return SalaryComputeRequest(
    purpose: purpose,
    sourceVersion: source,
    taskKey: key,
    writes: writes,
    serial: serial,
    payload: {'serial': serial, 'purpose': purpose.name},
    baselinePayload: baseline,
  );
}

void main() {
  test('a late result does not overwrite a newer ledger write', () async {
    final gate = Completer<void>();
    var applies = 0;
    final coord = SalaryComputeCoordinator(
      compute: (request) async {
        if (request.sourceVersion == 1) await gate.future;
        return SalaryComputeOutput(_state('h${request.sourceVersion}'));
      },
      applyLedger: (request, state) {
        applies++;
        return request.sourceVersion;
      },
    );
    final first = coord.submit(_request(
      purpose: SalaryPurpose.ledger,
      source: 1,
      writes: true,
      serial: 1,
    ));
    final second = coord.submit(_request(
      purpose: SalaryPurpose.ledger,
      source: 2,
      writes: true,
      serial: 2,
    ));
    gate.complete();
    final older = await first;
    final newer = await second;
    expect(older.superseded, isTrue);
    expect(newer.applied, isTrue);
    expect(applies, 1);
    expect(coord.published?.resultHash, 'h2');
  });

  test('an estimate never writes the ledger', () async {
    var applies = 0;
    final coord = SalaryComputeCoordinator(
      compute: (request) async => SalaryComputeOutput(
        _state('base'),
        _state('projected'),
      ),
      applyLedger: (request, state) {
        applies++;
        return request.sourceVersion;
      },
    );
    final result = await coord.submit(_request(
      purpose: SalaryPurpose.estimate,
      source: 4,
      key: 'week',
    ));
    expect(result.applied, isFalse);
    expect(applies, 0);
    expect(coord.published, isNull);
  });

  test('settlement survives a newer estimate and still writes', () async {
    final gate = Completer<void>();
    final applied = <SalaryPurpose>[];
    final coord = SalaryComputeCoordinator(
      compute: (request) async {
        if (request.sourceVersion == 1 && request.purpose == SalaryPurpose.ledger) {
          await gate.future;
        }
        return SalaryComputeOutput(_state('${request.purpose.name}-${request.sourceVersion}'));
      },
      applyLedger: (request, state) {
        applied.add(request.purpose);
        return request.sourceVersion;
      },
    );
    final ledger = coord.submit(_request(
      purpose: SalaryPurpose.ledger,
      source: 1,
      writes: true,
    ));
    final settlement = coord.submit(_request(
      purpose: SalaryPurpose.settlement,
      source: 1,
      writes: true,
      key: 'settle',
    ));
    final estimate = coord.submit(_request(
      purpose: SalaryPurpose.estimate,
      source: 2,
      key: 'week-next',
      baseline: {'fresh': true},
    ));
    gate.complete();
    expect((await ledger).superseded, isTrue);
    expect((await settlement).applied, isTrue);
    expect((await estimate).applied, isFalse);
    expect(applied, [SalaryPurpose.settlement]);
    expect(coord.published?.resultHash, isNot('estimate-2'));
  });

  test('closing the workspace cancels waiters and drops the result', () async {
    final gate = Completer<void>();
    var applies = 0;
    final coord = SalaryComputeCoordinator(
      compute: (request) async {
        await gate.future;
        return SalaryComputeOutput(_state('late'));
      },
      applyLedger: (request, state) {
        applies++;
        return request.sourceVersion;
      },
    );
    final pending = coord.submit(_request(
      purpose: SalaryPurpose.ledger,
      source: 1,
      writes: true,
    ));
    coord.abandon();
    gate.complete();
    expect((await pending).cancelled, isTrue);
    expect(applies, 0);
    expect(coord.published, isNull);
  });

  test('a failed ledger keeps the previous result and retries once', () async {
    var calls = 0;
    final coord = SalaryComputeCoordinator(
      compute: (request) async {
        calls++;
        if (calls == 1) throw StateError('worker down');
        return SalaryComputeOutput(_state('retried'));
      },
      applyLedger: (request, state) => request.sourceVersion,
    );
    coord.published = _state('old');
    coord.publishedSource = 1;
    final result = await coord.submit(_request(
      purpose: SalaryPurpose.ledger,
      source: 3,
      writes: true,
    ));
    expect(calls, 2);
    expect(result.applied, isTrue);
    expect(coord.published?.resultHash, 'retried');
  });

  test('same-version estimate, ledger and settlement all finish', () async {
    final gate = Completer<void>();
    final applied = <SalaryPurpose>[];
    final coord = SalaryComputeCoordinator(
      compute: (request) async {
        if (request.purpose == SalaryPurpose.ledger) await gate.future;
        return SalaryComputeOutput(_state(request.purpose.name));
      },
      applyLedger: (request, state) {
        applied.add(request.purpose);
        return request.sourceVersion;
      },
    );
    final ledger = coord.submit(_request(
      purpose: SalaryPurpose.ledger,
      source: 8,
      writes: true,
    ));
    final estimate = coord.submit(_request(
      purpose: SalaryPurpose.estimate,
      source: 8,
      key: 'month',
    ));
    final settlement = coord.submit(_request(
      purpose: SalaryPurpose.settlement,
      source: 8,
      writes: true,
      key: 'settle',
    ));
    gate.complete();
    expect((await ledger).applied, isTrue);
    expect((await settlement).applied, isTrue);
    expect((await estimate).applied, isFalse);
    expect(applied, containsAll([SalaryPurpose.ledger, SalaryPurpose.settlement]));
    expect(applied, isNot(contains(SalaryPurpose.estimate)));
  });

  test('a lesson recorded while salary is computing is calculated again', () async {
    final db = sqlite3.openInMemory();
    addTearDown(db.dispose);
    for (final sql in [
      'CREATE TABLE user_preferences (timezone TEXT)',
      'CREATE TABLE salary_institutions (id TEXT, calc_mode TEXT, calculation_group_id TEXT)',
      'CREATE TABLE tutoring_classes (id TEXT, institution_id TEXT, grade_level TEXT, custom_hourly_rate REAL)',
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
    ]) {
      db.execute(sql);
    }
    db.execute("INSERT INTO tutoring_sessions (id, status, updated_at) VALUES ('a', 'scheduled', 't0')");
    final started = Completer<void>();
    final gate = Completer<void>();
    final firstStamp = salarySourceStamp(db);
    final inputBefore = salaryInputStamp(db);
    var applies = 0;
    final coord = SalaryComputeCoordinator(
      compute: (request) async {
        if (!started.isCompleted) started.complete();
        if (request.sourceVersion == firstStamp) await gate.future;
        return SalaryComputeOutput(_state('v${request.sourceVersion}'));
      },
      applyLedger: (request, state) {
        applies++;
        return salarySourceStamp(request.db!);
      },
    );
    final done = coord.ensureBaseline(db);
    await started.future;
    db.execute("UPDATE tutoring_sessions SET status = 'completed', updated_at = 't1' WHERE id = 'a'");
    expect(salaryInputStamp(db), isNot(inputBefore));
    gate.complete();
    await done;
    final current = salarySourceStamp(db);
    expect(coord.published?.resultHash, 'v$current');
    expect(coord.publishedSource, current);
    expect(applies, 1);
  });

  test('worker matches the in-process engine and receives no database', () {
    final state = <String, Object?>{
      'preferences': null,
      'institutions': <Map<String, Object?>>[],
      'students': <Map<String, Object?>>[],
      'gradeRates': <Map<String, Object?>>[],
      'sessions': <Map<String, Object?>>[],
      'revisions': <Map<String, Object?>>[],
      'events': <Map<String, Object?>>[],
      'fieldValues': <Map<String, Object?>>[],
      'obligations': <Map<String, Object?>>[],
      'groupRevisions': <Map<String, Object?>>[],
      'groupEvents': <Map<String, Object?>>[],
      'memberships': <Map<String, Object?>>[],
      'obligationEvents': <Map<String, Object?>>[],
      'migrationStates': <Map<String, Object?>>[],
    };
    final message = {
      'state': state,
      'packages': <String, String?>{},
      'asOf': '2026-12-18',
      'pending': <Map<String, Object?>>[],
    };
    expect(message.values.every((value) => value is! DatabasePlaceholder), isTrue);
    final raw = runSalaryCompute(message);
    final direct = computeSalaryState(
      state,
      packageText: (_) => null,
      asOf: '2026-12-18',
    );
    expect(raw['ok'], isTrue);
    expect(raw['hash'], direct.resultHash);
  });

  test('same-version estimates with different keys both keep their own amounts', () async {
    final db = _estimateDb();
    addTearDown(db.dispose);
    final started = Completer<void>();
    final gate = Completer<void>();
    var ledgerApplies = 0;
    final coord = SalaryComputeCoordinator(
      compute: (request) async {
        if (request.purpose == SalaryPurpose.ledger) {
          if (!started.isCompleted) started.complete();
          await gate.future;
          return SalaryComputeOutput(_state('ledger'));
        }
        return _projectedFromPending(request);
      },
      applyLedger: (request, state) {
        ledgerApplies++;
        return request.sourceVersion;
      },
    );
    final stamp = salarySourceStamp(db);
    final ledger = coord.submit(SalaryComputeRequest(
      purpose: SalaryPurpose.ledger,
      sourceVersion: stamp,
      taskKey: 'baseline',
      writes: true,
      db: db,
      payload: const {'pending': <Map<String, Object?>>[]},
    ));
    await started.future;
    final week = coord.pendingAmounts(db, [
      {'id': 'week-lesson', 'fen': 33000},
    ], 'week:2026-12-15');
    final side = coord.pendingAmounts(db, [
      {'id': 'side-lesson', 'fen': 40000},
    ], 'sidebar:2026-12');
    gate.complete();
    expect(await week, {'week-lesson': 33000});
    expect(await side, {'side-lesson': 40000});
    expect((await ledger).applied, isTrue);
    expect(ledgerApplies, 1);
  });

  test('an estimate superseded by an input change is calculated again', () async {
    final db = _estimateDb();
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
    final pending = coord.pendingAmounts(db, [
      {'id': 'lesson', 'fen': 18000},
    ], 'week:current');
    await started.future;
    db.execute(
      "UPDATE tutoring_sessions SET status = 'completed', duration_minutes = 60, updated_at = 't1' WHERE id = 'row'",
    );
    gate.complete();
    expect(await pending, {'lesson': 18000});
    expect(estimates, 2);
  });

  test('a failed estimate is not reported as an empty amount map', () async {
    final db = _estimateDb();
    addTearDown(db.dispose);
    var calls = 0;
    final coord = SalaryComputeCoordinator(
      compute: (request) async {
        calls++;
        throw StateError('worker down');
      },
    );
    await expectLater(
      coord.pendingAmounts(db, [
        {'id': 'lesson', 'fen': 18000},
      ], 'week:current'),
      throwsA(isA<StateError>()),
    );
    expect(calls, 2);
  });
}

Database _estimateDb() {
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

class DatabasePlaceholder {}
