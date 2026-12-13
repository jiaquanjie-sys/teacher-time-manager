import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/database_opener.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/domain/models/data_pack.dart';
import 'package:teacher_time_manager/domain/services/data_pack_service.dart';

/// 升级时用核对过的服务器快照替换本机库。
///
/// 核对失败只删除临时文件，不碰正在使用的 data.db。
/// 替换成功后不在 recovery 里留可恢复副本，也不上传替换前的同步队列。
class LocalSnapshotReplace {
  static const generation = '2026-12-06';
  static const incomingName = 'data.db.incoming';
  static const receiptName = 'data.db.replace.json';
  static const retiringName = 'data.db.retiring';
  static const acceptedName = 'snapshot-generation.txt';
  static const declinedName = 'snapshot-replace.declined';

  static bool accepted(Directory dataDir) {
    final file = File(p.join(dataDir.path, acceptedName));
    if (!file.existsSync()) return false;
    return file.readAsStringSync().trim() == generation;
  }

  static bool declined(Directory dataDir) =>
      File(p.join(dataDir.path, declinedName)).existsSync();

  static void rememberDeclined(Directory dataDir) {
    File(p.join(dataDir.path, declinedName)).writeAsStringSync(generation);
  }

  static void forgetDeclined(Directory dataDir) {
    final file = File(p.join(dataDir.path, declinedName));
    if (file.existsSync()) file.deleteSync();
  }

  /// 账号、版本、结构和引用关系都对得上才通过。
  static void verifyPack(Map<String, Object?> pack, {required String accountId}) {
    final account = accountId.trim();
    if (account.isEmpty) {
      throw const AppException('云端快照不属于当前账号');
    }
    final claimed = pack['accountId'] ?? pack['userId'];
    if (claimed is! String || claimed.trim().isEmpty) {
      throw const AppException('云端快照不属于当前账号');
    }
    if (claimed.trim() != account) {
      throw const AppException('云端快照不属于当前账号');
    }
    if (pack['format'] != dataPackFormat) {
      throw const AppException('云端快照结构无法核对');
    }
    final version = pack['version'];
    final parsed = version is int ? version : int.tryParse('$version');
    if (parsed == null || parsed < 1 || parsed > dataPackVersion) {
      throw const AppException('云端快照版本无法核对');
    }
    final tablesRaw = pack['tables'];
    if (tablesRaw is! Map) {
      throw const AppException('云端快照不完整');
    }
    final tables = tablesRaw.cast<String, Object?>();
    for (final required in ['tutoring_classes', 'tutoring_sessions', 'salary_institutions']) {
      if (tables[required] is! List) {
        throw const AppException('云端快照不完整');
      }
    }
    for (final entry in tables.entries) {
      if (!DataPackService.importTableOrder.contains(entry.key) ||
          entry.value is! List) {
        throw const AppException('云端快照结构无法核对');
      }
    }
    final classes = _ids(tables, 'tutoring_classes');
    final sessions = _ids(tables, 'tutoring_sessions');
    _requireParent(tables, 'tutoring_sessions', 'tutoring_classes');
    _requireParent(tables, 'salary_records', 'tutoring_sessions');
    for (final row in _rows(tables, 'tutoring_sessions')) {
      final classId = row['class_id'];
      if (classId is String && classId.isNotEmpty && !classes.contains(classId)) {
        throw const AppException('云端快照里的课次找不到对应班级');
      }
      final institutionId = row['institution_id'];
      if (institutionId is String &&
          institutionId.isNotEmpty &&
          tables.containsKey('salary_institutions') &&
          !_ids(tables, 'salary_institutions').contains(institutionId)) {
        throw const AppException('云端快照里的课次找不到对应机构');
      }
    }
    for (final row in _rows(tables, 'salary_records')) {
      final sessionId = row['session_id'];
      if (sessionId is! String || !sessions.contains(sessionId)) {
        throw const AppException('云端快照里的薪资记录找不到对应课次');
      }
    }
  }

  /// 把核对过的库放到临时位置并写收据。不改当前 data.db。
  static Future<void> stageDatabase({
    required Directory dataDir,
    required File source,
    required String accountId,
    required int revision,
  }) async {
    if (accountId.trim().isEmpty || revision < 0) {
      throw const AppException('云端快照版本无法核对');
    }
    final bytes = await source.readAsBytes();
    if (bytes.isEmpty) throw const AppException('云端快照不完整');
    final incoming = File(p.join(dataDir.path, incomingName));
    final receipt = File(p.join(dataDir.path, receiptName));
    final partial = File('${incoming.path}.partial');
    await dataDir.create(recursive: true);
    await partial.writeAsBytes(bytes, flush: true);
    await receipt.writeAsString(
      jsonEncode({
        'accountId': accountId.trim(),
        'revision': revision,
        'sha256': sha256.convert(bytes).toString(),
        'generation': generation,
      }),
      flush: true,
    );
    if (incoming.existsSync()) incoming.deleteSync();
    await partial.rename(incoming.path);
  }

  /// 下载结果先落成一个独立库。任何失败都删掉临时文件。
  static Future<void> stageFromSnapshot({
    required Directory dataDir,
    required String accountId,
    required Map<String, dynamic> response,
    required List<MigrationScript> scripts,
  }) async {
    final revision = response['revision'];
    if (revision is! int || revision < 0) {
      throw const AppException('云端快照版本无法核对');
    }
    final pack = response['pack'];
    if (pack is! Map) throw const AppException('云端快照不完整');
    verifyPack(Map<String, Object?>.from(pack), accountId: accountId);
    final temp = await Directory.systemTemp.createTemp('ttm-snapshot-');
    try {
      final jsonFile = File(p.join(temp.path, 'pack.json'));
      await jsonFile.writeAsString(jsonEncode(pack));
      final dbFile = File(p.join(temp.path, 'incoming.db'));
      final db = openSqliteDatabase(dbFile.path);
      try {
        const MigrationRunner().run(db, scripts);
        DataPackService(db).importFromPath(jsonFile.path);
        final versions = db.select('SELECT count(*) n FROM schema_version');
        if (versions.isEmpty || (versions.first['n'] as int) < 1) {
          throw const AppException('云端快照结构无法核对');
        }
      } finally {
        db.dispose();
      }
      await stageDatabase(
        dataDir: dataDir,
        source: dbFile,
        accountId: accountId,
        revision: revision,
      );
    } finally {
      if (temp.existsSync()) {
        try {
          temp.deleteSync(recursive: true);
        } on FileSystemException {
          // The staged copy is already outside this directory.
        }
      }
    }
  }

  /// 启动、数据库还没打开时调用。成功替换后立刻删掉旧文件，不留可恢复副本。
  static Future<bool> commitIfStaged(Directory dataDir) async {
    final incoming = File(p.join(dataDir.path, incomingName));
    final receiptFile = File(p.join(dataDir.path, receiptName));
    final current = File(p.join(dataDir.path, 'data.db'));
    final retiring = File(p.join(dataDir.path, retiringName));
    if (!receiptFile.existsSync()) {
      _restoreRetiring(current, retiring);
      return false;
    }
    Map<String, Object?> receipt;
    try {
      final decoded = jsonDecode(receiptFile.readAsStringSync());
      if (decoded is! Map) throw const FormatException();
      receipt = decoded.cast<String, Object?>();
    } on FormatException {
      _discardStaged(incoming, receiptFile);
      _restoreRetiring(current, retiring);
      return false;
    }
    final accountId = receipt['accountId'];
    final revision = receipt['revision'];
    final digest = receipt['sha256'];
    if (accountId is! String ||
        accountId.trim().isEmpty ||
        revision is! int ||
        revision < 0 ||
        digest is! String ||
        receipt['generation'] != generation ||
        !incoming.existsSync()) {
      _discardStaged(incoming, receiptFile);
      _restoreRetiring(current, retiring);
      return false;
    }
    final actual = sha256.convert(await incoming.readAsBytes()).toString();
    if (actual != digest) {
      _discardStaged(incoming, receiptFile);
      _restoreRetiring(current, retiring);
      return false;
    }
    _deleteSidecar(current);
    if (current.existsSync()) {
      if (retiring.existsSync()) retiring.deleteSync();
      await current.rename(retiring.path);
    }
    try {
      await incoming.rename(current.path);
    } on FileSystemException {
      _restoreRetiring(current, retiring);
      _discardStaged(incoming, receiptFile);
      return false;
    }
    if (retiring.existsSync()) retiring.deleteSync();
    _deleteSidecar(retiring);
    await File(p.join(dataDir.path, acceptedName)).writeAsString(generation, flush: true);
    if (receiptFile.existsSync()) receiptFile.deleteSync();
    forgetDeclined(dataDir);
    return true;
  }

  static void _restoreRetiring(File current, File retiring) {
    if (!current.existsSync() && retiring.existsSync()) {
      retiring.renameSync(current.path);
    }
  }

  static void _discardStaged(File incoming, File receipt) {
    if (incoming.existsSync()) incoming.deleteSync();
    final partial = File('${incoming.path}.partial');
    if (partial.existsSync()) partial.deleteSync();
    if (receipt.existsSync()) receipt.deleteSync();
  }

  static void _deleteSidecar(File database) {
    for (final suffix in ['-wal', '-shm']) {
      final sidecar = File('${database.path}$suffix');
      if (sidecar.existsSync()) sidecar.deleteSync();
    }
  }

  static void _requireParent(
      Map<String, Object?> tables, String child, String parent) {
    final rows = tables[child];
    if (rows is List && rows.isNotEmpty && !tables.containsKey(parent)) {
      throw const AppException('云端快照不完整');
    }
  }

  static Set<String> _ids(Map<String, Object?> tables, String name) {
    return {
      for (final row in _rows(tables, name))
        if (row['id'] is String) row['id'] as String,
    };
  }

  static Iterable<Map<String, Object?>> _rows(
      Map<String, Object?> tables, String name) sync* {
    final rows = tables[name];
    if (rows is! List) return;
    for (final row in rows) {
      if (row is! Map) throw const AppException('云端快照结构无法核对');
      yield Map<String, Object?>.from(row);
    }
  }
}
