import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_time_manager/app/connection_startup.dart';

void main() {
  testWidgets('eight second wait offers choices without cancelling the request',
      (tester) async {
    var retries = 0, offline = false;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ConnectionStartup(
                onRetry: () => retries++, onOffline: () => offline = true))));
    expect(find.text('重新连接'), findsNothing);
    await tester.pump(const Duration(seconds: 7));
    expect(find.text('离线进入（仅查看）'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('重新连接'));
    expect(retries, 1);
    await tester.tap(find.text('离线进入（仅查看）'));
    expect(offline, isTrue);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('failure offers immediate recovery and network help',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ConnectionStartup(
                error: '无法连接（错误代码：CLOUD_NETWORK）', onRetry: () {}))));
    expect(find.text('重新连接'), findsOneWidget);
    expect(find.text('离线进入（仅查看）'), findsNothing);
    await tester.tap(find.text('检查网络'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Wi-Fi'), findsOneWidget);
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('reconnection progress window is dismissible', (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => Scaffold(
                body: TextButton(
                    onPressed: () => showDialog<void>(
                        context: context,
                        builder: (_) => Dialog(
                            child: ConnectionStartup(
                                compact: true, onRetry: () {}))),
                    child: const Text('连接'))))));
    await tester.tap(find.text('连接'));
    await tester.pump();
    await tester.tap(find.text('关闭窗口'));
    await tester.pumpAndSettle();
    expect(find.text('正在重新连接'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('idle refresh icon schedules no endless animation',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: ConnectionRefreshIcon(offline: false, busy: false))));
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(const SizedBox());
  });
}
