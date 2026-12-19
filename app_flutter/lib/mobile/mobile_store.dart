import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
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
import '../data/repositories/agenda_repository.dart';
import 'mobile_calendar.dart';
import 'mobile_projection.dart';
import '../domain/services/data_pack_service.dart';
import 'mobile_event.dart';
import 'mobile_notifications.dart';
import 'mobile_widget.dart';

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
      this.changes = true,
      this.mode = 'week',
      this.filter = 'all',
      this.hidePay = false,
      this.startMinute = 8 * 60,
      this.endMinute = 22 * 60,
      this.semesterName = '',
      this.week1Start = '',
      this.totalWeeks = 0,
      this.coverageStart = '',
      this.coverageEnd = '',
      this.widgets = const []});
  final List<MobileEvent> events;
  final int revision, lead, startMinute, endMinute, totalWeeks;
  final String synced, mode, filter, semesterName, week1Start, coverageStart, coverageEnd;
  final bool reminders, changes, hidePay;
  final List<WidgetConfig> widgets;

  MobileSnapshot copyWith(
          {List<MobileEvent>? events,
          int? revision,
          String? synced,
          int? lead,
          bool? reminders,
          bool? changes,
          String? mode,
          String? filter,
          bool? hidePay,
          int? startMinute,
          int? endMinute,
          String? semesterName,
          String? week1Start,
          int? totalWeeks,
          String? coverageStart,
          String? coverageEnd,
          List<WidgetConfig>? widgets}) =>
      MobileSnapshot(
          events: events ?? this.events,
          revision: revision ?? this.revision,
          synced: synced ?? this.synced,
          lead: lead ?? this.lead,
          reminders: reminders ?? this.reminders,
          changes: changes ?? this.changes,
          mode: mode ?? this.mode,
          filter: filter ?? this.filter,
          hidePay: hidePay ?? this.hidePay,
          startMinute: startMinute ?? this.startMinute,
          endMinute: endMinute ?? this.endMinute,
          semesterName: semesterName ?? this.semesterName,
          week1Start: week1Start ?? this.week1Start,
          totalWeeks: totalWeeks ?? this.totalWeeks,
          coverageStart: coverageStart ?? this.coverageStart,
          coverageEnd: coverageEnd ?? this.coverageEnd,
          widgets: widgets ?? this.widgets);

  Map<String, dynamic> toJson() => {
        'events': events.map((e) => e.toJson()).toList(),
        'revision': revision,
        'synced': synced,
        'lead': lead,
        'reminders': reminders,
        'changes': changes,
        'mode': mode,
        'filter': filter,
        'hidePay': hidePay,
        'startMinute': startMinute,
        'endMinute': endMinute,
        'semesterName': semesterName,
        'week1Start': week1Start,
        'totalWeeks': totalWeeks,
        'coverageStart': coverageStart,
        'coverageEnd': coverageEnd,
        'widgets': widgets.map((item) => item.toJson()).toList(),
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
          changes: j['changes'] != false,
          mode: j['mode'] == 'day' ? 'day' : 'week',
          filter: j['filter'] as String? ?? 'all',
          hidePay: j['hidePay'] == true,
          startMinute: (j['startMinute'] as num?)?.toInt() ?? 8 * 60,
          endMinute: (j['endMinute'] as num?)?.toInt() ?? 22 * 60,
          semesterName: j['semesterName'] as String? ?? '',
          week1Start: j['week1Start'] as String? ?? '',
          totalWeeks: (j['totalWeeks'] as num?)?.toInt() ?? 0,
          coverageStart: j['coverageStart'] as String? ?? '',
          coverageEnd: j['coverageEnd'] as String? ?? '',
          widgets: [
            for (final item in j['widgets'] as List? ?? [])
              WidgetConfig.fromJson(Map<String, dynamic>.from(item as Map))
          ]);

  Map<String, dynamic> widgetDocument({DateTime? now}) => agendaWidgetDocument(
      signedIn: true,
      synced: synced,
      coverageStart: coverageStart,
      coverageEnd: coverageEnd,
      events: events,
      configs: widgets,
      now: now ?? DateTime.now());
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
        await n.publish(_signedOutDocument());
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
          final span = _projectionSpan(now, old);
          final sorted =
              projectMobileEvents(db, now, from: span.start, to: span.end);
          final semester = AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db)).activeSemester();
          final view = old.copyWith(
              events: sorted,
              revision: revision,
              synced: remote != null ? now.toUtc().toIso8601String() : old.synced,
              semesterName: semester?.name ?? '',
              week1Start: semester?.week1StartDate ?? '',
              totalWeeks: semester?.totalTeachingWeeks ?? 0,
              coverageStart: _isoDate(span.start),
              coverageEnd: _isoDate(span.end));
          write(dir, view);
          await n.reconcile(sorted, view.lead, view.reminders);
          await n.publish(view.widgetDocument(now: now));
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
            old.copyWith(lead: lead, reminders: reminders, changes: changes));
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
        await n.publish(_signedOutDocument());
      });

  static Future<MobileSnapshot> saveView(MobileSnapshot view) =>
      locked((root) async {
        final s = await session();
        if (s == null) return const MobileSnapshot();
        final dir = accountDir(root, s);
        write(dir, view);
        final n = MobileNotifications();
        await n.initialize();
        await n.publish(view.widgetDocument());
        return view;
      });

  /// Opens the local snapshot database and fills a date span that is not in
  /// the default nine-week cache. Does not change reminder windows.
  static Future<MobileSnapshot> ensureRange(DateTime from, DateTime to) =>
      locked((root) async {
        final s = await session();
        if (s == null) return const MobileSnapshot();
        final dir = accountDir(root, s), old = read(dir);
        if (!File('${dir.path}/data.db').existsSync()) {
          throw StateError('尚未缓存');
        }
        final result = await DatabaseBootstrap(
                paths: AccountPaths(dir),
                migrationSource: AssetMigrationSource(rootBundle))
            .run();
        if (result is! Ok<BootstrapSuccess>) throw StateError('手机本地资料库无法打开');
        final db = result.value.database;
        try {
          final start = dateOnly(from);
          final end = dateOnly(to);
          final projected = projectMobileEvents(db, DateTime.now(),
              from: start, to: end);
          final endExclusive = end.add(const Duration(days: 1));
          final kept = old.events.where((event) =>
              event.start.isBefore(start) || !event.start.isBefore(endExclusive));
          final merged = [...kept, ...projected]
            ..sort((a, b) => a.start.compareTo(b.start));
          final view = old.copyWith(
              events: merged,
              coverageStart: _earlier(old.coverageStart, _isoDate(start)),
              coverageEnd: _later(old.coverageEnd, _isoDate(end)));
          write(dir, view);
          final n = MobileNotifications();
          await n.initialize();
          await n.publish(view.widgetDocument());
          return view;
        } finally {
          db.dispose();
        }
      });
}

Map<String, dynamic> _signedOutDocument() => agendaWidgetDocument(
    signedIn: false,
    synced: '',
    coverageStart: '',
    coverageEnd: '',
    events: const [],
    configs: const [],
    now: DateTime.now());

({DateTime start, DateTime end}) _projectionSpan(DateTime now, MobileSnapshot old) {
  final today = DateTime(now.year, now.month, now.day);
  final defaultStart = mondayOf(today);
  final defaultEnd = defaultStart.add(const Duration(days: 62));
  var start = defaultStart;
  var end = defaultEnd;
  final savedStart = _parseDate(old.coverageStart);
  final savedEnd = _parseDate(old.coverageEnd);
  if (savedStart != null && savedStart.isBefore(start)) start = savedStart;
  if (savedEnd != null && savedEnd.isAfter(end)) end = savedEnd;
  final capStart = today.subtract(const Duration(days: 120));
  final capEnd = today.add(const Duration(days: 210));
  if (start.isBefore(capStart)) start = mondayOf(capStart);
  if (end.isAfter(capEnd)) end = capEnd;
  return (start: start, end: end);
}

DateTime? _parseDate(String raw) {
  if (raw.isEmpty) return null;
  final parsed = DateTime.tryParse(raw.length == 10 ? '${raw}T00:00:00' : raw);
  return parsed == null ? null : dateOnly(parsed);
}

String _isoDate(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

String _earlier(String left, String right) {
  final a = _parseDate(left);
  final b = _parseDate(right);
  if (a == null) return right;
  if (b == null) return left;
  return a.isBefore(b) ? _isoDate(a) : _isoDate(b);
}

String _later(String left, String right) {
  final a = _parseDate(left);
  final b = _parseDate(right);
  if (a == null) return right;
  if (b == null) return left;
  return a.isAfter(b) ? _isoDate(a) : _isoDate(b);
}
