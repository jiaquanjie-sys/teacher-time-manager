import 'package:flutter/widgets.dart';
import 'package:local_notifier/local_notifier.dart';
import 'package:window_manager/window_manager.dart';

import 'package:teacher_time_manager/core/platform/desktop_capability.dart';

/// `window_manager` 实现（已确认 windows + macos）。
/// 首页 Widget 不得直接引用本文件；只通过 [DesktopCapability]。
class WindowManagerDesktopCapability with WindowListener implements DesktopCapability {
  WindowManagerDesktopCapability();

  final _restoreListeners = <void Function()>[];
  var _listening = false;

  @override
  Future<void> prepareWindow() async {
    await windowManager.ensureInitialized();
    try {
      await localNotifier.setup(appName: '时间工作台');
    } catch (_) {
      // Mac/无权限时保持 no-op，调用方仍可空安全继续。
    }
    const options = WindowOptions(
      title: '时间工作台',
      minimumSize: Size(1100, 700),
    );
    await windowManager.waitUntilReadyToShow(options, () async {
      await windowManager.show();
      await windowManager.focus();
    });
    if (!_listening) {
      windowManager.addListener(this);
      _listening = true;
    }
  }

  @override
  Future<void> setWindowTitle(String title) async {
    await windowManager.setTitle(title);
  }

  @override
  Future<void> showTray() async {}

  @override
  Future<void> notify({required String title, required String body}) async {
    try {
      final notification = LocalNotification(title: title, body: body);
      await notification.show();
    } catch (_) {}
  }

  @override
  void addRestoreListener(void Function() listener) {
    _restoreListeners.add(listener);
  }

  @override
  void removeRestoreListener(void Function() listener) {
    _restoreListeners.remove(listener);
  }

  @override
  void dispose() {
    if (_listening) {
      windowManager.removeListener(this);
      _listening = false;
    }
    _restoreListeners.clear();
  }

  @override
  void onWindowRestore() => _notifyRestore();

  @override
  void onWindowFocus() => _notifyRestore();

  void _notifyRestore() {
    for (final listener in List.of(_restoreListeners)) {
      listener();
    }
  }
}

Future<DesktopCapability> createDesktopCapability() async {
  try {
    final capability = WindowManagerDesktopCapability();
    await capability.prepareWindow();
    return capability;
  } catch (_) {
    return const UnsupportedDesktopCapability();
  }
}
