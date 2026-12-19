import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/domain/services/record_sync_store.dart';
import 'package:teacher_time_manager/modules/home/ui/sync_conflict_guide.dart';

void main() {
  late Database db;
  late RecordSyncStore store;
  setUp(() {
    db=sqlite3.openInMemory();
    db.execute('CREATE TABLE tasks(id TEXT PRIMARY KEY,name TEXT NOT NULL)');
    db.execute('CREATE TABLE salary_write_guard(id INTEGER PRIMARY KEY,maintenance INTEGER NOT NULL)');
    db.execute('INSERT INTO salary_write_guard VALUES(1,0)');
    store=RecordSyncStore(db)..install({'tasks':['id']});
    store.initialize({'generation':'g','cursor':0,'records':[]});
    for(final id in ['a','b']) {
      db.execute('INSERT INTO tasks VALUES(?,?)',[id,'本机$id']);
      db.execute('INSERT INTO sync_conflicts VALUES(?,?,?,?)',
          ['tasks',jsonEncode([id]),2,jsonEncode({'id':id,'name':'云端$id'})]);
    }
    db.execute('PRAGMA query_only=ON');
  });
  tearDown(()=>db.dispose());
  Future<void> open(WidgetTester tester,{bool canWrite=true}) async {
    await tester.pumpWidget(MaterialApp(home:SyncConflictGuide(store:store,canWrite:()=>canWrite)));
    await tester.tap(find.text('本机版本'));
    await tester.pump();
  }
  for(final local in [true,false]) {
    testWidgets('conflict choice restores query_only and salary guard: local=$local',(tester) async {
      await open(tester);
      if(!local) {await tester.tap(find.text('云端版本'));await tester.pump();}
      await tester.tap(find.text('确认此选择'));
      await tester.pump();
      expect(store.conflicts,hasLength(1));
      expect(db.select("SELECT name FROM tasks WHERE id='a'").single['name'],local?'本机a':'云端a');
      expect(db.select('PRAGMA query_only').single.values.first,1);
      expect(db.select('SELECT maintenance FROM salary_write_guard').single['maintenance'],0);
      expect(find.textContaining('SqliteException'),findsNothing);
      expect(find.text('处理冲突 · 已选择 1 条 · 剩余 1 条'),findsOneWidget);
    });
  }
  testWidgets('failed choice rolls back and restores both guards',(tester) async {
    db.execute('PRAGMA query_only=OFF');
    db.execute("CREATE TRIGGER fail_choice BEFORE INSERT ON sync_journal BEGIN SELECT RAISE(ABORT,'choice failed'); END");
    db.execute('PRAGMA query_only=ON');
    await open(tester);
    await tester.tap(find.text('确认此选择'));
    await tester.pump();
    expect(store.conflicts,hasLength(2));
    expect(db.select('PRAGMA query_only').single.values.first,1);
    expect(db.select('SELECT maintenance FROM salary_write_guard').single['maintenance'],0);
    expect(find.textContaining('错误代码：DB_'),findsOneWidget);
    expect(find.textContaining('choice failed'),findsNothing);
    expect(find.text('✓ 已选中'),findsOneWidget);
  });
  testWidgets('membership read-only never lifts database guard',(tester) async {
    await open(tester,canWrite:false);
    await tester.tap(find.text('确认此选择'));
    await tester.pump();
    expect(store.conflicts,hasLength(2));
    expect(db.select('PRAGMA query_only').single.values.first,1);
    expect(find.textContaining('请先联网验证账号权限'),findsOneWidget);
  });
  testWidgets('conflict options explain whole-row keep and remote reschedule',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: SyncConflictGuide(store: store, canWrite: () => true)));
    await tester.pump();
    expect(find.textContaining('保留本机记课'), findsOneWidget);
    expect(find.textContaining('采用本机整行'), findsOneWidget);
    expect(find.textContaining('采用云端改期'), findsOneWidget);
    expect(find.textContaining('请按新时间重新记课'), findsOneWidget);
    expect(find.textContaining('拼合两边'), findsNothing);
  });
}
