import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'app_update.dart';

/// 目标构建号必须高于这次正在运行的程序。更新器自己编译进去的构建号不能单独否决，
/// 否则安装目录里的更新器已经换新、主程序仍是旧进程时，会永远拒绝安装。
void ensureUpdateIncreases(int targetBuild, int currentBuild) {
  if (currentBuild <= 0 || targetBuild <= currentBuild) {
    throw StateError('更新版本必须递增');
  }
}

/// Executed only by the detached updater after the main process has exited.
Future<void> applyUpdateFiles(UpdateManifest manifest, Directory staging,
    Directory install, Directory rollback,
    {void Function(String)? beforeCopy}) async {
  rollback.createSync(recursive: true);
  final journal = File(p.join(rollback.path, 'journal.json'));
  if (journal.existsSync()) throw StateError('存在未恢复的更新记录');
  final entries = <Map<String, dynamic>>[];
  for (final f in manifest.files) {
    final path = f['path'] as String;
    checkUpdateTarget(staging.path, path);
    checkUpdateTarget(install.path, path);
    checkUpdateTarget(rollback.path, path);
    final source = File(p.join(staging.path, path));
    if (!source.existsSync() ||
        source.lengthSync() != f['size'] ||
        await updateFileHash(source) != f['sha256'])
      throw StateError('安装前校验失败：$path');
    final target = File(p.join(install.path, path));
    if (target.existsSync() && await updateFileHash(target) == f['sha256'])
      continue;
    final existed = target.existsSync();
    if (existed) {
      final backup = File(p.join(rollback.path, path));
      backup.parent.createSync(recursive: true);
      await target.copy(backup.path);
    }
    entries.add({'path': path, 'existed': existed});
  }
  // Remove only files tracked by a previously signed release.
  final oldReceipt = File(p.join(install.path, 'installed-update.json'));
  if (FileSystemEntity.typeSync(oldReceipt.path, followLinks: false) ==
      FileSystemEntityType.link) throw const FileSystemException('版本记录不能为链接');
  if (oldReceipt.existsSync()) {
    final old = UpdateManifest.verify(
        jsonDecode(oldReceipt.readAsStringSync()) as Map<String, dynamic>);
    if (old.build >= manifest.build) throw StateError('禁止重复安装或降级');
    final next =
        manifest.files.map((f) => (f['path'] as String).toLowerCase()).toSet();
    for (final f in old.files) {
      final path = f['path'] as String;
      if (next.contains(path.toLowerCase())) continue;
      checkUpdateTarget(install.path, path);
      checkUpdateTarget(rollback.path, path);
      final file = File(p.join(install.path, path));
      if (file.existsSync()) {
        final backup = File(p.join(rollback.path, path));
        backup.parent.createSync(recursive: true);
        await file.copy(backup.path);
        entries.add({'path': path, 'existed': true, 'remove': true});
      }
    }
    await oldReceipt.copy(p.join(rollback.path, 'installed-update.json'));
  }
  final pendingJournal = File('${journal.path}.tmp');
  pendingJournal.writeAsStringSync(jsonEncode(entries), flush: true);
  pendingJournal.renameSync(journal.path);
  try {
    for (final entry in entries) {
      final path = entry['path'] as String;
      beforeCopy?.call(path);
      final target = File(p.join(install.path, path));
      if (entry['remove'] == true) {
        if (target.existsSync()) target.deleteSync();
        continue;
      }
      target.parent.createSync(recursive: true);
      await File(p.join(staging.path, path)).copy(target.path);
      final spec = manifest.files.firstWhere((f) => f['path'] == path);
      if (await updateFileHash(target) != spec['sha256'])
        throw StateError('写入校验失败：$path');
    }
    oldReceipt.writeAsStringSync(jsonEncode(manifest.envelope), flush: true);
  } catch (_) {
    await rollbackUpdate(install, rollback);
    rethrow;
  }
}

Future<void> rollbackUpdate(Directory install, Directory rollback) async {
  final journal = File(p.join(rollback.path, 'journal.json'));
  if (!journal.existsSync()) return;
  final entries = jsonDecode(journal.readAsStringSync()) as List;
  for (final entry in entries.reversed) {
    final path = entry['path'] as String;
    checkUpdateTarget(install.path, path);
    checkUpdateTarget(rollback.path, path);
    final target = File(p.join(install.path, path));
    if (entry['existed'] == true) {
      final backup = File(p.join(rollback.path, path));
      if (!backup.existsSync()) throw StateError('回退文件缺失，停止恢复');
      target.parent.createSync(recursive: true);
      await backup.copy(target.path);
    } else if (target.existsSync()) {
      target.deleteSync();
    }
  }
  final receipt = File(p.join(install.path, 'installed-update.json'));
  if (FileSystemEntity.typeSync(receipt.path, followLinks: false) ==
      FileSystemEntityType.link) throw const FileSystemException('版本记录不能为链接');
  final old = File(p.join(rollback.path, 'installed-update.json'));
  if (old.existsSync()) {
    await old.copy(receipt.path);
  } else if (receipt.existsSync()) {
    receipt.deleteSync();
  }
  journal.renameSync('${journal.path}.rolled-back');
}
