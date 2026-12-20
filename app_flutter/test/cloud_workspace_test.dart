import 'support/pump_salary_workspace.dart';
import 'package:teacher_time_manager/domain/salary_framework/client_payroll.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_compute_coordinator.dart';
import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/official/cloud_workspace.dart';
import 'package:teacher_time_manager/app/shell.dart';
import 'package:teacher_time_manager/app/animated_sidebar.dart';
import 'package:teacher_time_manager/modules/settings/ui/app_update_panel.dart';
import 'package:teacher_time_manager/domain/services/app_update.dart';
import 'package:teacher_time_manager/app/routes.dart';
import 'package:teacher_time_manager/domain/services/cloud_membership.dart';
import 'package:teacher_time_manager/data/db/bootstrap.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/domain/models/data_pack.dart';
import 'package:teacher_time_manager/domain/services/data_pack_service.dart';
import 'package:teacher_time_manager/domain/services/local_snapshot_replace.dart';
import 'package:teacher_time_manager/domain/services/record_sync_store.dart';
import 'package:teacher_time_manager/domain/services/sync_request_budget.dart';
import 'package:teacher_time_manager/domain/services/workspace_diagnostics.dart';
import 'package:teacher_time_manager/domain/services/agenda_shortcuts.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/core/paths/account_paths.dart';
import 'package:teacher_time_manager/domain/services/update_version.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/rules_institution_dialogs.dart';

const syncTables = [
  'semesters',
  'user_preferences',
  'courses',
  'schedule_entries',
  'school_agenda_overrides',
  'salary_institutions',
  'salary_institution_grade_rates',
  'institution_staff_reviews',
  'tutoring_classes',
  'tutoring_schedules',
  'tutoring_schedule_dates',
  'salary_rules',
  'tutoring_sessions',
  'salary_records',
  'lesson_feedback_templates',
  'lesson_feedback_vocab',
  'lesson_feedback_records',
  'custom_tasks',
  'import_batches',
  'import_items',
  'study_projects',
  'study_tasks',
  'study_sessions',
  'fitness_goals',
  'fitness_plans',
  'fitness_logs',
  'notification_rules',
  'lesson_prep',
];

late Map<String, List<String>> syncKeys;

Map<String, List<String>> computeSyncKeys(Database db) {
  final keys = <String, List<String>>{};
  for (final table in syncTables) {
    final columns = db
        .select('PRAGMA table_info("$table")')
        .where((column) => (column['pk'] as int) > 0)
        .toList()
      ..sort((a, b) => (a['pk'] as int).compareTo(b['pk'] as int));
    if (columns.isEmpty) continue;
    keys[table] = columns.map((column) => column['name'] as String).toList();
  }
  keys['sync_resources'] = ['name'];
  return keys;
}

class MemoryCloud extends CloudClient {
  MemoryCloud({Map<String, List<String>>? keys})
      : _keys = keys ?? syncKeys,
        super('https://example.com');
  final Map<String, List<String>> _keys;
  int revision = 0;
  bool paid = true;
  bool emailBound = true;
  bool echoPack = false;
  bool loseReceipt = false;
  Completer<void>? snapshotGate;
  Map<String, dynamic>? pack;
  CloudFailure? migrationFailure;
  int migrationAttempts = 0;
  CloudFailure? snapshotFailure;
  CloudFailure? pushFailure;
  CloudFailure? membershipFailure;
  int membershipRequests = 0;
  CloudFailure? pullFailure;
  CloudFailure? bootstrapFailure;
  Completer<void>? pullGate;
  int snapshotRequests = 0;
  int bootstrapRequests = 0;
  int pullRequests = 0;
  int pushRequests = 0;
  final pushBodies = <String>[];
  Map<String, dynamic>? conflictReply;
  void Function()? beforeSnapshot;
  final declared = <String>{};
  // A server that declares capture columns; null emulates the old server.
  Map<String, dynamic>? columns;
  int? schema;
  Map<String, dynamic>? row(String table, String key) => _rows['$table:$key'];
  String? generation;
  int cursor = 0;
  final Map<String, int> _versions = {};
  final Map<String, Map<String, dynamic>?> _rows = {};
  final Map<String, String> _receipts = {};
  final List<Map<String, dynamic>> _changes = [];
  bool _bootstrapped = false;
  String? _seededPack;

  String _keyOf(String table, Map<String, dynamic> row) =>
      jsonEncode(_keys[table]!.map((column) => row[column]).toList());

  dynamic _canonical(dynamic value) => value is Map
      ? {
          for (final key
              in (value.keys.map((key) => key.toString()).toList()..sort()))
            key: _canonical(value[key])
        }
      : value is List
          ? value.map(_canonical).toList()
          : value;

  bool _same(dynamic left, dynamic right) =>
      jsonEncode(_canonical(left)) == jsonEncode(_canonical(right));

  void _syncRecordsFromPack() {
    final fingerprint = pack == null ? null : jsonEncode(pack);
    if (fingerprint == _seededPack) return;
    _seededPack = fingerprint;
    _versions.clear();
    _rows.clear();
    final snapshot = pack;
    if (snapshot == null) return;
    final tables = (snapshot['tables'] as Map?) ?? const {};
    for (final table
        in _keys.keys.where((table) => table != 'sync_resources')) {
      for (final raw in (tables[table] as List?) ?? const []) {
        final row = Map<String, dynamic>.from(raw as Map);
        final key = _keyOf(table, row);
        _versions['$table:$key'] = 1;
        _rows['$table:$key'] = row;
      }
    }
    final curriculum =
        (snapshot['files'] as Map?)?['lesson-feedback-curriculum.json'];
    if (curriculum != null) {
      _versions['sync_resources:["lesson-feedback-curriculum.json"]'] = 1;
      _rows['sync_resources:["lesson-feedback-curriculum.json"]'] = {
        'name': 'lesson-feedback-curriculum.json',
        'content': jsonEncode(curriculum)
      };
    }
  }

  void remoteWrite(String table, Map<String, dynamic> row) {
    final key = _keyOf(table, row);
    _versions['$table:$key'] = (_versions['$table:$key'] ?? 0) + 1;
    _rows['$table:$key'] = row;
    revision++;
  }

  List<Map<String, dynamic>> _records() {
    final records = <Map<String, dynamic>>[];
    _versions.forEach((identity, version) {
      final separator = identity.indexOf(':');
      records.add({
        'table': identity.substring(0, separator),
        'key': identity.substring(separator + 1),
        'version': version,
        'row': _rows[identity],
      });
    });
    return records;
  }

  Map<String, dynamic> _bootstrap(Map<String, dynamic> payload) {
    if (!_bootstrapped) {
      generation = 'test-generation';
      cursor = 0;
      _bootstrapped = true;
    }
    _syncRecordsFromPack();
    final baseRevision =
        payload['baseRevision'] as int? ?? payload['revision'] as int;
    return {
      'generation': generation,
      'cursor': cursor,
      'revision': revision,
      'basePack': baseRevision == revision
          ? (pack ?? {'tables': {}, 'files': {}})
          : null,
      'records': _records(),
      'pack': pack,
      'keys': _keys,
      if (columns != null) ...{'columns': columns, 'schema': schema},
    };
  }

  Map<String, dynamic> _push(Map<String, dynamic> payload) {
    if (payload['generation'] != generation) {
      throw CloudFailure('同步基准已变化，请重新连接并保留待提交资料', 409);
    }
    final operationId = payload['operationId'] as String;
    if (_receipts.containsKey(operationId)) {
      return jsonDecode(_receipts[operationId]!) as Map<String, dynamic>;
    }
    final records = payload['records'] as List? ?? const [];
    final cleanup = payload['cleanup'];
    final cleanupOnly = records.isEmpty &&
        cleanup is Map &&
        ['removed', 'detached'].any((key) =>
            cleanup[key] is Map && (cleanup[key] as Map).isNotEmpty);
    if (records.isEmpty && !cleanupOnly) {
      throw CloudFailure('同步操作格式无效', 400);
    }
    if (cleanupOnly) {
      revision++;
      pushRequests++;
      final snapshot = pack ?? {'tables': {}, 'files': {}};
      snapshot['cleanup'] = Map<String, dynamic>.from(cleanup);
      pack = snapshot;
      final result = {
        'generation': generation,
        'cursor': cursor,
        'revision': revision,
        'records': <Object?>[],
        'operationId': operationId,
        'cleanup': cleanup,
      };
      _receipts[operationId] = jsonEncode(result);
      return result;
    }
    final conflicts = <Map<String, dynamic>>[];
    final accepted = <Map<String, dynamic>>[];
    for (final raw in records) {
      final item = Map<String, dynamic>.from(raw as Map);
      final table = item['table'] as String;
      final key = item['key'] as String;
      final identity = '$table:$key';
      final row = item['row'] == null
          ? null
          : Map<String, dynamic>.from(item['row'] as Map);
      final oldVersion = _versions[identity] ?? 0;
      final oldRow = _rows[identity];
      final version = _same(oldRow, row) ? oldVersion : oldVersion + 1;
      if (oldVersion != item['baseVersion'] && !_same(oldRow, row)) {
        conflicts.add({
          'table': table,
          'key': key,
          'version': oldVersion,
          'row': oldRow,
        });
      } else {
        accepted.add({
          'table': table,
          'key': key,
          'version': version,
          'row': row,
        });
      }
    }
    if (conflicts.isNotEmpty) {
      return {'conflicts': conflicts, 'generation': generation};
    }
    for (final item in accepted) {
      final identity = '${item['table']}:${item['key']}';
      _versions[identity] = item['version'] as int;
      _rows[identity] = item['row'] == null
          ? null
          : Map<String, dynamic>.from(item['row'] as Map);
    }
    cursor++;
    revision++;
    pushRequests++;
    _changes.add({
      'cursor': cursor,
      'records': accepted,
      'operationId': operationId,
    });
    _rebuildPack(accepted);
    if (payload['cleanup'] is Map && (payload['cleanup'] as Map).isNotEmpty) {
      final snapshot = pack!;
      snapshot['cleanup'] = _combineCleanup(
          snapshot['cleanup'] is Map
              ? Map<String, dynamic>.from(snapshot['cleanup'] as Map)
              : null,
          Map<String, dynamic>.from(payload['cleanup'] as Map));
      _seededPack = jsonEncode(pack);
    }
    final result = {
      'generation': generation,
      'cursor': cursor,
      'revision': revision,
      'records': accepted,
      'operationId': operationId,
    };
    _receipts[operationId] = jsonEncode(result);
    if (loseReceipt) {
      loseReceipt = false;
      throw CloudFailure('回执丢失');
    }
    return result;
  }

  void enqueuePullChange(List<Map<String, dynamic>> records) {
    cursor++;
    revision++;
    for (final item in records) {
      final identity = '${item['table']}:${item['key']}';
      _versions[identity] = item['version'] as int;
      _rows[identity] = item['row'] == null
          ? null
          : Map<String, dynamic>.from(item['row'] as Map);
    }
    _changes.add({'cursor': cursor, 'records': records});
    _rebuildPack(records);
  }

  void _rebuildPack(List<Map<String, dynamic>> accepted) {
    final snapshot = pack ??
        {
          'format': 'teacher-time-manager-datapack',
          'version': 2,
          'tables': <String, dynamic>{},
          'files': <String, dynamic>{}
        };
    final source = snapshot['tables'] as Map? ?? const {};
    final tables = <String, dynamic>{
      for (final table
          in _keys.keys.where((table) => table != 'sync_resources'))
        table:
            List<Map<String, dynamic>>.from(source[table] as List? ?? const [])
    };
    final files = Map<String, dynamic>.from(snapshot['files'] as Map? ?? {});
    for (final item in accepted) {
      final table = item['table'] as String;
      final key = item['key'] as String;
      if (table == 'sync_resources') {
        if (item['row'] == null) {
          files.remove('lesson-feedback-curriculum.json');
        } else {
          files['lesson-feedback-curriculum.json'] =
              jsonDecode((item['row'] as Map)['content'] as String);
        }
        continue;
      }
      final rows = (tables[table] as List? ?? [])
          .where((raw) =>
              _keyOf(table, Map<String, dynamic>.from(raw as Map)) != key)
          .toList();
      if (item['row'] != null) rows.add(item['row']);
      tables[table] = rows;
    }
    snapshot['tables'] = tables;
    snapshot['files'] = files;
    pack = snapshot;
    _seededPack = jsonEncode(pack);
  }

  Map<String, dynamic> _combineCleanup(
      Map<String, dynamic>? base, Map<String, dynamic> add) {
    final result = <String, dynamic>{
      'removed': <String, int>{},
      'detached': <String, int>{}
    };
    for (final kind in ['removed', 'detached']) {
      final target = result[kind] as Map<String, int>;
      if (base?[kind] is Map) {
        for (final entry in (base![kind] as Map).entries) {
          target[entry.key as String] =
              (target[entry.key] ?? 0) + (entry.value as int);
        }
      }
      if (add[kind] is Map) {
        for (final entry in (add[kind] as Map).entries) {
          target[entry.key as String] =
              (target[entry.key] ?? 0) + (entry.value as int);
        }
      }
    }
    return result;
  }

  Map<String, dynamic> _pull(Map<String, dynamic> payload) {
    if (payload['generation'] != generation) {
      throw CloudFailure('同步基准已变化，请重新连接并保留待提交资料', 409);
    }
    final after = payload['cursor'] as int;
    if (after < 0 || after > cursor) {
      throw CloudFailure('同步游标无效，需要恢复基准', 409);
    }
    const pageSize = 30;
    final rows =
        _changes.where((change) => (change['cursor'] as int) > after).toList();
    final page = rows.take(pageSize).toList();
    final last = page.isEmpty ? after : page.last['cursor'] as int;
    return {
      'generation': generation,
      'cursor': last,
      'hasMore': page.isNotEmpty && last < cursor,
      'revision': revision,
      'keys': _keys,
      if (columns != null) ...{'columns': columns, 'schema': schema},
      'changes': page,
    };
  }

  @override
  Future<Map<String, dynamic>> request(String method, String path,
      [Map<String, dynamic>? payload]) async {
    declared.add('$appVersion/$schemaVersion');
    var requestPath = path;
    var requestPayload = payload;
    if (requestPath == '/v2/lessons/complete' && requestPayload != null) {
      requestPayload = {
        'generation': requestPayload['generation'],
        'operationId': requestPayload['operationId'],
        'records': [requestPayload['record']],
      };
      requestPath = '/v2/sync/push';
    }
    if (requestPath == '/v2/sync/push') {
      pushRequests++;
      if (requestPayload != null) pushBodies.add(jsonEncode(requestPayload));
      if (pushFailure != null) throw pushFailure!;
      if (conflictReply != null) {
        final wanted = {
          for (final raw in conflictReply!['conflicts'] as List? ?? const [])
            if (raw is Map) '${raw['table']}:${raw['key']}',
        };
        final records = requestPayload?['records'] as List? ?? const [];
        final hits = records.any((raw) {
          if (raw is! Map) return false;
          return wanted.contains('${raw['table']}:${raw['key']}');
        });
        if (hits || wanted.isEmpty) {
          return {
            ...conflictReply!,
            'generation': generation,
            'operationId': requestPayload!['operationId'],
          };
        }
      }
    }
    if (requestPath == '/v2/sync/pull' && pullFailure != null) throw pullFailure!;
    if (requestPath == '/v2/sync/bootstrap' && bootstrapFailure != null) {
      throw bootstrapFailure!;
    }
    if (method == 'GET' && requestPath == '/v1/snapshot') {
      snapshotRequests++;
      await snapshotGate?.future;
      beforeSnapshot?.call();
    }
    if (requestPath == '/v2/sync/pull') {
      pullRequests++;
      await pullGate?.future;
    }
    if (requestPath == '/v2/sync/bootstrap') bootstrapRequests++;
    if (method == 'GET' && requestPath == '/v1/snapshot' && snapshotFailure != null) {
      throw snapshotFailure!;
    }
    if (requestPath == '/v1/legacy-migration') {
      migrationAttempts++;
      throw migrationFailure ?? CloudFailure('迁移失败', 500);
    }
    if (requestPath == '/v1/profile')
      return {
        'phone': '13800000001',
        'realName': '张三',
        'email': emailBound ? 'bound@example.com' : ''
      };
    if (requestPath == '/v1/membership') {
      membershipRequests++;
      if (membershipFailure != null) throw membershipFailure!;
      return {
        'serverTime': 1000,
        'expiresAt': paid ? 9999999999999 : null,
        'suspended': false
      };
    }
    if (method == 'GET') return {'revision': revision, 'pack': pack};
    if (requestPath == '/v2/sync/bootstrap') return _bootstrap(requestPayload!);
    if (requestPath == '/v2/sync/push') return _push(requestPayload!);
    if (requestPath == '/v2/sync/pull') return _pull(requestPayload!);
    return {'ok': true};
  }
}

void main() {
  late Directory directory;
  late Database db;
  late BootstrapSuccess bootstrap;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('cloud-workspace-');
    File('${directory.path}/${LocalSnapshotReplace.acceptedName}')
        .writeAsStringSync(LocalSnapshotReplace.generation);
    db = sqlite3.openInMemory();
    const MigrationRunner()
        .run(db, await FilesystemMigrationSource(findRepoRoot()!).loadAll());
    syncKeys = computeSyncKeys(db);
    bootstrap = BootstrapSuccess(
        dataDir: directory.path,
        dbPath: '',
        database: db,
        appliedCount: 0,
        schemaVersionCount: 0,
        licenseStorePath: '',
        curriculumStatePath: '');
  });
  tearDown(() async {
    db.dispose();
    for (var attempt = 0; attempt < 8; attempt++) {
      try {
        await directory.delete(recursive: true);
        return;
      } on FileSystemException {
        await Future<void>.delayed(const Duration(milliseconds: 40));
      }
    }
    await directory.delete(recursive: true);
  });
  testWidgets('settings navigation and scroll survive cloud subtree refresh',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    UserSettingsRepository(db).ensureDefaultRow();
    final membership = CloudMembership(MemoryCloud());
    final bucket = PageStorageBucket();
    Widget shell(int epoch) => MaterialApp(
        home: PageStorage(
            bucket: bucket,
            child: KeyedSubtree(
                key: ValueKey(epoch),
                child: AppShell(
                    bootstrap: bootstrap,
                    curriculumSeedJson: '{}',
                    license: CloudLicenseService(
                        membership: membership,
                        storeFile: File('${directory.path}/license'))))));
    await tester.runAsync(() async {
      ClientPayroll.bind(db);
      await SalaryComputeCoordinator.of(db).ensureBaseline(db);
    });
    await tester.pumpWidget(shell(0));
    await settleSalaryWorkspace(tester, db);
    await tester.tap(find.byTooltip('账号与设置')); await tester.pump(); await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(find.byIcon(Icons.settings_outlined).first);
    await settleSalaryWorkspace(tester, db);
    expect(find.text('保存偏好').hitTestable(), findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, '教学'));
    await settleSalaryWorkspace(tester, db);
    expect(find.text('学期管理'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, '常用'));
    await settleSalaryWorkspace(tester, db);
    await tester.tap(find.text('作息与偏好'));
    await settleSalaryWorkspace(tester, db);
    expect(find.text('保存偏好'), findsOneWidget);
    final list = find.byKey(const PageStorageKey('settings-scroll'));
    final gesture = await tester.startGesture(tester.getCenter(list));
    await gesture.moveBy(const Offset(0, -24));
    await tester.pump();
    await gesture.moveBy(const Offset(0, -600));
    await tester.pump();
    double offset() => tester
        .state<ScrollableState>(
            find.descendant(of: list, matching: find.byType(Scrollable)).first)
        .position
        .pixels;
    final before = offset();
    expect(before, greaterThan(0));
    await tester.pumpWidget(shell(1));
    await settleSalaryWorkspace(tester, db);
    expect(
        tester
            .widget<AnimatedSidebar>(find.byType(AnimatedSidebar))
            .selectedIndex,
        AppSection.settings.index);
    expect(offset(), closeTo(before, 1));
    await gesture.up();
    await tester.pumpWidget(const SizedBox());
    membership.dispose();
  });
  Widget view(MemoryCloud api,
          {bool accountSettings = true,
          AccountPaths? legacyPaths,
          VoidCallback? onLogout,
          SyncRequestBudget? requestBudget}) =>
      MaterialApp(
          home: Scaffold(
              body: CloudWorkspace(
                  bootstrap: bootstrap,
                  client: api,
                  legacyPaths: legacyPaths,
                  migrationSource: FilesystemMigrationSource(findRepoRoot()!),
                  logout: onLogout ?? () {},
                  requestBudget: requestBudget,
                  builder: (member) => Builder(
                      builder: (context) => Column(children: [
                            if (accountSettings)
                              CloudAccountScope.panelOf(context),
                            const Text('工作台'),
                            TextButton(
                                onPressed: member.refreshManually,
                                child: const Text('刷新会员'))
                          ])))));
  testWidgets(
      'declared server columns are captured and persisted; an undeclared server falls back to the oldest schema',
      (tester) async {
    String trigger() => db
        .select(
            "SELECT sql FROM sqlite_master WHERE name='sync_salary_institutions_update'")
        .single['sql'] as String;
    final file = File('${directory.path}/record-sync-columns.json');
    final api = MemoryCloud()
      ..schema = 50
      ..columns = {
        for (final table in syncKeys.keys)
          table: table == 'sync_resources'
              ? ['name', 'content']
              : db
                  .select('PRAGMA table_info("$table")')
                  .map((c) => c['name'] as String)
                  .where((c) =>
                      table != 'user_preferences' ||
                      !RecordSyncStore.localPreferences.contains(c))
                  .toList()
      };
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    expect(jsonDecode(file.readAsStringSync())['schema'], 50);
    expect(trigger(), contains('"calc_mode"'));
    db.execute(
        "UPDATE salary_institutions SET calc_mode='rules' WHERE id='inst-default'");
    await tester.tap(find.text('立即保存'));
    await tester.pumpAndSettle();
    expect(api.row('salary_institutions', '["inst-default"]')?['calc_mode'],
        'rules');
    await tester.pumpWidget(const SizedBox());

    // The same account later meets a server that declares nothing.
    api.columns = null;
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    expect(file.existsSync(), isFalse);
    expect(trigger(), isNot(contains('"calc_mode"')));
    db.execute(
        "UPDATE salary_institutions SET calc_mode='legacy' WHERE id='inst-default'");
    db.execute(
        "UPDATE salary_institutions SET teacher_name='王老师' WHERE id='inst-default'");
    await tester.tap(find.text('立即保存'));
    await tester.pumpAndSettle();
    final pushed = api.row('salary_institutions', '["inst-default"]')!;
    expect(pushed['teacher_name'], '王老师');
    expect(pushed.containsKey('calc_mode'), isFalse);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('identical upload receipt does not recreate the active page',
      (tester) async {
    final api = MemoryCloud()..echoPack = true;
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    final before = tester.element(find.text('工作台'));
    db.execute("UPDATE user_preferences SET wake_time='07:15'");
    await tester.tap(find.text('立即保存'));
    await tester.pumpAndSettle();
    expect(identical(before, tester.element(find.text('工作台'))), isTrue);
    expect(api.revision, greaterThan(1));
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('update alert overlays workspace without moving its content',
      (tester) async {
    await tester.pumpWidget(view(MemoryCloud()));
    await tester.pumpAndSettle();
    final before = tester.getTopLeft(find.text('工作台'));
    final panel =
        tester.widget<AppUpdatePanel>(find.byType(AppUpdatePanel).first);
    final fixture =
        jsonDecode(File('test/fixtures/update-test.json').readAsStringSync())
            as Map<String, dynamic>;
    panel.controller.release = UpdateManifest.verify(
        Map<String, dynamic>.from(fixture['envelope'] as Map),
        publicKey: fixture['publicKey'] as String);
    panel.controller.message = '测试更新提示';
    panel.controller.changed();
    await tester.pumpAndSettle();
    expect(find.text('测试更新提示'), findsOneWidget);
    expect(tester.getTopLeft(find.text('工作台')), before);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('lost save receipt retries without a false conflict',
      (tester) async {
    final api = MemoryCloud();
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    db.execute("UPDATE user_preferences SET wake_time='07:15'");
    api.loseReceipt = true;
    await tester.tap(find.text('立即保存'));
    await tester.pumpAndSettle();
    final savedRevision = api.revision;
    expect(db.select('PRAGMA query_only').first.values.first, 0);
    expect(db.select('SELECT count(*) n FROM sync_journal').first['n'],
        greaterThan(0));
    expect(
        db.select('SELECT wake_time FROM user_preferences').single['wake_time'],
        '07:15');
    await tester.tap(find.text('立即保存'));
    await tester.pumpAndSettle();
    expect(find.textContaining('同步已暂停'), findsNothing);
    expect(db.select('PRAGMA query_only').first.values.first, 0);
    expect(api.revision, greaterThanOrEqualTo(savedRevision));
    expect(db.select('SELECT count(*) n FROM sync_journal').first['n'], 0);
    expect(
        ((api.pack!['tables'] as Map)['user_preferences'] as List)
            .single['wake_time'],
        '07:15');
    await tester.pumpWidget(const SizedBox());
  });
  for (final message in [
    '此账号已完成首次单机迁移，新增资料请在设置中直接导入数据包',
    '此单机资料已经迁移至其他账号',
    '云端冲突',
  ]) {
    testWidgets('migration startup handles $message', (tester) async {
      final legacy = Directory('${directory.path}/legacy')..createSync();
      final source = File('${legacy.path}/data.db');
      final oldDb = sqlite3.open(source.path);
      const MigrationRunner().run(
          oldDb,
          (await tester.runAsync(
              () => FilesystemMigrationSource(findRepoRoot()!).loadAll()))!);
      oldDb.execute(
          "INSERT INTO semesters(id,name,start_date,end_date,total_teaching_weeks,week1_start_date,is_active) VALUES('legacy-only','旧学期','2026-08-31','2027-01-17',18,'2026-08-31',1)");
      oldDb.dispose();
      final before = source.readAsBytesSync();
      final api = MemoryCloud()
        ..migrationFailure = CloudFailure(message, 409)
        ..revision = 4
        ..pack = {
          'format': 'teacher-time-manager-datapack',
          'version': 2,
          'tables': {},
          'files': {}
        };
      await tester.runAsync(() async {
        await tester.pumpWidget(view(api, legacyPaths: AccountPaths(legacy)));
        // Migration uses filesystem futures outside the widget fake clock.
        for (var i = 0; i < 250 && api.migrationAttempts == 0; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      });
      await tester.pumpAndSettle();
      expect(api.migrationAttempts, 1);
      final completed = message.startsWith('此账号已完成');
      expect(find.text('工作台'), findsOneWidget);
      if (completed) {
        expect(find.textContaining('本机旧资料已保留'), findsOneWidget);
        expect(find.text('立即保存'), findsOneWidget);
      } else {
        expect(find.textContaining('旧资料迁移未完成'), findsOneWidget);
      }
      expect(source.readAsBytesSync(), before);
      expect(File('${legacy.path}/.legacy-cloud-cleanup.json').existsSync(),
          false);
      expect(db.select("SELECT id FROM semesters WHERE id='legacy-only'"),
          isEmpty);
      expect(api.revision, 4);
      await tester.pumpWidget(const SizedBox());
    });
  }
  testWidgets(
      'cached workspace is visible before delayed cloud comparison and stays read-only',
      (tester) async {
    final api = MemoryCloud();
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    db.execute(
        "INSERT INTO semesters(id,name,start_date,end_date,total_teaching_weeks,week1_start_date,is_active) VALUES('cache','本地学期','2026-08-31','2027-01-17',18,'2026-08-31',1)");
    await tester.tap(find.text('立即保存'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    api.enqueuePullChange([
      {
        'table': 'semesters',
        'key': '["cache"]',
        'version': 2,
        'row': {
          'id': 'cache',
          'name': '云端学期',
          'start_date': '2026-08-31',
          'end_date': '2027-01-17',
          'total_teaching_weeks': 18,
          'week1_start_date': '2026-08-31',
          'is_active': 1,
        }
      }
    ]);
    api.pullGate = Completer<void>();
    await tester.pumpWidget(view(api));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('工作台'), findsOneWidget);
    expect(find.textContaining('已显示本地资料'), findsNothing);
    expect(
        db.select("SELECT name FROM semesters WHERE id='cache'").first['name'],
        '本地学期');
    expect(db.select('PRAGMA query_only').first.values.first, 1);
    api.pullGate!.complete();
    await tester.pumpAndSettle();
    expect(
        db.select("SELECT name FROM semesters WHERE id='cache'").first['name'],
        '云端学期');
    expect(db.select('PRAGMA query_only').first.values.first, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('workspace has no account strip outside settings',
      (tester) async {
    await tester.pumpWidget(view(MemoryCloud(), accountSettings: false));
    await tester.pumpAndSettle();
    expect(find.text('工作台'), findsOneWidget);
    expect(find.text('立即保存'), findsNothing);
    expect(find.text('退出账号'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
      'lost upload receipt and metadata changes do not create a data conflict',
      (tester) async {
    final api = MemoryCloud();
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    final file = File('${directory.path}/cloud-state.json');
    final state = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    state['digest'] = 'old-export-format';
    file.writeAsStringSync(jsonEncode(state));
    api.revision++;
    api.pack!['exportedAt'] = 'different timestamp';
    api.pack!['cleanup'] = {'removed': {}};
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    expect(find.text('工作台'), findsOneWidget);
    expect(find.text('备份后使用云端资料'), findsNothing);
    expect(api.revision, greaterThan(1));
    expect((jsonDecode(file.readAsStringSync()) as Map)['revision'], api.revision);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
      'expired auth cannot open cache and export failure cannot trap logout',
      (tester) async {
    final api = MemoryCloud();
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    api.pullFailure = CloudFailure('登录已失效', 401);
    var loggedOut = false;
    await tester.pumpWidget(view(api, onLogout: () => loggedOut = true));
    await tester.pumpAndSettle();
    expect(find.text('只读查看本机资料'), findsNothing);
    expect(find.text('备份后使用云端资料'), findsNothing);
    final staging = File('${directory.path}/cloud-staging.json');
    if (staging.existsSync()) staging.deleteSync();
    Directory(staging.path).createSync();
    await tester.tap(find.text('退出账号').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('仍要退出'));
    await tester.pumpAndSettle();
    expect(loggedOut, true);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
      'offline startup offers read-only cache and reconnect restores writes',
      (tester) async {
    final api = MemoryCloud();
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    // Second start uses incremental pull; fail that path instead of snapshot.
    api.pullFailure = CloudFailure('连接超时');
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    expect(find.text('重新连接').hitTestable(), findsOneWidget);
    expect(find.text('只读查看本机资料'), findsNothing);
    expect(find.text('工作台'), findsOneWidget);
    expect(db.select('PRAGMA query_only').first.values.first, 1);
    await tester.tap(find.text('离线进入（仅查看）'));
    await tester.pumpAndSettle();
    expect(db.select('PRAGMA query_only').first.values.first, 1);
    api.pullFailure = null;
    await tester.tap(find.text('查看连接'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('关闭窗口'));
    await tester.pumpAndSettle();
    expect(find.text('立即保存'), findsOneWidget);
    expect(db.select('PRAGMA query_only').first.values.first, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'a dropped save stays local and uploads once after the network returns',
      (tester) async {
    final api = MemoryCloud();
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    final revision = api.revision;
    db.execute("UPDATE user_preferences SET wake_time='07:19'");
    api.pushFailure = CloudFailure('无法连接云端，请检查网络后重试');
    await tester.tap(find.text('立即保存'));
    await tester.pumpAndSettle();
    expect(db.select('PRAGMA query_only').first.values.first, 0);
    expect(api.revision, revision);
    expect(find.textContaining('购买授权'), findsNothing);
    expect(find.textContaining('免费会员'), findsNothing);
    expect(
        db.select('SELECT wake_time FROM user_preferences').single['wake_time'],
        '07:19');
    expect(db.select('SELECT count(*) n FROM sync_journal').first['n'],
        greaterThan(0));
    api.pushFailure = null;
    await tester.tap(find.text('立即保存'));
    await tester.pumpAndSettle();
    expect(db.select('PRAGMA query_only').first.values.first, 0);
    expect(api.revision, greaterThan(revision));
    expect(db.select('SELECT count(*) n FROM sync_journal').first['n'], 0);
    expect(
        ((api.pack!['tables'] as Map)['user_preferences'] as List)
            .single['wake_time'],
        '07:19');
    final uploaded = api.revision;
    await tester.tap(find.text('立即保存'));
    await tester.pumpAndSettle();
    expect(api.revision, uploaded);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
      'membership network failure keeps local edits and clears after refresh',
      (tester) async {
    final api = MemoryCloud();
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    final revision = api.revision;
    api.membershipFailure = CloudFailure('云端连接超时，请检查网络后重试');
    api.pushFailure = CloudFailure('云端连接超时，请检查网络后重试');
    await tester.tap(find.text('刷新会员'));
    await tester.pumpAndSettle();
    expect(find.textContaining('修改已保存在本机'), findsOneWidget);
    expect(find.textContaining('购买授权'), findsNothing);
    expect(find.textContaining('免费会员'), findsNothing);
    expect(db.select('PRAGMA query_only').first.values.first, 0);
    db.execute(
        "INSERT INTO semesters(id,name,start_date,end_date,total_teaching_weeks,week1_start_date,is_active) VALUES('offline-s','离线记下','2026-01-01','2026-06-01',20,'2026-01-01',0)");
    expect(db.select('SELECT count(*) n FROM sync_journal').first['n'],
        greaterThan(0));
    expect(api.revision, revision);
    api.membershipFailure = null;
    api.pushFailure = null;
    await tester.tap(find.text('刷新会员').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('修改已保存在本机'), findsNothing);
    expect(db.select('PRAGMA query_only').first.values.first, 0);
    expect(api.revision, greaterThan(revision));
    expect(db.select("SELECT name FROM semesters WHERE id='offline-s'").single['name'],
        '离线记下');
    final remote = ((api.pack!['tables'] as Map)['semesters'] as List)
        .cast<Map>()
        .where((row) => row['id'] == 'offline-s');
    expect(remote, hasLength(1));
    expect(db.select('SELECT count(*) n FROM sync_journal').first['n'], 0);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('login expiry stays read-only and does not offer a purchase',
      (tester) async {
    final api = MemoryCloud();
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    api.membershipFailure = CloudFailure('登录已过期，请重新登录', 401);
    await tester.tap(find.text('刷新会员'));
    await tester.pumpAndSettle();
    expect(find.textContaining('登录已失效'), findsOneWidget);
    expect(find.textContaining('购买授权'), findsNothing);
    expect(db.select('PRAGMA query_only').first.values.first, 1);
    expect(() => db.execute("DELETE FROM semesters"), throwsException);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('foreground resume retries a failed membership check',
      (tester) async {
    final api = MemoryCloud();
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    api.membershipFailure = CloudFailure('无法连接云端，请检查网络后重试');
    await tester.tap(find.text('刷新会员'));
    await tester.pumpAndSettle();
    expect(find.textContaining('修改已保存在本机'), findsOneWidget);
    final before = api.membershipRequests;
    api.membershipFailure = null;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(api.membershipRequests, greaterThan(before));
    expect(find.textContaining('修改已保存在本机'), findsNothing);
    expect(db.select('PRAGMA query_only').first.values.first, 0);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
      'damaged metadata recovers from cloud only after confirmed backup',
      (tester) async {
    final api = MemoryCloud();
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    File('${directory.path}/cloud-state.json').writeAsStringSync('{broken');
    db.execute(
        "INSERT INTO semesters(id,name,start_date,end_date,total_teaching_weeks,week1_start_date,is_active) VALUES('private','本机待保存','2026-01-01','2026-06-01',20,'2026-01-01',1)");
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    await tester.tap(find.text('备份后使用云端资料'));
    await tester.pumpAndSettle();
    expect(db.select('SELECT name FROM semesters').single['name'], '本机待保存');
    await tester.tap(find.text('备份并恢复'));
    await tester.pumpAndSettle();
    expect(find.text('工作台'), findsOneWidget);
    expect(db.select("SELECT id FROM semesters WHERE id='private'"), isEmpty);
    final backups = Directory('${directory.path}/recovery')
        .listSync()
        .whereType<Directory>()
        .toList();
    expect(backups, hasLength(1));
    final backup =
        sqlite3.open('${backups.single.path}/data.db', mode: OpenMode.readOnly);
    expect(backup.select('SELECT name FROM semesters').single['name'], '本机待保存');
    backup.dispose();
    expect(File('${backups.single.path}/cloud-state.json').readAsStringSync(),
        '{broken');
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('unbound email prompts after entry and can be deferred',
      (tester) async {
    await tester.pumpWidget(view(MemoryCloud()..emailBound = false));
    await tester.pumpAndSettle();
    expect(find.text('绑定邮箱'), findsOneWidget);
    await tester.tap(find.text('稍后在设置中绑定'));
    await tester.pumpAndSettle();
    expect(find.text('工作台'), findsOneWidget);
    expect(find.text('绑定邮箱'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
      'old inconsistent cloud snapshot is purified and the cleanup is saved back once',
      (tester) async {
    final api = MemoryCloud()
      ..revision = 1
      ..pack = {
        'format': 'teacher-time-manager-datapack',
        'version': 2,
        'tables': {
          'salary_institution_grade_rates': [
            {
              'institution_id': 'missing-inst',
              'grade_level': 'junior_high',
              'hourly_rate': 90
            }
          ]
        },
        'files': {}
      };
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    expect(find.text('工作台'), findsOneWidget);
    expect(db.select('PRAGMA query_only').first.values.first, 0);
    expect(
        db.select(
            "SELECT 1 FROM salary_institution_grade_rates WHERE institution_id='missing-inst'"),
        isEmpty);
    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();
    expect(api.revision, 2);
    expect(
        api.pack!['cleanup']['removed']['salary_institution_grade_rates'], 1);
    expect((api.pack!['tables'] as Map)['salary_institution_grade_rates'],
        isEmpty);
    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();
    expect(api.revision, 2);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
      'every request declares versions; a version-gated push keeps the local queue',
      (tester) async {
    final api = MemoryCloud();
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    final schema =
        db.select('SELECT MAX(version) v FROM schema_version').first['v'];
    expect(api.declared, {'$updateVersion/$schema'});
    final revision = api.revision;
    api.pushFailure = CloudFailure('请更新软件后再保存到云端', 426);
    db.execute("UPDATE user_preferences SET wake_time='07:15'");
    await tester.tap(find.text('立即保存'));
    await tester.pumpAndSettle();
    expect(find.textContaining('请更新软件后再保存到云端'), findsWidgets);
    expect(api.revision, revision);
    expect(db.select('SELECT count(*) n FROM sync_pending').first['n'], 1);
    expect(db.select('PRAGMA query_only').first.values.first, 0);
    // Saving again reconnects while the queue is still rejected; the unsent
    // edit must survive that reconciliation instead of being replaced.
    await tester.tap(find.text('立即保存'));
    await tester.pumpAndSettle();
    expect(
        db.select('SELECT wake_time FROM user_preferences').first['wake_time'],
        '07:15');
    expect(api.revision, revision);
    expect(db.select('SELECT count(*) n FROM sync_journal').first['n'],
        greaterThan(0));
    api.pushFailure = null;
    await tester.tap(find.text('立即保存'));
    await tester.pumpAndSettle();
    expect(api.revision, greaterThan(revision));
    expect(db.select('SELECT count(*) n FROM sync_pending').first['n'], 0);
    final preferences =
        ((api.pack!['tables'] as Map)['user_preferences'] as List).single
            as Map;
    expect(preferences['wake_time'], '07:15');
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
      'a version-gated reconnect stays read-only and keeps unsent edits',
      (tester) async {
    final api = MemoryCloud();
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    final revision = api.revision;
    db.execute("UPDATE user_preferences SET wake_time='07:15'");
    await tester.pumpWidget(const SizedBox());
    // Next startup pushes the local queue; a writable-version gate must keep it.
    api.pushFailure = CloudFailure('请更新软件后再保存到云端', 426);
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    expect(find.textContaining('请更新软件后再保存到云端'), findsWidgets);
    expect(
        db.select('SELECT wake_time FROM user_preferences').first['wake_time'],
        '07:15');
    expect(db.select('SELECT count(*) n FROM sync_journal').first['n'],
        greaterThan(0));
    expect(api.revision, revision);
    api.pushFailure = null;
    await tester.tap(find.text('立即保存'));
    await tester.pumpAndSettle();
    expect(api.revision, greaterThan(revision));
    final preferences =
        ((api.pack!['tables'] as Map)['user_preferences'] as List).single
            as Map;
    expect(preferences['wake_time'], '07:15');
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('new account saves and later edits upload with current revision',
      (tester) async {
    final api = MemoryCloud();
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    expect(api.revision, greaterThan(0));
    expect(find.text('工作台'), findsOneWidget);
    final revision = api.revision;
    db.execute(
        "INSERT INTO semesters(id,name,start_date,end_date,total_teaching_weeks,week1_start_date,is_active) VALUES('s','修改','2026-01-01','2026-06-01',20,'2026-01-01',1)");
    await tester.tap(find.text('立即保存'));
    await tester.pumpAndSettle();
    expect(api.revision, greaterThan(revision));
    expect((api.pack!['tables'] as Map)['semesters'], isNotEmpty);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('custom shortcuts are stored in the cloud account snapshot',
      (tester) async {
    final api = MemoryCloud();
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    AgendaShortcuts({'copy': 'Ctrl+Shift+C', 'paste': 'Ctrl+Shift+V'})
        .save(UserSettingsRepository(db));
    await tester.tap(find.text('立即保存'));
    await tester.pumpAndSettle();
    final tables = api.pack!['tables'] as Map;
    final preferences = (tables['user_preferences'] as List).single as Map;
    expect(jsonDecode(preferences['agenda_shortcuts_json'] as String)['copy'],
        'Ctrl+Shift+C');
    expect(tables.containsKey('school_agenda_overrides'), isTrue);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('unpaid account sees read-only data and cannot upload',
      (tester) async {
    final api = MemoryCloud()..paid = false;
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    expect(find.text('工作台'), findsOneWidget);
    expect(find.text('购买授权 / 兑换授权码'), findsOneWidget);
    expect(() => db.execute("DELETE FROM semesters"), throwsException);
    expect(find.text('立即保存'), findsNothing);
    expect(api.revision, 0);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('membership expiry replaces editable shell with read-only view',
      (tester) async {
    final api = MemoryCloud();
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    expect(find.text('工作台'), findsOneWidget);
    api.paid = false;
    await tester.tap(find.text('刷新会员'));
    await tester.pumpAndSettle();
    expect(find.text('工作台'), findsOneWidget);
    expect(find.text('购买授权 / 兑换授权码'), findsOneWidget);
    expect(api.revision, greaterThan(0));
    expect(db.select('PRAGMA query_only').first['query_only'], 1);
    api.paid = true;
    await tester.tap(find.text('刷新会员').first);
    await tester.pumpAndSettle();
    expect(db.select('PRAGMA query_only').first['query_only'], 0);
    expect(find.text('购买授权 / 兑换授权码'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('another device restores cloud pack before entering workspace',
      (tester) async {
    db.execute(
        "INSERT INTO semesters(id,name,start_date,end_date,total_teaching_weeks,week1_start_date,is_active) VALUES('s','云端资料','2026-01-01','2026-06-01',20,'2026-01-01',1)");
    final path = '${directory.path}/remote.json';
    DataPackService(db, dataDir: directory.path).exportToPath(
        path, const DataPackExportOptions(includeNotifications: true));
    final api = MemoryCloud()
      ..revision = 5
      ..pack = jsonDecode(File(path).readAsStringSync());
    db.execute('DELETE FROM semesters');
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    expect(db.select('SELECT name FROM semesters').single['name'], '云端资料');
    expect(api.revision, 5);
    expect(find.text('工作台'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('stale device retains its edits without overwriting cloud',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = MemoryCloud();
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    api.enqueuePullChange([
      {
        'table': 'semesters',
        'key': '["s"]',
        'version': 2,
        'row': {
          'id': 's',
          'name': '云端已改',
          'start_date': '2026-01-01',
          'end_date': '2026-06-01',
          'total_teaching_weeks': 20,
          'week1_start_date': '2026-01-01',
          'is_active': 1,
        }
      }
    ]);
    db.execute(
        "INSERT INTO semesters(id,name,start_date,end_date,total_teaching_weeks,week1_start_date,is_active) VALUES('s','待处理','2026-01-01','2026-06-01',20,'2026-01-01',1)");
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    expect(find.text('工作台'), findsOneWidget);
    expect(find.textContaining('本机与云端都有不同的修改'), findsWidgets);
    expect(db.select('SELECT name FROM semesters').single['name'], '待处理');
    expect(db.select('PRAGMA query_only').first.values.first, 1);
    await tester.tap(find.text('前往冲突').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('云端版本'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('云端版本'));
    await tester.pump();
    await tester.tap(find.text('确认此选择'));
    await tester.pumpAndSettle();
    expect(find.text('选择已保存'), findsOneWidget);
    await tester.tap(find.text('返回工作台'));
    await tester.pumpAndSettle();
    expect(db.select('PRAGMA query_only').first.values.first, 0);
    expect(db.select("SELECT name FROM semesters WHERE id='s'").single['name'],
        '云端已改');
    expect(find.text('立即保存'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('unchanged restart uses incremental pull without full snapshot',
      (tester) async {
    final api = MemoryCloud();
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    expect(api.bootstrapRequests, 1);
    expect(api.snapshotRequests, 1);
    final generation = api.generation;
    final cursor = api.cursor;
    await tester.pumpWidget(const SizedBox());
    api.snapshotRequests = 0;
    api.bootstrapRequests = 0;
    api.pullRequests = 0;
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    expect(api.snapshotRequests, 0);
    expect(api.bootstrapRequests, 0);
    expect(api.pullRequests, greaterThan(0));
    expect(api.generation, generation);
    expect(api.cursor, greaterThanOrEqualTo(cursor));
    expect(find.text('工作台'), findsOneWidget);
    expect(db.select('PRAGMA query_only').first.values.first, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'incremental startup pulls remote changes and keeps local pending edits',
      (tester) async {
    final api = MemoryCloud();
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    db.execute(
        "INSERT INTO semesters(id,name,start_date,end_date,total_teaching_weeks,week1_start_date,is_active) VALUES('local','本机未传','2026-01-01','2026-06-01',20,'2026-01-01',0)");
    api.enqueuePullChange([
      {
        'table': 'semesters',
        'key': '["remote"]',
        'version': 1,
        'row': {
          'id': 'remote',
          'name': '云端增量',
          'start_date': '2026-01-01',
          'end_date': '2026-06-01',
          'total_teaching_weeks': 20,
          'week1_start_date': '2026-01-01',
          'is_active': 0,
        }
      }
    ]);
    api.bootstrapRequests = 0;
    api.snapshotRequests = 0;
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    expect(api.snapshotRequests, 0);
    expect(api.bootstrapRequests, 0);
    expect(
        db
            .select("SELECT name FROM semesters WHERE id='remote'")
            .single['name'],
        '云端增量');
    expect(
        db
            .select("SELECT name FROM semesters WHERE id='local'")
            .single['name'],
        '本机未传');
    expect(find.text('立即保存'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('generation mismatch keeps local rows and offers recovery',
      (tester) async {
    final api = MemoryCloud();
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    db.execute(
        "INSERT INTO semesters(id,name,start_date,end_date,total_teaching_weeks,week1_start_date,is_active) VALUES('keep','保留本机','2026-01-01','2026-06-01',20,'2026-01-01',1)");
    await tester.pumpWidget(const SizedBox());
    api.generation = 'other-generation';
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    expect(find.textContaining('本机资料已保留'), findsWidgets);
    expect(find.text('备份后使用云端资料'), findsOneWidget);
    expect(
        db.select("SELECT name FROM semesters WHERE id='keep'").single['name'],
        '保留本机');
    expect(db.select('SELECT generation FROM sync_meta WHERE id=1').single['generation'],
        isNot(null));
    expect(api.bootstrapRequests, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('invalid cursor keeps local data without resetting sync state',
      (tester) async {
    final api = MemoryCloud();
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    final generationBefore =
        db.select('SELECT generation FROM sync_meta WHERE id=1').single['generation'];
    db.execute('UPDATE sync_meta SET cursor=999 WHERE id=1');
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    expect(find.textContaining('本机资料已保留'), findsWidgets);
    expect(
        db.select('SELECT generation FROM sync_meta WHERE id=1').single['generation'],
        generationBefore);
    expect(db.select('SELECT cursor FROM sync_meta WHERE id=1').single['cursor'], 999);
    expect(api.bootstrapRequests, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('paged incremental pull applies every change group', (tester) async {
    final api = MemoryCloud();
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    for (var i = 0; i < 35; i++) {
      api.enqueuePullChange([
        {
          'table': 'semesters',
          'key': '["s$i"]',
          'version': 1,
          'row': {
            'id': 's$i',
            'name': '学期$i',
            'start_date': '2026-01-01',
            'end_date': '2026-06-01',
            'total_teaching_weeks': 20,
            'week1_start_date': '2026-01-01',
            'is_active': 0,
          }
        }
      ]);
    }
    api.pullRequests = 0;
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    expect(api.pullRequests, greaterThanOrEqualTo(2));
    expect(db.select('SELECT count(*) n FROM semesters').single['n'], 35);
    await tester.pumpWidget(const SizedBox());
  });

  Future<void> openRecovery(WidgetTester tester, MemoryCloud api) async {
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    File('${directory.path}/cloud-state.json').writeAsStringSync('{broken');
    db.execute(
        "INSERT INTO semesters(id,name,start_date,end_date,total_teaching_weeks,week1_start_date,is_active) VALUES('private','本机待保存','2026-01-01','2026-06-01',20,'2026-01-01',1)");
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
  }

  testWidgets('cloud restore drops abandoned local edits and does not journal the import',
      (tester) async {
    final api = MemoryCloud();
    await openRecovery(tester, api);
    final pushes = api.pushRequests;
    await tester.tap(find.text('备份后使用云端资料'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('备份并恢复'));
    await tester.pumpAndSettle();
    expect(find.text('工作台'), findsOneWidget);
    expect(db.select("SELECT id FROM semesters WHERE id='private'"), isEmpty);
    expect(db.select('SELECT count(*) n FROM sync_pending').first['n'], 0);
    expect(
        db.select(
            "SELECT count(*) n FROM sync_journal WHERE table_name='semesters' AND record_key='[\"private\"]'").first['n'],
        0);
    expect(api.pushRequests, pushes);
    expect(
        ((api.pack!['tables'] as Map)['semesters'] as List?) ?? const [],
        isEmpty);
    await tester.pumpWidget(const SizedBox());
    File('${directory.path}/cloud-state.json').writeAsStringSync('{broken');
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    await tester.tap(find.text('备份后使用云端资料'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('备份并恢复'));
    await tester.pumpAndSettle();
    expect(find.text('工作台'), findsOneWidget);
    expect(db.select('SELECT generation FROM sync_meta WHERE id=1').single['generation'],
        api.generation);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('backup failure and a changed cloud revision keep the local database',
      (tester) async {
    final api = MemoryCloud();
    await openRecovery(tester, api);
    File('${directory.path}/recovery').writeAsStringSync('not-a-directory');
    await tester.tap(find.text('备份后使用云端资料'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('备份并恢复'));
    await tester.pumpAndSettle();
    expect(find.textContaining('备份失败'), findsWidgets);
    expect(db.select("SELECT name FROM semesters WHERE id='private'").single['name'],
        '本机待保存');
    File('${directory.path}/recovery').deleteSync();
    var snapshots = 0;
    api.beforeSnapshot = () {
      snapshots++;
      if (snapshots == 2) api.revision++;
    };
    await tester.tap(find.text('备份后使用云端资料'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('备份并恢复'));
    await tester.pumpAndSettle();
    expect(find.textContaining('云端资料已变化'), findsWidgets);
    expect(db.select("SELECT name FROM semesters WHERE id='private'").single['name'],
        '本机待保存');
    expect(db.select('SELECT count(*) n FROM sync_pending').first['n'], 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an interrupted cloud restore can be retried without uploading abandoned edits',
      (tester) async {
    final api = MemoryCloud();
    await openRecovery(tester, api);
    api.bootstrapFailure = CloudFailure('恢复中断', 500);
    await tester.tap(find.text('备份后使用云端资料'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('备份并恢复'));
    await tester.pumpAndSettle();
    expect(find.textContaining('同步基准尚未建立'), findsWidgets);
    expect(db.select("SELECT id FROM semesters WHERE id='private'"), isEmpty);
    expect(db.select('SELECT count(*) n FROM sync_pending').first['n'], 0);
    final pushes = api.pushRequests;
    api.bootstrapFailure = null;
    await tester.tap(find.text('重新连接'));
    await tester.pumpAndSettle();
    expect(find.text('工作台'), findsOneWidget);
    expect(db.select("SELECT id FROM semesters WHERE id='private'"), isEmpty);
    expect(api.pushRequests, pushes);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('institution rules name a sync failure instead of membership expiry',
      (tester) async {
    addTearDown(() => RulesInstitutionService.readOnlyExplanation = null);
    db.execute('PRAGMA query_only=1');
    RulesInstitutionService.readOnlyExplanation = () =>
        '同步尚未恢复，资料只读：不能修改机构规则。尚未保存到云端：关联资料不完整（错误代码：CLOUD_422）';
    await tester.pumpWidget(MaterialApp(
        home: RulesInstitutionSettingsDialog(
            ui: RulesUi(db, null), institutionId: 'inst-default')));
    await tester.pumpAndSettle();
    expect(find.textContaining('同步尚未恢复'), findsOneWidget);
    expect(find.textContaining('会员已到期'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('startup_operation_reused_does_not_offer_baseline_recovery',
      (tester) async {
    final api = MemoryCloud();
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    db.execute("UPDATE user_preferences SET wake_time='07:21'");
    api.pushFailure = CloudFailure('无法连接云端，请检查网络后重试');
    await tester.tap(find.text('立即保存'));
    await tester.pumpAndSettle();
    expect(db.select('SELECT count(*) n FROM sync_journal').first['n'],
        greaterThan(0));
    await tester.pumpWidget(const SizedBox());
    api.pushFailure =
        CloudFailure('重复操作内容不一致', 409, 'E_OPERATION_REUSED');
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    expect(find.text('备份后使用云端资料'), findsNothing);
    expect(find.textContaining('请先备份，再选择恢复方式'), findsNothing);
    expect(find.textContaining('本机资料已保留'), findsNothing);
    expect(db.select('SELECT count(*) n FROM sync_journal').first['n'],
        greaterThan(0));
    expect(
        db.select('SELECT paused, reason FROM sync_pause WHERE id=1').single,
        containsPair('reason', 'operation_reused'));
    expect(
        db.select("SELECT wake_time FROM user_preferences").single['wake_time'],
        '07:21');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('generation_mismatch_still_offers_baseline_recovery',
      (tester) async {
    final api = MemoryCloud();
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    db.execute(
        "INSERT INTO semesters(id,name,start_date,end_date,total_teaching_weeks,week1_start_date,is_active) VALUES('keep-gen','保留本机','2026-01-01','2026-06-01',20,'2026-01-01',1)");
    await tester.pumpWidget(const SizedBox());
    api.generation = 'other-generation';
    api.pullFailure =
        CloudFailure('同步基准已变化，请重新连接并保留待提交资料', 409, 'E_GENERATION');
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    expect(find.textContaining('本机资料已保留'), findsWidgets);
    expect(find.text('备份后使用云端资料'), findsOneWidget);
    expect(
        db.select("SELECT name FROM semesters WHERE id='keep-gen'").single['name'],
        '保留本机');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('pending_operation_body_is_immutable_after_first_dispatch',
      (tester) async {
    final api = MemoryCloud();
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    final file = File('${directory.path}/cloud-state.json');
    final state = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    state['cleanup'] = {
      'removed': {'orphan_a': 1},
      'detached': <String, int>{},
    };
    file.writeAsStringSync(jsonEncode(state));
    db.execute("UPDATE user_preferences SET wake_time='07:22'");
    api.pushFailure = CloudFailure('无法连接云端，请检查网络后重试');
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    expect(api.pushBodies, isNotEmpty);
    final first = api.pushBodies.last;
    expect(jsonDecode(first)['cleanup'], isNotNull);
    await tester.pumpWidget(const SizedBox());
    final again = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    again['cleanup'] = {
      'removed': {'orphan_b': 2},
      'detached': <String, int>{},
    };
    file.writeAsStringSync(jsonEncode(again));
    api.pushBodies.clear();
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    expect(api.pushBodies, isNotEmpty);
    expect(api.pushBodies.last, first);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('conflict_diagnostics_include_codes_and_are_redacted',
      (tester) async {
    final api = MemoryCloud();
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    db.execute("UPDATE user_preferences SET wake_time='07:23'");
    api.conflictReply = {
      'conflicts': [
        {
          'table': 'user_preferences',
          'key': '["default"]',
          'version': 2,
          'code': 'E_FIELD_GROUP',
          'row': {'id': 1, 'wake_time': '06:00'}
        }
      ]
    };
    await tester.tap(find.text('立即保存'));
    await tester.pumpAndSettle();
    await WorkspaceDiagnostics.of(db)?.flush();
    final log = File('${directory.path}/diagnostics/runtime.jsonl');
    expect(log.existsSync(), isTrue);
    final text = log.readAsStringSync();
    expect(text, contains('sync.conflict'));
    expect(text, contains('E_FIELD_GROUP'));
    expect(text, isNot(contains('07:23')));
    expect(text, isNot(contains('wake_time')));
    expect(text, isNot(contains('user_preferences')));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('field group pause uses dedicated copy', (tester) async {
    final api = MemoryCloud();
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    db.execute("UPDATE user_preferences SET wake_time='07:24'");
    api.conflictReply = {
      'conflicts': [
        {
          'table': 'user_preferences',
          'key': '["default"]',
          'version': 1,
          'code': 'E_FIELD_GROUP',
          'row': db.select('SELECT * FROM user_preferences').single
        }
      ]
    };
    await tester.tap(find.text('立即保存'));
    await tester.pumpAndSettle();
    expect(find.textContaining('有修改被云端规则拒绝，本地修改已保留'), findsWidgets);
    expect(find.textContaining('同步冲突反复出现'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('startup_respects_existing_pause', (tester) async {
    final api = MemoryCloud();
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    db.execute("UPDATE user_preferences SET wake_time='07:31'");
    api.pushFailure = CloudFailure('无法连接云端，请检查网络后重试');
    await tester.tap(find.text('立即保存'));
    await tester.pumpAndSettle();
    expect(db.select('SELECT count(*) n FROM sync_journal').first['n'],
        greaterThan(0));
    db.execute(
        "UPDATE sync_pause SET paused=1, reason='no_progress', generation=? WHERE id=1",
        [api.generation]);
    await tester.pumpWidget(const SizedBox());
    api.pushFailure = null;
    api.pushRequests = 0;
    api.pushBodies.clear();
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    expect(api.pushRequests, 0);
    expect(
        db.select('SELECT paused FROM sync_pause WHERE id=1').single['paused'],
        1);
    expect(db.select('SELECT count(*) n FROM sync_journal').first['n'],
        greaterThan(0));
    expect(
        db.select("SELECT wake_time FROM user_preferences").single['wake_time'],
        '07:31');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('pull_recomputes_push_admission', (tester) async {
    final api = MemoryCloud();
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    db.execute(
        "INSERT INTO semesters(id,name,start_date,end_date,total_teaching_weeks,week1_start_date,is_active) VALUES('s-pull','本机学期','2026-01-01','2026-06-01',20,'2026-01-01',0)");
    await tester.tap(find.text('立即保存'));
    await tester.pumpAndSettle();
    db.execute("UPDATE semesters SET name='本机已改' WHERE id='s-pull'");
    db.execute("UPDATE user_preferences SET wake_time='07:33'");
    api.enqueuePullChange([
      {
        'table': 'semesters',
        'key': '["s-pull"]',
        'version': 2,
        'row': {
          'id': 's-pull',
          'name': '云端已改',
          'start_date': '2026-01-01',
          'end_date': '2026-06-01',
          'total_teaching_weeks': 20,
          'week1_start_date': '2026-01-01',
          'is_active': 0,
        }
      }
    ]);
    api.pushRequests = 0;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(db.select('SELECT count(*) n FROM sync_conflicts').first['n'],
        greaterThan(0));
    expect(api.pushRequests, greaterThan(0));
    expect(
        db.select("SELECT name FROM semesters WHERE id='s-pull'").single['name'],
        '本机已改');
    expect(
        db.select("SELECT wake_time FROM user_preferences").single['wake_time'],
        '07:33');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('manual_retry_does_not_claim_resolution', (tester) async {
    final api = MemoryCloud();
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    db.execute("UPDATE user_preferences SET wake_time='07:32'");
    api.conflictReply = {
      'conflicts': [
        {
          'table': 'user_preferences',
          'key': '["default"]',
          'version': 1,
          'code': 'E_FIELD_GROUP',
          'row': db.select('SELECT * FROM user_preferences').single
        }
      ]
    };
    await tester.tap(find.text('立即保存'));
    await tester.pumpAndSettle();
    expect(
        db.select('SELECT paused FROM sync_pause WHERE id=1').single['paused'],
        1);
    expect(find.text('检查并重试'), findsOneWidget);
    await tester.tap(find.text('检查并重试'));
    await tester.pumpAndSettle();
    expect(
        db.select('SELECT paused FROM sync_pause WHERE id=1').single['paused'],
        1);
    expect(
        db.select("SELECT wake_time FROM user_preferences").single['wake_time'],
        '07:32');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('shared_account_budget_survives_foreground_resume',
      (tester) async {
    final budget = SyncRequestBudget(limit: 3);
    final api = MemoryCloud();
    await tester.pumpWidget(view(api, requestBudget: budget));
    await tester.pumpAndSettle();
    while (budget.allow()) {
      budget.noteRequest();
    }
    expect(budget.blocked, isTrue);
    api.pushRequests = 0;
    api.pullRequests = 0;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(api.pushRequests, 0);
    expect(api.pullRequests, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('manual_retry_respects_retry_after', (tester) async {
    final api = MemoryCloud();
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    db.execute("UPDATE user_preferences SET wake_time='07:41'");
    api.pushFailure = CloudFailure(
        '请求过于频繁，请稍后重试', 429, null, false, const Duration(seconds: 30));
    await tester.tap(find.text('立即保存'));
    await tester.pumpAndSettle();
    final pushes = api.pushRequests;
    api.pushFailure = null;
    await tester.tap(find.text('立即保存'));
    await tester.pumpAndSettle();
    expect(api.pushRequests, pushes);
    expect(
        db.select("SELECT wake_time FROM user_preferences").single['wake_time'],
        '07:41');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('regular_pull_refreshes_schema_without_mutating_pending_body',
      (tester) async {
    final api = MemoryCloud()
      ..schema = 50
      ..columns = {
        for (final table in syncKeys.keys)
          table: table == 'user_preferences'
              ? ['id', 'wake_time']
              : db
                  .select('PRAGMA table_info("$table")')
                  .map((c) => c['name'] as String)
                  .toList(),
        'sync_resources': ['name', 'content'],
      };
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    db.execute("UPDATE user_preferences SET wake_time='07:42'");
    api.pushFailure = CloudFailure('无法连接云端，请检查网络后重试');
    await tester.tap(find.text('立即保存'));
    await tester.pumpAndSettle();
    final pending = db.select('SELECT body FROM sync_pending').first['body'];
    api.columns = {
      for (final table in syncKeys.keys)
        table: db
            .select('PRAGMA table_info("$table")')
            .map((c) => c['name'] as String)
            .where((c) =>
                table != 'user_preferences' ||
                !RecordSyncStore.localPreferences.contains(c))
            .toList(),
      'sync_resources': ['name', 'content'],
    };
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(db.select('SELECT body FROM sync_pending').first['body'], pending);
    expect(
        db
            .select(
                "SELECT sql FROM sqlite_master WHERE name='sync_user_preferences_update'")
            .single['sql'] as String,
        contains('sleep_time'));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('cleanup_only_has_explicit_supported_operation', (tester) async {
    final api = MemoryCloud();
    await tester.pumpWidget(view(api));
    await tester.pumpAndSettle();
    api.pushBodies.clear();
    api.pushRequests = 0;
    // Drive the same cleanup-only payload the workspace uses after local repair.
    final receipt = await api.request('POST', '/v2/sync/push', {
      'generation': api.generation,
      'operationId': 'cleanuponly000001',
      'records': <Object?>[],
      'cleanup': {
        'removed': {'salary_institution_grade_rates': 1}
      },
    });
    expect(receipt['cleanup']['removed']['salary_institution_grade_rates'], 1);
    await expectLater(
        api.request('POST', '/v2/sync/push', {
          'generation': api.generation,
          'operationId': 'emptyrecords000001',
          'records': <Object?>[],
        }),
        throwsA(isA<CloudFailure>().having((e) => e.status, 'status', 400)));
    await tester.pumpWidget(const SizedBox());
  });
}




