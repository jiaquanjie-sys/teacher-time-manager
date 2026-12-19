import '../app_identity.dart';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Host OS used by [AppPaths]. Platform branches stay in `core/`.
enum HostPlatform {
  windows,
  macos,
  other;

  static HostPlatform get current {
    if (Platform.isWindows) return HostPlatform.windows;
    if (Platform.isMacOS) return HostPlatform.macos;
    return HostPlatform.other;
  }
}

/// Single source of truth for the on-disk data directory.
///
/// Win/Mac 行为差异：
/// - Windows：`{Documents}/TeacherTimeManager/`，与旧 Tauri `resolve_data_dir()` 一致。
/// - macOS：默认 `{ApplicationSupport}/TeacherTimeManager/`；
///   若 `{Documents}/TeacherTimeManager/data.db` 已存在（从 Windows 拷贝），则优先用 Documents。
abstract class AppPaths {
  Future<Directory> dataDir();
  Future<File> dbFile();
  Future<Directory> logDir();
  Future<File> logFile();

  /// 与旧 Tauri `license-store.json` 同路径（Win: Documents/TeacherTimeManager/）。
  Future<File> licenseStoreFile();

  /// 课反馈教材库（旧版 localStorage 的桌面等价文件）。
  Future<File> curriculumStateFile();
}

class DesktopAppPaths implements AppPaths {
  DesktopAppPaths({
    required this.documentsDir,
    required this.applicationSupportDir,
    HostPlatform? platform,
  }) : platform = platform ?? HostPlatform.current;

  /// User Documents folder (Windows Known Folder / macOS NSDocumentDirectory).
  final Directory documentsDir;

  /// Application Support *root* (e.g. `~/Library/Application Support`), not app-id subdir.
  final Directory applicationSupportDir;

  final HostPlatform platform;

  static const folderName = frameworkDataFolder;
  static const dbFileName = 'data.db';

  @override
  Future<Directory> dataDir() async {
    switch (platform) {
      case HostPlatform.windows:
      case HostPlatform.other:
        return Directory(p.join(documentsDir.path, folderName));
      case HostPlatform.macos:
        final copiedDb = File(
          p.join(documentsDir.path, folderName, dbFileName),
        );
        if (await copiedDb.exists()) {
          return Directory(p.join(documentsDir.path, folderName));
        }
        return Directory(p.join(applicationSupportDir.path, folderName));
    }
  }

  @override
  Future<File> dbFile() async {
    final dir = await dataDir();
    return File(p.join(dir.path, dbFileName));
  }

  @override
  Future<Directory> logDir() async {
    final dir = await dataDir();
    return Directory(p.join(dir.path, 'logs'));
  }

  @override
  Future<File> logFile() async {
    final dir = await logDir();
    return File(p.join(dir.path, 'app.log'));
  }

  @override
  Future<File> licenseStoreFile() async {
    final dir = await dataDir();
    return File(p.join(dir.path, 'license-store.json'));
  }

  @override
  Future<File> curriculumStateFile() async {
    final dir = await dataDir();
    return File(p.join(dir.path, 'lesson-feedback-curriculum.json'));
  }
}

