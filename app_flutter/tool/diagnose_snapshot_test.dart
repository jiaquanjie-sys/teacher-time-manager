// Manual, isolated restore diagnostic. Never connects to or updates an account.
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/domain/services/data_pack_service.dart';
import 'package:teacher_time_manager/domain/models/data_pack.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('authorized snapshot restores and merges in isolated databases',
      () async {
    const path = String.fromEnvironment('DIAGNOSTIC_PACK');
    expect(path.isNotEmpty, isTrue,
        reason: 'Pass --dart-define=DIAGNOSTIC_PACK=<approved local snapshot>');
    final remote =
        jsonDecode(File(path).readAsStringSync().replaceFirst('\uFEFF', ''))
            as Map;
    final directory =
        await Directory.systemTemp.createTemp('ttm-snapshot-diagnostic-');
    final db = sqlite3.openInMemory();
    try {
      const MigrationRunner()
          .run(db, await FilesystemMigrationSource(findRepoRoot()!).loadAll());
      UserSettingsRepository(db).ensureDefaultRow();
      final file = File('${directory.path}/pack.json')
        ..writeAsStringSync(jsonEncode(remote['pack']));
      final service = DataPackService(db, dataDir: directory.path);
      final imported = service.importFromPath(file.path);
      const output = String.fromEnvironment('DIAGNOSTIC_OUTPUT');
      if (output.isNotEmpty)
        service.exportToPath(
            output,
            const DataPackExportOptions(
                includeNotifications: true, includeSkinFiles: false),
            cleanupReport: imported.cleanup);
      print(jsonEncode({
        'cleanup': imported.cleanup,
        'classes':
            db.select('SELECT count(*) n FROM tutoring_classes').first['n'],
        'sessions':
            db.select('SELECT count(*) n FROM tutoring_sessions').first['n'],
        'salaryRecords':
            db.select('SELECT count(*) n FROM salary_records').first['n']
      }));
      expect(db.select('PRAGMA foreign_key_check'), isEmpty);
      // Existing account cache restore and merge use the same contract.
      service.importFromPath(file.path);
      service.importFromPath(file.path, mode: 'merge-keep');
      expect(db.select('PRAGMA foreign_key_check'), isEmpty);
    } finally {
      db.dispose();
      await directory.delete(recursive: true);
    }
  });
}
