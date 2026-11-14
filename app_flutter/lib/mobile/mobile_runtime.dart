import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:workmanager/workmanager.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';
import 'mobile_store.dart';
import 'mobile_notifications.dart';

const _syncName = 'ttm.mobile.sync';
String mobilePushState = '未配置即时推送，使用后台同步';
String? mobileBackgroundError;
bool _firebaseReady = false;

@pragma('vm:entry-point')
void mobileWorkerDispatcher() {
  Workmanager().executeTask((task, input) async {
    WidgetsFlutterBinding.ensureInitialized();
    await applyWorkaroundToOpenSqlite3OnOldAndroidVersions();
    try {
      await MobileStore.sync(background: true);
      return true;
    } catch (_) {
      return false;
    }
  });
}

@pragma('vm:entry-point')
Future<void> mobilePushBackground(RemoteMessage message) async {
  WidgetsFlutterBinding.ensureInitialized();
  await applyWorkaroundToOpenSqlite3OnOldAndroidVersions();
  if (message.data['type'] != 'snapshot_changed') return;
  // Durable work survives the short push-handler execution window.
  await queueMobileSync();
}

Future<void> queueMobileSync() =>
    Workmanager().registerOneOffTask('ttm.mobile.push-sync', _syncName,
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingWorkPolicy.keep);

Future<void> initializeMobileRuntime() async {
  final n = MobileNotifications();
  await n.initialize();
  try {
    await Workmanager().initialize(mobileWorkerDispatcher);
    await Workmanager().registerPeriodicTask(_syncName, _syncName,
        frequency: const Duration(minutes: 15),
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.keep);
  } catch (_) {
    mobileBackgroundError = '后台同步初始化失败，请在前台刷新';
  }
  final launch = await n.plugin.getNotificationAppLaunchDetails();
  if (launch?.didNotificationLaunchApp == true) {
    mobileOpenEvent.value =
        notificationEventId(launch?.notificationResponse?.payload);
  }
  FirebaseMessaging.onBackgroundMessage(mobilePushBackground);
  // Optional configuration: an ordinary APK runs without a Firebase project.
  const appId = String.fromEnvironment('TTM_FIREBASE_APP_ID');
  const apiKey = String.fromEnvironment('TTM_FIREBASE_API_KEY');
  const sender = String.fromEnvironment('TTM_FIREBASE_SENDER_ID');
  const project = String.fromEnvironment('TTM_FIREBASE_PROJECT_ID');
  if ([appId, apiKey, sender, project].any((s) => s.isEmpty)) return;
  try {
    await Firebase.initializeApp(
        options: const FirebaseOptions(
            apiKey: apiKey,
            appId: appId,
            messagingSenderId: sender,
            projectId: project));
    _firebaseReady = true;
    mobilePushState = '正在连接即时推送';
    FirebaseMessaging.onMessage.listen((message) {
      if (message.data['type'] == 'snapshot_changed') {
        unawaited(queueMobileSync());
      }
    });
    FirebaseMessaging.instance.onTokenRefresh.listen((token) {
      unawaited(MobileStore.registerPush(token).catchError((_) {}));
    });
  } catch (_) {
    mobilePushState = '即时推送不可用，使用后台同步';
  }
}

Future<void> connectMobilePush() async {
  if (!_firebaseReady) return;
  try {
    await FirebaseMessaging.instance.setAutoInitEnabled(true);
    final token = await FirebaseMessaging.instance
        .getToken()
        .timeout(const Duration(seconds: 12));
    if (token == null) {
      mobilePushState = '设备未取得推送标识，使用后台同步';
      return;
    }
    await MobileStore.registerPush(token);
    mobilePushState = await MobileStore.pushStatus();
  } catch (_) {
    mobilePushState = '即时推送连接失败，使用后台同步';
  }
}

Future<void> disconnectMobilePush() async {
  if (!_firebaseReady) return;
  try {
    await FirebaseMessaging.instance.setAutoInitEnabled(false);
    await FirebaseMessaging.instance
        .deleteToken()
        .timeout(const Duration(seconds: 8));
  } catch (_) {}
}
