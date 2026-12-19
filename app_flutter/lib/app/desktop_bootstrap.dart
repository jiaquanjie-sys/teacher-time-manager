import 'package:flutter/material.dart';
import '../core/platform/window_manager_capability.dart';
import 'public_composition.dart';

Future<void> runPublicDesktopWorkspace() async {
  WidgetsFlutterBinding.ensureInitialized();
  final desktop = await createDesktopCapability();
  await desktop.setWindowTitle('时间工作台 · 基础版');
  runApp(PublicFrameworkApp(desktop: desktop));
}
