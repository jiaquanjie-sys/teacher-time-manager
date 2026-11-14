import 'package:flutter/material.dart';

import 'package:teacher_time_manager/domain/models/appearance.dart';
import 'package:teacher_time_manager/domain/services/appearance_controller.dart';

class AppearanceScope extends InheritedWidget {
  const AppearanceScope({
    super.key,
    required this.controller,
    required super.child,
  });

  final AppearanceController controller;

  static AppearanceController of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppearanceScope>();
    if (scope == null) {
      throw StateError('AppearanceScope missing');
    }
    return scope.controller;
  }

  static AppearanceController? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<AppearanceScope>()?.controller;
  }

  static ResolvedAppearance resolvedOf(BuildContext context) {
    return maybeOf(context)?.resolved ??
        resolveAppearance(
          styleId: appearanceStyleDefault,
          skin: AppearanceSkin.empty,
          dataDir: '',
        );
  }

  @override
  bool updateShouldNotify(AppearanceScope oldWidget) =>
      controller != oldWidget.controller;
}
