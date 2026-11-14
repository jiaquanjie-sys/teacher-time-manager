import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:home_widget/home_widget.dart';
import 'package:timezone/timezone.dart' as tz;
import 'mobile_event.dart';

final mobileOpenEvent = ValueNotifier<String?>(null);
String? notificationEventId(String? payload) {
  if (payload == null) return null;
  try {
    return (jsonDecode(payload) as Map)['event'] as String?;
  } catch (_) {
    return payload;
  }
}

class MobileNotifications {
  final plugin = FlutterLocalNotificationsPlugin();
  AndroidFlutterLocalNotificationsPlugin? get android =>
      plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
  Future<void> initialize() async {
    await plugin.initialize(
        settings: const InitializationSettings(
            android: AndroidInitializationSettings('ic_notification')),
        onDidReceiveNotificationResponse: (r) =>
            mobileOpenEvent.value = notificationEventId(r.payload));
  }

  Future<void> permissions({bool exact = false}) async {
    await android?.requestNotificationsPermission();
    if (exact) await android?.requestExactAlarmsPermission();
  }

  static const details = NotificationDetails(
      android: AndroidNotificationDetails('task_reminders', '任务提醒',
          channelDescription: '已同步日程的到时提醒',
          importance: Importance.high,
          priority: Priority.high,
          visibility: NotificationVisibility.private));
  Future<void> reconcile(List<MobileEvent> events, int lead, bool enabled,
      {DateTime? at}) async {
    final now = at ?? DateTime.now();
    final desired =
        enabled ? reminderEvents(events, now, lead) : <MobileEvent>[];
    final pending = await plugin.pendingNotificationRequests();
    final exact = await android?.canScheduleExactNotifications() ?? false;
    String payload(MobileEvent e) => jsonEncode({
          'event': e.id,
          'fireAt':
              e.start.subtract(Duration(minutes: lead)).millisecondsSinceEpoch,
          'title': e.title,
          'location': e.location,
          'category': e.category
        });
    // Ordinary alarms may be delayed by Android. Do not cancel an unchanged,
    // already-due alarm at the next sync before the OS has a chance to fire it.
    final ids = desired.map((e) => e.notificationId).toSet();
    final due = enabled
        ? {
            for (final e in events)
              if (!e.completed &&
                  !e.start.subtract(Duration(minutes: lead)).isAfter(now) &&
                  now.isBefore(e.start
                      .subtract(Duration(minutes: lead))
                      .add(const Duration(minutes: 30))))
                e.notificationId: payload(e)
          }
        : <int, String>{};
    for (final old in pending) {
      if (!ids.contains(old.id) &&
          !(due.containsKey(old.id) && due[old.id] == old.payload)) {
        await plugin.cancel(id: old.id);
      }
    }
    for (final e in desired) {
      // Same IDs replace existing alarms, including changed times and titles.
      await plugin.zonedSchedule(
          id: e.notificationId,
          title: e.title,
          body:
              '${e.start.hour.toString().padLeft(2, '0')}:${e.start.minute.toString().padLeft(2, '0')} ${e.location} · ${e.category}',
          scheduledDate: tz.TZDateTime.from(
              e.start.subtract(Duration(minutes: lead)), tz.UTC),
          notificationDetails: details,
          payload: payload(e),
          androidScheduleMode: exact
              ? AndroidScheduleMode.exactAllowWhileIdle
              : AndroidScheduleMode.inexactAllowWhileIdle);
    }
  }

  Future<void> changed() => plugin.show(
      id: 2147483646,
      title: '日程已更新',
      body: '已同步电脑端的最新安排',
      notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails('schedule_changes', '日程变更',
              channelDescription: '云端日程变更提示',
              visibility: NotificationVisibility.private)));
  Future<void> test() => plugin.show(
      id: 2147483645,
      title: '提醒测试',
      body: '任务通知已可以显示。请再测试锁屏后的定时提醒。',
      notificationDetails: details);
  Future<void> widget(List<MobileEvent> events, String synced,
      {bool signedIn = true}) async {
    await HomeWidget.saveWidgetData<String>(
        'agenda',
        jsonEncode({
          'signedIn': signedIn,
          'synced': synced,
          'events': events.map((e) => e.toJson()).toList()
        }));
    await HomeWidget.updateWidget(androidName: 'AgendaWidgetProvider');
  }
}
