import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:teacher_time_manager/mobile/mobile_event.dart';
import 'package:teacher_time_manager/mobile/mobile_notifications.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
      'sync preserves Android delayed alarms, but cancels deleted and completed tasks',
      () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    const channel = MethodChannel('dexterous.com/flutter/local_notifications');
    final pending = <Map<String, dynamic>>[], cancelled = <int>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'initialize') return true;
      if (call.method == 'pendingNotificationRequests') return pending;
      if (call.method == 'canScheduleExactNotifications') return false;
      if (call.method == 'zonedSchedule') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        pending.removeWhere((p) => p['id'] == args['id']);
        pending.add({
          'id': args['id'],
          'title': args['title'],
          'body': args['body'],
          'payload': args['payload']
        });
      }
      if (call.method == 'cancel') {
        final id = (call.arguments as Map)['id'] as int;
        cancelled.add(id);
        pending.removeWhere((p) => p['id'] == id);
      }
      return null;
    });
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });
    final now = DateTime.now().add(const Duration(hours: 1));
    final task = MobileEvent(
        id: 'task',
        title: '备课',
        start: now.add(const Duration(minutes: 10)),
        end: now.add(const Duration(hours: 1)),
        category: '任务');
    final n = MobileNotifications();
    await n.initialize();
    await n.reconcile([task], 5, true, at: now);
    expect(pending.length, 1);
    expect(notificationEventId(pending.single['payload'] as String), task.id);
    await n.reconcile([task], 5, true, at: now.add(const Duration(minutes: 6)));
    expect(cancelled, isEmpty,
        reason: 'Android has not delivered its ordinary alarm yet');
    await n.reconcile([], 5, true, at: now.add(const Duration(minutes: 6)));
    expect(cancelled, [task.notificationId]);
    await n.reconcile([task], 5, true, at: now);
    await n.reconcile([
      MobileEvent(
          id: task.id,
          title: task.title,
          start: task.start,
          end: task.end,
          category: task.category,
          completed: true)
    ], 5, true, at: now);
    expect(pending, isEmpty);
  });
}
