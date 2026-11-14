import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'package:teacher_time_manager/core/platform/desktop_capability.dart';

/// Forces a frame after minimize / occlusion / focus restore.
/// Flutter Desktop 不走 WebView；此处只补一帧，避免 GPU 表面休眠后不刷新。
class AppSurfaceLifecycle extends StatefulWidget {
  const AppSurfaceLifecycle({
    super.key,
    required this.child,
    this.capability,
  });

  final Widget child;
  final DesktopCapability? capability;

  @override
  State<AppSurfaceLifecycle> createState() => _AppSurfaceLifecycleState();
}

class _AppSurfaceLifecycleState extends State<AppSurfaceLifecycle>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.capability?.addRestoreListener(_onRestore);
  }

  @override
  void didUpdateWidget(AppSurfaceLifecycle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.capability != widget.capability) {
      oldWidget.capability?.removeRestoreListener(_onRestore);
      widget.capability?.addRestoreListener(_onRestore);
    }
  }

  @override
  void dispose() {
    widget.capability?.removeRestoreListener(_onRestore);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.inactive) {
      if (state == AppLifecycleState.resumed) {
        _onRestore();
      }
    }
  }

  void _onRestore() {
    if (!mounted) return;
    setState(() {});
    SchedulerBinding.instance.ensureVisualUpdate();
    SchedulerBinding.instance.scheduleWarmUpFrame();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(child: widget.child);
  }
}
