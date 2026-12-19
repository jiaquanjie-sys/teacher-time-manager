import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';

void main() {
  test('official migrations retain schema and builtin seeds', () async {
    final root = findRepoRoot()!;
    final scripts = await FilesystemMigrationSource(root).loadAll();
    expect(scripts.length, 67);
    final db = sqlite3.openInMemory();
    addTearDown(db.dispose);
    const runner = MigrationRunner();
    runner.run(db, scripts);
    expect(
        db.select("SELECT * FROM salary_institutions WHERE id='inst-ruixue'"),
        isNotEmpty);
    expect(db.select('SELECT * FROM lesson_feedback_templates'), isNotEmpty);
    expect(
        db
            .select('PRAGMA table_info(salary_institutions)')
            .any((r) => r['name'] == 'student_hour_bonus_rule_json'),
        isTrue);
    expect(
        db
            .select('PRAGMA table_info(tutoring_sessions)')
            .any((r) => r['name'] == 'trial_kind'),
        isTrue);
    expect(runner.run(db, scripts).appliedVersions, isEmpty);
    for (final script in scripts) {
      expect(
          File('${root.path}/app_flutter/assets/project_root/${script.relativePath}')
              .readAsStringSync(),
          script.sql);
    }
  });
  for (final version in [26, 43]) {
    test('upgrade from $version preserves tables', () async {
      final scripts =
          await FilesystemMigrationSource(findRepoRoot()!).loadAll();
      final db = sqlite3.openInMemory();
      addTearDown(db.dispose);
      const runner = MigrationRunner();
      runner.run(db, scripts.where((s) => s.version <= version).toList());
      db.execute("INSERT INTO tutoring_classes(id,name,created_at,updated_at) VALUES('historical-student','Synthetic','','')");
      db.execute("INSERT INTO tutoring_sessions(id,class_id,scheduled_at,status,duration_minutes,created_at,updated_at) VALUES('historical-lesson','historical-student','2026-11-10T04:00:00Z','completed',90,'','')");
      db.execute("INSERT INTO salary_records(id,session_id,calculated_amount,is_settled,created_at) VALUES('historical-salary','historical-lesson',150,1,'')");
      final before =
          db.select("SELECT name FROM sqlite_master WHERE type='table'");
      runner.run(db, scripts);
      expect(db.select("SELECT name FROM tutoring_classes WHERE id='historical-student'").single['name'],'Synthetic');
      expect(db.select("SELECT duration_minutes FROM tutoring_sessions WHERE id='historical-lesson'").single['duration_minutes'],90);
      final salary=db.select("SELECT * FROM salary_records WHERE id='historical-salary'").single;
      expect(salary['calculated_amount'],150);expect(salary['is_settled'],1);
      expect(db.select('SELECT * FROM schema_version').length, 67);
      for (final row in before) {
        expect(
            db.select(
                "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
                [row['name']]),
            isNotEmpty);
      }
    });
  }
}
