import 'workspace_access.dart';
import 'package:flutter/material.dart';

import 'package:teacher_time_manager/core/platform/desktop_capability.dart';
import 'package:teacher_time_manager/domain/services/curriculum_service.dart';
import 'package:teacher_time_manager/domain/services/license_service.dart';
import 'package:teacher_time_manager/domain/services/notification_scheduler.dart';
import 'package:teacher_time_manager/domain/services/notification_service.dart';

class AppServicesScope extends InheritedWidget {
  const AppServicesScope({
    super.key,
    required this.license,
    required this.access,
    required this.onWriteDenied,
    required this.curriculum,
    required this.notifications,
    required this.scheduler,
    required this.desktop,
    required super.child,
  });

  final LicenseService license;
  final WorkspaceAccess access;
  final Future<bool> Function(BuildContext)? onWriteDenied;
  final CurriculumService curriculum;
  final NotificationService notifications;
  final NotificationScheduler scheduler;
  final DesktopCapability desktop;

  static AppServicesScope of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppServicesScope>();
    if (scope == null) {
      throw StateError('AppServicesScope missing');
    }
    return scope;
  }

  static AppServicesScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<AppServicesScope>();
  }

  @override
  bool updateShouldNotify(AppServicesScope oldWidget) =>
      access != oldWidget.access || onWriteDenied != oldWidget.onWriteDenied || license != oldWidget.license ||
      curriculum != oldWidget.curriculum ||
      notifications != oldWidget.notifications;
}
