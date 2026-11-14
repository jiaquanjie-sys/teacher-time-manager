import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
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
}
