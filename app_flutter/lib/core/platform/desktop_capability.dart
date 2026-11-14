/// Desktop OS capabilities. Callers must tolerate no-op on unsupported platforms.
///
/// Win/Mac 行为差异：
/// - 窗口标题 / 恢复后强制重绘走 [DesktopCapability]；实现可用 `window_manager`（windows + macos）。
/// - 托盘 / 通知：Windows 可接插件；macOS 无支持时保持 [UnsupportedDesktopCapability]，不得让 UI 崩溃。
abstract class DesktopCapability {
  Future<void> prepareWindow();
  Future<void> setWindowTitle(String title);
  Future<void> showTray();
  Future<void> notify({required String title, required String body});

  /// Called by the shell when the OS restores / focuses the window.
  void addRestoreListener(void Function() listener);
  void removeRestoreListener(void Function() listener);
  void dispose();
}

class UnsupportedDesktopCapability implements DesktopCapability {
  const UnsupportedDesktopCapability();

  @override
  Future<void> prepareWindow() async {}

  @override
  Future<void> setWindowTitle(String title) async {}

  @override
  Future<void> showTray() async {}

  @override
  Future<void> notify({required String title, required String body}) async {}

  @override
  void addRestoreListener(void Function() listener) {}

  @override
  void removeRestoreListener(void Function() listener) {}

  @override
  void dispose() {}
}
