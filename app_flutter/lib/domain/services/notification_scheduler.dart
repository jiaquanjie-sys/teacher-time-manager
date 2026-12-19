import 'dart:async';

import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/platform/desktop_capability.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/domain/services/notification_service.dart';

/// 60s tick：重建未来 48h 任务并发送到期系统通知（N-041 过期 5 分钟标 failed）。
class NotificationScheduler {
  NotificationScheduler({
    required this.service,
    required this.settings,
    required this.desktop,
    this.clock = const SystemAppClock(),
    this.tick = const Duration(seconds: 60),
  });

  final NotificationService service;
  final UserSettingsRepository settings;
  final DesktopCapability desktop;
  final AppClock clock;
  final Duration tick;

  static const window = Duration(hours: 48);
  static const rebuildEvery = Duration(minutes: 15);
  static const expiredGrace = Duration(minutes: 5);

  Timer? _timer;
  DateTime? _lastRebuild;
  var _ticking = false;
  int _generation = 0;

  bool get isRunning => _timer != null;

  void start() {
    if (_timer != null) return;
    _timer = Timer.periodic(tick, (_) => runTick());
    unawaited(runTick(forceRebuild: true));
  }

  void stop() {
    _generation++;
    _timer?.cancel();
    _timer = null;
  }

  Future<void> runTick({bool forceRebuild = false}) async {
    if (_ticking) return;
    _ticking = true;
    final generation = _generation;
    try {
      final now = clock.now();
      final prefs = settings.getPreferences();
      if (prefs.enableNotifications &&
          (forceRebuild ||
              _lastRebuild == null ||
              now.difference(_lastRebuild!) >= rebuildEvery)) {
        service.scheduleJobs(
          from: now,
          to: now.add(window),
          now: now,
        );
        _lastRebuild = now;
      }
      if (!prefs.enableNotifications || service.mute.isGloballyMuted(now)) {
        return;
      }
      for (final job in service.duePendingJobs(now)) {
        final fireAt = DateTime.tryParse(job.fireAt);
        if (fireAt == null) continue;
        final late = now.difference(fireAt.toLocal());
        if (late > expiredGrace) {
          service.jobs.markJobFailed(job.id);
          continue;
        }
        if (!now.isBefore(fireAt.toLocal())) {
          await desktop.notify(
            title: job.payload.title,
            body: job.payload.body,
          );
          if (generation != _generation) return;
          service.jobs.markJobSent(job.id, now.toUtc().toIso8601String());
        }
      }
    } finally {
      _ticking = false;
    }
  }
}
