import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/app/cloud_gate.dart';
import 'package:teacher_time_manager/official/cloud_workspace.dart';
import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'package:teacher_time_manager/app/shell.dart';
import 'package:teacher_time_manager/data/db/bootstrap.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/data/repositories/holiday_calendar_repository.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/domain/services/cloud_membership.dart';
import 'package:teacher_time_manager/domain/services/holiday_calendar_service.dart';
import '../test/cloud_workspace_test.dart' as fixture;

void main(){
  late Database db;
  late Directory temp;
  setUp(()async{temp=Directory.systemTemp.createTempSync('readonly-diagnosis-');db=sqlite3.openInMemory();
    const MigrationRunner().run(db,await FilesystemMigrationSource(findRepoRoot()!).loadAll());
    fixture.syncKeys=fixture.computeSyncKeys(db);
  });
  tearDown((){db.dispose();temp.deleteSync(recursive:true);});
  void sameError(void Function() action){
    try {action();fail('Expected SQLite read-only rejection');}
    on SqliteException catch(e,st){expect(e.resultCode,8);expect(e.toString(),contains("INSERT OR IGNORE INTO user_preferences"));
      print('$e\n${st.toString().split('\n').take(5).join('\n')}');}
  }
  for(final seeded in [false,true]){
    test('query_only readers seeded=$seeded',(){
      if(seeded)UserSettingsRepository(db).ensureDefaultRow();
      db.execute('PRAGMA query_only=ON');
      expect(UserSettingsRepository(db).getPreferences().timezone,'Asia/Shanghai');
      sameError(()=>HolidayCalendarRepository(db).syncedAt());
      sameError(()=>HolidayCalendarRepository(db).checkedDate());
    });
  }
  test('physical read-only connection and query_only are independent',(){
    final file='${temp.path}/readonly.db';
    final writable=sqlite3.open(file);
    writable.execute("CREATE TABLE user_preferences(id TEXT PRIMARY KEY); INSERT INTO user_preferences VALUES('default')");writable.dispose();
    final readonly=sqlite3.open(file,mode:OpenMode.readOnly);
    try{expect(readonly.select('PRAGMA query_only').first.values.first,0);
      sameError(()=>HolidayCalendarRepository(readonly).syncedAt());
      UserSettingsRepository(readonly).ensureDefaultRow();
    }finally{readonly.dispose();}
  });
  test('holiday async fetch can lose write access before markChecked',()async{
    UserSettingsRepository(db).ensureDefaultRow();
    final gate=Completer<String>();
    final service=HolidayCalendarService(repo:HolidayCalendarRepository(db),fetcher:(_)=>gate.future);
    final work=service.checkDaily();
    db.execute('PRAGMA query_only=ON');
    final expectation=expectLater(work,throwsA(isA<SqliteException>().having((e)=>e.resultCode,'code',8)
      .having((e)=>e.toString(),'statement',contains('INSERT OR IGNORE INTO user_preferences'))));
    gate.complete('{"code":0,"holiday":{}}');await expectation;
  });
  test('other identical SQL sites: guarded settings versus manual color write',(){
    UserSettingsRepository(db).ensureDefaultRow();db.execute('PRAGMA query_only=ON');
    expect(()=>UserSettingsRepository(db).ensureDefaultPreferences(),throwsA(isA<AppException>()));
    sameError(()=>AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db)).updateCompletedBlockColors(fillColor:'#ffffff'));
  });
  testWidgets('cached login returning to settings reproduces the banner',(tester)async{
    tester.view.physicalSize=const Size(1600,1000);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    final bootstrap=BootstrapSuccess(dataDir:temp.path,dbPath:'',database:db,appliedCount:0,schemaVersionCount:0,
      licenseStorePath:'',curriculumStatePath:'');
    final api=fixture.MemoryCloud();final bucket=PageStorageBucket();
    Widget view()=>MaterialApp(home:PageStorage(bucket:bucket,child:CloudWorkspace(
      bootstrap:bootstrap,client:api,logout:(){},builder:(member)=>AppShell(bootstrap:bootstrap,
        curriculumSeedJson:'{}',license:CloudLicenseService(membership:member,storeFile:File('${temp.path}/license'))))));
    await tester.pumpWidget(view());await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.settings_outlined).first);await tester.pumpAndSettle();
    expect(find.textContaining('INSERT OR IGNORE INTO user_preferences'),findsNothing);
    await tester.pumpWidget(const SizedBox());await tester.pumpAndSettle();
    api.snapshotGate=Completer<void>();
    await tester.pumpWidget(view());await tester.pump(const Duration(milliseconds:100));
    expect(db.select('PRAGMA query_only').first.values.first,1);
    print('Settings page restored on login=${find.text('作息与偏好').evaluate().isNotEmpty}');
    // If initial navigation was not retained, explicitly enter it during the same cached window.
    if(find.text('作息与偏好').evaluate().isEmpty){
      await tester.tap(find.byIcon(Icons.settings_outlined).first);await tester.pump();await tester.pump();
    }
    expect(find.textContaining('INSERT OR IGNORE INTO user_preferences'),findsOneWidget);
    print('UI reproduced: cached login query_only=1; settings banner contains exact screenshot statement.');
    api.snapshotGate!.complete();await tester.pumpAndSettle();
    expect(db.select('PRAGMA query_only').first.values.first,0);
    expect(find.textContaining('INSERT OR IGNORE INTO user_preferences'),findsOneWidget);
    print('After sync: query_only=0; banner remains=${find.textContaining('INSERT OR IGNORE INTO user_preferences').evaluate().isNotEmpty}');
    await tester.pumpWidget(const SizedBox());await tester.pumpAndSettle();
  });
}
