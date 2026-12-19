import 'dart:convert';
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
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_compute_coordinator.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';
import 'package:teacher_time_manager/domain/services/record_sync_store.dart';
import 'package:teacher_time_manager/domain/services/tutoring_commands.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';
import 'package:teacher_time_manager/official/salary/official_salary_operations.dart';
import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => applyWorkaroundToOpenSqlite3OnOldAndroidVersions());

  test('choose_remote_after_completion_reverts_lesson_payroll', () async {
    final root = findRepoRoot()!;
    final package = File(p.join(
      root.path,
      'server',
      'test',
      'fixtures',
      'salary-ledger',
      'cumulative.ttmrule',
    )).readAsStringSync();
    final tempDir = await Directory.systemTemp.createTemp('ttm-choose-remote-');
    addTearDown(() {
      officialRuleCache = null;
      rulesFrameworkNow = DateTime.now;
      tempDir.deleteSync(recursive: true);
    });
    final db = sqlite3.open(p.join(tempDir.path, 'data.db'));
    addTearDown(db.dispose);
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
    db.execute('UPDATE sync_meta SET payroll_primary=1 WHERE id=1');
    final clock = FixedAppClock(DateTime.utc(2026, 11, 20, 4));
    rulesFrameworkNow = clock.now;
    final repo =
        AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db));
    final service = TutoringService(repo,
        salary: OfficialSalaryOperations(repo), clock: clock);
    final commands =
        TutoringCommands(repo, salary: OfficialSalaryOperations(repo), clock: clock);
    String hashOf(String text) =>
        (localSalaryEngine({'op': 'canonical', 'package': text})['result']
            as Map)['contentHash'] as String;
    const pkg = 'fixture.ledger.cumulative';
    const t = '2026-11-01T00:00:00.000Z';
    officialRuleCache = MemoryOfficialRuleCache({
      MemoryOfficialRuleCache.key(pkg, '1.0.0', hashOf(package)): package,
    });
    db.execute(
      "INSERT INTO salary_institutions(id, name, created_at, updated_at, calc_mode) VALUES('inst-a', '机构A', ?, ?, 'rules')",
      [t, t],
    );
    db.execute(
      "INSERT INTO salary_institution_grade_rates(institution_id, grade_level, hourly_rate, grade_label) VALUES('inst-a', 'senior_1', 0, '高一')",
    );
    db.execute(
      "INSERT INTO institution_rule_revisions VALUES('r-a', 'inst-a', ?, '1.0.0', 'official', ?, '{}', '', ?)",
      [pkg, hashOf(package), t],
    );
    for (final stage in ['session', 'obligation', 'period']) {
      db.execute(
        "INSERT INTO institution_rule_effective_events(id, institution_id, stage, revision_id, effective_from, created_at) VALUES(?, 'inst-a', ?, 'r-a', '2026-11-01', ?)",
        ['e-a-$stage', stage, t],
      );
    }

    TutoringSession seed(String name) {
      final student = service.upsertStudent(
        name: name,
        subject: '数学',
        gradeLevel: 'senior_1',
        institutionId: 'inst-a',
      );
      return repo.upsertSession(
        classId: student.id,
        scheduledAt: '2026-11-20T04:00:00.000Z',
        status: TutoringSessionStatus.scheduled,
        durationMinutes: 120,
        lessonType: LessonType.regular,
        nowIso: clock.now().toIso8601String(),
      );
    }

    void complete(TutoringSession session) {
      commands.recordOrphanCompleted(
        sessionId: session.id,
        classId: session.classId,
        startIso: session.scheduledAt,
        endIso: DateTime.parse(session.scheduledAt)
            .add(const Duration(minutes: 120))
            .toUtc()
            .toIso8601String(),
      );
    }

    int activeFen(String sessionId) {
      final rows = db.select(
        "SELECT IFNULL(SUM(amount_fen), 0) AS n FROM salary_ledger_entries e "
        "WHERE source_id = ? AND entry_kind != 'reversal' "
        "AND NOT EXISTS (SELECT 1 FROM salary_ledger_entries r WHERE r.reverses_entry_id = e.id)",
        [sessionId],
      );
      return rows.single['n'] as int;
    }

    List<Map<String, Object?>> sealedRows() => db
        .select(
            "SELECT id, amount_fen, status, settled_at FROM salary_ledger_entries WHERE status='settled' ORDER BY id")
        .map((row) => Map<String, Object?>.from(row))
        .toList();

    final sealedSession = seed('已封账');
    complete(sealedSession);
    final openSession = seed('待撤回');
    complete(openSession);
    ClientPayroll.bind(db);
    await SalaryComputeCoordinator.of(db).ensureBaseline(db);
    expect(activeFen(openSession.id), greaterThan(0));
    await ClientPayroll.settleWhenReady(db, sealedSession.id);
    await ClientPayroll.sealWhenReady(db);
    final sealedBefore = sealedRows();
    expect(sealedBefore, isNotEmpty);

    final store = RecordSyncStore(db)
      ..install({
        'tutoring_sessions': ['id'],
      });
    final remote = Map<String, dynamic>.from(
        db.select('SELECT * FROM tutoring_sessions WHERE id=?', [openSession.id]).single);
    remote['status'] = 'scheduled';
    remote['actual_start'] = null;
    remote['actual_end'] = null;
    db.execute(
      'INSERT INTO sync_conflicts VALUES(?,?,?,?)',
      [
        'tutoring_sessions',
        jsonEncode([openSession.id]),
        2,
        jsonEncode(remote),
      ],
    );
    db.execute('PRAGMA query_only=OFF');
    store.choose('tutoring_sessions', jsonEncode([openSession.id]),
        keepLocal: false);
    expect(
      db
          .select('SELECT status FROM tutoring_sessions WHERE id=?',
              [openSession.id])
          .single['status'],
      'scheduled',
    );

    await ClientPayroll.ensureCurrentLedger(db);
    expect(activeFen(openSession.id), 0);
    expect(sealedRows(), sealedBefore);
    expect(activeFen(sealedSession.id), greaterThan(0));
  });
}
