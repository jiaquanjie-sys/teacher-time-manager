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
import 'package:teacher_time_manager/domain/salary_framework/payroll_incremental.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_compute_coordinator.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';
import 'package:teacher_time_manager/domain/services/tutoring_commands.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => applyWorkaroundToOpenSqlite3OnOldAndroidVersions());

  test('fixed-price record matches full recompute and skips unrelated history',
      () async {
    final env = await _openFixedEnv(sessionCount: 400, fileDb: true);
    addTearDown(env.dispose);
    ClientPayroll.bind(env.db);
    final coord = SalaryComputeCoordinator.of(env.db);
    await coord.ensureBaseline(env.db);
    expect(coord.published?.sessions.length, env.sessionCount - 1);
    final beforeB = env.ledgerFen(env.otherCompletedId);
    final pending = env.pendingA;

    final recordWatch = Stopwatch()..start();
    env.complete(pending);
    recordWatch.stop();
    final ledgerWatch = Stopwatch()..start();
    await coord.ensureBaseline(env.db);
    ledgerWatch.stop();

    expect(env.ledgerFen(pending.id), greaterThan(0));
    expect(coord.published?.sessions.length, env.sessionCount);
    expect(env.ledgerFen(env.otherCompletedId), beforeB);
    expect(coord.lastComputedScopes, ['scope:inst-a']);
    expect(coord.lastReadSessions, lessThan(20));
    expect(coord.lastReadSessions, lessThan(env.sessionCount));

    final rules = RulesFramework(env.db);
    final full = computeSalaryState(
      rules.loadState(),
      packageText: rules.packageText,
      asOf: rules.today,
    );
    expect(
      {for (final row in full.sessions) row['sessionId']: row['totalFen']},
      {
        for (final row in (coord.published?.sessions ?? const []))
          row['sessionId']: row['totalFen'],
      },
    );

    // ignore: avoid_print
    print(
      'FIXED-PRICE recordMs=${recordWatch.elapsedMilliseconds} '
      'ledgerMs=${ledgerWatch.elapsedMilliseconds} '
      'readSessions=${coord.lastReadSessions} '
      'engineCalls=${coord.engineCalls} '
      'scopes=${coord.lastComputedScopes}',
    );
  }, timeout: const Timeout(Duration(minutes: 4)));

  test('cumulative record matches full recompute for the affected student',
      () async {
    final env = await _openCumulativeEnv();
    addTearDown(env.dispose);
    ClientPayroll.bind(env.db);
    final coord = SalaryComputeCoordinator.of(env.db);
    await coord.ensureBaseline(env.db);
    env.complete(env.pendingA);
    await coord.ensureBaseline(env.db);
    final rules = RulesFramework(env.db);
    final full = computeSalaryState(
      rules.loadState(),
      packageText: rules.packageText,
      asOf: rules.today,
    );
    expect(
      {for (final row in full.sessions) row['sessionId']: row['totalFen']},
      {
        for (final row in (coord.published?.sessions ?? const []))
          row['sessionId']: row['totalFen'],
      },
    );
    expect(coord.lastReadSessions, lessThan(env.sessionCount));
  });

  test('incremental merge keeps conversion rewards idempotent', () async {
    final env = await _openCumulativeEnv();
    addTearDown(env.dispose);
    ClientPayroll.bind(env.db);
    final coord = SalaryComputeCoordinator.of(env.db);
    await coord.ensureBaseline(env.db);
    env.complete(env.pendingA);
    await coord.ensureBaseline(env.db);
    final before = coord.published!.redemptions.length;
    await coord.ensureBaseline(env.db);
    expect(coord.published!.redemptions.length, before);
    final rules = RulesFramework(env.db);
    final full = computeSalaryState(
      rules.loadState(),
      packageText: rules.packageText,
      asOf: rules.today,
    );
    expect(coord.published!.redemptions.length, full.redemptions.length);
  });

  test('duplicate apply after the same record stays idempotent', () async {
    final env = await _openFixedEnv(sessionCount: 40, fileDb: false);
    addTearDown(env.dispose);
    ClientPayroll.bind(env.db);
    final coord = SalaryComputeCoordinator.of(env.db);
    await coord.ensureBaseline(env.db);
    env.complete(env.pendingA);
    await coord.ensureBaseline(env.db);
    final fen = env.ledgerFen(env.pendingA.id);
    final rows = env.count('salary_ledger_entries');
    await coord.ensureBaseline(env.db);
    ClientPayroll.applyComputed(env.db, coord.published!);
    expect(env.ledgerFen(env.pendingA.id), fen);
    expect(env.count('salary_ledger_entries'), rows);
  });

  test(
      'isolated 20000-session file db records one lesson without full history reload',
      () async {
    final env = await _openFixedEnv(
      sessionCount: 21000,
      fileDb: true,
      institutionCount: 3,
    );
    addTearDown(env.dispose);
    ClientPayroll.bind(env.db);
    final coord = SalaryComputeCoordinator.of(env.db);

    final coldWatch = Stopwatch()..start();
    await coord.ensureBaseline(env.db);
    coldWatch.stop();
    expect(coord.published?.blocked, isEmpty);
    expect(coord.published?.sessions.length, env.sessionCount - 1);
    final coldReads = coord.lastReadSessions;
    final coldEngines = coord.engineCalls;
    final beforeB = env.ledgerFen(env.otherCompletedId);

    final readyWatch = Stopwatch()..start();
    final ready = coord.ledgerReady(env.db);
    readyWatch.stop();
    expect(ready, isTrue);

    final recordWatch = Stopwatch()..start();
    env.complete(env.pendingA);
    recordWatch.stop();
    expect(coord.ledgerReady(env.db), isFalse);

    final hotWatch = Stopwatch()..start();
    await coord.ensureBaseline(env.db);
    hotWatch.stop();

    expect(env.ledgerFen(env.pendingA.id), greaterThan(0));
    expect(env.ledgerFen(env.otherCompletedId), beforeB);
    expect(coord.published?.sessions.length, env.sessionCount);
    expect(coord.lastComputedScopes, ['scope:inst-a']);
    expect(coord.lastReadSessions, lessThan(50));
    expect(coord.lastReadSessions, lessThan(env.sessionCount ~/ 10));

    final hitWatch = Stopwatch()..start();
    await coord.ensureBaseline(env.db);
    hitWatch.stop();

    // ignore: avoid_print
    print(
      'PERF20K sessions=${env.sessionCount} '
      'coldLedgerMs=${coldWatch.elapsedMilliseconds} coldReads=$coldReads coldEngines=$coldEngines '
      'ledgerReadyMs=${readyWatch.elapsedMilliseconds} '
      'recordMs=${recordWatch.elapsedMilliseconds} '
      'hotLedgerMs=${hotWatch.elapsedMilliseconds} hotReads=${coord.lastReadSessions} '
      'hotEngines=${coord.engineCalls} scopes=${coord.lastComputedScopes} '
      'cacheHitMs=${hitWatch.elapsedMilliseconds}',
    );
  }, timeout: const Timeout(Duration(minutes: 12)));
}

class _FixedEnv {
  _FixedEnv({
    required this.db,
    required this.repo,
    required this.clock,
    required this.pendingA,
    required this.otherCompletedId,
    required this.sessionCount,
    required this.tempDir,
  });

  final Database db;
  final AgendaRepository repo;
  final FixedAppClock clock;
  final TutoringSession pendingA;
  final String otherCompletedId;
  final int sessionCount;
  final Directory? tempDir;

  void dispose() {
    db.dispose();
    tempDir?.deleteSync(recursive: true);
  }

  int count(String table) =>
      db.select('SELECT COUNT(*) AS n FROM $table').single['n'] as int;

  int ledgerFen(String sessionId) {
    final rows = db.select(
      "SELECT IFNULL(SUM(amount_fen), 0) AS n FROM salary_ledger_entries e "
      "WHERE source_id = ? AND entry_kind != 'reversal' "
      "AND NOT EXISTS (SELECT 1 FROM salary_ledger_entries r WHERE r.reverses_entry_id = e.id)",
      [sessionId],
    );
    return rows.single['n'] as int;
  }

  void complete(TutoringSession session) {
    TutoringCommands(repo, salary: OfficialSalaryOperations(repo), clock: clock)
        .recordOrphanCompleted(
      sessionId: session.id,
      classId: session.classId,
      startIso: session.scheduledAt,
      endIso: DateTime.parse(session.scheduledAt)
          .add(Duration(minutes: session.durationMinutes ?? 60))
          .toUtc()
          .toIso8601String(),
    );
  }
}

Future<_FixedEnv> _openFixedEnv({
  required int sessionCount,
  required bool fileDb,
  int institutionCount = 2,
}) async {
  final root = findRepoRoot()!;
  final package = File(p.join(
    root.path,
    'rule-packs',
    'official',
    'official.grade-hourly.ttmrule',
  )).readAsStringSync();
  Directory? tempDir;
  late final Database db;
  if (fileDb) {
    tempDir = await Directory.systemTemp.createTemp('ttm-incr-');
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
  const pkg = 'official.grade-hourly';
  const t = '2026-11-01T00:00:00.000Z';
  db.execute(
    "INSERT INTO user_rule_packages VALUES(?, '1.0.0', ?, 'authored', NULL, ?, 0, ?, ?)",
    [pkg, hashOf(package), package, t, t],
  );
  final institutions = [
    ['inst-a', '机构A'],
    ['inst-b', '机构B'],
    if (institutionCount > 2) ['inst-c', '机构C'],
  ];
  for (final inst in institutions) {
    db.execute(
      "INSERT INTO salary_institutions(id, name, created_at, updated_at, calc_mode) VALUES(?, ?, ?, ?, 'rules')",
      [inst[0], inst[1], t, t],
    );
    db.execute(
      "INSERT INTO salary_institution_grade_rates(institution_id, grade_level, hourly_rate, grade_label) VALUES(?, 'senior_1', 90, '高一')",
      [inst[0]],
    );
    db.execute(
      "INSERT INTO institution_rule_revisions VALUES(?, ?, ?, '1.0.0', 'user', ?, '{}', '', ?)",
      ['r-${inst[0]}', inst[0], pkg, hashOf(package), t],
    );
    for (final stage in ['session', 'obligation', 'period']) {
      db.execute(
        "INSERT INTO institution_rule_effective_events(id, institution_id, stage, revision_id, effective_from, created_at) VALUES(?, ?, ?, ?, '2026-11-01', ?)",
        ['e-${inst[0]}-$stage', inst[0], stage, 'r-${inst[0]}', t],
      );
    }
  }

  final studentA = service.upsertStudent(
    name: '学生A',
    subject: '数学',
    gradeLevel: 'senior_1',
    institutionId: 'inst-a',
  );
  final studentB = service.upsertStudent(
    name: '学生B',
    subject: '英语',
    gradeLevel: 'senior_1',
    institutionId: 'inst-b',
  );
  final studentC = institutionCount > 2
      ? service.upsertStudent(
          name: '学生C',
          subject: '物理',
          gradeLevel: 'senior_1',
          institutionId: 'inst-c',
        )
      : null;
  final students = [studentA, studentB, if (studentC != null) studentC];
  final pendingA = repo.upsertSession(
    classId: studentA.id,
    scheduledAt: '2026-11-20T04:00:00.000Z',
    status: TutoringSessionStatus.scheduled,
    durationMinutes: 60,
    lessonType: LessonType.regular,
    nowIso: clock.now().toIso8601String(),
  );
  final other = repo.upsertSession(
    classId: studentB.id,
    scheduledAt: '2026-11-19T04:00:00.000Z',
    actualStart: '2026-11-19T04:00:00.000Z',
    status: TutoringSessionStatus.completed,
    durationMinutes: 60,
    lessonType: LessonType.regular,
    nowIso: clock.now().toIso8601String(),
  );

  final start = DateTime.utc(2026, 11, 1, 0);
  db.execute('BEGIN');
  for (var i = 0; i < sessionCount; i++) {
    final at = start.add(Duration(minutes: i)).toIso8601String();
    repo.upsertSession(
      classId: students[i % students.length].id,
      scheduledAt: at,
      actualStart: at,
      status: TutoringSessionStatus.completed,
      durationMinutes: 60,
      lessonType: LessonType.regular,
      nowIso: clock.now().toIso8601String(),
    );
  }
  db.execute('COMMIT');
  rebuildPayrollRelationCache(db);
  return _FixedEnv(
    db: db,
    repo: repo,
    clock: clock,
    pendingA: pendingA,
    otherCompletedId: other.id,
    sessionCount: sessionCount + 2,
    tempDir: tempDir,
  );
}

Future<_FixedEnv> _openCumulativeEnv() async {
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
  const pkg = 'fixture.ledger.cumulative';
  const t = '2026-11-01T00:00:00.000Z';
  db.execute(
    "INSERT INTO user_rule_packages VALUES(?, '1.0.0', ?, 'authored', NULL, ?, 0, ?, ?)",
    [pkg, hashOf(package), package, t, t],
  );
  for (final inst in [
    ['inst-a', '机构A'],
    ['inst-b', '机构B'],
  ]) {
    db.execute(
      "INSERT INTO salary_institutions(id, name, created_at, updated_at, calc_mode) VALUES(?, ?, ?, ?, 'rules')",
      [inst[0], inst[1], t, t],
    );
    db.execute(
      "INSERT INTO salary_institution_grade_rates(institution_id, grade_level, hourly_rate, grade_label) VALUES(?, 'senior_1', 0, '高一')",
      [inst[0]],
    );
    db.execute(
      "INSERT INTO institution_rule_revisions VALUES(?, ?, ?, '1.0.0', 'user', ?, '{}', '', ?)",
      ['r-${inst[0]}', inst[0], pkg, hashOf(package), t],
    );
    for (final stage in ['session', 'obligation', 'period']) {
      db.execute(
        "INSERT INTO institution_rule_effective_events(id, institution_id, stage, revision_id, effective_from, created_at) VALUES(?, ?, ?, ?, '2026-11-01', ?)",
        ['e-${inst[0]}-$stage', inst[0], stage, 'r-${inst[0]}', t],
      );
    }
  }
  final studentA = service.upsertStudent(
    name: '累计学生A',
    subject: '数学',
    gradeLevel: 'senior_1',
    institutionId: 'inst-a',
  );
  final studentB = service.upsertStudent(
    name: '累计学生B',
    subject: '英语',
    gradeLevel: 'senior_1',
    institutionId: 'inst-b',
  );
  final start = DateTime.utc(2026, 11, 1, 4);
  for (var i = 0; i < 19; i++) {
    final at = start.add(Duration(days: i)).toIso8601String();
    repo.upsertSession(
      classId: studentA.id,
      scheduledAt: at,
      actualStart: at,
      status: TutoringSessionStatus.completed,
      durationMinutes: 60,
      lessonType: LessonType.regular,
      nowIso: clock.now().toIso8601String(),
    );
  }
  for (var i = 0; i < 5; i++) {
    final at = start.add(Duration(days: i, hours: 2)).toIso8601String();
    repo.upsertSession(
      classId: studentB.id,
      scheduledAt: at,
      actualStart: at,
      status: TutoringSessionStatus.completed,
      durationMinutes: 60,
      lessonType: LessonType.regular,
      nowIso: clock.now().toIso8601String(),
    );
  }
  final pendingA = repo.upsertSession(
    classId: studentA.id,
    scheduledAt: '2026-11-20T04:00:00.000Z',
    status: TutoringSessionStatus.scheduled,
    durationMinutes: 60,
    lessonType: LessonType.regular,
    nowIso: clock.now().toIso8601String(),
  );
  final other = repo.upsertSession(
    classId: studentB.id,
    scheduledAt: '2026-11-19T06:00:00.000Z',
    actualStart: '2026-11-19T06:00:00.000Z',
    status: TutoringSessionStatus.completed,
    durationMinutes: 60,
    lessonType: LessonType.regular,
    nowIso: clock.now().toIso8601String(),
  );
  rebuildPayrollRelationCache(db);
  return _FixedEnv(
    db: db,
    repo: repo,
    clock: clock,
    pendingA: pendingA,
    otherCompletedId: other.id,
    sessionCount: 26,
    tempDir: null,
  );
}
