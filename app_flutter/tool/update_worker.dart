import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:teacher_time_manager/domain/services/app_update.dart';
import 'package:teacher_time_manager/domain/services/update_install.dart';
import 'package:teacher_time_manager/domain/services/update_version.dart';

String friendlyError(Object error) {
  if (error is StateError && error.message.isNotEmpty) {
    return error.message;
  }
  if (error is FormatException) {
    final text = error.message.toString();
    if (text.isNotEmpty) return text;
  }
  return error.toString();
}

Directory resolveInstallDir(Object? value) {
  if (value is! String || !p.isAbsolute(value))
    throw StateError('安装目录参数无效');
  final dir = Directory(p.normalize(value));
  var current = p.absolute(dir.path);
  while (p.dirname(current) != current) {
    if (FileSystemEntity.typeSync(current, followLinks: false) ==
        FileSystemEntityType.link)
      throw StateError('安装目录不能包含链接');
    current = p.dirname(current);
  }
  if (!File(p.join(dir.path, 'teacher_time_manager.exe')).existsSync() ||
      !File(p.join(dir.path, 'ttm_updater.exe')).existsSync())
    throw StateError('安装目录不完整，请重新安装后更新');
  return dir;
}

Future<void> main(List<String> args) async {
  if (!Platform.isWindows || args.length != 1) exit(2);
  final root = p.join(
      Platform.environment['LOCALAPPDATA']!, 'TeacherTimeManagerUpdates');
  final jobFile = File(p.absolute(args.single));
  if (!p.isWithin(root, jobFile.path) || p.basename(jobFile.path) != 'job.json')
    exit(2);
  final work = jobFile.parent;
  final rollback = Directory(p.join(work.path, 'rollback'));
  final log = File(p.join(work.path, 'result.txt'));
  final lock =
      File(p.join(root, 'install.lock')).openSync(mode: FileMode.append);
  Process? child;
  var exclusive = false, appExited = false;
  late Directory install;
  const runOnce = r'HKCU\Software\Microsoft\Windows\CurrentVersion\RunOnce';
  Future<void> clearRecovery() async {
    await Process.run(
        'reg', ['delete', runOnce, '/v', 'TeacherTimeManagerUpdate', '/f']);
  }

  try {
    lock.lockSync(FileLock.exclusive);
    exclusive = true;
    final job = jsonDecode(jobFile.readAsStringSync()) as Map<String, dynamic>;
    final pid = job['pid'];
    if (pid is! int || pid <= 0) throw StateError('进程参数无效');
    install = resolveInstallDir(job['installDir']);
    final manifest =
        UpdateManifest.verify(Map<String, dynamic>.from(job['release'] as Map));
    if (job['build'] is! int ||
        manifest.build <= updateBuild ||
        manifest.build <= (job['build'] as int)) throw StateError('更新版本必须递增');
    // Never replace files while the app still holds them open.
    for (var attempt = 0; attempt < 90; attempt++) {
      final result = await Process.run('tasklist', [
        '/FI',
        'IMAGENAME eq teacher_time_manager.exe',
        '/FO',
        'CSV',
        '/NH'
      ]);
      if (result.exitCode != 0) throw StateError('无法确认程序已退出，未执行更新');
      if (!result.stdout
          .toString()
          .toLowerCase()
          .contains('"teacher_time_manager.exe"')) {
        appExited = true;
        break;
      }
      if (attempt == 89) throw StateError('主程序尚未退出，未执行更新');
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    final journal = File(p.join(rollback.path, 'journal.json'));
    if (journal.existsSync()) {
      await rollbackUpdate(install, rollback);
      log.writeAsStringSync('已恢复中断更新前的程序。');
      await clearRecovery();
      await Process.start(p.join(install.path, 'teacher_time_manager.exe'), [],
          workingDirectory: install.path, mode: ProcessStartMode.detached);
      return;
    }
    final registration = await Process.run('reg', [
      'add',
      runOnce,
      '/v',
      'TeacherTimeManagerUpdate',
      '/t',
      'REG_SZ',
      '/d',
      '"${Platform.resolvedExecutable}" "${jobFile.path}"',
      '/f'
    ]);
    if (registration.exitCode != 0) throw StateError('无法登记中断恢复任务，未执行更新');
    await applyUpdateFiles(
        manifest, Directory(p.join(work.path, 'files')), install, rollback);
    final ack = File(p.join(work.path, 'boot-ok'));
    if (ack.existsSync()) ack.deleteSync();
    child = await Process.start(
        p.join(install.path, 'teacher_time_manager.exe'), [],
        workingDirectory: install.path,
        mode: ProcessStartMode.detached,
        environment: {'TTM_UPDATE_ACK': ack.path});
    var healthy = false;
    for (var i = 0; i < 45; i++) {
      if (ack.existsSync()) {
        healthy = true;
        break;
      }
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    if (!healthy) throw StateError('新程序未通过启动检查');
    journal.renameSync('${journal.path}.complete');
    await clearRecovery();
    log.writeAsStringSync('更新成功：${manifest.version}（${manifest.build}）');
  } catch (e) {
    if (!exclusive || !appExited) {
      log.writeAsStringSync('未执行更新：${friendlyError(e)}');
      return;
    }
    if (child != null) {
      Process.killPid(child.pid);
      for (var i = 0; i < 20; i++) {
        final state = await Process.run(
            'tasklist', ['/FI', 'PID eq ${child.pid}', '/FO', 'CSV', '/NH']);
        if (state.exitCode == 0 &&
            !state.stdout.toString().contains('"${child.pid}"')) break;
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    }
    try {
      await rollbackUpdate(install, rollback);
      await clearRecovery();
      log.writeAsStringSync('更新失败，已恢复旧程序：${friendlyError(e)}');
      await Process.start(p.join(install.path, 'teacher_time_manager.exe'), [],
          workingDirectory: install.path, mode: ProcessStartMode.detached);
    } catch (restoreError) {
      log.writeAsStringSync(
          '更新未完成：${friendlyError(e)}；恢复失败：${friendlyError(restoreError)}。请保留此目录和 rollback 子目录。');
    }
  } finally {
    lock.closeSync();
  }
}
