import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';

/// Shared startup and reconnect surface. Hiding it never cancels a request.
class ConnectionStartup extends StatefulWidget {
  const ConnectionStartup(
      {super.key,
      required this.onRetry,
      this.onOffline,
      this.onBack,
      this.completionMessage,
      this.retryEnabled = true,
      this.error,
      this.compact = false,
      this.finished = false});
  final VoidCallback onRetry;
  final VoidCallback? onOffline;
  final VoidCallback? onBack;
  final String? completionMessage;
  final bool retryEnabled;
  final String? error;
  final bool compact, finished;
  @override
  State<ConnectionStartup> createState() => _ConnectionStartupState();
}

class _ConnectionStartupState extends State<ConnectionStartup> {
  Timer? timer;
  bool timedOut = false;
  @override
  void initState() {
    super.initState();
    timer = Timer(const Duration(seconds: 8), () {
      if (mounted) setState(() => timedOut = true);
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final inherited = Theme.of(context);
    final theme = inherited.copyWith(
        colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF426E8B),
            brightness: inherited.brightness));
    final choices = timedOut || widget.error != null;
    return Theme(
        data: theme,
        child: Material(
          color: theme.colorScheme.surface,
          child: Center(
              child: SingleChildScrollView(
                  child: Padding(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 450),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  TweenAnimationBuilder<double>(
                      tween: Tween(begin: .92, end: 1),
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 500),
                      builder: (_, value, child) => Opacity(
                          opacity: ((value - .92) / .08).clamp(0, 1),
                          child: Transform.scale(scale: value, child: child)),
                      child: Container(
                          width: 72,
                          height: 72,
                          decoration: BoxDecoration(
                              color: theme.colorScheme.secondaryContainer,
                              borderRadius: BorderRadius.circular(22)),
                          child: Icon(
                              widget.compact ? Icons.sync : Icons.access_time,
                              size: 34,
                              color: theme.colorScheme.onSecondaryContainer))),
                  const SizedBox(height: 22),
                  TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 650),
                      builder: (_, value, child) => Opacity(
                          opacity: value,
                          child: Transform.translate(
                              offset: Offset(0, 6 * (1 - value)),
                              child: child)),
                      child: Text(
                          widget.compact
                              ? (widget.finished ? '连接处理完成' : '正在重新连接')
                              : '时间工作台',
                          style: theme.textTheme.headlineSmall)),
                  const SizedBox(height: 12),
                  if (widget.finished)
                    Text(widget.completionMessage ??
                        '请查看顶部连接状态；若需登录或处理冲突，请按提示操作。')
                  else if (!choices) ...[
                    const Text('正在连接并校验资料，请稍候'),
                    const SizedBox(height: 22),
                    const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2)),
                  ] else ...[
                    Text(widget.error ?? '连接时间比平时长一些'),
                    const SizedBox(height: 18),
                    Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        alignment: WrapAlignment.center,
                        children: [
                          FilledButton(
                              onPressed:
                                  widget.retryEnabled ? widget.onRetry : null,
                              child:
                                  Text(widget.retryEnabled ? '重新连接' : '正在连接…')),
                          if (widget.onOffline != null)
                            OutlinedButton(
                                onPressed: widget.onOffline,
                                child: const Text('离线进入（仅查看）')),
                          TextButton(
                              onPressed: () => showDialog<void>(
                                  context: context,
                                  builder: (context) => AlertDialog(
                                          title: const Text('检查网络'),
                                          content: const Text(
                                              '请确认 Wi-Fi 或网线已连接，尝试打开网页，并检查代理设置。若网络正常，服务器可能暂时不可用。\n\n仍无法连接时，可关闭软件后重新打开。'),
                                          actions: [
                                            TextButton(
                                                onPressed: () =>
                                                    Navigator.pop(context),
                                                child: const Text('知道了'))
                                          ])),
                              child: const Text('检查网络')),
                          if (!widget.compact && Platform.isWindows)
                            TextButton(
                                onPressed: () async {
                                  try {
                                    await Process.start(
                                        Platform.resolvedExecutable, const [],
                                        mode: ProcessStartMode.detached,
                                        workingDirectory:
                                            File(Platform.resolvedExecutable)
                                                .parent
                                                .path);
                                    exit(0);
                                  } catch (_) {
                                    if (context.mounted)
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(const SnackBar(
                                              content: Text(
                                                  '无法自动重启，请关闭后重新打开（错误代码：APP_RESTART）')));
                                  }
                                },
                                child: const Text('重启软件')),
                        ]),
                  ],
                  if (widget.onBack != null && choices)
                    TextButton(
                        onPressed: widget.onBack, child: const Text('返回登录')),
                  if (widget.compact) ...[
                    const SizedBox(height: 20),
                    const Text('关闭窗口后仍会在后台继续连接。'),
                    TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('关闭窗口'))
                  ],
                ])),
          ))),
        ));
  }
}

class ConnectionRefreshIcon extends StatefulWidget {
  const ConnectionRefreshIcon(
      {super.key, required this.offline, required this.busy});
  final bool offline, busy;
  @override
  State<ConnectionRefreshIcon> createState() => _ConnectionRefreshIconState();
}

class _ConnectionRefreshIconState extends State<ConnectionRefreshIcon>
    with SingleTickerProviderStateMixin {
  late final controller =
      AnimationController(vsync: this, duration: const Duration(seconds: 2));
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    updateAnimation();
  }

  @override
  void didUpdateWidget(ConnectionRefreshIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    updateAnimation();
  }

  void updateAnimation() {
    if ((widget.offline || widget.busy) &&
        !MediaQuery.disableAnimationsOf(context)) {
      if (!controller.isAnimating) controller.repeat();
    } else {
      controller.stop();
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: controller,
      builder: (_, __) {
        final reduced = MediaQuery.disableAnimationsOf(context);
        return Stack(clipBehavior: Clip.none, children: [
          Transform.rotate(
              angle: widget.busy && !reduced ? controller.value * 6.283 : 0,
              child: const Icon(Icons.refresh)),
          if (widget.offline)
            Positioned(
                right: -2,
                top: -2,
                child: Opacity(
                    opacity: reduced
                        ? 1
                        : .4 + .6 * (2 * controller.value - 1).abs(),
                    child: Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.primary,
                            shape: BoxShape.circle)))),
        ]);
      });
}
