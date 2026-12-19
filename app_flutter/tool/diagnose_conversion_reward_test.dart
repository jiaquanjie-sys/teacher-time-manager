import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'package:teacher_time_manager/domain/services/data_pack_service.dart';
import 'package:teacher_time_manager/domain/services/conversion_reward_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
      'provided pack recovers missing reward once without changing original salaries',
      () async {
    const path = String.fromEnvironment('DIAGNOSTIC_PACK');
    const classId = String.fromEnvironment('DIAGNOSTIC_CLASS');
    expect(path, isNotEmpty);
    expect(classId, isNotEmpty);
    final original = File(path).readAsBytesSync();
    final directory = Directory.systemTemp.createTempSync('reward-check-');
    final db = sqlite3.openInMemory();
    try {
      const MigrationRunner()
          .run(db, await FilesystemMigrationSource(findRepoRoot()!).loadAll());
      DataPackService(db, dataDir: directory.path).importFromPath(path);
      final salaries = db
          .select('SELECT * FROM salary_records ORDER BY id')
          .map((r) => Map<String, Object?>.from(r))
          .toList();
      final repo = AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db));
      for (var i = 0; i < 3; i++) {
        repairMissingConversionRewards(repo, '2026-10-14T08:00:00Z');
      }
      final rewards = db.select(
          "SELECT s.scheduled_at,r.calculated_amount FROM tutoring_sessions s JOIN salary_records r ON r.session_id=s.id WHERE s.class_id=? AND s.notes LIKE '试听转化奖励%' AND s.status='completed'",
          [classId]);
      expect(rewards, hasLength(1));
      expect(rewards.single['calculated_amount'], 125);
      expect(DateTime.parse(rewards.single['scheduled_at'] as String),
          DateTime.utc(2026, 10, 3, 0, 50));
      for (final row in salaries) {
        expect(
            Map<String, Object?>.from(db.select(
                'SELECT * FROM salary_records WHERE id=?', [row['id']]).single),
            row);
      }
      expect(File(path).readAsBytesSync(), original);
    } finally {
      db.dispose();
      directory.deleteSync(recursive: true);
    }
  });
}
