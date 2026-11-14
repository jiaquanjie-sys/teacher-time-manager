import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:teacher_time_manager/core/paths/account_paths.dart';
import 'package:teacher_time_manager/data/db/bootstrap.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/domain/services/data_pack_service.dart';
import 'package:teacher_time_manager/domain/salary_framework/official_rule_cache.dart';
import 'package:teacher_time_manager/domain/services/appearance_controller.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';

class SupportCopy {
  SupportCopy(this.directory, this.source, this.bootstrap,
      {this.curriculumSeedJson = '{}'});
  final Directory directory;
  final Map<String, dynamic> source;
  final BootstrapSuccess bootstrap;
  final String curriculumSeedJson;
  void close() => bootstrap.database.dispose();
}

class SupportCopies {
  SupportCopies(this.operatorDirectory, {MigrationSource? migrationSource})
      : migrationSource = migrationSource ?? createDefaultMigrationSource();
  final String operatorDirectory;
  final MigrationSource migrationSource;
  Directory get root => Directory(p.join(operatorDirectory, 'support-copies'));
  Directory checkedDirectory(String name) {
    if (!RegExp(r'^[a-f0-9]{32}$').hasMatch(name)) throw StateError('诊断副本标识无效');
    final directory = Directory(p.join(root.path, name));
    if (root.existsSync()) {
      final expected = p.normalize(p.join(
          Directory(operatorDirectory).resolveSymbolicLinksSync(),
          'support-copies'));
      if (p.normalize(root.resolveSymbolicLinksSync()) != expected ||
          FileSystemEntity.isLinkSync(root.path)) throw StateError('诊断副本根目录无效');
    }
    if (directory.existsSync() &&
        (!p.isWithin(root.resolveSymbolicLinksSync(),
                directory.resolveSymbolicLinksSync()) ||
            FileSystemEntity.isLinkSync(directory.path)))
      throw StateError('诊断副本路径无效');
    return directory;
  }

  List<Map<String, dynamic>> list() {
    if (!root.existsSync()) return [];
    final rows = <Map<String, dynamic>>[];
    for (final entity in root.listSync(followLinks: false)) {
      if (entity is! Directory) continue;
      try {
        final dir = checkedDirectory(p.basename(entity.path));
        final meta = jsonDecode(
            File(p.join(dir.path, 'source.json')).readAsStringSync());
        rows.add({
          ...Map<String, dynamic>.from(meta as Map),
          'copyId': p.basename(dir.path)
        });
      } catch (_) {/* Incomplete copies never become selectable. */}
    }
    rows.sort((a, b) => (b['copiedAt'] as int).compareTo(a['copiedAt'] as int));
    return rows;
  }

  Future<SupportCopy> open(String name) async {
    final dir = checkedDirectory(name);
    for (final name in ['data.db', 'source.json']) {
      final file = File(p.join(dir.path, name));
      if (FileSystemEntity.isLinkSync(file.path) ||
          (file.existsSync() &&
              !p.isWithin(dir.resolveSymbolicLinksSync(),
                  file.resolveSymbolicLinksSync())))
        throw StateError('诊断副本文件路径无效');
    }
    final source = Map<String, dynamic>.from(
        jsonDecode(File(p.join(dir.path, 'source.json')).readAsStringSync())
            as Map);
    final boot = (await DatabaseBootstrap(
                paths: AccountPaths(dir), migrationSource: migrationSource)
            .run())
        .unwrap();
    var seed = '{}';
    try {
      seed = await rootBundle.loadString('assets/curriculum_seed.json');
    } catch (_) {/* Same fallback as the normal bootstrap. */}
    return SupportCopy(dir, source, boot, curriculumSeedJson: seed);
  }

  Future<SupportCopy> create(
      CloudClient client, String userId, String reason) async {
    final response = await client.request(
        'POST', '/v1/support/copy', {'userId': userId, 'reason': reason});
    final name = List.generate(
            16,
            (_) =>
                Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'))
        .join();
    final dir = checkedDirectory(name)..createSync(recursive: true);
    BootstrapSuccess? boot;
    try {
      boot = (await DatabaseBootstrap(
                  paths: AccountPaths(dir), migrationSource: migrationSource)
              .run())
          .unwrap();
      final incoming = File(p.join(dir.path, 'incoming.json'))
        ..writeAsStringSync(jsonEncode(response['pack']));
      DataPackService(boot.database, dataDir: dir.path)
          .importFromPath(incoming.path, cleanOrphans: false);
      incoming.deleteSync();
      final columns =
          File(p.join(operatorDirectory, 'record-sync-columns.json'));
      if (columns.existsSync())
        columns.copySync(p.join(dir.path, 'record-sync-columns.json'));
      final cache =
          OfficialRulePackCache(OfficialRulePackCache.under(dir.path));
      final sync =
          OfficialRuleSync(boot.database, cache, OfficialCatalogClient(client));
      final referenced = boot.database.select(
          "SELECT package_id,version FROM institution_rule_revisions WHERE package_source='official' UNION SELECT package_id,version FROM salary_group_rule_revisions WHERE package_source='official'");
      for (final row in referenced) {
        await sync.ensure(
            row['package_id'] as String, row['version'] as String);
      }
      final appearance = AppearanceController(
          repo: UserSettingsRepository(boot.database), dataDir: dir.path);
      try {
        await appearance.restoreManagedWallpaper(client);
      } finally {
        appearance.dispose();
      }
      final source = Map<String, dynamic>.from(response['source'] as Map);
      File(p.join(dir.path, 'source.json'))
          .writeAsStringSync(jsonEncode(source), flush: true);
      boot.database.dispose();
      boot = null;
      return await open(name);
    } catch (_) {
      boot?.database.dispose();
      delete(name);
      rethrow;
    }
  }

  void delete(String name) {
    final dir = checkedDirectory(name);
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  }
}
