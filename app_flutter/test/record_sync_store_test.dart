import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/domain/services/lesson_server_commit.dart';
import 'package:teacher_time_manager/domain/services/record_sync_store.dart';

void main() {
  late Database db;
  late RecordSyncStore store;
  setUp(() {
    db=sqlite3.openInMemory();
    db.execute('CREATE TABLE tasks(id TEXT PRIMARY KEY,name TEXT NOT NULL)');
    store=RecordSyncStore(db)..install({'tasks':['id']});
    store.initialize({'generation':'g','cursor':0,'records':[]});
  });
  tearDown(()=>db.dispose());
  test('failed bootstrap rolls back baseline writes and can be retried', () {
    db.execute('UPDATE sync_meta SET generation=NULL WHERE id=1');
    db.execute("INSERT INTO tasks VALUES('a','local')");
    final beforeJournal = store.pendingCount;
    Map<String,dynamic> boot(Object? name) => {
      'generation':'g2','cursor':2,'records':[
        {'table':'tasks','key':'["a"]','version':2,
          'row':{'id':'a','name':name}},
      ],
    };
    expect(() => store.reconcileBootstrap(boot(null), localClean:true), throwsA(isA<SqliteException>()));
    expect(store.generation, isNull);
    expect(db.select('SELECT * FROM sync_base'), isEmpty);
    expect(store.pendingCount, beforeJournal);
    expect(db.select('SELECT capture FROM sync_meta').single['capture'], 1);
    store.reconcileBootstrap(boot('remote'), localClean:true);
    expect(store.generation, 'g2');
    expect(store.localRow('tasks','["a"]')!['name'], 'remote');
    expect(db.select('SELECT version FROM sync_base').single['version'], 2);
  });
  test('field stamps keep the journal edit time of each changed field', () {
    db.execute("INSERT INTO tasks VALUES('a','first')");
    db.execute('UPDATE sync_journal SET edited_at=1000');
    db.execute("UPDATE tasks SET name='second' WHERE id='a'");
    db.execute('UPDATE sync_journal SET edited_at=2000 WHERE seq=(SELECT max(seq) FROM sync_journal)');
    final operation = store.prepare()!;
    final stamps = (operation['records'] as List).single['stamps'] as Map;
    expect(stamps['id']['updatedAt'], 1000);
    expect(stamps['name']['updatedAt'], 2000);
  });
  test('one record can be sealed without taking other pending edits', () {
    db.execute("INSERT INTO tasks VALUES('a','first')");
    db.execute("INSERT INTO tasks VALUES('b','second')");
    final sealed = store.sealRecord('tasks', '["a"]');
    expect(sealed, isNotNull);
    expect((sealed!['records'] as List).single['row']['name'], 'first');
    expect(store.hasOpenBatch, isTrue);
    final again = store.prepare()!;
    expect(again['operationId'], sealed['operationId']);
    expect((again['records'] as List), hasLength(1));
  });
  test('a conflict or a deferred amount is not a saved lesson', () {
    expect(
        () => LessonServerCommit.requireSaved({'conflicts': const []}),
        throwsA(isA<AppException>().having(
            (e) => e.message,
            'message',
            contains('本机已记为完成，云端尚未接受，修改已保留并等待处理'))));
    expect(
        () => LessonServerCommit.requireSaved({
              'salary': {'status': 'deferred'}
            }),
        throwsA(isA<LessonAmountPending>()));
    LessonServerCommit.requireSaved({'records': const []});
  });
  test('rebase_keeps_original_edit_time', () {
    db.execute('ALTER TABLE tasks ADD COLUMN note TEXT NOT NULL DEFAULT ""');
    store.install({'tasks': ['id']});
    store.initialize({
      'generation': 'g',
      'cursor': 1,
      'records': [
        {
          'table': 'tasks',
          'key': '["a"]',
          'version': 1,
          'row': {'id': 'a', 'name': 'first', 'note': ''}
        }
      ]
    });
    db.execute("INSERT INTO tasks VALUES('a','first','')");
    db.execute("UPDATE tasks SET name='local' WHERE id='a'");
    db.execute(
        'UPDATE sync_journal SET edited_at=2500 WHERE seq=(SELECT max(seq) FROM sync_journal)');
    final operation = store.prepare()!;
    store.accept({
      'generation': 'g',
      'operationId': operation['operationId'],
      'conflicts': [
        {
          'table': 'tasks',
          'key': '["a"]',
          'version': 2,
          'row': {'id': 'a', 'name': 'first', 'note': 'remote'}
        }
      ],
    });
    expect(store.conflicts, isEmpty);
    expect(store.localRow('tasks', '["a"]')!['name'], 'local');
    expect(store.localRow('tasks', '["a"]')!['note'], 'remote');
    final edited = db
        .select(
            'SELECT edited_at FROM sync_journal WHERE table_name=? AND record_key=? ORDER BY seq DESC LIMIT 1',
            ['tasks', '["a"]'])
        .single['edited_at'];
    expect(edited, 2500);
    final stamps =
        ((store.prepare()!['records'] as List).single as Map)['stamps'] as Map;
    expect(stamps['name']['updatedAt'], 2500);
  });
  test('pending_operation_migration_is_restart_safe', () {
    db.execute("INSERT INTO tasks VALUES('a','first')");
    final sealed = store.prepare()!;
    final body = jsonEncode(sealed);
    db.execute(
        'INSERT OR REPLACE INTO sync_pending(id,body,max_seq) VALUES(?,?,?)',
        [sealed['operationId'], body, 1]);
    final restarted = RecordSyncStore(db)..install({'tasks': ['id']});
    final again = restarted.prepare()!;
    expect(again['operationId'], sealed['operationId']);
    expect(jsonEncode(again['records']), jsonEncode(sealed['records']));
    expect(restarted.operationRoute(sealed['operationId'] as String),
        '/v2/sync/push');
  });
  test('journal commits and rolls back with business data',() {
    expect(()=>store.atomic(() {
      db.execute("INSERT INTO tasks VALUES('a','first')");
      throw StateError('abort');
    }),throwsStateError);
    expect(store.pendingCount,0);
    expect(db.select('SELECT * FROM tasks'),isEmpty);
  });
  test('old ACK preserves a newer local edit and retry body is immutable',() {
    db.execute("INSERT INTO tasks VALUES('a','first')");
    final op=store.prepare()!;
    db.execute("UPDATE tasks SET name='second' WHERE id='a'");
    expect(store.prepare(),op);
    store.accept({'generation':'g','operationId':op['operationId'],'records':[
      {'table':'tasks','key':'["a"]','version':1,'row':{'id':'a','name':'first'}}
    ]});
    expect(db.select('SELECT name FROM tasks').first['name'],'second');
    final next=store.prepare()!;
    expect((next['records'] as List).single['baseVersion'],1);
    expect((next['records'] as List).single['row']['name'],'second');
  });
  test('pull of own committed operation confirms lost ACK without conflict',() {
    db.execute("INSERT INTO tasks VALUES('a','first')");
    final op=store.prepare()!;
    store.accept({'generation':'g','cursor':1,'operationId':op['operationId'],'records':[
      {'table':'tasks','key':'["a"]','version':1,'row':{'id':'a','name':'first'}}
    ]},pull:true);
    expect(store.pendingCount,0);
    expect(store.cursor,1);
    expect(store.conflicts,isEmpty);
  });
  test('remote conflict preserves local edits and locks only that record',() {
    db.execute("INSERT INTO tasks VALUES('a','local')");
    store.accept({'generation':'g','cursor':1,'records':[
      {'table':'tasks','key':'["a"]','version':1,'row':{'id':'a','name':'remote'}}
    ]},pull:true);
    expect(store.conflicts,hasLength(1));
    expect(db.select('SELECT name FROM tasks').first['name'],'local');
    expect(()=>db.execute("UPDATE tasks SET name='unsafe' WHERE id='a'"),throwsException);
    db.execute("INSERT INTO tasks VALUES('b','independent')");
    expect(db.select('SELECT * FROM tasks'),hasLength(2));
  });
  test('triggers are rebuilt when a synced table gains a column',() {
    String triggers()=>db.select("SELECT group_concat(sql,';') s FROM sqlite_master WHERE type='trigger'").first['s'] as String;
    final before=triggers();
    store.install({'tasks':['id']});
    expect(triggers(),before);
    db.execute("INSERT INTO tasks VALUES('a','first')");
    store.accept({'generation':'g','operationId':store.prepare()!['operationId'],'records':[
      {'table':'tasks','key':'["a"]','version':1,'row':{'id':'a','name':'first'}}
    ]});
    db.execute('ALTER TABLE tasks ADD COLUMN note TEXT');
    db.execute("UPDATE tasks SET note='lost' WHERE id='a'");
    expect(store.pendingCount,0);
    store.install({'tasks':['id']});
    expect(triggers(),isNot(before));
    db.execute("UPDATE tasks SET note='captured' WHERE id='a'");
    expect((store.prepare()!['records'] as List).single['row'],{'id':'a','name':'first','note':'captured'});
  });
  group('field merge',() {
    late Database fdb;
    late RecordSyncStore fstore;
    Map<String,dynamic> remote(String name,String note)=>{'id':'a','name':name,'note':note};
    setUp(() {
      fdb=sqlite3.openInMemory();
      fdb.execute('CREATE TABLE tasks(id TEXT PRIMARY KEY,name TEXT NOT NULL,note TEXT,weight REAL)');
      fdb.execute("INSERT INTO tasks VALUES('a','base','base',2.0)");
      fstore=RecordSyncStore(fdb)..install({'tasks':['id']});
      fstore.initialize({'generation':'g','cursor':0,'records':[
        {'table':'tasks','key':'["a"]','version':1,'row':{...remote('base','base'),'weight':2}}
      ]});
    });
    tearDown(()=>fdb.dispose());
    Map<String,dynamic> local()=>Map<String,dynamic>.from(fdb.select('SELECT * FROM tasks').single);
    Map<String,dynamic> conflict(int version,Map<String,dynamic>? row)=>{'table':'tasks','key':'["a"]','version':version,'row':row};

    test('different fields changed concurrently merge and requeue on the newer version',() {
      fdb.execute("UPDATE tasks SET name='local' WHERE id='a'");
      final op=fstore.prepare()!;
      fstore.accept({'generation':'g','operationId':op['operationId'],'conflicts':[conflict(2,{...remote('base','remote'),'weight':2})]});
      expect(fstore.conflicts,isEmpty);
      expect(local(),{'id':'a','name':'local','note':'remote','weight':2.0});
      final next=fstore.prepare()!;
      expect(next['operationId'],isNot(op['operationId']));
      final record=(next['records'] as List).single as Map;
      expect(record['baseVersion'],2);
      expect(record['row'],{'id':'a','name':'local','note':'remote','weight':2.0});
    });
    test('a mixed conflict keeps the whole rejected batch together', () {
      fdb.execute(
          "INSERT INTO sync_base VALUES('tasks','[\"b\"]',1,'{\"id\":\"b\",\"name\":\"base\",\"note\":\"base\",\"weight\":2}')");
      fdb.execute("INSERT INTO tasks VALUES('b','base','base',2.0)");
      fdb.execute("UPDATE tasks SET name='local-a' WHERE id='a'");
      fdb.execute("UPDATE tasks SET note='local-b' WHERE id='b'");
      final op = fstore.prepare()!;
      expect((op['records'] as List), hasLength(1));
      final firstKey = (op['records'] as List).single['key'] as String;
      fstore.accept({
        'generation': 'g',
        'operationId': op['operationId'],
        'conflicts': [
          {
            'table': 'tasks',
            'key': firstKey,
            'version': 2,
            'row': {
              'id': firstKey == '["a"]' ? 'a' : 'b',
              'name': 'remote',
              'note': 'remote',
              'weight': 2
            }
          },
        ],
      });
      expect(fstore.conflicts, isNotEmpty);
      expect(
        fdb.select('SELECT blocked FROM sync_pending WHERE id=?', [op['operationId']]),
        isNotEmpty,
      );
      final next = fstore.prepare();
      expect(next, isNotNull);
      expect((next!['records'] as List).single['key'],
          firstKey == '["a"]' ? '["b"]' : '["a"]');
      expect(
        fdb.select("SELECT note FROM tasks WHERE id='b'").single['note'],
        'local-b',
      );
    });
    test('the same field changed on both sides goes to the conflict guide',() {
      fdb.execute("UPDATE tasks SET name='local' WHERE id='a'");
      final op=fstore.prepare()!;
      fstore.accept({'generation':'g','operationId':op['operationId'],'conflicts':[conflict(2,{...remote('remote','base'),'weight':2})]});
      expect(fstore.conflicts,hasLength(1));
      expect(local()['name'],'local');
      expect(fstore.prepare(),isNull);
    });
    test('a remote delete is never merged into a local edit',() {
      fdb.execute("UPDATE tasks SET note='local' WHERE id='a'");
      final op=fstore.prepare()!;
      fstore.accept({'generation':'g','operationId':op['operationId'],'conflicts':[conflict(2,null)]});
      expect(fstore.conflicts.single['payload'],isNull);
      expect(local()['note'],'local');
    });
    test('a local delete is never merged into a remote edit',() {
      fdb.execute("DELETE FROM tasks WHERE id='a'");
      final op=fstore.prepare()!;
      fstore.accept({'generation':'g','operationId':op['operationId'],'conflicts':[conflict(2,{...remote('base','remote'),'weight':2})]});
      expect(fstore.conflicts,hasLength(1));
      expect(fdb.select('SELECT * FROM tasks'),isEmpty);
    });
    test('pull keeps a field-disjoint local edit queued and conflicts on the same field',() {
      fdb.execute("UPDATE tasks SET name='local' WHERE id='a'");
      fstore.accept({'generation':'g','cursor':1,'records':[conflict(2,{...remote('base','remote'),'weight':2})]},pull:true);
      expect(fstore.conflicts,isEmpty);
      expect(local()['name'],'local');
      expect(fstore.pendingCount,1);
      fstore.accept({'generation':'g','cursor':2,'records':[conflict(3,{...remote('other','remote'),'weight':2})]},pull:true);
      expect(fstore.conflicts,hasLength(1));
    });
    test('startup reconciliation merges field-disjoint offline edits',() {
      fdb.execute("UPDATE tasks SET name='offline' WHERE id='a'");
      fdb.execute("UPDATE sync_meta SET generation=NULL WHERE id=1");
      fdb.execute('DELETE FROM sync_journal');
      fstore.reconcileBootstrap({'generation':'g2','cursor':3,
        'basePack':{'tables':{'tasks':[{...remote('base','base'),'weight':2}]}},
        'records':[conflict(4,{...remote('base','remote'),'weight':2})]},localClean:false);
      expect(fstore.conflicts,isEmpty);
      expect(local(),{'id':'a','name':'offline','note':'remote','weight':2.0});
      final record=(fstore.prepare()!['records'] as List).single as Map;
      expect([record['baseVersion'],record['row']['name'],record['row']['note']],[4,'offline','remote']);
    });
  });

  RecordSyncStore linkedStore() {
    db.execute('CREATE TABLE tutoring_schedules(id TEXT PRIMARY KEY, class_id TEXT NOT NULL)');
    db.execute('CREATE TABLE tutoring_sessions(id TEXT PRIMARY KEY, class_id TEXT NOT NULL, linked_schedule_id TEXT, amount REAL)');
    db.execute('CREATE TABLE salary_records(id TEXT PRIMARY KEY, session_id TEXT, calculated_amount REAL)');
    db.execute("INSERT INTO tutoring_schedules VALUES('sch','cls')");
    db.execute("INSERT INTO tutoring_sessions VALUES('lesson','cls','sch',80)");
    db.execute("INSERT INTO salary_records VALUES('pay','lesson',80)");
    final sync=RecordSyncStore(db)..install({
      'tutoring_schedules':['id'],
      'tutoring_sessions':['id'],
      'salary_records':['id'],
    });
    sync.initialize({'generation':'g','cursor':4,'records':[
      {'table':'tutoring_schedules','key':'["sch"]','version':1,'row':{'id':'sch','class_id':'cls'}},
      {'table':'tutoring_sessions','key':'["lesson"]','version':1,'row':{'id':'lesson','class_id':'cls','linked_schedule_id':'sch','amount':80}},
      {'table':'salary_records','key':'["pay"]','version':1,'row':{'id':'pay','session_id':'lesson','calculated_amount':80}},
    ]});
    return sync;
  }
  test('rejected schedule delete is resent with the lesson link cleared and pay unchanged',() {
    final sync=linkedStore();
    db.execute("DELETE FROM tutoring_schedules WHERE id='sch'");
    final sealed=sync.prepare()!;
    expect((sealed['records'] as List).map((row)=>(row as Map)['table']),['tutoring_schedules']);
    expect(sync.recoverRejectedOperation(sealed['operationId'] as String),isTrue);
    final repaired=sync.prepare()!;
    final records=(repaired['records'] as List).cast<Map>();
    final session=records.singleWhere((row)=>row['table']=='tutoring_sessions');
    expect(session['row']['linked_schedule_id'],isNull);
    expect((session['row']['amount'] as num).toDouble(),80);
    expect(records.singleWhere((row)=>row['table']=='tutoring_schedules')['row'],isNull);
    expect(records.where((row)=>row['table']=='salary_records'),isEmpty);
    expect((db.select('SELECT amount,linked_schedule_id FROM tutoring_sessions').single['amount'] as num).toDouble(),80);
    expect((db.select('SELECT calculated_amount FROM salary_records').single['calculated_amount'] as num).toDouble(),80);
  });
  test('a superseded schedule delete is dropped instead of replayed',() {
    final sync=linkedStore();
    db.execute("DELETE FROM tutoring_schedules WHERE id='sch'");
    final sealed=sync.prepare()!;
    db.execute("INSERT INTO tutoring_schedules VALUES('sch','cls')");
    expect(sync.recoverRejectedOperation(sealed['operationId'] as String),isTrue);
    expect(db.select('SELECT linked_schedule_id FROM tutoring_sessions').single['linked_schedule_id'],'sch');
    expect((db.select('SELECT calculated_amount FROM salary_records').single['calculated_amount'] as num).toDouble(),80);
    expect(sync.prepare(),isNull);
    expect(db.select("SELECT count(*) n FROM sync_journal").single['n'],0);
    expect(db.select('SELECT id FROM tutoring_schedules').single['id'],'sch');
  });
  test('payrollSkipped success does not clear unconfirmed salary rows', () {
    final salaryDb = sqlite3.openInMemory();
    addTearDown(salaryDb.dispose);
    salaryDb.execute('CREATE TABLE tasks(id TEXT PRIMARY KEY,name TEXT NOT NULL)');
    salaryDb.execute(
        'CREATE TABLE salary_ledger_entries(id TEXT PRIMARY KEY, amount_fen INTEGER NOT NULL)');
    final salary = RecordSyncStore(salaryDb)
      ..install({
        'tasks': ['id'],
        'salary_ledger_entries': ['id'],
      }, serverColumns: {
        'tasks': ['id', 'name'],
        'salary_ledger_entries': ['id', 'amount_fen'],
      });
    salary.initialize({
      'generation': 'g',
      'cursor': 0,
      'records': [
        {
          'table': 'tasks',
          'key': '["a"]',
          'version': 1,
          'row': {'id': 'a', 'name': 'first'}
        },
      ]
    });
    salaryDb.execute("INSERT INTO tasks VALUES('a','first')");
    salaryDb.execute("UPDATE tasks SET name='local' WHERE id='a'");
    salaryDb.execute("INSERT INTO salary_ledger_entries VALUES('pay', 100)");
    final op = salary.prepare()!;
    salary.accept({
      'generation': 'g',
      'operationId': op['operationId'],
      'records': [
        {
          'table': 'tasks',
          'key': '["a"]',
          'version': 2,
          'row': {'id': 'a', 'name': 'local'}
        }
      ],
      'payrollSkipped': [
        {
          'table': 'salary_ledger_entries',
          'key': '["pay"]',
          'reason': 'not_primary'
        }
      ],
    });
    expect(salary.pendingCount, greaterThan(0));
    expect(salary.uploadPaused, isTrue);
    expect(
      salaryDb
          .select('SELECT amount_fen FROM salary_ledger_entries')
          .single['amount_fen'],
      100,
    );
  });
  test('repeated no-progress conflicts pause upload across restart', () {
    db.execute("INSERT INTO tasks VALUES('a','local')");
    for (var i = 0; i < 8; i++) {
      store.accept({
        'generation': 'g',
        'operationId': 'missing',
        'conflicts': [
          {
            'table': 'tasks',
            'key': '["a"]',
            'version': 2,
            'row': {'id': 'a', 'name': 'remote'}
          }
        ],
      });
    }
    expect(store.uploadPaused, isTrue);
    final restarted = RecordSyncStore(db)..install({'tasks': ['id']});
    expect(restarted.uploadPaused, isTrue);
    restarted.resumeUpload();
    expect(restarted.uploadPaused, isTrue);
    restarted.resumeUpload(userResolved: true);
    expect(restarted.uploadPaused, isFalse);
  });
  test('mergeable conflict replies and later pulls do not reset the upload budget', () {
    final mergeDb = sqlite3.openInMemory();
    addTearDown(mergeDb.dispose);
    mergeDb.execute(
        'CREATE TABLE tasks(id TEXT PRIMARY KEY, name TEXT NOT NULL, note TEXT)');
    mergeDb.execute("INSERT INTO tasks VALUES('a','base','base')");
    final merge = RecordSyncStore(mergeDb)..install({'tasks': ['id']});
    merge.initialize({
      'generation': 'g',
      'cursor': 0,
      'records': [
        {
          'table': 'tasks',
          'key': '["a"]',
          'version': 1,
          'row': {'id': 'a', 'name': 'base', 'note': 'base'}
        },
      ]
    });
    mergeDb.execute("UPDATE tasks SET name='local' WHERE id='a'");
    for (var i = 0; i < 8; i++) {
      final op = merge.prepare();
      expect(op, isNotNull);
      merge.accept({
        'generation': 'g',
        'operationId': op!['operationId'],
        'conflicts': [
          {
            'table': 'tasks',
            'key': '["a"]',
            'version': 2 + i,
            'row': {'id': 'a', 'name': 'base', 'note': 'remote-$i'}
          }
        ],
      });
      expect(merge.conflicts, isEmpty);
      expect(
        mergeDb.select("SELECT name FROM tasks WHERE id='a'").single['name'],
        'local',
      );
      merge.accept({
        'generation': 'g',
        'cursor': 10 + i,
        'records': const [],
      }, pull: true);
      expect(merge.uploadPaused, i >= 7);
    }
    expect(merge.uploadPaused, isTrue);
    expect(merge.pendingCount, greaterThan(0));
    expect(
      mergeDb.select("SELECT name FROM tasks WHERE id='a'").single['name'],
      'local',
    );
  });
  test('field_group_rejection_is_not_auto_rebased', () {
    final gdb = sqlite3.openInMemory();
    addTearDown(gdb.dispose);
    gdb.execute(
        'CREATE TABLE tasks(id TEXT PRIMARY KEY, name TEXT NOT NULL, note TEXT)');
    gdb.execute("INSERT INTO tasks VALUES('a','base','base')");
    final gstore = RecordSyncStore(gdb)..install({'tasks': ['id']});
    gstore.initialize({
      'generation': 'g',
      'cursor': 0,
      'records': [
        {
          'table': 'tasks',
          'key': '["a"]',
          'version': 1,
          'row': {'id': 'a', 'name': 'base', 'note': 'base'}
        },
      ]
    });
    gdb.execute("UPDATE tasks SET name='local' WHERE id='a'");
    final op = gstore.prepare()!;
    gstore.accept({
      'generation': 'g',
      'operationId': op['operationId'],
      'conflicts': [
        {
          'table': 'tasks',
          'key': '["a"]',
          'version': 1,
          'code': 'E_FIELD_GROUP',
          'row': {'id': 'a', 'name': 'base', 'note': 'base'}
        }
      ],
    });
    expect(gstore.conflicts, isEmpty);
    expect(gstore.uploadPaused, isTrue);
    expect(gstore.pauseReason, 'rejected_field_group');
    expect(
      gdb.select('SELECT id FROM sync_pending WHERE id=?', [op['operationId']]),
      isNotEmpty,
    );
    expect(gstore.prepare(), isNull);
    expect(gstore.prepare(includeHeld: true)!['operationId'], op['operationId']);
    expect(
      gdb.select("SELECT name FROM tasks WHERE id='a'").single['name'],
      'local',
    );
  });
  test('field_tie_rejection_is_not_auto_rebased', () {
    final gdb = sqlite3.openInMemory();
    addTearDown(gdb.dispose);
    gdb.execute(
        'CREATE TABLE tasks(id TEXT PRIMARY KEY, name TEXT NOT NULL, note TEXT)');
    gdb.execute("INSERT INTO tasks VALUES('a','base','base')");
    final gstore = RecordSyncStore(gdb)..install({'tasks': ['id']});
    gstore.initialize({
      'generation': 'g',
      'cursor': 0,
      'records': [
        {
          'table': 'tasks',
          'key': '["a"]',
          'version': 1,
          'row': {'id': 'a', 'name': 'base', 'note': 'base'}
        },
      ]
    });
    gdb.execute("UPDATE tasks SET name='local' WHERE id='a'");
    final op = gstore.prepare()!;
    gstore.accept({
      'generation': 'g',
      'operationId': op['operationId'],
      'conflicts': [
        {
          'table': 'tasks',
          'key': '["a"]',
          'version': 1,
          'code': 'E_FIELD_TIE',
          'row': {'id': 'a', 'name': 'base', 'note': 'base'}
        }
      ],
    });
    expect(gstore.uploadPaused, isTrue);
    expect(gstore.pauseReason, 'rejected_field_tie');
    expect(
      gdb.select('SELECT id FROM sync_pending WHERE id=?', [op['operationId']]),
      isNotEmpty,
    );
  });
  group('session field groups', () {
    late Database sdb;
    late RecordSyncStore sstore;
    Map<String, dynamic> session({
      required String scheduledAt,
      String? actualStart,
      String? actualEnd,
      required String status,
      required String updatedAt,
      String notes = '',
    }) =>
        {
          'id': 's1',
          'scheduled_at': scheduledAt,
          'actual_start': actualStart,
          'actual_end': actualEnd,
          'status': status,
          'notes': notes,
          'updated_at': updatedAt,
        };
    setUp(() {
      sdb = sqlite3.openInMemory();
      sdb.execute('''CREATE TABLE tutoring_sessions(
        id TEXT PRIMARY KEY,
        scheduled_at TEXT NOT NULL,
        actual_start TEXT,
        actual_end TEXT,
        status TEXT NOT NULL,
        notes TEXT NOT NULL DEFAULT '',
        updated_at TEXT NOT NULL
      )''');
      sdb.execute(
          "INSERT INTO tutoring_sessions VALUES('s1','2026-12-19T02:00:00.000Z',NULL,NULL,'scheduled','','2026-12-19T01:00:00.000Z')");
      sstore = RecordSyncStore(sdb)..install({'tutoring_sessions': ['id']});
      sstore.initialize({
        'generation': 'g',
        'cursor': 0,
        'records': [
          {
            'table': 'tutoring_sessions',
            'key': '["s1"]',
            'version': 1,
            'row': session(
              scheduledAt: '2026-12-19T02:00:00.000Z',
              status: 'scheduled',
              updatedAt: '2026-12-19T01:00:00.000Z',
            )
          },
        ]
      });
    });
    tearDown(() => sdb.dispose());
    Map<String, dynamic> localSession() =>
        Map<String, dynamic>.from(sdb.select('SELECT * FROM tutoring_sessions').single);

    test('concurrent_reschedule_and_completion_needs_resolution', () {
      sdb.execute(
          "UPDATE tutoring_sessions SET actual_start='2026-12-19T02:00:00.000Z', actual_end='2026-12-19T04:00:00.000Z', status='completed', updated_at='2026-12-19T04:01:00.000Z' WHERE id='s1'");
      final op = sstore.prepare()!;
      sstore.accept({
        'generation': 'g',
        'operationId': op['operationId'],
        'conflicts': [
          {
            'table': 'tutoring_sessions',
            'key': '["s1"]',
            'version': 2,
            'row': session(
              scheduledAt: '2026-12-19T06:00:00.000Z',
              status: 'rescheduled',
              updatedAt: '2026-12-19T03:00:00.000Z',
            )
          }
        ],
      });
      expect(sstore.conflicts, hasLength(1));
      expect(localSession()['status'], 'completed');
      expect(localSession()['actual_start'], '2026-12-19T02:00:00.000Z');
      expect(
        sdb.select('SELECT blocked FROM sync_pending WHERE id=?', [op['operationId']]).single['blocked'],
        1,
      );
      expect(sstore.prepare(), isNull);
    });
    test('group_guard_without_updated_at_change', () {
      sdb.execute(
          "UPDATE tutoring_sessions SET actual_start='2026-12-19T02:00:00.000Z', actual_end='2026-12-19T04:00:00.000Z', status='completed' WHERE id='s1'");
      final op = sstore.prepare()!;
      sstore.accept({
        'generation': 'g',
        'operationId': op['operationId'],
        'conflicts': [
          {
            'table': 'tutoring_sessions',
            'key': '["s1"]',
            'version': 2,
            'row': session(
              scheduledAt: '2026-12-19T06:00:00.000Z',
              status: 'scheduled',
              updatedAt: '2026-12-19T01:00:00.000Z',
            )
          }
        ],
      });
      expect(sstore.conflicts, hasLength(1));
      expect(localSession()['status'], 'completed');
      expect(localSession()['scheduled_at'], '2026-12-19T02:00:00.000Z');
      expect(sstore.prepare(), isNull);
    });
    test('disjoint_group_edits_still_merge', () {
      sdb.execute("UPDATE tutoring_sessions SET notes='本机备注' WHERE id='s1'");
      final op = sstore.prepare()!;
      sstore.accept({
        'generation': 'g',
        'operationId': op['operationId'],
        'conflicts': [
          {
            'table': 'tutoring_sessions',
            'key': '["s1"]',
            'version': 2,
            'row': session(
              scheduledAt: '2026-12-19T06:00:00.000Z',
              status: 'rescheduled',
              updatedAt: '2026-12-19T03:00:00.000Z',
            )
          }
        ],
      });
      expect(sstore.conflicts, isEmpty);
      expect(localSession()['notes'], '本机备注');
      expect(localSession()['scheduled_at'], '2026-12-19T06:00:00.000Z');
      expect(localSession()['status'], 'rescheduled');
      final next = sstore.prepare()!;
      expect(next['operationId'], isNot(op['operationId']));
    });
  });

  test('confirmed_generation_replace_retires_old_pause', () {
    store.progress.pause('no_progress', generation: 'g');
    expect(store.uploadPaused, isTrue);
    store.discardUnsyncedLocalChanges();
    store.reconcileBootstrap({
      'generation': 'g2',
      'cursor': 0,
      'records': const [],
    }, localClean: true);
    expect(store.generation, 'g2');
    expect(store.uploadPaused, isFalse);
  });

  test('cancelled_generation_replace_keeps_old_pause', () {
    store.progress.pause('no_progress', generation: 'g');
    expect(store.uploadPaused, isTrue);
    expect(store.generation, 'g');
    expect(store.uploadPaused, isTrue);
    expect(store.pauseReason, 'no_progress');
  });

  test('unrelated_local_edit_does_not_resume_pause', () {
    db.execute("INSERT INTO tasks VALUES('a','local')");
    store.pauseUpload('no_progress');
    db.execute("INSERT INTO tasks VALUES('b','other')");
    store.resumeUpload();
    expect(store.uploadPaused, isTrue);
  });

  test('relevant_remote_change_rechecks_only_affected_group', () {
    db.execute("INSERT INTO tasks VALUES('a','local')");
    store.pauseUpload('no_progress');
    db.execute("INSERT INTO tasks VALUES('b','other')");
    store.accept({
      'generation': 'g',
      'cursor': 1,
      'records': [
        {
          'table': 'tasks',
          'key': '["b"]',
          'version': 2,
          'row': {'id': 'b', 'name': 'remote-b'}
        }
      ],
    }, pull: true);
    store.reevaluateBlocked();
    expect(store.uploadPaused, isTrue);
    db.execute("DELETE FROM sync_journal WHERE table_name='tasks' AND record_key='[\"a\"]'");
    store.reevaluateBlocked();
    expect(store.uploadPaused, isFalse);
    expect(store.pendingCount, greaterThan(0));
  });

  test('readonly_recovery_does_not_unlock_business_tables', () {
    store.progress.pause('no_progress', generation: 'g');
    db.execute('PRAGMA query_only=ON');
    store.reevaluateBlocked();
    expect(db.select('PRAGMA query_only').first.values.first, 1);
    expect(store.uploadPaused, isTrue);
    expect(
        () => db.execute("INSERT INTO tasks VALUES('locked','no')"),
        throwsA(isA<SqliteException>()));
    db.execute('PRAGMA query_only=OFF');
  });

  test('lesson_and_background_share_single_flight', () {
    db.execute("INSERT INTO tasks VALUES('a','one')");
    final first = store.prepare();
    expect(first, isNotNull);
    expect(store.beginSend(first!['operationId'] as String), isTrue);
    expect(store.beginSend(first['operationId'] as String), isFalse);
    expect(store.prepare()!['operationId'], first['operationId']);
    store.endSend(first['operationId'] as String);
    expect(store.beginSend(first['operationId'] as String), isTrue);
    store.endSend(first['operationId'] as String);
  });

  test('unrelated_group_uploads_while_one_group_conflicts', () {
    db.execute("INSERT INTO tasks VALUES('a','local-a')");
    db.execute("INSERT INTO tasks VALUES('b','local-b')");
    store.accept({
      'generation': 'g',
      'operationId': 'missing',
      'conflicts': [
        {
          'table': 'tasks',
          'key': '["a"]',
          'version': 2,
          'row': {'id': 'a', 'name': 'remote-a'}
        }
      ],
    });
    expect(store.conflicts, isNotEmpty);
    final next = store.prepare();
    expect(next, isNotNull);
    final tables = [
      for (final raw in next!['records'] as List) (raw as Map)['key']
    ];
    expect(tables, ['["b"]']);
    expect(store.hasUploadableWork, isTrue);
  });

  test('dependent_session_rows_stay_in_one_group', () {
    final gdb = sqlite3.openInMemory();
    gdb.execute(
        'CREATE TABLE tutoring_sessions(id TEXT PRIMARY KEY, status TEXT NOT NULL)');
    gdb.execute(
        'CREATE TABLE lesson_feedback_records(id TEXT PRIMARY KEY, session_id TEXT NOT NULL, generated_text TEXT NOT NULL)');
    final gstore = RecordSyncStore(gdb)
      ..install({
        'tutoring_sessions': ['id'],
        'lesson_feedback_records': ['id'],
      }, serverColumns: {
        'tutoring_sessions': ['id', 'status'],
        'lesson_feedback_records': ['id', 'session_id', 'generated_text'],
      });
    gstore.initialize({'generation': 'g', 'cursor': 0, 'records': []});
    gdb.execute("INSERT INTO tutoring_sessions VALUES('s1','completed')");
    gdb.execute(
        "INSERT INTO lesson_feedback_records VALUES('f1','s1','反馈')");
    gdb.execute("INSERT INTO tutoring_sessions VALUES('s2','scheduled')");
    final first = gstore.prepare()!;
    final keys = [
      for (final raw in first['records'] as List)
        '${(raw as Map)['table']}:${raw['key']}'
    ]..sort();
    expect(keys, [
      'lesson_feedback_records:["f1"]',
      'tutoring_sessions:["s1"]',
    ]);
    gdb.dispose();
  });

  test('non_primary_payroll_wait_does_not_block_independent_course_edit', () {
    final salaryDb = sqlite3.openInMemory();
    salaryDb.execute('CREATE TABLE tasks(id TEXT PRIMARY KEY,name TEXT NOT NULL)');
    salaryDb.execute(
        'CREATE TABLE salary_ledger_entries(id TEXT PRIMARY KEY, amount_fen INTEGER NOT NULL)');
    final salary = RecordSyncStore(salaryDb)
      ..install({
        'tasks': ['id'],
        'salary_ledger_entries': ['id'],
      }, serverColumns: {
        'tasks': ['id', 'name'],
        'salary_ledger_entries': ['id', 'amount_fen'],
      });
    salary.initialize({'generation': 'g', 'cursor': 0, 'records': []});
    salary.setPayrollPrimary(false);
    salaryDb.execute("INSERT INTO salary_ledger_entries VALUES('pay', 100)");
    salaryDb.execute("INSERT INTO tasks VALUES('c','course')");
    final first = salary.prepare()!;
    expect(
        [for (final raw in first['records'] as List) (raw as Map)['table']],
        isNot(contains('salary_ledger_entries')));
    salary.accept({
      'generation': 'g',
      'operationId': first['operationId'],
      'records': [
        {
          'table': 'tasks',
          'key': '["c"]',
          'version': 1,
          'row': {'id': 'c', 'name': 'course'}
        }
      ],
    });
    expect(salary.pendingCount, greaterThan(0));
    expect(salary.prepare(), isNull);
    salaryDb.execute("UPDATE tasks SET name='course-2' WHERE id='c'");
    final later = salary.prepare();
    expect(later, isNotNull);
    expect((later!['records'] as List).single['table'], 'tasks');
    salaryDb.dispose();
  });

  test('non_primary_session_group_uploads_without_salary_rows', () {
    final salaryDb = sqlite3.openInMemory();
    addTearDown(salaryDb.dispose);
    salaryDb.execute(
        'CREATE TABLE tutoring_sessions(id TEXT PRIMARY KEY, status TEXT NOT NULL)');
    salaryDb.execute(
        'CREATE TABLE salary_ledger_entries(id TEXT PRIMARY KEY, source_type TEXT NOT NULL, source_id TEXT NOT NULL, amount_fen INTEGER NOT NULL)');
    final salary = RecordSyncStore(salaryDb)
      ..install({
        'tutoring_sessions': ['id'],
        'salary_ledger_entries': ['id'],
      }, serverColumns: {
        'tutoring_sessions': ['id', 'status'],
        'salary_ledger_entries': ['id', 'source_type', 'source_id', 'amount_fen'],
      });
    salary.initialize({'generation': 'g', 'cursor': 0, 'records': []});
    salary.setPayrollPrimary(false);
    salaryDb.execute("INSERT INTO tutoring_sessions VALUES('s1','completed')");
    salaryDb.execute(
        "INSERT INTO salary_ledger_entries VALUES('pay','session','s1',7500)");
    expect(salary.hasUploadableWork, isTrue);
    final first = salary.prepare()!;
    expect(
        [for (final raw in first['records'] as List) (raw as Map)['table']],
        ['tutoring_sessions']);
    salary.accept({
      'generation': 'g',
      'operationId': first['operationId'],
      'records': [
        {
          'table': 'tutoring_sessions',
          'key': '["s1"]',
          'version': 1,
          'row': {'id': 's1', 'status': 'completed'}
        }
      ],
    });
    expect(salary.prepare(), isNull);
    expect(
        salaryDb
            .select(
                "SELECT count(*) n FROM sync_journal WHERE table_name='salary_ledger_entries' AND batch_id IS NULL")
            .single['n'],
        1);
  });

  test('primary_claim_rechecks_waiting_primary', () {
    final salaryDb = sqlite3.openInMemory();
    salaryDb.execute(
        'CREATE TABLE salary_ledger_entries(id TEXT PRIMARY KEY, amount_fen INTEGER NOT NULL)');
    final salary = RecordSyncStore(salaryDb)
      ..install({
        'salary_ledger_entries': ['id'],
      }, serverColumns: {
        'salary_ledger_entries': ['id', 'amount_fen'],
      });
    salary.initialize({'generation': 'g', 'cursor': 0, 'records': []});
    salary.setPayrollPrimary(false);
    salaryDb.execute("INSERT INTO salary_ledger_entries VALUES('pay', 100)");
    expect(salary.prepare(), isNull);
    salary.setPayrollPrimary(true);
    salary.reevaluateBlocked();
    final ready = salary.prepare();
    expect(ready, isNotNull);
    expect((ready!['records'] as List).single['table'], 'salary_ledger_entries');
    salary.setPayrollPrimary(false);
    expect(salary.prepare(), isNull);
    expect(salary.prepare(includeHeld: true)?['operationId'], ready['operationId']);
    salaryDb.dispose();
  });

  test('legacy_queue_without_boundaries_remains_conservative', () {
    db.execute('UPDATE sync_meta SET capture=0 WHERE id=1');
    db.execute("INSERT INTO tasks VALUES('a','one')");
    db.execute("INSERT INTO tasks VALUES('b','two')");
    db.execute('DELETE FROM sync_journal');
    db.execute(
        "INSERT INTO sync_journal(table_name,record_key,payload) VALUES('tasks','[\"a\"]','{\"id\":\"a\",\"name\":\"one\"}')");
    db.execute(
        "INSERT INTO sync_journal(table_name,record_key,payload) VALUES('tasks','[\"b\"]','{\"id\":\"b\",\"name\":\"two\"}')");
    db.execute('UPDATE sync_meta SET capture=1 WHERE id=1');
    final batch = store.prepare()!;
    expect((batch['records'] as List).length, 2);
  });

  test('partial_receipt_confirms_only_accepted_records', () {
    db.execute('UPDATE sync_meta SET capture=0 WHERE id=1');
    db.execute("INSERT INTO tasks VALUES('a','one')");
    db.execute('DELETE FROM sync_journal');
    db.execute(
        "INSERT INTO sync_journal(table_name,record_key,payload) VALUES('tasks','[\"a\"]','{\"id\":\"a\",\"name\":\"one\"}')");
    db.execute('UPDATE sync_meta SET capture=1 WHERE id=1');
    final op = store.prepare()!;
    store.accept({
      'generation': 'g',
      'operationId': op['operationId'],
      'records': [
        {
          'table': 'tasks',
          'key': '["a"]',
          'version': 1,
          'row': {'id': 'a', 'name': 'one'}
        }
      ],
      'payrollSkipped': [
        {
          'table': 'tasks',
          'key': '["missing"]',
          'reason': 'not_primary'
        }
      ],
    });
    expect(
        db.select(
            "SELECT count(*) n FROM sync_journal WHERE record_key='[\"a\"]'").first['n'],
        0);
  });

  test('independent_records_split_only_at_transaction_boundaries', () {
    for (var i = 0; i < 3; i++) {
      db.execute("INSERT INTO tasks VALUES('t$i','n$i')");
    }
    final first = store.prepare()!;
    expect((first['records'] as List).length, 1);
    expect(store.pendingCount, 3);
  });

  test('legacy_queue_over_10000_is_blocked_instead_of_sent', () {
    db.execute('UPDATE sync_meta SET capture=0 WHERE id=1');
    for (var i = 0; i < 10001; i++) {
      db.execute("INSERT INTO tasks VALUES('k$i','v$i')");
    }
    db.execute('DELETE FROM sync_journal');
    for (var i = 0; i < 10001; i++) {
      db.execute(
          "INSERT INTO sync_journal(table_name,record_key,payload) VALUES('tasks','[\"k$i\"]','{\"id\":\"k$i\",\"name\":\"v$i\"}')");
    }
    db.execute('UPDATE sync_meta SET capture=1 WHERE id=1');
    expect(store.prepare(), isNull);
    expect(store.uploadPaused, isTrue);
    expect(store.pauseReason, 'batch_too_large');
  });

  test('second_completed_occurrence_is_kept_as_conflict', () {
    final sessionDb = sqlite3.openInMemory();
    addTearDown(sessionDb.dispose);
    sessionDb.execute('''
      CREATE TABLE tutoring_sessions(
        id TEXT PRIMARY KEY,
        status TEXT NOT NULL,
        occurrence_key TEXT
      )
    ''');
    sessionDb.execute(
        "CREATE UNIQUE INDEX idx_tutoring_sessions_occurrence_completed ON tutoring_sessions(occurrence_key) WHERE status='completed' AND occurrence_key IS NOT NULL AND occurrence_key != ''");
    final sessionStore = RecordSyncStore(sessionDb)
      ..install({
        'tutoring_sessions': ['id'],
      }, serverColumns: {
        'tutoring_sessions': ['id', 'status', 'occurrence_key'],
      });
    sessionStore.initialize({
      'generation': 'g',
      'cursor': 0,
      'records': [
        {
          'table': 'tutoring_sessions',
          'key': '["local"]',
          'version': 1,
          'row': {
            'id': 'local',
            'status': 'completed',
            'occurrence_key': 'sched-1:2026-11-01'
          }
        }
      ]
    });
    sessionDb.execute(
        "INSERT INTO tutoring_sessions VALUES('local','completed','sched-1:2026-11-01')");
    sessionStore.accept({
      'generation': 'g',
      'cursor': 1,
      'records': [
        {
          'table': 'tutoring_sessions',
          'key': '["remote"]',
          'version': 1,
          'row': {
            'id': 'remote',
            'status': 'completed',
            'occurrence_key': 'sched-1:2026-11-01'
          }
        }
      ]
    }, pull: true);
    expect(
        sessionDb
            .select("SELECT id FROM tutoring_sessions WHERE status='completed'")
            .map((row) => row['id'])
            .toList(),
        ['local']);
    expect(sessionStore.conflicts, isNotEmpty);
  });

  test('oversized_single_payload_is_held_at_the_20_mib_boundary', () {
    final huge = 'x' * (20 * 1024 * 1024);
    db.execute("INSERT INTO tasks VALUES('big', ?)", [huge]);
    expect(store.prepare(), isNull);
    expect(
        db.select(
            "SELECT reason FROM sync_group_holds WHERE group_id LIKE 'tasks:%'").first['reason'],
        'batch_too_large');
  });
}
