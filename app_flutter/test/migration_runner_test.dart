import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';

import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/paths/app_paths.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/core/result/result.dart';
import 'package:teacher_time_manager/data/db/bootstrap.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';

class _FixedClock implements AppClock {
  const _FixedClock(this._now);
  final DateTime _now;
  @override
  DateTime now() => _now;
  @override
  String todayDateOnly() => formatClockDateOnly(_now);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;

  setUpAll(() async {
    await applyWorkaroundToOpenSqlite3OnOldAndroidVersions();
  });

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('ttm-mig-');
  });

  tearDown(() async {
    if (await temp.exists()) {
      await temp.delete(recursive: true);
    }
  });

  test('parseMigrationVersion reads leading integer', () {
    expect(
      parseMigrationVersion(
        'src/modules/user-settings/migrations/001_user_semesters_preferences.sql',
      ),
      1,
    );
    expect(
        parseMigrationVersion('migrations/000_global_schema_version.sql'), 0);
  });

  test('migration runner applies scripts and is idempotent', () {
    final db = sqlite3.openInMemory();
    addTearDown(db.dispose);

    const runner = MigrationRunner();
    final scripts = [
      const MigrationScript(
        relativePath: 'migrations/000_global_schema_version.sql',
        version: 0,
        sql:
            'CREATE TABLE IF NOT EXISTS schema_version (version INTEGER PRIMARY KEY);',
      ),
      const MigrationScript(
        relativePath: 'src/modules/demo/migrations/001_demo.sql',
        version: 1,
        sql: '''
CREATE TABLE IF NOT EXISTS semesters (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  start_date TEXT NOT NULL,
  end_date TEXT NOT NULL,
  total_teaching_weeks INTEGER NOT NULL,
  week1_start_date TEXT NOT NULL,
  is_active INTEGER NOT NULL DEFAULT 0
);
''',
      ),
    ];

    final first = runner.run(db, scripts);
    expect(first.appliedVersions, [0, 1]);
    final second = runner.run(db, scripts);
    expect(second.appliedVersions, isEmpty);
    expect(second.skippedVersions, [0, 1]);

    final tables = db.select(
      "SELECT name FROM sqlite_master WHERE type='table' AND name='semesters'",
    );
    expect(tables, isNotEmpty);
  });

  test('sql that already inserts schema_version still applies', () {
    final db = sqlite3.openInMemory();
    addTearDown(db.dispose);

    const runner = MigrationRunner();
    final report = runner.run(db, [
      const MigrationScript(
        relativePath: 'migrations/035_with_version_insert.sql',
        version: 35,
        sql: '''
CREATE TABLE salary_institution_grade_rates (
  id INTEGER PRIMARY KEY
);
ALTER TABLE salary_institution_grade_rates
  ADD COLUMN billing_grade_level TEXT NOT NULL DEFAULT '';
INSERT INTO schema_version (version) VALUES (35);
''',
      ),
    ]);

    expect(report.appliedVersions, [35]);
    final versions = db.select('SELECT version FROM schema_version');
    expect(versions.map((row) => row['version'] as int).toList(), [35]);
    final cols = db.select('PRAGMA table_info(salary_institution_grade_rates)');
    expect(
      cols.map((row) => row['name'] as String).toList(),
      contains('billing_grade_level'),
    );
  });

  test('failed script rolls back its own statements', () {
    final db = sqlite3.openInMemory();
    addTearDown(db.dispose);

    const runner = MigrationRunner();
    final scripts = [
      const MigrationScript(
        relativePath: 'migrations/000_ok.sql',
        version: 0,
        sql: 'CREATE TABLE IF NOT EXISTS keep_me (id INTEGER PRIMARY KEY);',
      ),
      const MigrationScript(
        relativePath: 'migrations/001_bad.sql',
        version: 1,
        sql: '''
CREATE TABLE IF NOT EXISTS should_not_remain (id INTEGER PRIMARY KEY);
CREATE TABLE keep_me (id INTEGER PRIMARY KEY);
''',
      ),
    ];

    expect(() => runner.run(db, scripts), throwsA(isA<AppException>()));

    final keep = db.select(
      "SELECT name FROM sqlite_master WHERE type='table' AND name='keep_me'",
    );
    expect(keep, isNotEmpty);
    final dropped = db.select(
      "SELECT name FROM sqlite_master WHERE type='table' AND name='should_not_remain'",
    );
    expect(dropped, isEmpty);
    final versions = db.select('SELECT version FROM schema_version');
    expect(versions.map((row) => row['version'] as int).toList(), [0]);
  });

  test('full repo manifest dry-run on empty in-memory db', () async {
    final repoRoot = findRepoRoot();
    expect(repoRoot, isNotNull,
        reason: 'run tests from app_flutter or repo root');
    final scripts = await FilesystemMigrationSource(repoRoot!).loadAll();
    expect(scripts.length, greaterThanOrEqualTo(28));

    final db = sqlite3.openInMemory();
    addTearDown(db.dispose);
    const runner = MigrationRunner();
    final report = runner.run(db, scripts);
    expect(report.appliedVersions.length, scripts.length);
    expect(report.skippedVersions, isEmpty);

    final semesters = db.select(
      "SELECT name FROM sqlite_master WHERE type='table' AND name='semesters'",
    );
    expect(semesters, isNotEmpty);
  });

  test('opens a copy of the existing Windows user data.db', () async {
    final home = Platform.environment['USERPROFILE'];
    if (home == null || home.isEmpty) {
      return;
    }
    final live = File(
      p.join(home, 'Documents', 'TeacherTimeManager', 'data.db'),
    );
    if (!await live.exists()) {
      return;
    }

    final copy = File(p.join(temp.path, 'data.db'));
    await live.copy(copy.path);

    final repoRoot = findRepoRoot();
    expect(repoRoot, isNotNull);
    final scripts = await FilesystemMigrationSource(repoRoot!).loadAll();
    final db = sqlite3.open(copy.path);
    addTearDown(db.dispose);

    const runner = MigrationRunner();
    final report = runner.run(db, scripts);
    expect(report.appliedVersions.length + report.skippedVersions.length,
        scripts.length);

    final tables = db.select(
      "SELECT name FROM sqlite_master WHERE type='table' AND name='semesters'",
    );
    expect(tables, isNotEmpty);
  },
      skip: Platform.environment['TTM_TEST_USER_DB'] != '1'
          ? 'Explicitly opt in with TTM_TEST_USER_DB=1 to inspect a user DB copy'
          : !Platform.isWindows
              ? 'Windows user-db check'
              : false);

  test('filesystem source + bootstrap dry-run on temp directory', () async {
    final projectRoot = Directory(p.join(temp.path, 'repo'));
    final migrationDir = Directory(p.join(projectRoot.path, 'migrations'));
    await migrationDir.create(recursive: true);
    await File(p.join(migrationDir.path, 'manifest.json')).writeAsString('''
{
  "migrations": [
    "migrations/000_global_schema_version.sql"
  ]
}
''');
    await File(p.join(migrationDir.path, '000_global_schema_version.sql'))
        .writeAsString(
      '''
CREATE TABLE IF NOT EXISTS schema_version (version INTEGER PRIMARY KEY);
CREATE TABLE IF NOT EXISTS semesters (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  start_date TEXT NOT NULL,
  end_date TEXT NOT NULL,
  total_teaching_weeks INTEGER NOT NULL,
  week1_start_date TEXT NOT NULL,
  is_active INTEGER NOT NULL DEFAULT 0
);
''',
    );

    final documents = Directory(p.join(temp.path, 'Documents'));
    final paths = DesktopAppPaths(
      documentsDir: documents,
      applicationSupportDir: Directory(p.join(temp.path, 'support')),
      platform: HostPlatform.windows,
    );

    final bootstrap = DatabaseBootstrap(
      paths: paths,
      migrationSource: FilesystemMigrationSource(projectRoot),
      clock: _FixedClock(DateTime(2026, 8, 14, 12, 0, 0)),
    );

    final result = await bootstrap.run();
    if (result is Err<BootstrapSuccess>) {
      fail('bootstrap failed: ${result.error}');
    }
    expect(result, isA<Ok<BootstrapSuccess>>());
    final ok = result as Ok<BootstrapSuccess>;
    expect(
      ok.value.dbPath,
      p.join(documents.path, 'TeacherTimeManager', 'data.db'),
    );
    expect(ok.value.appliedCount, 1);
    expect(File(ok.value.dbPath).existsSync(), isTrue);
    ok.value.database.dispose();
  });
}
