import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/official/cloud_workspace.dart';
import 'package:teacher_time_manager/app/shell.dart';
import 'package:teacher_time_manager/data/db/bootstrap.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/data/repositories/holiday_calendar_repository.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/core/result/user_error.dart';
import 'package:teacher_time_manager/domain/services/cloud_membership.dart';
import 'package:teacher_time_manager/domain/services/holiday_calendar_service.dart';
import 'package:teacher_time_manager/domain/services/local_snapshot_replace.dart';
import 'package:teacher_time_manager/domain/models/holiday_calendar.dart';
import 'cloud_workspace_test.dart' as fixture;

void main(){
  late Database db;
  late Directory temp;
  setUp(()async{temp=Directory.systemTemp.createTempSync('readonly-diagnosis-');db=sqlite3.openInMemory();
    File('${temp.path}/${LocalSnapshotReplace.acceptedName}')
        .writeAsStringSync(LocalSnapshotReplace.generation);
    const MigrationRunner().run(db,await FilesystemMigrationSource(findRepoRoot()!).loadAll());
    fixture.syncKeys=fixture.computeSyncKeys(db);
  });
  tearDown((){db.dispose();temp.deleteSync(recursive:true);});
  void sameError(void Function() action){
    try {action();fail('Expected SQLite read-only rejection');}
    on SqliteException catch(e){expect(e.resultCode,8);expect(e.toString(),contains("INSERT OR IGNORE INTO user_preferences"));
      expect(userErrorMessage(e),contains('错误代码：DB_8'));
      expect(userErrorMessage(e),isNot(contains('INSERT')));}
  }
  for(final seeded in [false,true]){
    test('query_only readers seeded=$seeded',(){
      if(seeded)UserSettingsRepository(db).ensureDefaultRow();
      db.execute('PRAGMA query_only=ON');
      expect(UserSettingsRepository(db).getPreferences().timezone,'Asia/Shanghai');
      final changes=db.select('SELECT total_changes() n').single['n'];
      expect(HolidayCalendarRepository(db).syncedAt(),isNull);
      expect(HolidayCalendarRepository(db).checkedDate(),isNull);
      expect(db.select('SELECT total_changes() n').single['n'],changes);
    });
  }
  test('physical read-only connection and query_only are independent',(){
    final file='${temp.path}/readonly.db';
    final writable=sqlite3.open(file);
    writable.execute("CREATE TABLE user_preferences(id TEXT PRIMARY KEY,holiday_calendar_synced_at TEXT,holiday_calendar_checked_date TEXT); INSERT INTO user_preferences(id) VALUES('default')");writable.dispose();
    final readonly=sqlite3.open(file,mode:OpenMode.readOnly);
    try{expect(readonly.select('PRAGMA query_only').first.values.first,0);
      expect(HolidayCalendarRepository(readonly).syncedAt(),isNull);
      sameError(()=>HolidayCalendarRepository(readonly).markChecked(checkedDate:'2026-11-08'));
      UserSettingsRepository(readonly).ensureDefaultRow();
    }finally{readonly.dispose();}
  });
  test('holiday async fetch can lose write access before markChecked',()async{
    UserSettingsRepository(db).ensureDefaultRow();
    final gate=Completer<String>();
    final service=HolidayCalendarService(repo:HolidayCalendarRepository(db),fetcher:(_)=>gate.future);
    final work=service.checkDaily();
    db.execute('PRAGMA query_only=ON');
    final expectation=expectLater(work,throwsA(isA<AppException>().having((e)=>e.code,'code','READ_ONLY')));
    gate.complete('{"code":0,"holiday":{}}');await expectation;
    expect(HolidayCalendarRepository(db).checkedDate(),isNull);
  });
  test('other identical SQL sites: guarded settings versus manual color write',(){
    UserSettingsRepository(db).ensureDefaultRow();db.execute('PRAGMA query_only=ON');
    expect(()=>UserSettingsRepository(db).ensureDefaultPreferences(),throwsA(isA<AppException>()));
    expect(()=>AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db)).updateCompletedBlockColors(fillColor:'#ffffff'),throwsA(isA<AppException>()));
  });
  test('read-only sync does not start a network request',()async{
    db.execute('PRAGMA query_only=ON');var requests=0;
    final service=HolidayCalendarService(repo:HolidayCalendarRepository(db),fetcher:(_)async{
      requests++;return '{"code":0,"holiday":{}}';});
    await expectLater(service.checkDaily(),throwsA(isA<AppException>()));
    expect(requests,0);
  });
  test('a multi-year sync rolls back all years and the checked marker on failure',(){
    final repo=HolidayCalendarRepository(db);
    db.execute("CREATE TRIGGER reject_diagnostic_year BEFORE INSERT ON public_calendar_holidays WHEN NEW.year=2027 BEGIN SELECT RAISE(ABORT,'diagnostic failure'); END");
    expect(()=>repo.saveSync({
      2026:[const HolidayCalendarDay(dateKey:'2026-01-01',year:2026,kind:'holiday',name:'元旦')],
      2027:[const HolidayCalendarDay(dateKey:'2027-01-01',year:2027,kind:'holiday',name:'元旦')],
    },'2026-11-08','2026-11-08T00:00:00Z'),throwsA(isA<SqliteException>()));
    expect(repo.countYear(2026),0);expect(repo.checkedDate(),isNull);
  });
  testWidgets('cached login settings reads remain safe and save access recovers',(tester)async{
    tester.view.physicalSize=const Size(1600,1000);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    final bootstrap=BootstrapSuccess(dataDir:temp.path,dbPath:'',database:db,appliedCount:0,schemaVersionCount:0,
      licenseStorePath:'',curriculumStatePath:'');
    final api=fixture.MemoryCloud();final bucket=PageStorageBucket();
    Widget view()=>MaterialApp(home:PageStorage(bucket:bucket,child:CloudWorkspace(
      bootstrap:bootstrap,client:api,logout:(){},builder:(member)=>AppShell(bootstrap:bootstrap,
        curriculumSeedJson:'{}',license:CloudLicenseService(membership:member,storeFile:File('${temp.path}/license'))))));
    await tester.pumpWidget(view());await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('账号与设置'));await tester.pump();await tester.pump(const Duration(milliseconds:250));
    await tester.tap(find.byIcon(Icons.settings_outlined).first);await tester.pumpAndSettle();
    expect(find.textContaining('INSERT OR IGNORE INTO user_preferences'),findsNothing);
    await tester.pumpWidget(const SizedBox());await tester.pumpAndSettle();
    api.snapshotGate=Completer<void>();
    api.pullGate=Completer<void>();
    await tester.pumpWidget(view());await tester.pump(const Duration(milliseconds:100));
    expect(db.select('PRAGMA query_only').first.values.first,1);
    await tester.pump(const Duration(seconds:8));
    await tester.tap(find.text('离线进入（仅查看）'));
    await tester.pump();
    // If initial navigation was not retained, explicitly enter it during the same cached window.
    if(find.text('作息与偏好').evaluate().isEmpty){
      await tester.tap(find.byTooltip('账号与设置'));await tester.pump();await tester.pump(const Duration(milliseconds:250));
      await tester.tap(find.byIcon(Icons.settings_outlined).first);await tester.pump();await tester.pump();
    }
    expect(find.textContaining('INSERT OR IGNORE INTO user_preferences'),findsNothing);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton,'保存偏好')).onPressed,isNull);
    api.snapshotGate!.complete();
    api.pullGate!.complete();
    await tester.pumpAndSettle();
    expect(db.select('PRAGMA query_only').first.values.first,0);
    expect(find.textContaining('INSERT OR IGNORE INTO user_preferences'),findsNothing);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton,'保存偏好')).onPressed,isNotNull);
    await tester.pumpWidget(const SizedBox());await tester.pumpAndSettle();
  });
}
