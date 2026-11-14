import 'package:teacher_time_manager/core/result/user_error.dart';
import 'package:flutter/material.dart';
import 'package:sqlite3/sqlite3.dart' hide Row;

import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/platform/desktop_capability.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/domain/models/notification.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/notification_scheduler.dart';
import 'package:teacher_time_manager/domain/services/notification_service.dart';

class NotificationsPage extends StatefulWidget {
  const NotificationsPage({
    super.key,
    required this.database,
    required this.scheduler,
    required this.service,
    this.clock = const SystemAppClock(),
    this.desktop = const UnsupportedDesktopCapability(),
  });

  final Database database;
  final NotificationScheduler scheduler;
  final NotificationService service;
  final AppClock clock;
  final DesktopCapability desktop;

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  var _loading = true;
  var _rebuilding = false;
  String? _error;
  String _toast = '';
  var _enableNotifications = true;
  var _reminderMinutes = 30;
  List<NotificationJob> _jobs = const [];

  NotificationService get _service => widget.service;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final prefs = UserSettingsRepository(widget.database).getPreferences();
      final now = widget.clock.now();
      final jobs = _service.listVisibleJobs(
        from: now,
        to: now.add(const Duration(hours: 48)),
      );
      if (!mounted) return;
      setState(() {
        _enableNotifications = prefs.enableNotifications;
        _reminderMinutes = prefs.defaultReminderMinutes;
        _jobs = jobs;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = userErrorMessage(error);
      });
    }
  }

  Future<void> _rebuild() async {
    if (!_enableNotifications) {
      setState(() => _error = '已在设置中关闭通知，无法重建任务');
      return;
    }
    setState(() {
      _rebuilding = true;
      _error = null;
      _toast = '';
    });
    try {
      final now = widget.clock.now();
      _service.scheduleJobs(
        from: now,
        to: now.add(const Duration(hours: 48)),
        now: now,
      );
      await widget.scheduler.runTick(forceRebuild: true);
      _toast = '已重建未来 48 小时提醒任务';
      await _reload();
    } catch (error) {
      setState(() {
        _error = userErrorMessage(error);
      });
    } finally {
      if (mounted) setState(() => _rebuilding = false);
    }
  }

  Future<void> _sendTest() async {
    await widget.desktop.notify(
      title: '测试通知',
      body: 'Teacher Time Manager 提醒功能正常（此条不计入历史）',
    );
    setState(() => _toast = '已发送测试通知（不计入历史）');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final now = widget.clock.now();
    final muted = _service.mute.isGloballyMuted(now);
    final muteUntil = _service.mute.muteExpiresAt(now);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('提醒', style: theme.textTheme.headlineSmall),
          Text(
            '课前提醒与任务队列（未来 48 小时）',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          if (_error != null)
            _Banner(text: _error!, color: const Color(0xFFFEE2E2)),
          if (_toast.isNotEmpty)
            _Banner(text: _toast, color: const Color(0xFFDCFCE7)),
          if (_loading)
            const Expanded(child: Center(child: CircularProgressIndicator()))
          else
            Expanded(
              child: ListView(
                children: [
                  if (!_enableNotifications)
                    const Card(
                      color: Color(0xFFFEF3C7),
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('已在设置中关闭「启用通知」，不会创建或发送课前提醒。'),
                      ),
                    ),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('调度状态', style: theme.textTheme.titleMedium),
                          const SizedBox(height: 8),
                          Text(
                            '调度器：${widget.scheduler.isRunning ? '运行中（60 秒 tick）' : '未运行'}',
                          ),
                          Text('默认提前：$_reminderMinutes 分钟'),
                          Text(
                            muted && muteUntil != null
                                ? '全部静音至 ${muteUntil.toLocal()}'
                                : '全部静音：未开启',
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              FilledButton(
                                onPressed: _rebuilding || !_enableNotifications
                                    ? null
                                    : _rebuild,
                                child: Text(_rebuilding ? '重建中…' : '立即重建任务'),
                              ),
                              OutlinedButton(
                                onPressed: muted
                                    ? null
                                    : () {
                                        _service.mute.muteAllFor24Hours(
                                          widget.clock.now(),
                                        );
                                        setState(
                                          () => _toast = '已全部静音 24 小时（重启应用后失效）',
                                        );
                                      },
                                child: const Text('全部静音 24h'),
                              ),
                              OutlinedButton(
                                onPressed: _sendTest,
                                child: const Text('发送测试通知'),
                              ),
                              OutlinedButton(
                                onPressed: _reload,
                                child: const Text('刷新列表'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('提醒任务', style: theme.textTheme.titleMedium),
                          const SizedBox(height: 8),
                          if (_jobs.isEmpty)
                            const Text(
                              '未来 48 小时内暂无 pending / sent 任务。请先在课表录入课程，或点击「立即重建任务」。',
                            )
                          else
                            for (final job in _jobs)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  job.payload.body.split(' · ').first,
                                ),
                                subtitle: Text(job.payload.body),
                                trailing: Text(
                                  '${_statusLabel(job.status)}\n${_formatFire(job.fireAt)}',
                                  textAlign: TextAlign.right,
                                ),
                              ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  String _statusLabel(String status) {
    return switch (status) {
      'pending' => '待发送',
      'sent' => '已发送',
      'cancelled' => '已取消',
      'failed' => '失败',
      _ => status,
    };
  }

  String _formatFire(String iso) {
    final date = DateTime.tryParse(iso);
    if (date == null) return iso;
    final local = date.toLocal();
    return '${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')} ${formatHm(local)}';
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: color,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text(text),
        ),
      ),
    );
  }
}
