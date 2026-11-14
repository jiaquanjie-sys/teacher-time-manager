import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/paths/account_paths.dart';
import 'package:teacher_time_manager/core/paths/app_paths.dart';
import 'package:teacher_time_manager/core/result/result.dart';
import 'package:teacher_time_manager/data/db/bootstrap.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/domain/models/data_pack.dart';
import 'package:teacher_time_manager/domain/services/data_pack_service.dart';

/// Only the old standalone root is eligible; account caches are never sources.
class LegacyCloudMigration {
  LegacyCloudMigration(this.paths, this.workDir, this.migrations);
  final AppPaths paths;
  final Directory workDir;
  final MigrationSource migrations;
  late Directory root;
  late String source;
  Map<String, dynamic>? original;
  String? cleanupMessage;

  File get _cleanupMarker =>
      File(p.join(root.path, '.legacy-cloud-cleanup.json'));

  bool _allowedOldFile(String name) =>
      [
        'data.db',
        'data.db-wal',
        'data.db-shm',
        'lesson-feedback-curriculum.json',
        'license-store.json'
      ].contains(name) ||
      (name.startsWith('data.db.bak-') &&
          !name.contains('/') &&
          !name.contains('\\')) ||
      name.startsWith('skins/');

  String _resumeCleanup() {
    final entries = (jsonDecode(_cleanupMarker.readAsStringSync())
        as Map<String, dynamic>)['files'] as Map<String, dynamic>;
    for (final name in ['data.db', 'data.db-wal']) {
      final file = File(p.join(root.path, name));
      if (name == 'data.db-wal' &&
          file.existsSync() &&
          file.lengthSync() == 0 &&
          !entries.containsKey(name)) continue;
      if (file.existsSync() &&
          sha256.convert(file.readAsBytesSync()).toString() != entries[name]) {
        return '旧单机资料在上传后发生变化，已保留全部旧文件，请联系管理员处理';
      }
    }
    var remaining = false;
    for (final entry in entries.entries) {
      final target = p.normalize(p.join(root.path, entry.key));
      if (!_allowedOldFile(entry.key) || !p.isWithin(root.path, target))
        throw StateError('旧资料清理路径无效');
      final file = File(target);
      if (!file.existsSync()) continue;
      if (sha256.convert(file.readAsBytesSync()).toString() != entry.value) {
        remaining = true;
        continue;
      }
      try {
        file.deleteSync();
      } catch (_) {
        remaining = true;
        break;
      }
    }
    if (!remaining) _cleanupMarker.deleteSync();
    return remaining
        ? '资料已迁移，旧文件被占用或已变化，已保留；关闭旧版本后重新登录重试'
        : '原单机资料已迁移至当前账号，旧单机资料已清理';
  }

  List<File> _sourceFiles() {
    final files = <File>[];
    for (final name in [
      'data.db',
      'data.db-wal',
      'lesson-feedback-curriculum.json'
    ]) {
      final file = File(p.join(root.path, name));
      if (file.existsSync() && (name != 'data.db-wal' || file.lengthSync() > 0))
        files.add(file);
    }
    final skins = Directory(p.join(root.path, 'skins'));
    if (skins.existsSync()) {
      files.addAll(skins
          .listSync(recursive: true, followLinks: false)
          .whereType<File>());
    }
    files.sort((a, b) => a.path.compareTo(b.path));
    return files;
  }

  String fingerprint() => sha256
      .convert(utf8.encode(jsonEncode([
        for (final file in _sourceFiles())
          [
            p.relative(file.path, from: root.path),
            sha256.convert(file.readAsBytesSync()).toString()
          ]
      ])))
      .toString();

  Future<Map<String, dynamic>?> prepare() async {
    root = await paths.dataDir();
    if (_cleanupMarker.existsSync()) {
      cleanupMessage = _resumeCleanup();
      // A receipt already exists. Never re-upload a partially cleaned source.
      return null;
    }
    final old = File(p.join(root.path, 'data.db'));
    if (!old.existsSync()) return null;
    if (p.equals(
        p.normalize(root.absolute.path), p.normalize(workDir.absolute.path))) {
      throw StateError('迁移来源不能是当前账号缓存');
    }
    workDir.createSync(recursive: true);
    source = fingerprint();
    final copy = File(p.join(workDir.path, 'data.db'));
    if (copy.existsSync()) throw StateError('迁移临时目录已存在');
    final db = sqlite3.open(old.path, mode: OpenMode.readOnly);
    try {
      db.execute('VACUUM INTO ?', [copy.path]);
    } finally {
      db.dispose();
    }
    for (final file in _sourceFiles()) {
      final relative = p.relative(file.path, from: root.path);
      if (relative == 'data.db' ||
          relative == 'data.db-wal' ||
          relative.startsWith('skins${p.separator}')) continue;
      final destination = File(p.join(workDir.path, relative));
      destination.parent.createSync(recursive: true);
      file.copySync(destination.path);
    }
    if (fingerprint() != source) throw StateError('原单机资料正在变化，请关闭旧版本后重新登录');
    final result = await DatabaseBootstrap(
            paths: AccountPaths(workDir), migrationSource: migrations)
        .run();
    if (result is! Ok<BootstrapSuccess>) throw StateError('原单机资料升级失败，已保留原资料');
    try {
      final pack = File(p.join(workDir.path, 'legacy.json'));
      DataPackService(result.value.database, dataDir: workDir.path)
          .exportToPath(
              pack.path,
              const DataPackExportOptions(
                  includeNotifications: true, includeSkinFiles: false),
              sanitize: false);
      original = jsonDecode(pack.readAsStringSync()) as Map<String, dynamic>;
      return original;
    } finally {
      result.value.database.dispose();
    }
  }

  /// Called only after a matching server receipt has been verified.
  String cleanup() {
    if (fingerprint() != source) return '旧版本资料已变化，已保留，请关闭旧版本后重新登录完成迁移';
    final candidates = <File>[
      ..._sourceFiles()
          .where((file) => !p.isWithin(p.join(root.path, 'skins'), file.path)),
      for (final entry in root.listSync(followLinks: false))
        if (entry is File &&
            (p.basename(entry.path) == 'data.db-shm' ||
                p.basename(entry.path) == 'data.db-wal' ||
                p.basename(entry.path).startsWith('data.db.bak-') ||
                p.basename(entry.path) == 'license-store.json'))
          entry,
    ];
    // Delete the database first: Windows refuses this if an old process holds it.
    candidates.sort((a, b) => p.basename(a.path) == 'data.db'
        ? -1
        : p.basename(b.path) == 'data.db'
            ? 1
            : 0);
    final marker = File('${_cleanupMarker.path}.tmp');
    marker.writeAsStringSync(
        jsonEncode({
          'source': source,
          'files': {
            for (final file in candidates)
              p.relative(file.path, from: root.path).replaceAll('\\', '/'):
                  sha256.convert(file.readAsBytesSync()).toString()
          }
        }),
        flush: true);
    marker.renameSync(_cleanupMarker.path);
    return _resumeCleanup();
  }

  void dispose() {
    // workDir is a uniquely created temporary child of the account directory.
    if (workDir.existsSync()) workDir.deleteSync(recursive: true);
  }
}
