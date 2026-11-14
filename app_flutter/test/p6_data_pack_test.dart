import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';

import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/domain/models/data_pack.dart';
import 'package:teacher_time_manager/domain/services/data_pack_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database db;
  late Directory temp;

  setUpAll(() async {
    await applyWorkaroundToOpenSqlite3OnOldAndroidVersions();
  });

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('ttm-pack-');
    final repoRoot = findRepoRoot();
    final scripts = await FilesystemMigrationSource(repoRoot!).loadAll();
    db = sqlite3.openInMemory();
    const MigrationRunner().run(db, scripts);
    db.execute(
      "INSERT INTO semesters (id, name, start_date, end_date, total_teaching_weeks, week1_start_date, is_active) "
      "VALUES ('s1', '秋', '2026-08-31', '2027-01-17', 18, '2026-08-31', 1)",
    );
  });

  tearDown(() async {
    db.dispose();
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  test('data pack export/import roundtrip keeps semester rows', () async {
    final service = DataPackService(db, clockIso: () => 't0');
    final path = '${temp.path}/pack.ttmpack';
    final exported = service.exportToPath(
      path,
      const DataPackExportOptions(
        includeTutoring: false,
        includeStudy: false,
        includeFitness: false,
      ),
    );
    expect(exported.tableCounts['semesters'], 1);
    expect(File(path).readAsStringSync(), contains(dataPackFormat));

    final dest = sqlite3.openInMemory();
    addTearDown(dest.dispose);
    final repoRoot = findRepoRoot()!;
    final scripts = await FilesystemMigrationSource(repoRoot).loadAll();
    const MigrationRunner().run(dest, scripts);
    dest.execute('DELETE FROM semesters');
    final imported = DataPackService(dest).importFromPath(path);
    expect(imported.mode, 'replace');
    final rows = dest.select('SELECT name FROM semesters');
    expect(rows.single['name'], '秋');
  });

  test('data pack export strips llm api key', () {
    db.execute(
        "INSERT OR IGNORE INTO user_preferences (id) VALUES ('default')");
    db.execute(
      "UPDATE user_preferences SET llm_settings_json = ? WHERE id = 'default'",
      [
        '{"baseUrl":"https://example.local","model":"demo","apiKey":"sk-secret"}'
      ],
    );
    final service = DataPackService(db, clockIso: () => 't0');
    final path = '${temp.path}/pack-llm.ttmpack';
    service.exportToPath(path, const DataPackExportOptions());
    final raw = File(path).readAsStringSync();
    expect(raw, contains('example.local'));
    expect(raw, isNot(contains('sk-secret')));
  });

  test('history-free export keeps feedback aligned with exported sessions', () {
    db.execute(
      "INSERT INTO tutoring_classes "
      "(id, name, subject, created_at, updated_at) "
      "VALUES ('c1', '小明', '数学', 't0', 't0')",
    );
    db.execute(
      "INSERT INTO tutoring_sessions "
      "(id, class_id, scheduled_at, status, duration_minutes, notes, created_at, updated_at) "
      "VALUES "
      "('done', 'c1', '2026-09-01T10:00:00Z', 'completed', 60, '', 't0', 't0'), "
      "('pending', 'c1', '2026-09-02T10:00:00Z', 'scheduled', 60, '', 't0', 't0')",
    );
    db.execute(
      "INSERT INTO lesson_feedback_records "
      "(id, session_id, class_id, student_name, created_at, updated_at) "
      "VALUES "
      "('f-done', 'done', 'c1', '小明', 't0', 't0'), "
      "('f-pending', 'pending', 'c1', '小明', 't0', 't0')",
    );
    final path = '${temp.path}/no-history.ttmpack';
    DataPackService(db).exportToPath(
      path,
      const DataPackExportOptions(
        includeSettings: false,
        includeSchoolSchedule: false,
        includeTutoringHistory: false,
        includeCustomTasks: false,
        includeTodos: false,
        includeStudy: false,
        includeFitness: false,
        includeHolidays: false,
      ),
    );

    final pack = (jsonDecode(File(path).readAsStringSync()) as Map)
        .cast<String, dynamic>();
    final tables = (pack['tables'] as Map).cast<String, dynamic>();
    final sessions =
        (tables['tutoring_sessions'] as List).cast<Map<String, dynamic>>();
    final feedback = (tables['lesson_feedback_records'] as List)
        .cast<Map<String, dynamic>>();
    expect(sessions.map((item) => item['id']), ['pending']);
    expect(feedback.map((item) => item['session_id']), ['pending']);
  });

  test('history-free replace preserves completed sessions and their children',
      () async {
    db.execute(
      "INSERT INTO tutoring_classes "
      "(id, name, subject, created_at, updated_at) "
      "VALUES ('c1', '目标学生', '数学', 't0', 't0')",
    );
    db.execute(
      "INSERT INTO tutoring_sessions "
      "(id, class_id, scheduled_at, status, duration_minutes, notes, created_at, updated_at) "
      "VALUES "
      "('done', 'c1', '2026-09-01T10:00:00Z', 'completed', 60, '', 't0', 't0'), "
      "('old-pending', 'c1', '2026-09-02T10:00:00Z', 'scheduled', 60, '', 't0', 't0')",
    );
    db.execute(
      "INSERT INTO salary_records "
      "(id, session_id, calculated_amount, is_settled, created_at) "
      "VALUES ('pay-done', 'done', 100, 0, 't0')",
    );
    db.execute(
      "INSERT INTO lesson_feedback_records "
      "(id, session_id, class_id, student_name, created_at, updated_at) "
      "VALUES ('f-done', 'done', 'c1', '目标学生', 't0', 't0')",
    );

    final source = sqlite3.openInMemory();
    addTearDown(source.dispose);
    final scripts = await FilesystemMigrationSource(findRepoRoot()!).loadAll();
    const MigrationRunner().run(source, scripts);
    source.execute(
      "INSERT INTO tutoring_classes "
      "(id, name, subject, created_at, updated_at) "
      "VALUES ('c1', '来源学生', '数学', 't1', 't1')",
    );
    source.execute(
      "INSERT INTO tutoring_sessions "
      "(id, class_id, scheduled_at, status, duration_minutes, notes, created_at, updated_at) "
      "VALUES ('new-pending', 'c1', '2026-09-03T10:00:00Z', 'scheduled', 60, '', 't1', 't1')",
    );
    final path = '${temp.path}/replace-no-history.ttmpack';
    DataPackService(source).exportToPath(
      path,
      const DataPackExportOptions(
        includeSettings: false,
        includeSchoolSchedule: false,
        includeTutoringHistory: false,
        includeCustomTasks: false,
        includeTodos: false,
        includeStudy: false,
        includeFitness: false,
        includeHolidays: false,
      ),
    );

    DataPackService(db).importFromPath(path, mode: 'replace');

    final ids = db
        .select('SELECT id FROM tutoring_sessions ORDER BY id')
        .map((row) => row['id'])
        .toList();
    expect(ids, ['done', 'new-pending']);
    expect(
      db.select("SELECT id FROM salary_records WHERE session_id = 'done'"),
      hasLength(1),
    );
    expect(
      db.select(
        "SELECT id FROM lesson_feedback_records WHERE session_id = 'done'",
      ),
      hasLength(1),
    );
  });
}
