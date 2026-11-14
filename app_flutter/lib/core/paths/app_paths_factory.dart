import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app_paths.dart';

/// Resolves real OS folders via `path_provider` (windows + macos).
Future<AppPaths> createDefaultAppPaths() async {
  final documents = await getApplicationDocumentsDirectory();
  final supportRoot = _applicationSupportRoot();
  return DesktopAppPaths(
    documentsDir: documents,
    applicationSupportDir: supportRoot,
    platform: HostPlatform.current,
  );
}

Directory _applicationSupportRoot() {
  if (Platform.isMacOS) {
    final home = Platform.environment['HOME'];
    if (home != null && home.isNotEmpty) {
      return Directory(p.join(home, 'Library', 'Application Support'));
    }
  }
  if (Platform.isWindows) {
    final appData = Platform.environment['APPDATA'];
    if (appData != null && appData.isNotEmpty) {
      return Directory(appData);
    }
  }
  return Directory.current;
}
