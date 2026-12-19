import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'package:teacher_time_manager/domain/models/data_pack.dart';
import 'package:teacher_time_manager/domain/salary_framework/official_rule_cache.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/services/data_integrity_cleaner.dart';
import 'package:teacher_time_manager/domain/services/data_pack_service.dart';
import 'package:teacher_time_manager/domain/services/record_sync_store.dart';
import 'package:teacher_time_manager/domain/services/tutoring_dashboard_metrics.dart';
import 'package:teacher_time_manager/domain/services/tutoring_stats_period.dart';

dynamic canonical(dynamic v) => v is Map
    ? {for(final k in v.keys.map((e)=>e.toString()).toList()..sort()) k:canonical(v[k])}
    : v is List ? v.map(canonical).toList() : v;
String digest(Map pack) {
 final tables=Map<String,dynamic>.from(pack['tables'] as Map);
 for(final k in tables.keys) {
  if(tables[k] is List) tables[k]=(tables[k] as List).map((r)=>jsonEncode(canonical(r))).toList()..sort();
 }
 return sha256.convert(utf8.encode(jsonEncode(canonical({'tables':tables,'files':pack['files']??{}})))).toString();
}
void main() {
 test('login phase measurements on isolated snapshots', () async {
  final results=<Object>[];
  for(final directory in Directory('../packaging/login-perf').listSync().whereType<Directory>()) {
   for(var run=0;run<2;run++) {
    final times=<String,Object>{'account':directory.path.split(Platform.pathSeparator).last,'run':run};
    T time<T>(String name,T Function() fn) {final watch=Stopwatch()..start();final result=fn();times[name]=watch.elapsedMicroseconds/1000;return result;}
    final path='${directory.path}/bench-$run.sqlite';
    File('${directory.path}/source.sqlite').copySync(path);
    final db=time('openMs',()=>sqlite3.open(path));
    final keys=Map<String,dynamic>.from(jsonDecode(File('${directory.path}/record-sync-keys.json').readAsStringSync()) as Map);
    final columns=Map<String,dynamic>.from((jsonDecode(File('${directory.path}/record-sync-columns.json').readAsStringSync()) as Map)['columns'] as Map);
    final store=RecordSyncStore(db);
    time('installCachedMs',()=>store.install(keys,serverColumns:columns));
    Map<String,dynamic> export() {
     store.materializeResource(directory.path);
     DataPackService(db,dataDir:directory.path).exportToPath('${directory.path}/staging.json',const DataPackExportOptions(includeNotifications:true,includeSkinFiles:false));
     return Map<String,dynamic>.from(jsonDecode(File('${directory.path}/staging.json').readAsStringSync()) as Map);
    }
    final pack=time('exportBeforeMs',export);
    final beforeDigest=time('digestBeforeMs',()=>digest(pack));
    final records=[for(final table in store.keys.keys) for(final raw in db.select('SELECT * FROM "$table"')) {
     'table':table,'key':jsonEncode(store.keys[table]!.map((k)=>raw[k]).toList()),'version':1,
     'row':{for(final c in store.columns[table]!) c:raw[c]},
    }];
    final boot={'generation':store.generation,'cursor':store.cursor,'revision':1,'pack':pack,'basePack':pack,'records':records};
    times['rows']=records.length;
    time('installServerMs',()=>store.install(keys,serverColumns:columns));
    time('resetMs',(){db.execute('UPDATE sync_meta SET generation=NULL,cursor=0 WHERE id=1');db.execute('DELETE FROM sync_base');db.execute('DELETE FROM sync_journal');db.execute('DELETE FROM sync_pending');});
    time('reconcileUnchangedMs',()=>store.reconcileBootstrap(boot,localClean:true));
    expect(store.pendingCount, 0);
    expect(store.conflicts, isEmpty);
    expect(db.select('SELECT count(*) n FROM sync_base').first['n'], records.length);
    time('materializeMs',()=>store.materializeResource(directory.path));
    time('cleanMs',()=>DataIntegrityCleaner.clean(db));
    final after=time('exportAfterMs',export);
    expect(time('digestAfterMs',()=>digest(after)), beforeDigest);
    final source=Directory(Platform.environment['TTM_PERF_ACCOUNTS']!).listSync().whereType<Directory>().where((d)=>d.path.endsWith(directory.path.split(Platform.pathSeparator).last)).single;
    officialRuleCache=OfficialRulePackCache(OfficialRulePackCache.under(source.path));
    time('rulesPreviewColdMs',()=>RulesFramework(db).preview());
    final metrics=time('homeMetricsMs',()=>buildTutoringDashboardMetrics(repo:AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db)),period:const TutoringStatsPeriod(scope:TutoringStatsScope.month,value:'2026-11')));
    times['metrics']={'projectedSalary':metrics.projectedSalary,'projectedHours':metrics.projectedHours,'earnedSalary':metrics.earnedSalary,'earnedHours':metrics.earnedHours,'warnings':metrics.projectionWarnings};
    db.dispose();officialRuleCache=null;results.add(times);print(jsonEncode(times));
   }
  }
  final client=CloudClient('https://api.teacherdesk.top');
  for(var i=0;i<3;i++) {
   final watch=Stopwatch()..start();
   try {await client.request('GET','/health');final item={'network':'Dart CloudClient health','run':i,'ms':watch.elapsedMilliseconds};results.add(item);print(jsonEncode(item));}
   catch(e){final item={'network':'Dart CloudClient health','run':i,'ms':watch.elapsedMilliseconds,'error':e.runtimeType.toString()};results.add(item);print(jsonEncode(item));}
  }
  File('../packaging/login-perf/measurements.json').writeAsStringSync(const JsonEncoder.withIndent('  ').convert(results));
 },timeout:const Timeout(Duration(minutes:3)));
}
