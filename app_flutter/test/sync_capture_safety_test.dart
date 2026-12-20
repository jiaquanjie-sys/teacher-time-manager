import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/domain/services/data_pack_service.dart';
import 'package:teacher_time_manager/domain/services/record_sync_store.dart';
import 'package:teacher_time_manager/domain/services/sync_schema_contract.dart';
import 'package:teacher_time_manager/domain/services/sync_schema_view.dart';

const newColumns = {
  'salary_institutions': ['official_institution_id', 'calculation_group_id', 'calc_mode', 'user_visible'],
  'tutoring_sessions': ['institution_id', 'pricing_order_key', 'occurrence_timezone', 'occurrence_local_date'],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<MigrationScript> scripts;
  late Database db;
  setUpAll(() async {
    scripts = await FilesystemMigrationSource(findRepoRoot()!).loadAll();
  });
  setUp(() {
    db = sqlite3.openInMemory();
    const MigrationRunner().run(db, scripts);
  });
  tearDown(() => db.dispose());

  final oldest = SyncSchemaView(null);
  final synced = [
    for (final t in DataPackService.importTableOrder)
      if (!['notification_jobs', 'public_calendar_holidays'].contains(t)) t
  ];
  List<String> pk(String table) {
    final cols = db.select('PRAGMA table_info("$table")').where((c) => (c['pk'] as int) > 0).toList()
      ..sort((a, b) => (a['pk'] as int).compareTo(b['pk'] as int));
    return cols.map((c) => c['name'] as String).toList();
  }

  // What each server generation sends in /v2/sync/bootstrap.
  Map<String, dynamic> oldServerKeys() => {
        for (final t in synced)
          if (oldest.knowsTable(t)) t: pk(t),
        'sync_resources': ['name'],
      };
  Map<String, dynamic> newServerKeys() => {for (final t in synced) t: pk(t), 'sync_resources': ['name']};
  Map<String, dynamic> newServerColumns() => {
        for (final t in synced)
          t: db.select('PRAGMA table_info("$t")').map((c) => c['name'] as String)
              .where((c) => t != 'user_preferences' || !RecordSyncStore.localPreferences.contains(c)).toList(),
        'sync_resources': ['name', 'content'],
      };
  String trigger(String name) =>
      db.select("SELECT sql FROM sqlite_master WHERE type='trigger' AND name=?", [name]).firstOrNull?['sql'] as String? ?? '';
  void ledger(String id) => db.execute('''INSERT INTO salary_ledger_entries(id,source_type,source_id,scope_id,line_id,amount_fen,confirmed_at,created_at)
      VALUES('$id','session','s1','inst-default','regular',100,'t','t')''');
  List<Map> records(Map<String, dynamic>? op) => List<Map>.from(op?['records'] as List? ?? const []);

  test('the desktop copy of the server sync contract matches the server file', () {
    final server = File('${findRepoRoot()!.path}/server/src/sync-schema.json').readAsStringSync();
    expect(jsonDecode(syncSchemaContractJson), jsonDecode(server));
  });

  test('schema 52 hides trial and reward tables that schema 59 accepts', () {
    expect(SyncSchemaView(52).knowsTable('trial_lessons'), isFalse);
    expect(SyncSchemaView(52).knowsTable('salary_rewards'), isFalse);
    expect(SyncSchemaView(59).knowsTable('trial_lessons'), isTrue);
    expect(SyncSchemaView(59).knowsTable('salary_rewards'), isTrue);
  });

  test('against an old server that declares no columns, framework tables and columns are never captured', () {
    final store = RecordSyncStore(db)..install(oldServerKeys());
    store.initialize({'generation': 'g', 'cursor': 0, 'records': []});
    for (final entry in newColumns.entries) {
      expect(store.columns[entry.key], isNot(containsAll(entry.value)));
      for (final column in entry.value) {
        expect(trigger('sync_${entry.key}_update'), isNot(contains('"$column"')));
      }
    }
    expect(trigger('sync_salary_ledger_entries_insert'), isEmpty);
    db.execute("UPDATE salary_institutions SET calc_mode='rules',official_institution_id='wxx' WHERE id='inst-default'");
    ledger('l1');
    expect(store.pendingCount, 0);
    db.execute("INSERT INTO salary_institutions(id,name,created_at,updated_at,calc_mode) VALUES('inst-x','私课','t','t','rules')");
    final op = store.prepare()!;
    expect(records(op).map((r) => r['table']), ['salary_institutions']);
    expect((records(op).single['row'] as Map).keys, isNot(contains('calc_mode')));
    expect((records(op).single['row'] as Map)['name'], '私课');

    final pack = {'schemaVersion': 50, 'tables': {
      'salary_institutions': [{'id': 'a', 'calc_mode': 'rules'}],
      'salary_ledger_entries': [{'id': 'l1'}],
    }, 'cleanup': {'removed': {'salary_ledger_entries': 1, 'courses': 2}}};
    expect(oldest.trimPack(pack), {'schemaVersion': 49, 'tables': {'salary_institutions': [{'id': 'a'}]},
      'cleanup': {'removed': {'courses': 2}}});
    expect(SyncSchemaView(50).trimPack(pack), pack);
  });

  test('a server that declares the columns gets them; switching servers shrinks and expands capture', () {
    final store = RecordSyncStore(db)..install(newServerKeys(), serverColumns: newServerColumns());
    store.initialize({'generation': 'g', 'cursor': 0, 'records': []});
    expect(trigger('sync_salary_institutions_update'), contains('"calc_mode"'));
    expect(trigger('sync_tutoring_sessions_insert'), contains('"pricing_order_key"'));
    db.execute("UPDATE salary_institutions SET calc_mode='rules' WHERE id='inst-default'");
    ledger('l1');
    final queuedTables = db
        .select('SELECT DISTINCT table_name FROM sync_journal')
        .map((row) => row['table_name'] as String)
        .toSet();
    expect(queuedTables, containsAll(['salary_institutions', 'salary_ledger_entries']));
    final institutionPayload = jsonDecode(db
        .select(
            "SELECT payload FROM sync_journal WHERE table_name='salary_institutions'")
        .first['payload'] as String) as Map;
    expect(institutionPayload['calc_mode'], 'rules');
    final wide = store.prepare()!;
    expect(records(wide), isNotEmpty);
    expect(
        records(wide).every((r) =>
            r['table'] == 'salary_institutions' ||
            r['table'] == 'salary_ledger_entries'),
        isTrue);

    // The same database later talks to an old server: the queued group and the
    // triggers shrink, so neither this client nor an older one pushes rejected data.
    store.install(oldServerKeys());
    expect(trigger('sync_salary_ledger_entries_insert'), isEmpty);
    expect(trigger('sync_salary_institutions_update'), isNot(contains('"calc_mode"')));
    final narrow = store.prepare()!;
    expect(narrow['operationId'], isNot(wide['operationId']));
    expect(records(narrow).map((r) => r['table']), ['salary_institutions']);
    expect((records(narrow).single['row'] as Map).keys, isNot(contains('calc_mode')));
    expect(db.select('SELECT count(*) n FROM sync_pending').single['n'], 1);
    ledger('l2');
    db.execute("UPDATE salary_institutions SET calc_mode='legacy' WHERE id='inst-default'");
    expect(db.select("SELECT count(*) n FROM sync_journal WHERE table_name='salary_ledger_entries' AND record_key='[\"l2\"]'").single['n'], 0);

    store.install(newServerKeys(), serverColumns: newServerColumns());
    expect(trigger('sync_salary_institutions_update'), contains('"calc_mode"'));
    expect(trigger('sync_salary_ledger_entries_insert'), isNotEmpty);
    ledger('l3');
    expect(db.select("SELECT count(*) n FROM sync_journal WHERE record_key='[\"l3\"]'").single['n'], 1);
  });

  test('a client that captures columns outside its server view settles on the trimmed receipt without resending', () {
    // Like 0.2.34 on a database migrated to 050: its triggers hold every local
    // column, while the server's view for it hides the new ones and drops them.
    final wide = newServerColumns();
    final store = RecordSyncStore(db)
      ..install(oldServerKeys(), serverColumns: {for (final t in oldServerKeys().keys) t: wide[t]});
    store.initialize({'generation': 'g', 'cursor': 0, 'records': [
      {'table': 'salary_institutions', 'key': '["inst-default"]', 'version': 1,
        'row': {for (final e in store.localRow('salary_institutions', '["inst-default"]')!.entries)
          if (!newColumns['salary_institutions']!.contains(e.key)) e.key: e.value}},
    ]});
    db.execute("UPDATE salary_institutions SET calc_mode='rules',teacher_name='王老师' WHERE id='inst-default'");
    final op = store.prepare()!;
    final sent = Map<String, dynamic>.from(records(op).single['row'] as Map);
    expect(sent['calc_mode'], 'rules');
    final visible = {for (final e in sent.entries) if (!newColumns['salary_institutions']!.contains(e.key)) e.key: e.value};
    final receipt = {'generation': 'g', 'cursor': 1, 'revision': 2, 'operationId': op['operationId'],
      'records': [{'table': 'salary_institutions', 'key': '["inst-default"]', 'version': 2, 'row': visible}]};
    store.accept(receipt);
    expect(store.pendingCount, 0);
    expect(db.select('SELECT count(*) n FROM sync_pending').single['n'], 0);
    expect(store.prepare(), isNull);
    final base = jsonDecode(db.select("SELECT payload FROM sync_base WHERE record_key='[\"inst-default\"]'").single['payload'] as String) as Map;
    expect(base.containsKey('calc_mode'), isFalse);
    expect(db.select("SELECT calc_mode,teacher_name FROM salary_institutions WHERE id='inst-default'").single.values, ['rules', '王老师']);
    // The same change arriving again by pull is already known and queues nothing.
    store.accept({...receipt, 'operationId': null}, pull: true);
    expect(store.pendingCount, 0);
    expect(store.conflicts, isEmpty);
    expect(store.prepare(), isNull);
  });

  test('reconnecting to an old server does not resend rows that differ only in columns it cannot see', () {
    db.execute("UPDATE salary_institutions SET calc_mode='rules',user_visible=1 WHERE id='inst-default'");
    db.execute("INSERT INTO tutoring_classes(id,name,created_at,updated_at,institution_id) VALUES('c1','学生','t','t','inst-default')");
    db.execute('''INSERT INTO tutoring_sessions(id,class_id,scheduled_at,status,created_at,updated_at,institution_id,occurrence_local_date)
      VALUES('s1','c1','2026-11-02T01:00:00.000Z','completed','t','t','inst-default','2026-11-02')''');
    final store = RecordSyncStore(db)..install(oldServerKeys());
    // The old server holds exactly what it can see of every local record.
    final remote = <Map<String, dynamic>>[];
    final tables = <String, List<Map<String, dynamic>>>{};
    for (final table in store.keys.keys) {
      for (final row in db.select('SELECT * FROM "$table"')) {
        final key = jsonEncode(store.keys[table]!.map((c) => row[c]).toList());
        final visible = store.localRow(table, key)!;
        expect(visible.keys, isNot(contains('calc_mode')));
        remote.add({'table': table, 'key': key, 'version': 1, 'row': visible});
        (tables[table] ??= []).add(visible);
      }
    }
    store.reconcileBootstrap({'generation': 'g', 'cursor': 0, 'records': remote, 'basePack': {'tables': tables}}, localClean: false);
    expect(store.pendingCount, 0);
    expect(store.conflicts, isEmpty);
    expect(db.select("SELECT calc_mode FROM salary_institutions WHERE id='inst-default'").single['calc_mode'], 'rules');
    expect(db.select("SELECT institution_id FROM tutoring_sessions WHERE id='s1'").single['institution_id'], 'inst-default');
  });
}
