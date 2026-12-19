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
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_compute_coordinator.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';
import 'package:teacher_time_manager/domain/services/home_dashboard_service.dart';
import 'package:teacher_time_manager/domain/services/pending_rules_salary.dart';
import 'package:teacher_time_manager/domain/services/tutoring_commands.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => applyWorkaroundToOpenSqlite3OnOldAndroidVersions());

  for (final size in [1000, 5000, 20000]) {
    test('isolated $size-session cache-miss path does not recompute the same baseline', () async {
      final env = await _openPerfEnv(size);
      addTearDown(env.db.dispose);
      ClientPayroll.bind(env.db);
      final coord = SalaryComputeCoordinator.of(env.db);
      coord.engineCalls = 0;

      final readWatch = Stopwatch()..start();
      final payload = captureSalaryPayload(env.db);
      final week = env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
      final overlays = pendingSalaryOverlays(
        env.db,
        week.days.map((day) => day.blocks),
      );
      readWatch.stop();

      final ledgerWatch = Stopwatch()..start();
      await coord.ensureBaseline(env.db);
      ledgerWatch.stop();
      final afterLedger = coord.engineCalls;

      final estimateWatch = Stopwatch()..start();
      if (overlays.isNotEmpty) {
        await coord.pendingAmounts(env.db, overlays, 'week:${week.weekStart}');
      }
      estimateWatch.stop();

      // ignore: avoid_print
      print(
        'PERF size=$size sessions=${env.sessionCount} '
        'readMs=${readWatch.elapsedMilliseconds} '
        'ledgerMs=${ledgerWatch.elapsedMilliseconds} '
        'estimateMs=${estimateWatch.elapsedMilliseconds} '
        'engineAfterLedger=$afterLedger '
        'engineTotal=${coord.engineCalls} '
        'payloadSessions=${(payload['state'] as Map)['sessions'] is List ? ((payload['state'] as Map)['sessions'] as List).length : 0} '
        'overlays=${overlays.length} '
        'readSessions=${coord.lastReadSessions} '
        'scopes=${coord.lastComputedScopes} '
        'estimateHits=${coord.estimateHits} '
        'estimateMisses=${coord.estimateMisses}',
      );

      expect(afterLedger, 1);
      if (overlays.isNotEmpty) {
        expect(coord.engineCalls, 2);
        final pending = env.repo.listSessions().firstWhere(
              (item) => item.status == TutoringSessionStatus.scheduled,
            );
        TutoringCommands(env.repo, salary: OfficialSalaryOperations(env.repo), clock: env.clock).recordOrphanCompleted(
          sessionId: pending.id,
          classId: pending.classId,
          startIso: pending.scheduledAt,
          endIso: DateTime.parse(pending.scheduledAt)
              .add(Duration(minutes: pending.durationMinutes ?? 60))
              .toUtc()
              .toIso8601String(),
        );
        final ledgerAfterRecord = Stopwatch()..start();
        await coord.ensureBaseline(env.db);
        ledgerAfterRecord.stop();
        final afterRecordWeek =
            env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
        final afterRecordOverlays = pendingSalaryOverlays(
          env.db,
          afterRecordWeek.days.map((day) => day.blocks),
        );
        final hitsBefore = coord.estimateHits;
        final callsBeforeReuse = coord.engineCalls;
        final reuseWatch = Stopwatch()..start();
        if (afterRecordOverlays.isNotEmpty) {
          await coord.pendingAmounts(
            env.db,
            afterRecordOverlays,
            'week:${afterRecordWeek.weekStart}#reuse',
          );
        }
        reuseWatch.stop();
        // ignore: avoid_print
        print(
          'PERF-REUSE size=$size ledgerAfterRecordMs=${ledgerAfterRecord.elapsedMilliseconds} '
          'reuseMs=${reuseWatch.elapsedMilliseconds} '
          'engineAfterReuse=${coord.engineCalls} '
          'estimateHits=${coord.estimateHits} '
          'scopes=${coord.lastComputedScopes} '
          'readSessions=${coord.lastReadSessions}',
        );
        expect(coord.estimateHits, greaterThan(hitsBefore));
        expect(coord.engineCalls, callsBeforeReuse);
      } else {
        expect(coord.engineCalls, 1);
      }
    }, timeout: Timeout(Duration(minutes: size >= 20000 ? 12 : 6)));
  }
}

class _PerfEnv {
  _PerfEnv(this.db, this.repo, this.home, this.clock, this.sessionCount);
  final Database db;
  final AgendaRepository repo;
  final HomeDashboardService home;
  final FixedAppClock clock;
  final int sessionCount;
}

Future<_PerfEnv> _openPerfEnv(int size) async {
  final root = findRepoRoot()!;
  final package = File(p.join(
    root.path,
    'server',
    'test',
    'fixtures',
    'salary-ledger',
    'cumulative.ttmrule',
  )).readAsStringSync();
  final db = sqlite3.openInMemory();
  const MigrationRunner().run(db, await FilesystemMigrationSource(root).loadAll());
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
  db.execute('INSERT OR IGNORE INTO sync_meta(id, payroll_primary) VALUES(1, 1)');
  final clock = FixedAppClock(DateTime.utc(2026, 11, 20, 4));
  final repo = AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db));
  final service = TutoringService(repo, salary: OfficialSalaryOperations(repo), clock: clock);
  String hashOf(String text) =>
      (localSalaryEngine({'op': 'canonical', 'package': text})['result'] as Map)['contentHash']
          as String;
  const pkg = 'fixture.ledger.cumulative';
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
  final student = service.upsertStudent(
    name: '性能学生',
    subject: '数学',
    gradeLevel: 'senior_1',
    institutionId: 'inst-r',
  );
  final start = DateTime.utc(2024, 1, 1, 4);
  db.execute('BEGIN');
  for (var i = 0; i < size; i++) {
    final pending = i >= size - 3;
    final at = pending
        ? DateTime.utc(2026, 11, 20 + (i - (size - 3)), 4).toIso8601String()
        : start.add(Duration(hours: i)).toIso8601String();
    repo.upsertSession(
      classId: student.id,
      scheduledAt: at,
      actualStart: pending ? null : at,
      status: pending
          ? TutoringSessionStatus.scheduled
          : TutoringSessionStatus.completed,
      durationMinutes: 60,
      lessonType: LessonType.regular,
      nowIso: clock.now().toIso8601String(),
    );
  }
  db.execute('COMMIT');
  return _PerfEnv(
    db,
    repo,
    HomeDashboardService(repo, salary: OfficialSalaryOperations(repo), clock: clock),
    clock,
    size,
  );
}
