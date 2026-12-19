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
import 'package:teacher_time_manager/domain/salary_framework/payroll_scope.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_compute_coordinator.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';
import 'package:teacher_time_manager/domain/services/home_dashboard_service.dart';
import 'package:teacher_time_manager/domain/services/home_refresh_snapshot.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => applyWorkaroundToOpenSqlite3OnOldAndroidVersions());

  test('baseline scan cost on 5000 isolated sessions', () async {
    final env = await _open(5000);
    addTearDown(env.db.dispose);
    ClientPayroll.bind(env.db);

    int timeMs(void Function() run) {
      final watch = Stopwatch()..start();
      run();
      watch.stop();
      return watch.elapsedMilliseconds;
    }

    final graphMs = timeMs(() => buildPayrollScopeGraph(env.db));
    final identityMs = timeMs(() => payrollActualIdentity(env.db));
    final readyMs = timeMs(() => SalaryComputeCoordinator.of(env.db).ledgerReady(env.db));
    final snapshotMs = timeMs(() => HomeRefreshSnapshot.capture(env.repo, computeSalary: false));
    final allSessions = env.db.select('SELECT COUNT(*) AS n FROM tutoring_sessions').single['n'];

    // ignore: avoid_print
    print(
      'BASELINE sessions=$allSessions graphMs=$graphMs identityMs=$identityMs '
      'ledgerReadyMs=$readyMs snapshotMs=$snapshotMs',
    );
    expect(allSessions, 5000);
  }, timeout: const Timeout(Duration(minutes: 3)));
}

class _Env {
  _Env(this.db, this.repo);
  final Database db;
  final AgendaRepository repo;
}

Future<_Env> _open(int size) async {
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
    name: '基线学生',
    subject: '数学',
    gradeLevel: 'senior_1',
    institutionId: 'inst-r',
  );
  final start = DateTime.utc(2024, 1, 1, 4);
  db.execute('BEGIN');
  for (var i = 0; i < size; i++) {
    final at = start.add(Duration(hours: i)).toIso8601String();
    repo.upsertSession(
      classId: student.id,
      scheduledAt: at,
      actualStart: at,
      status: TutoringSessionStatus.completed,
      durationMinutes: 60,
      lessonType: LessonType.regular,
      nowIso: clock.now().toIso8601String(),
    );
  }
  db.execute('COMMIT');
  HomeDashboardService(repo, salary: OfficialSalaryOperations(repo), clock: clock);
  return _Env(db, repo);
}
