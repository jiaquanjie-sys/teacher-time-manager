import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/paths/account_paths.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/domain/services/legacy_cloud_migration.dart';
import 'package:teacher_time_manager/domain/services/data_pack_service.dart';
import 'package:teacher_time_manager/domain/models/data_pack.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late FilesystemMigrationSource migrations;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('ttm-legacy-migration-');
    migrations = FilesystemMigrationSource(findRepoRoot()!);
  });
  tearDown(() {
    root.deleteSync(recursive: true);
  });
  Future<void> seed() async {
    final db = sqlite3.open(p.join(root.path, 'data.db'));
    const MigrationRunner().run(db, await migrations.loadAll());
    db.execute(
        "INSERT INTO semesters(id,name,start_date,end_date,total_teaching_weeks,week1_start_date,is_active) VALUES('legacy','旧学期','2026-08-31','2027-01-17',18,'2026-08-31',1)");
    db.dispose();
  }

  test(
      'consistent copy includes WAL, preserves account caches and cleans only verified legacy source',
      () async {
    await seed();
    final writer = sqlite3.open(p.join(root.path, 'data.db'));
    writer.execute('PRAGMA journal_mode=WAL; PRAGMA wal_autocheckpoint=0');
    writer.execute("UPDATE semesters SET name='WAL资料' WHERE id='legacy'");
    final account = File(p.join(root.path, 'accounts', 'account', 'data.db'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('cache');
    final migration = LegacyCloudMigration(
        AccountPaths(root),
        Directory(p.join(root.path, 'accounts', 'account', 'migration')),
        migrations);
    final pack = await migration.prepare();
    expect((pack!['tables'] as Map)['semesters'][0]['name'], 'WAL资料');
    // Never clean while the original data changes after capture.
    writer.execute("UPDATE semesters SET name='新的改动' WHERE id='legacy'");
    expect(migration.cleanup(), contains('已保留'));
    expect(File(p.join(root.path, 'data.db')).existsSync(), true);
    writer.dispose();
    migration.dispose();
    final retry = LegacyCloudMigration(
        AccountPaths(root),
        Directory(p.join(root.path, 'accounts', 'account', 'migration2')),
        migrations);
    await retry.prepare();
    expect(retry.cleanup(), contains('已清理'));
    expect(File(p.join(root.path, 'data.db')).existsSync(), false);
    expect(account.readAsStringSync(), 'cache');
    retry.dispose();
  });
  test(
      'large personal skins are excluded from migration and not deleted without archival',
      () async {
    await seed();
    final image = File(p.join(root.path, 'skins', 'old.png'));
    image.parent.createSync();
    image.writeAsBytesSync(List<int>.filled(24 * 1024 * 1024, 0));
    final db = sqlite3.open(p.join(root.path, 'data.db'));
    db.execute("INSERT OR IGNORE INTO user_preferences(id) VALUES('default')");
    db.execute('UPDATE user_preferences SET appearance_skin_json=?', [
      jsonEncode({'wallpaperImage': 'skins/old.png', 'agendaOpacity': 0.5})
    ]);
    db.dispose();
    final migration = LegacyCloudMigration(AccountPaths(root),
        Directory(p.join(root.path, 'accounts', 'a', 'temp')), migrations);
    final pack = await migration.prepare();
    expect(
        (pack!['files'] as Map)
            .keys
            .where((name) => name.toString().startsWith('skins/')),
        isEmpty);
    expect(jsonEncode(pack).length, lessThan(1024 * 1024));
    final preferences = (pack['tables'] as Map)['user_preferences'] as List;
    final skin =
        jsonDecode(preferences.first['appearance_skin_json'] as String) as Map;
    expect(skin.containsKey('wallpaperImage'), false);
    expect(skin['agendaOpacity'], 0.5);
    expect((pack['tables'] as Map)['semesters'][0]['name'], '旧学期');
    expect(migration.cleanup(), contains('已清理'));
    expect(image.existsSync(), true);
    migration.dispose();
  });
  test(
      'cleanup resumes after interruption even if legacy database was already removed',
      () async {
    await seed();
    final curriculum =
        File(p.join(root.path, 'lesson-feedback-curriculum.json'))
          ..writeAsStringSync('{}');
    final migration = LegacyCloudMigration(AccountPaths(root),
        Directory(p.join(root.path, 'accounts', 'a', 'temp')), migrations);
    await migration.prepare();
    migration.cleanup();
    migration.dispose();
    // Marker can outlive a successful database deletion if the process was interrupted.
    curriculum.writeAsStringSync('{}');
    final marker = File(p.join(root.path, '.legacy-cloud-cleanup.json'));
    final files = {
      'lesson-feedback-curriculum.json':
          '44136fa355b3678a1146ad16f7e8649e94fb4fc21fe77e8310c060f61caaff8a'
    };
    marker.writeAsStringSync(jsonEncode({'files': files}));
    final retry = LegacyCloudMigration(AccountPaths(root),
        Directory(p.join(root.path, 'accounts', 'a', 'temp2')), migrations);
    expect(await retry.prepare(), null);
    expect(curriculum.existsSync(), false);
    expect(marker.existsSync(), false);
    retry.dispose();
  });
  test(
      'merge-keep preserves current primary-key rows and includes distinct legacy rows',
      () async {
    await seed();
    final source = sqlite3.open(p.join(root.path, 'data.db'));
    final path = p.join(root.path, 'pack.json');
    DataPackService(source).exportToPath(path, const DataPackExportOptions());
    final checked = await Process.run(
        'node',
        [
          '--input-type=module',
          '-e',
          "import {validatePack} from './server/src/data-transfers.mjs'; import {readFileSync} from 'node:fs'; validatePack(JSON.parse(readFileSync(process.argv[1],'utf8')));",
          path
        ],
        workingDirectory: findRepoRoot()!.path);
    expect(checked.exitCode, 0, reason: '${checked.stderr}');
    source.dispose();
    final db = sqlite3.openInMemory();
    const MigrationRunner().run(db, await migrations.loadAll());
    db.execute(
        "INSERT INTO semesters(id,name,start_date,end_date,total_teaching_weeks,week1_start_date,is_active) VALUES('legacy','云端保留','2026-08-31','2027-01-17',18,'2026-08-31',1)");
    DataPackService(db, dataDir: root.path)
        .importFromPath(path, mode: 'merge-keep');
    expect(
        db
            .select("SELECT name FROM semesters WHERE id='legacy'")
            .single['name'],
        '云端保留');
    db.dispose();
  });
}
