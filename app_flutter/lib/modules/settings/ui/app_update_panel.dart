import 'package:teacher_time_manager/core/app_identity.dart';
import 'dart:async';
import 'package:teacher_time_manager/core/result/user_error.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/domain/services/app_update.dart';
import 'package:teacher_time_manager/domain/services/update_version.dart';

String _friendlyUpdateError(Object error) {
  return userErrorMessage(error);
}

bool _updateFailure(String result) =>
    result.startsWith('未执行更新') ||
    result.startsWith('更新失败') ||
    result.startsWith('更新未完成');

/// 版本号比较（x.y.z）；格式不对时视为相等。
int compareAppVersions(String a, String b) {
  final x = a.split('.').map(int.tryParse).toList();
  final y = b.split('.').map(int.tryParse).toList();
  if (x.length != 3 || y.length != 3 || x.contains(null) || y.contains(null)) return 0;
  for (var i = 0; i < 3; i++) {
    final d = x[i]!.compareTo(y[i]!);
    if (d != 0) return d;
  }
  return 0;
}

class AppUpdateController extends ChangeNotifier {
  AppUpdateController(this.client, this.backup, {this.onReadOnly});
  final CloudClient client;
  final Future<void> Function() backup;

  /// 强制更新下载期间切换为只读（方案 15.2）。
  final void Function(bool readOnly)? onReadOnly;
  UpdateManifest? release;

  /// 发布记录中的「强制安装」与「最低可同步版本」（服务器在 release 之外附带，旧客户端忽略）。
  bool forceInstall = false;
  String? minimumSyncVersion;

  /// 有更新且被标为强制安装，或本机版本低于最低可同步版本：显示不可关闭的更新提示。
  bool get forced =>
      release != null &&
      (forceInstall ||
          (minimumSyncVersion != null && compareAppVersions(updateVersion, minimumSyncVersion!) < 0));
  bool checking = false,
      downloading = false,
      downloaded = false,
      installing = false,
      dismissed = false,
      disposed = false;
  double progress = 0;
  String message = '';
  String lastResult = '';
  Timer? timer;
  Directory get work => Directory(p.join(Platform.environment['LOCALAPPDATA']!,
      frameworkUpdatesFolder, 'build-${release!.build}'));
  void changed() {
    if (!disposed) notifyListeners();
  }

  void start() {
    if (!Platform.isWindows) return;
    try {
      final root = Directory(p.join(
          Platform.environment['LOCALAPPDATA']!, frameworkUpdatesFolder));
      if (root.existsSync()) {
        final results = root
            .listSync(followLinks: false)
            .whereType<Directory>()
            .map((d) => File(p.join(d.path, 'result.txt')))
            .where((f) => f.existsSync())
            .toList()
          ..sort(
              (a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
        if (results.isNotEmpty && results.first.lengthSync() < 16384)
          lastResult = results.first.readAsStringSync();
      }
    } catch (_) {}
    unawaited(check());
    timer = Timer.periodic(const Duration(minutes: 30), (_) => check());
  }

  Future<void> check() async {
    if (checking || downloading || installing || !Platform.isWindows) return;
    checking = true;
    changed();
    try {
      final response = await client.request('GET', '/v1/updates/latest');
      final value = response['release'];
      forceInstall = response['forceInstall'] == true;
      final minimum = response['minimumSyncVersion'];
      minimumSyncVersion =
          minimum is String && RegExp(r'^\d+\.\d+\.\d+$').hasMatch(minimum) ? minimum : null;
      if (value == null) {
        release = null;
        downloaded = false;
        message = '当前没有可用更新';
      } else {
        final next =
            UpdateManifest.verify(Map<String, dynamic>.from(value as Map));
        if (next.build <= updateBuild) {
          release = null;
          downloaded = false;
          message = '已是最新版本';
        } else {
          final buildChanged = release?.build != next.build;
          final payloadChanged = release != null &&
              release!.envelope['payload'] != next.envelope['payload'];
          if (buildChanged || payloadChanged) {
            downloaded = false;
            dismissed = false;
          }
          release = next;
          message = forced ? '发现必须安装的新版本 ${next.version}' : '发现新版本 ${next.version}';
        }
      }
    } catch (e) {
      message = '检查更新失败，可稍后重试：${_friendlyUpdateError(e)}';
    } finally {
      checking = false;
      changed();
    }
    // 强制更新自动开始下载；下载期间只读。
    if (forced && !downloaded && !downloading) unawaited(download());
  }

  Future<void> download() async {
    if (release == null || downloading || checking || installing) return;
    downloading = true;
    message = '正在校验和下载变化文件';
    if (forced) onReadOnly?.call(true);
    changed();
    try {
      await prepareUpdate(
          release!,
          client.base,
          Directory(p.dirname(Platform.resolvedExecutable)),
          Directory(p.join(work.path, 'files')), (done, total, path) {
        progress = total == 0 ? 1 : done / total;
        message = '正在准备 $path';
        changed();
      });
      downloaded = true;
      message = forced ? '必须安装的更新已下载，请重启安装（安装前会备份完整数据库）' : '更新已下载，重启后生效';
    } catch (e) {
      message = e is HandshakeException ||
              e is SocketException ||
              e is TimeoutException ||
              e is HttpException
          ? '网络连接中断，已保留下载进度。请稍后点击“继续下载”。'
          : '下载未完成，点击继续下载：${_friendlyUpdateError(e)}';
    } finally {
      downloading = false;
      changed();
    }
  }

  Future<void> install() async {
    if (!downloaded || release == null || installing || downloading) return;
    installing = true;
    message = '正在备份本机资料';
    changed();
    try {
      final installDir = p.dirname(Platform.resolvedExecutable);
      final helper = File(p.join(installDir, 'ttm_updater.exe'));
      if (!helper.existsSync())
        throw StateError('请从正式安装目录启动后再更新（当前目录缺少更新组件）');
      // Recheck publication immediately before installing a previously downloaded build.
      final current = await client.request('GET', '/v1/updates/latest');
      if (current['release'] == null) throw StateError('此更新已撤下');
      final verified = UpdateManifest.verify(
          Map<String, dynamic>.from(current['release'] as Map));
      if (verified.envelope['payload'] != release!.envelope['payload']) {
        downloaded = false;
        release = verified;
        throw StateError('发布版本已变化，请重新下载后再重启');
      }
      await backup();
      work.createSync(recursive: true);
      await helper.copy(p.join(work.path, 'updater.exe'));
      File(p.join(work.path, 'job.json')).writeAsStringSync(
          jsonEncode({
            'release': release!.envelope,
            'pid': pid,
            'build': updateBuild,
            'installDir': installDir,
          }),
          flush: true);
      // A manual recovery entry remains if Windows shuts down during replacement.
      File(p.join(work.path, '恢复更新.cmd')).writeAsStringSync(
          '@echo off\r\n"%~dp0updater.exe" "%~dp0job.json"\r\n');
      final ready = File(p.join(work.path, updateReadyFileName));
      final resultFile = File(p.join(work.path, 'result.txt'));
      if (ready.existsSync()) ready.deleteSync();
      if (resultFile.existsSync()) resultFile.deleteSync();
      await Process.start(
          p.join(work.path, 'updater.exe'), [p.join(work.path, 'job.json')],
          mode: ProcessStartMode.detached);
      message = '正在交接更新程序';
      changed();
      final deadline = DateTime.now().add(const Duration(seconds: 30));
      while (true) {
        if (resultFile.existsSync() && resultFile.lengthSync() > 0) {
          final text = resultFile.readAsStringSync().trim();
          if (text.isNotEmpty) {
            lastResult = text;
            message = text;
            installing = false;
            changed();
            return;
          }
        }
        if (ready.existsSync()) exit(0);
        if (!DateTime.now().isBefore(deadline)) {
          throw StateError('更新程序没有响应，软件未关闭。请稍后重试');
        }
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    } catch (e) {
      message = '未执行更新，资料已保留：${_friendlyUpdateError(e)}';
      installing = false;
      changed();
    }
  }

  @override
  void dispose() {
    disposed = true;
    timer?.cancel();
    super.dispose();
  }
}

class AppUpdatePanel extends StatelessWidget {
  const AppUpdatePanel(
      {super.key, required this.controller, this.banner = false});
  final AppUpdateController controller;
  final bool banner;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        if (!Platform.isWindows ||
            (banner &&
                (controller.release == null ||
                    (controller.dismissed && !controller.forced))))
          return const SizedBox.shrink();
        final busy = controller.checking ||
            controller.downloading ||
            controller.installing;
        return Card(
            elevation: banner ? 12 : 1,
            child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('软件更新 · 当前 $updateVersion（$updateBuild）'),
                      if (controller.forced)
                        const Text(
                            '此版本必须安装：下载期间只能查看、不能修改资料；下载完成后请重启安装。安装前会备份完整数据库，本机尚未上传的修改会保留并在更新后提交。',
                            style: TextStyle(fontWeight: FontWeight.w600)),
                      if (controller.lastResult.isNotEmpty &&
                          (!banner || _updateFailure(controller.lastResult)))
                        Text(controller.lastResult),
                      if (controller.message.isNotEmpty)
                        Text(controller.message),
                      if (controller.release != null && !banner)
                        Text(controller.release!.notes),
                      if (controller.downloading)
                        LinearProgressIndicator(value: controller.progress),
                      Wrap(spacing: 8, children: [
                        TextButton(
                            onPressed: busy ? null : controller.check,
                            child: const Text('检查更新')),
                        if (controller.release != null &&
                            !controller.downloaded)
                          TextButton(
                              onPressed: busy ? null : controller.download,
                              child: const Text('下载 / 继续下载')),
                        if (controller.downloaded)
                          FilledButton(
                              onPressed: busy
                                  ? null
                                  : () async {
                                      final ok = await showDialog<bool>(
                                          context: context,
                                          builder: (context) => AlertDialog(
                                                  title: const Text('重启并更新'),
                                                  content: const Text(
                                                      '请先保存正在编辑的表单。程序会备份本机资料，关闭后安装更新并自动重启。同步冲突不会覆盖云端资料。'),
                                                  actions: [
                                                    TextButton(
                                                        onPressed: () =>
                                                            Navigator.pop(
                                                                context, false),
                                                        child:
                                                            const Text('稍后')),
                                                    FilledButton(
                                                        onPressed: () =>
                                                            Navigator.pop(
                                                                context, true),
                                                        child: const Text(
                                                            '已保存，重启更新'))
                                                  ]));
                                      if (ok == true)
                                        await controller.install();
                                    },
                              child: const Text('重启更新')),
                        if (banner && !controller.forced)
                          TextButton(
                              onPressed: busy
                                  ? null
                                  : () {
                                      controller.dismissed = true;
                                      controller.changed();
                                    },
                              child: const Text('稍后提醒')),
                      ])
                    ])));
      });
}

/// 强制更新：覆盖整个工作台、不能关闭的更新提示（方案 15.2）。下载期间资料只读，下载完成后重启安装。
class ForcedUpdateBarrier extends StatelessWidget {
  const ForcedUpdateBarrier({super.key, required this.controller});
  final AppUpdateController controller;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        if (!Platform.isWindows || !controller.forced) return const SizedBox.shrink();
        return Stack(children: [
          const ModalBarrier(dismissible: false, color: Color(0x99000000)),
          Center(
              child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: AppUpdatePanel(controller: controller))),
        ]);
      });
}

