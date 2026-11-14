import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'mobile_lock.dart';
import '../core/paths/account_paths.dart';
import '../core/result/result.dart';
import '../data/db/bootstrap.dart';
import '../data/db/migration_source.dart';
import '../data/remote/cloud_client.dart';
import 'mobile_projection.dart';
import '../domain/services/data_pack_service.dart';
import 'mobile_event.dart';
import 'mobile_notifications.dart';

const mobileCloudAddress = String.fromEnvironment('TTM_CLOUD_URL');
const _storage = FlutterSecureStorage();
const _sessionKey = 'ttm.mobile.session';

class MobileSnapshot {
  const MobileSnapshot(
      {this.events = const [],
      this.revision = 0,
      this.synced = '',
      this.lead = 10,
      this.reminders = true,
      this.changes = true});
  final List<MobileEvent> events;
  final int revision, lead;
  final String synced;
  final bool reminders, changes;
  Map<String, dynamic> toJson() => {
        'events': events.map((e) => e.toJson()).toList(),
        'revision': revision,
        'synced': synced,
        'lead': lead,
        'reminders': reminders,
        'changes': changes
      };
  factory MobileSnapshot.fromJson(Map<String, dynamic> j) => MobileSnapshot(
          events: [
            for (final e in j['events'] as List? ?? [])
              MobileEvent.fromJson(Map<String, dynamic>.from(e as Map))
          ],
          revision: j['revision'] as int? ?? 0,
          synced: j['synced'] as String? ?? '',
          lead: j['lead'] as int? ?? 10,
          reminders: j['reminders'] != false,
          changes: j['changes'] != false);
}

/// Foreground and headless workers use the same account-scoped cache. A SQLite
/// transaction coordinates independent engines, including isolates in the same
/// Android process (POSIX file locks alone are process-scoped).
class MobileStore {
  static Future<void> _queue = Future.value();
  static Future<T> locked<T>(Future<T> Function(Directory root) action) {
    final next = _queue.then((_) async {
      final base = await getApplicationSupportDirectory();
      final root = Directory('${base.path}/mobile')
        ..createSync(recursive: true);
      return withMobileLock(root, () => action(root));
    });
    _queue = next.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return next;
  }

  static Future<Map<String, dynamic>?> session() async {
    final raw = await _storage.read(key: _sessionKey);
    if (raw == null) return null;
    final data = jsonDecode(raw) as Map<String, dynamic>;
    if (data['origin'] != mobileCloudAddress) return null;
    return data;
  }

  static Directory accountDir(Directory root, Map<String, dynamic> s) {
    final key = sha256.convert(utf8.encode('${s['origin']}|${s['userId']}'));
    return Directory('${root.path}/$key')..createSync(recursive: true);
  }

  static MobileSnapshot read(Directory dir) {
    final file = File('${dir.path}/view.json');
    return file.existsSync()
        ? MobileSnapshot.fromJson(
            jsonDecode(file.readAsStringSync()) as Map<String, dynamic>)
        : const MobileSnapshot();
  }

  static void write(Directory dir, MobileSnapshot view) {
    final file = File('${dir.path}/view.json.tmp')
      ..writeAsStringSync(jsonEncode(view.toJson()), flush: true);
    file.renameSync('${dir.path}/view.json');
  }

  static Future<MobileSnapshot> cached() => locked((root) async {
        final s = await session();
        return s == null ? const MobileSnapshot() : read(accountDir(root, s));
      });
  static Future<void> login(
          String identifier, String password, bool remember) =>
      locked((root) async {
        if (mobileCloudAddress.isEmpty) throw CloudFailure('安装包缺少正式云端配置');
        final api = CloudClient(mobileCloudAddress);
        final r = await api.request('POST', '/v1/login',
            {'identifier': identifier.trim(), 'password': password});
        if (r['token'] is! String || r['userId'] is! String) {
          throw CloudFailure('登录响应无效');
        }
        final s = {
          'origin': mobileCloudAddress,
          'userId': r['userId'],
          'token': r['token'],
          'identifier': identifier.trim(),
          if (remember) 'password': password
        };
        final n = MobileNotifications();
        await n.initialize();
        await n.plugin.cancelAll();
        await n.widget(const [], '', signedIn: false);
        await _storage.write(key: _sessionKey, value: jsonEncode(s));
      });
  static Future<CloudClient> client(Map<String, dynamic> s) async {
    final api = CloudClient(mobileCloudAddress)..token = s['token'] as String;
    return api;
  }

  static Future<Map<String, dynamic>> request(
      CloudClient api, Map<String, dynamic> s, String method, String path,
      [Map<String, dynamic>? body]) async {
    try {
      return await api.request(method, path, body);
    } on CloudFailure catch (e) {
      if (e.status != 401 || s['password'] is! String) rethrow;
      final auth = CloudClient(mobileCloudAddress);
      final r = await auth.request('POST', '/v1/login',
          {'identifier': s['identifier'], 'password': s['password']});
      if (r['userId'] != s['userId']) throw CloudFailure('账号已变化，请重新登录', 401);
      s['token'] = r['token'];
      api.token = r['token'] as String;
      await _storage.write(key: _sessionKey, value: jsonEncode(s));
      return api.request(method, path, body);
    }
  }

  static Future<MobileSnapshot> sync({bool background = false}) =>
      locked((root) async {
        final s = await session();
        if (s == null) return const MobileSnapshot();
        final dir = accountDir(root, s), old = read(accountDir(root, s));
        final n = MobileNotifications();
        await n.initialize();
        final api = await client(s);
        Map<String, dynamic>? remote;
        Object? failure;
        try {
          Map<String, dynamic>? state;
          try {
            state = await request(api, s, 'GET', '/v1/mobile/state');
          } on CloudFailure catch (e) {
            if (e.status != 404) rethrow;
          }
          remote = state != null &&
                  state['revision'] == old.revision &&
                  old.synced.isNotEmpty
              ? {'revision': old.revision, 'pack': null}
              : await request(api, s, 'GET', '/v1/snapshot');
          final pushToken = await _storage.read(key: 'ttm.mobile.pushToken');
          if (pushToken != null) {
            try {
              await request(
                  api, s, 'POST', '/v1/mobile/push', {'token': pushToken});
            } catch (_) {}
          }
        } catch (e) {
          failure = e;
        }
        final result = await DatabaseBootstrap(
                paths: AccountPaths(dir),
                migrationSource: AssetMigrationSource(rootBundle))
            .run();
        if (result is! Ok<BootstrapSuccess>) throw StateError('手机本地资料库无法打开');
        final db = result.value.database;
        try {
          var revision = old.revision;
          if (remote != null &&
              (remote['revision'] != old.revision || old.synced.isEmpty)) {
            final pack = remote['pack'];
            if (pack != null) {
              final stage = File('${dir.path}/snapshot.json')
                ..writeAsStringSync(jsonEncode(pack));
              try {
                DataPackService(db, dataDir: dir.path)
                    .importFromPath(stage.path, cleanOrphans: false);
              } finally {
                if (stage.existsSync()) stage.deleteSync();
              }
            }
            revision = remote['revision'] as int;
          }
          final now = DateTime.now();
          final sorted = projectMobileEvents(db, now);
          final view = MobileSnapshot(
              events: sorted,
              revision: revision,
              synced:
                  remote != null ? now.toUtc().toIso8601String() : old.synced,
              lead: old.lead,
              reminders: old.reminders,
              changes: old.changes);
          write(dir, view);
          await n.reconcile(sorted, view.lead, view.reminders);
          await n.widget(sorted, view.synced);
          if (background &&
              remote != null &&
              old.synced.isNotEmpty &&
              old.changes &&
              upcomingChanged(old.events, sorted, now)) {
            await n.changed();
          }
          if (failure != null) throw failure;
          return view;
        } finally {
          db.dispose();
        }
      });
  static Future<void> settings(int lead, bool reminders, bool changes) =>
      locked((root) async {
        final s = await session();
        if (s == null) return;
        final dir = accountDir(root, s), old = read(accountDir(root, s));
        write(
            dir,
            MobileSnapshot(
                events: old.events,
                revision: old.revision,
                synced: old.synced,
                lead: lead,
                reminders: reminders,
                changes: changes));
        final n = MobileNotifications();
        await n.initialize();
        await n.reconcile(old.events, lead, reminders);
      });
  static Future<void> registerPush(String token) => locked((root) async {
        final s = await session();
        if (s == null) return;
        final api = await client(s);
        final r =
            await request(api, s, 'POST', '/v1/mobile/push', {'token': token});
        await _storage.write(key: 'ttm.mobile.pushToken', value: token);
        await _storage.write(
            key: 'ttm.mobile.pushStatus',
            value: r['enabled'] == true ? '已连接即时推送' : '服务端尚未启用即时推送');
      });
  static Future<String> pushStatus() async =>
      await _storage.read(key: 'ttm.mobile.pushStatus') ?? '未配置即时推送，使用后台同步';
  static Future<void> logout() => locked((root) async {
        final s = await session();
        if (s != null) {
          final api = await client(s);
          try {
            await api.request('DELETE', '/v1/mobile/push');
            await api.request('POST', '/v1/logout', {});
          } catch (_) {}
        }
        await _storage.delete(key: _sessionKey);
        await _storage.delete(key: 'ttm.mobile.pushStatus');
        await _storage.delete(key: 'ttm.mobile.pushToken');
        final n = MobileNotifications();
        await n.initialize();
        await n.plugin.cancelAll();
        await n.widget(const [], '', signedIn: false);
      });
}
