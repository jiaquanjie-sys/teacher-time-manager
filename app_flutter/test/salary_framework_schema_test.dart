import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/domain/models/data_pack.dart';
import 'package:teacher_time_manager/domain/services/data_pack_service.dart';
import 'package:teacher_time_manager/domain/services/salary_write_guard.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<MigrationScript> scripts;
  late Directory temp;
  setUpAll(() async {
    scripts = await FilesystemMigrationSource(findRepoRoot()!).loadAll();
  });
  setUp(() async => temp = await Directory.systemTemp.createTemp('ttm-framework-'));
  tearDown(() => temp.deleteSync(recursive: true));

  Database open({int upTo = 1 << 30}) {
    final db = sqlite3.openInMemory()..execute('PRAGMA foreign_keys=ON');
    addTearDown(db.dispose);
    const MigrationRunner()
        .run(db, scripts.where((s) => s.version <= upTo).toList());
    return db;
  }

  List<String> columns(Database db, String table) => db
      .select('PRAGMA table_info("$table")')
      .map((r) => r['name'] as String)
      .toList();
  int visible(Database db, String id) => db.select(
      'SELECT user_visible FROM salary_institutions WHERE id=?',
      [id]).single['user_visible'] as int;
  Matcher rejected(String message) => throwsA(isA<SqliteException>()
      .having((e) => e.message, 'message', contains(message)));

  void seedHistory(Database db) {
    db.execute('''
INSERT INTO salary_institutions(id,name,created_at,updated_at,calc_mode,official_institution_id,calculation_group_id)
  VALUES('inst-x','私课','t','t','rules','official-x','g1');
INSERT INTO tutoring_classes(id,name,created_at,updated_at,institution_id) VALUES('c1','学生甲','t','t','inst-x');
INSERT INTO tutoring_sessions(id,class_id,scheduled_at,status,created_at,updated_at,institution_id,pricing_order_key,occurrence_timezone,occurrence_local_date)
  VALUES('s1','c1','2026-11-02T01:00:00.000Z','completed','t','t','inst-x','2026-11-02T01:00:00.000Z|0|s1','Asia/Shanghai','2026-11-02');
INSERT INTO user_rule_packages VALUES('u.pkg','1.0.0','${'a' * 64}','authored',NULL,'{}',0,'t','t');
INSERT INTO salary_calculation_groups(id,name,created_at,updated_at) VALUES('g1','主合同','t','t');
INSERT INTO institution_rule_revisions VALUES('r1','inst-x','u.pkg','1.0.0','user','${'a' * 64}','{"hourly":"100"}','','t');
INSERT INTO institution_rule_effective_events(id,institution_id,stage,revision_id,effective_from,created_at) VALUES('e1','inst-x','session','r1','2026-11-01','t');
INSERT INTO salary_group_rule_revisions VALUES('gr1','g1','u.pkg','1.0.0','user','${'a' * 64}','{}','','t');
INSERT INTO salary_group_rule_effective_events(id,group_id,stage,revision_id,effective_from,created_at) VALUES('ge1','g1','period','gr1','2026-11-01','t');
INSERT INTO salary_group_membership_events(id,group_id,institution_id,action,effective_from,created_at) VALUES('m1','g1','inst-x','join','2026-11-01','t');
INSERT INTO custom_field_definitions(id,package_id,field_key,schema_version,owner_type,value_type,created_at,updated_at)
  VALUES('u.pkg:renewed:1','u.pkg','renewed',1,'student','bool','t','t');
INSERT INTO custom_field_values VALUES('u.pkg:renewed:1','student','c1','true','t');
INSERT INTO salary_obligations VALUES('conversion_reward:s1','conversion_reward','s1','c1','inst-x','r1','origin',
  '{"student":{"id":"c1"},"grade":{"key":"senior_1"}}','hours','1.67','1.67','active',NULL,'{}','k1','t','t');
INSERT INTO salary_obligation_events(id,obligation_id,event_type,order_key,created_at) VALUES('oe1','conversion_reward:s1','created','k1','t');
INSERT INTO salary_ledger_entries(id,source_type,source_id,scope_id,line_id,amount_fen,revision_id,confirmed_at,created_at)
  VALUES('l1','session','s1','inst-x','regular',18000,'r1','t','t');
INSERT INTO salary_period_records(id,calculation_scope,scope_id,period_type,period_key,period_start,period_end,period_timezone,line_id,settlement,amount_fen,status,locked_at,created_at,updated_at)
  VALUES('p1','group','g1','calendar_month','2026-11','2026-11-01','2026-12-01','Asia/Shanghai','overtime','lock_on_period_end',7200,'locked','t','t','t');
INSERT INTO rule_migration_state(id,scope_type,scope_id,status,effective_path,effective_from,migration_operation_id,updated_at)
  VALUES('institution:inst-x','institution','inst-x','active','initial','2026-11-01','op1','t');
INSERT INTO rule_migration_backup VALUES('b1','op1','salary_record','sr1','inst-x','{"amount":180}','t');
INSERT INTO salary_adjustment_suggestions(id,source_type,source_id,scope_id,period_key,line_id,entry_id,current_fen,expected_fen,reason,created_at,updated_at)
  VALUES('sg1','session','s1','inst-x','2026-11','regular','l1',18000,19000,'已结算记录的源数据已变化','t','t');
INSERT INTO student_institution_events(id,operation_id,student_id,from_institution_id,to_institution_id,from_grade_level,to_grade_level,effective_from,mode,session_changes,created_at)
  VALUES('mv1','op-move','c1',NULL,'inst-x','senior_1','senior_1','2026-11-01','framework','[{"sessionId":"s1","fromInstitutionId":null,"toInstitutionId":"inst-x"}]','t');
''');
  }

  test('the migration runner keeps trigger bodies whole', () {
    final db = sqlite3.openInMemory();
    addTearDown(db.dispose);
    const MigrationRunner().run(db, [
      const MigrationScript(
          relativePath: 'migrations/001_trigger.sql',
          version: 1,
          sql: '''
CREATE TABLE t(id INTEGER PRIMARY KEY, v TEXT);
-- two statements inside one trigger body
CREATE TRIGGER t_keep BEFORE DELETE ON t
BEGIN
  SELECT CASE WHEN OLD.v = 'keep' THEN RAISE(ABORT, 'kept') END;
  SELECT 1;
END;
INSERT INTO t(v) VALUES ('keep');
''')
    ]);
    expect(() => db.execute('DELETE FROM t'), rejected('kept'));
    expect(db.select('SELECT version FROM schema_version').single['version'], 1);
  });

  test('a fresh database reaches schema 69 and hides unreferenced seed institutions', () {
    final db = open();
    expect(db.select('SELECT MAX(version) v FROM schema_version').single['v'], 69);
    expect(columns(db, 'tutoring_sessions'), contains('occurrence_local_time'));
    for (final table in DataPackService.salaryFrameworkTables) {
      expect(columns(db, table), isNotEmpty, reason: table);
    }
    expect(columns(db, 'salary_institutions'),
        containsAll(['official_institution_id', 'calculation_group_id', 'calc_mode', 'user_visible']));
    expect(columns(db, 'tutoring_sessions'),
        containsAll(['institution_id', 'pricing_order_key', 'occurrence_timezone', 'occurrence_local_date']));
    expect(
        db.select('SELECT id,calc_mode,user_visible FROM salary_institutions ORDER BY id')
            .map((r) => [r['id'], r['calc_mode'], r['user_visible']]),
        [['inst-default', 'legacy', 0], ['inst-ruixue', 'legacy', 0]]);
    // Historical references must not bring a hidden legacy institution back.
    db.execute(
        "INSERT INTO tutoring_classes(id,name,created_at,updated_at,institution_id) VALUES('c1','学生','t','t','inst-ruixue')");
    expect([visible(db, 'inst-ruixue'), visible(db, 'inst-default')], [0, 0]);
    db.execute("UPDATE salary_institutions SET user_visible=0 WHERE id='inst-ruixue'");
    expect(visible(db, 'inst-ruixue'), 0);
    db.execute(
        "INSERT INTO institution_staff_reviews VALUES('rv','inst-default','张老师','consultant',5,'好','t','t')");
    expect(visible(db, 'inst-default'), 0);
    expect(columns(db, 'custom_tasks'), contains('salary_amount'));
  });

  test('upgrading from schema 49 keeps referenced seeds visible and existing rows legacy', () {
    final db = open(upTo: 49);
    db.execute('''
INSERT INTO salary_institutions(id,name,created_at,updated_at) VALUES('inst-own','私课','t','t');
INSERT INTO tutoring_classes(id,name,created_at,updated_at,institution_id) VALUES('c1','学生','t','t','inst-default');
INSERT INTO tutoring_sessions(id,class_id,scheduled_at,status,created_at,updated_at) VALUES('s1','c1','2026-11-01T01:00:00.000Z','completed','t','t');
INSERT INTO salary_records(id,session_id,calculated_amount,created_at) VALUES('sr1','s1',180,'t');
''');
    final report = const MigrationRunner().run(db, scripts);
    expect(report.appliedVersions, [50, 51, 52, 53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63, 64, 65, 66, 67, 68, 69]);
    expect(
        db.select('SELECT id,calc_mode,user_visible FROM salary_institutions ORDER BY id')
            .map((r) => [r['id'], r['calc_mode'], r['user_visible']]),
        [['inst-default', 'legacy', 1], ['inst-own', 'legacy', 1], ['inst-ruixue', 'legacy', 0]]);
    expect(db.select('SELECT institution_id,pricing_order_key FROM tutoring_sessions').single.values, [null, null]);
    expect(db.select('SELECT calculated_amount FROM salary_records').single['calculated_amount'], 180);
    expect(db.select('PRAGMA foreign_key_check'), isEmpty);
  });

  test('a copy of a real account database upgrades in place', () {
    final source = File(Platform.environment['TTM_TEST_UPGRADE_DB']!);
    final copy = p.join(temp.path, 'data.db');
    source.copySync(copy);
    final db = sqlite3.open(copy)..execute('PRAGMA foreign_keys=ON');
    addTearDown(db.dispose);
    final before = db.select('SELECT count(*) n FROM salary_records').single['n'];
    final beforeSum =
        db.select('SELECT ROUND(SUM(calculated_amount), 2) s FROM salary_records').single['s'];
    const MigrationRunner().run(db, scripts);
    expect(db.select('SELECT MAX(version) v FROM schema_version').single['v'],
        scripts.map((s) => s.version).reduce((a, b) => a > b ? a : b));
    expect(db.select('SELECT count(*) n FROM salary_records').single['n'], before);
    expect(db.select('SELECT ROUND(SUM(calculated_amount), 2) s FROM salary_records').single['s'],
        beforeSum);
    expect(columns(db, 'tutoring_sessions'), contains('occurrence_local_time'));
    expect(columns(db, 'salary_adjustment_suggestions'),
        containsAll(['id', 'source_type', 'source_id', 'status', 'server_revision']));
    expect(db.select('SELECT count(*) n FROM salary_adjustment_suggestions').single['n'], 0);
    expect(
        db.select("SELECT id FROM salary_institutions WHERE user_visible=0 AND id IN "
            "(SELECT institution_id FROM tutoring_classes WHERE institution_id IS NOT NULL)"),
        isEmpty);
    expect(db.select("SELECT count(*) n FROM salary_institutions WHERE calc_mode<>'legacy'").single['n'], 0);
    expect(db.select('PRAGMA integrity_check').single.values.single, 'ok');
    expect(db.select('PRAGMA foreign_key_check'), isEmpty);
  }, skip: Platform.environment['TTM_TEST_UPGRADE_DB'] == null
      ? 'Set TTM_TEST_UPGRADE_DB to a copy of an account data.db'
      : false);

  group('confirmed salary history', () {
    late Database db;
    setUp(() {
      db = open();
      seedHistory(db);
    });

    test('ledger entries only move from confirmed to settled; corrections are appended', () {
      expect(() => db.execute("UPDATE salary_ledger_entries SET amount_fen=1 WHERE id='l1'"), rejected('不可修改'));
      expect(() => db.execute("DELETE FROM salary_ledger_entries WHERE id='l1'"), rejected('不可删除'));
      db.execute("UPDATE salary_ledger_entries SET amount_fen=amount_fen WHERE id='l1'");
      db.execute("UPDATE salary_ledger_entries SET status='settled',settled_at='t2' WHERE id='l1'");
      expect(() => db.execute("UPDATE salary_ledger_entries SET settled_at='t3' WHERE id='l1'"), rejected('不可修改'));
      expect(() => db.execute("UPDATE salary_ledger_entries SET status='confirmed',settled_at=NULL WHERE id='l1'"), rejected('不可修改'));
      db.execute('''INSERT INTO salary_ledger_entries(id,source_type,source_id,scope_id,line_id,entry_kind,amount_fen,reverses_entry_id,reason,confirmed_at,created_at)
        VALUES('l2','session','s1','inst-x','regular','reversal',-18000,'l1','录入纠错','t','t')''');
      expect(() => db.execute('''INSERT INTO salary_ledger_entries(id,source_type,source_id,scope_id,line_id,entry_kind,amount_fen,reverses_entry_id,reason,confirmed_at,created_at)
        VALUES('l3','session','s1','inst-x','regular','reversal',-18000,'l1','重复冲销','t','t')'''), rejected('UNIQUE'));
      expect(() => db.execute('''INSERT INTO salary_ledger_entries(id,source_type,source_id,scope_id,line_id,amount_fen,confirmed_at,created_at)
        VALUES('l4','session','s1','inst-x','regular',-1,'t','t')'''), rejected('CHECK'));
    });

    test('revisions, effective events, membership history and backups are append-only', () {
      for (final sql in [
        "UPDATE institution_rule_revisions SET params_snapshot='{}' WHERE id='r1'",
        "UPDATE institution_rule_effective_events SET effective_from='2026-12-01' WHERE id='e1'",
        "UPDATE salary_group_rule_revisions SET content_hash='x' WHERE id='gr1'",
        "UPDATE salary_group_rule_effective_events SET kind='stop',revision_id=NULL WHERE id='ge1'",
        "UPDATE salary_group_membership_events SET action='leave' WHERE id='m1'",
        "UPDATE salary_obligation_events SET units='9' WHERE id='oe1'",
        "UPDATE rule_migration_backup SET payload='{}' WHERE id='b1'",
        "UPDATE user_rule_packages SET content='{\"x\":1}'",
        "UPDATE student_institution_events SET to_institution_id='inst-y' WHERE id='mv1'",
      ]) {
        expect(() => db.execute(sql), rejected('不'), reason: sql);
      }
      for (final table in [
        'institution_rule_revisions', 'institution_rule_effective_events', 'salary_group_rule_revisions',
        'salary_group_rule_effective_events', 'salary_group_membership_events', 'salary_obligation_events',
        'salary_obligations', 'rule_migration_backup', 'user_rule_packages', 'salary_calculation_groups',
        'custom_field_definitions', 'student_institution_events',
      ]) {
        expect(() => db.execute('DELETE FROM "$table"'), rejected('不'), reason: table);
      }
      db.execute("UPDATE user_rule_packages SET hidden=1,updated_at='t2'");
      db.execute("UPDATE salary_calculation_groups SET name='新名称',archived=1");
      db.execute("UPDATE custom_field_definitions SET label='续费',status='retired'");
      db.execute('''INSERT INTO institution_rule_effective_events(id,institution_id,stage,kind,effective_from,supersedes_event_id,reason,created_at)
        VALUES('e2','inst-x','session','stop','2026-12-01','e1','回退到旧算法','t')''');
      expect(() => db.execute('''INSERT INTO institution_rule_effective_events(id,institution_id,stage,revision_id,effective_from,supersedes_event_id,created_at)
        VALUES('e3','inst-x','session','r1','2027-01-01','e1','t')'''), rejected('UNIQUE'));
      // 学生移动记录（D56）：反向事件必须指向原事件，每条移动最多被反向一次。
      const reverse = "INSERT INTO student_institution_events(id,operation_id,kind,reverses_event_id,student_id,from_institution_id,"
          "to_institution_id,from_grade_level,to_grade_level,effective_from,mode,reason,created_at) "
          "VALUES(?,'op-back','reverse',?,'c1','inst-x','inst-y','senior_1','senior_1','2026-11-01','framework','回退到旧算法','t')";
      expect(() => db.execute(reverse, ['rv0', null]), rejected('CHECK'));
      db.execute(reverse, ['rv1', 'mv1']);
      expect(() => db.execute(reverse, ['rv2', 'mv1']), rejected('UNIQUE'));
    });

    test('obligations keep their pricing snapshot while their state advances', () {
      db.execute("UPDATE salary_obligations SET remaining='0',status='fulfilled',snapshot='{\"redeemed\":1}' WHERE id='conversion_reward:s1'");
      expect(() => db.execute("UPDATE salary_obligations SET pricing_context='{}' WHERE id='conversion_reward:s1'"), rejected('不可修改'));
      expect(() => db.execute("UPDATE salary_obligations SET revision_id='r2' WHERE id='conversion_reward:s1'"), rejected('不可修改'));
    });

    test('locked period amounts are only settled, never rewritten or removed', () {
      expect(() => db.execute("UPDATE salary_period_records SET amount_fen=1 WHERE id='p1'"), rejected('不可修改'));
      expect(() => db.execute("UPDATE salary_period_records SET status='void' WHERE id='p1'"), rejected('不可修改'));
      expect(() => db.execute("DELETE FROM salary_period_records WHERE id='p1'"), rejected('不可删除'));
      expect(() => db.execute('''INSERT INTO salary_period_records(id,calculation_scope,scope_id,period_type,period_key,period_start,period_end,period_timezone,line_id,settlement,amount_fen,status,locked_at,created_at,updated_at)
        VALUES('p2','group','g1','calendar_month','2026-11','2026-11-01','2026-12-01','Asia/Shanghai','overtime','lock_on_period_end',1,'locked','t','t','t')'''), rejected('UNIQUE'));
      db.execute("UPDATE salary_period_records SET status='settled',settled_at='t2',updated_at='t2' WHERE id='p1'");
      db.execute('''INSERT INTO salary_period_records(id,calculation_scope,scope_id,period_type,period_key,period_start,period_end,period_timezone,line_id,settlement,amount_fen,status,created_at,updated_at)
        VALUES('p3','group','g1','calendar_month','2026-12','2026-12-01','2027-01-01','Asia/Shanghai','overtime','realtime',10,'preview','t','t')''');
      db.execute("UPDATE salary_period_records SET amount_fen=20 WHERE id='p3'");
      db.execute("DELETE FROM salary_period_records WHERE id='p3'");
    });

    test('custom field ids are namespaced and values follow the declared owner', () {
      expect(() => db.execute('''INSERT INTO custom_field_definitions(id,package_id,field_key,schema_version,owner_type,value_type,created_at,updated_at)
        VALUES('renewed','other','renewed',1,'student','bool','t','t')'''), rejected('CHECK'));
      expect(() => db.execute("UPDATE custom_field_definitions SET value_type='number'"), rejected('不可修改'));
      expect(() => db.execute("INSERT INTO custom_field_values VALUES('u.pkg:renewed:1','lesson','s1','true','t')"), rejected('归属'));
      expect(() => db.execute("INSERT INTO custom_field_values VALUES('missing:x:1','student','c1','1','t')"), rejected('FOREIGN KEY'));
      db.execute("UPDATE custom_field_values SET value='false'");
      db.execute('DELETE FROM custom_field_values');
    });

    test('maintenance lifts the guard only inside its own savepoint', () {
      int guard() => db.select('SELECT maintenance FROM salary_write_guard').single['maintenance'] as int;
      expect(
          () => SalaryWriteGuard.maintenance(db, () {
                db.execute('DELETE FROM rule_migration_backup');
                throw StateError('abort');
              }),
          throwsStateError);
      expect(db.select('SELECT id FROM rule_migration_backup'), hasLength(1));
      expect(guard(), 0);
      SalaryWriteGuard.maintenance(db, () {
        SalaryWriteGuard.maintenance(db, () => db.execute("DELETE FROM salary_ledger_entries"));
        expect(guard(), 1);
      });
      expect(guard(), 0);
      expect(db.select('SELECT id FROM salary_ledger_entries'), isEmpty);
    });
  });

  test('data packs carry framework tables round trip and old packs import as legacy', () {
    final source = open();
    seedHistory(source);
    source.execute("UPDATE salary_ledger_entries SET status='settled',settled_at='t2'");
    final path = p.join(temp.path, 'full.ttmpack');
    final exported = DataPackService(source, clockIso: () => 't0')
        .exportToPath(path, const DataPackExportOptions(includeSkinFiles: false));
    expect((jsonDecode(File(path).readAsStringSync()) as Map)['schemaVersion'],63,
        reason:'数据包带上本机结构版本；旧包没有 salary_amount 时导入仍可写入，该列保持为空');
    for (final table in DataPackService.salaryFrameworkTables) {
      expect(exported.tableCounts[table], greaterThan(0), reason: table);
    }
    final target = open();
    seedHistory(target);
    // Restoring over existing confirmed history replaces it as a whole.
    DataPackService(target).importFromPath(path);
    for (final table in [...DataPackService.salaryFrameworkTables, 'salary_institutions', 'tutoring_sessions']) {
      expect(target.select('SELECT * FROM "$table" ORDER BY 1').map((r) => r.values).toList(),
          source.select('SELECT * FROM "$table" ORDER BY 1').map((r) => r.values).toList(),
          reason: table);
    }
    expect(target.select('SELECT maintenance FROM salary_write_guard').single['maintenance'], 0);

    final old = jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
    final tables = old['tables'] as Map<String, dynamic>;
    for (final table in DataPackService.salaryFrameworkTables) {
      tables.remove(table);
    }
    for (final row in tables['salary_institutions'] as List) {
      (row as Map).removeWhere((k, _) => ['official_institution_id', 'calculation_group_id', 'calc_mode', 'user_visible'].contains(k));
    }
    for (final row in tables['tutoring_sessions'] as List) {
      (row as Map).removeWhere((k, _) => ['institution_id', 'pricing_order_key', 'occurrence_timezone', 'occurrence_local_date'].contains(k));
    }
    old['schemaVersion'] = 49;
    final oldPath = p.join(temp.path, 'old.ttmpack');
    File(oldPath).writeAsStringSync(jsonEncode(old));
    Map<String, dynamic> accountState(Database db) {
      final row = db.select("SELECT status,details FROM rule_migration_state WHERE scope_type='account'").single;
      return {'status': row['status'], ...jsonDecode(row['details'] as String) as Map<String, dynamic>};
    }

    // Merging a pre-framework pack keeps the framework history and only flags the conversion.
    final merged = open();
    seedHistory(merged);
    merged.execute("INSERT INTO rule_migration_state(id,scope_type,status,updated_at) VALUES('account','account','active','t')");
    DataPackService(merged, clockIso: () => 't1').importFromPath(oldPath, mode: 'merge');
    expect(merged.select('SELECT id FROM salary_ledger_entries'), hasLength(1));
    expect(accountState(merged), {'status': 'active',
      DataPackService.legacyImportKey: {'packSchemaVersion': 49, 'mode': 'merge', 'importedAt': 't1'}});
    expect(merged.select("SELECT calc_mode FROM salary_institutions WHERE id='inst-x'").single['calc_mode'], 'rules',
        reason: '已经转成规则模式的机构不能被旧包改回旧算法');

    // Replacing with it clears the framework tables it replaces and hands the data to the assistant.
    DataPackService(target, clockIso: () => 't2').importFromPath(oldPath);
    for (final table in DataPackService.salaryFrameworkTables.where((t) => t != 'rule_migration_state')) {
      expect(target.select('SELECT 1 FROM "$table"'), isEmpty, reason: table);
    }
    expect(accountState(target), {'status': 'not_migrated',
      DataPackService.legacyImportKey: {'packSchemaVersion': 49, 'mode': 'replace', 'importedAt': 't2'}});
    expect(target.select("SELECT DISTINCT calc_mode FROM salary_institutions").map((r) => r['calc_mode']), ['legacy']);
    expect(target.select("SELECT user_visible FROM salary_institutions WHERE id='inst-x'").single['user_visible'], 1);
    expect(target.select('SELECT id FROM tutoring_sessions').map((r) => r['id']), ['s1']);
    expect(target.select('SELECT maintenance FROM salary_write_guard').single['maintenance'], 0);

    // An old label on a pack that already holds framework data is not a legacy pack.
    final relabelled = jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
    relabelled['schemaVersion'] = 49;
    File(oldPath).writeAsStringSync(jsonEncode(relabelled));
    DataPackService(target).importFromPath(oldPath);
    expect(target.select('SELECT id FROM salary_ledger_entries'), hasLength(1));
    expect(target.select("SELECT calc_mode FROM salary_institutions WHERE id='inst-x'").single['calc_mode'], 'rules');
    expect(target.select("SELECT details FROM rule_migration_state WHERE scope_type='account'"), isEmpty);
  });

  test('a custom task pack without salary_amount imports as no salary', () {
    final source = open();
    source.execute(
      "INSERT INTO custom_tasks(id,type_label,title,color,scheduled_at,duration_minutes,status,notes,created_at,updated_at) "
      "VALUES('t1','事务','旧任务','#22c55e','2026-03-10T01:00:00.000Z',30,'planned','','t','t')",
    );
    final path = p.join(temp.path, 'tasks.ttmpack');
    DataPackService(source, clockIso: () => 't0').exportToPath(
      path,
      const DataPackExportOptions(includeSkinFiles: false),
    );
    final pack = jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
    final rows = (pack['tables'] as Map)['custom_tasks'] as List;
    expect(rows, isNotEmpty);
    for (final row in rows) {
      (row as Map).remove('salary_amount');
    }
    File(path).writeAsStringSync(jsonEncode(pack));
    final target = open();
    DataPackService(target).importFromPath(path);
    expect(target.select("SELECT salary_amount FROM custom_tasks WHERE id='t1'").single['salary_amount'], isNull);
  });
}

