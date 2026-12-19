import 'package:teacher_time_manager/core/app_identity.dart';
import 'package:flutter/material.dart';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:teacher_time_manager/mobile/mobile_app.dart';
import 'package:teacher_time_manager/mobile/mobile_runtime.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';

import 'package:teacher_time_manager/app/app.dart';
import 'package:teacher_time_manager/core/platform/window_manager_capability.dart';

Future<void> main() async {
  // Acknowledge executable loading before database migrations run. Rollback
  // after this point must consider schema compatibility, not just binaries.
  if (Platform.isWindows) {
    final ack = Platform.environment['TTM_UPDATE_ACK'];
    final local = Platform.environment['LOCALAPPDATA'];
    if (ack != null &&
        local != null &&
        p.isWithin(
            p.join(local, frameworkUpdatesFolder), p.normalize(ack)) &&
        p.basename(ack) == 'boot-ok') {
      try {
        File(ack).writeAsStringSync('loaded', flush: true);
      } catch (_) {}
    }
  }
  WidgetsFlutterBinding.ensureInitialized();
  await applyWorkaroundToOpenSqlite3OnOldAndroidVersions();
  if (Platform.isAndroid) {
    try {
      await initializeMobileRuntime();
    } catch (error, stack) {
      mobileBackgroundError = '系统提醒初始化失败，请重新打开应用或检查系统权限';
      FlutterError.reportError(
          FlutterErrorDetails(exception: error, stack: stack));
    }
    runApp(const MobileApp());
    return;
  }
  final desktop = await createDesktopCapability();
  await desktop.setWindowTitle('时间工作台');
  runApp(TeacherTimeApp(desktop: desktop));
}

