import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/official_rule_cache.dart';

void main(){test('restore authorized official Wenxiaoxing binding',(){
  final home=Platform.environment['USERPROFILE']!;
  final root=Directory('$home/Documents/TeacherTimeManager/accounts');
  final account=root.listSync().whereType<Directory>().expand((d)=>d.listSync().whereType<Directory>())
    .where((d)=>d.path.endsWith('8cef77ca-ffa3-498e-bff0-39a7728ce92a')).single;
  final declared=File('${account.path}/record-sync-columns.json').readAsStringSync();
  expect(declared,contains('institution_rule_revisions'));
  final db=sqlite3.open('${account.path}/data.db');
  try{
    officialRuleCache=OfficialRulePackCache(Directory('${account.path}/rule-packs/official'));
    rulesFrameworkProbe=()=>true;
    const id='inst-1794043641833-9cca0f';
    final service=RulesInstitutionService(db);
    final current=service.binding(id)!;
    if(current.official){print('Already official; no changes.');return;}
    expect(current.packageId,'user.dc721d5d8d1cf623178bbd8812136a84');
    final previous=Map<String,Object?>.from(db.select("SELECT * FROM institution_rule_revisions WHERE institution_id=? AND package_source='official' ORDER BY created_at DESC LIMIT 1",[id]).single);
    final text=RulesFramework(db).packageText(previous);
    expect(text,isNotNull,reason:'Official cache must verify before restoration');
    final target=RuleTarget(packageId:previous['package_id'] as String,version:previous['version'] as String,
      source:'official',contentHash:previous['content_hash'] as String,text:text!,params:current.params);
    final plan=service.preview(institutionId:id,target:target,choice:RuleEffectiveChoice.monthStart);
    print('Restoration preview: session differences=${plan.sessions.length}; period differences=${plan.periods.length}; deltaFen=${plan.deltaFen}; effective=${plan.sessionFrom}');
    expect(plan.sessions,isEmpty);expect(plan.periods,isEmpty);
    if(Platform.environment['TTM_RULE_RESTORE_COMMIT']!='1'){print('Preview only; account unchanged.');return;}
    final backup=Directory('${account.path}/recovery/before-official-restore-${DateTime.now().millisecondsSinceEpoch}')..createSync(recursive:true);
    db.execute('VACUUM INTO ?',['${backup.path}/data.db']);
    final records=db.select('SELECT * FROM salary_records').map((r)=>Map.of(r)).toList();
    final ledger=db.select('SELECT COUNT(*) n FROM salary_ledger_entries').single['n'];
    final copies=db.select('SELECT COUNT(*) n FROM user_rule_packages').single['n'];
    service.apply(institutionId:id,target:target,choice:RuleEffectiveChoice.monthStart,reason:'用户要求恢复官方文小星绑定；保留当前参数，自制副本另存');
    expect(service.binding(id)!.official,isTrue);
    expect(db.select('SELECT * FROM salary_records').map((r)=>Map.of(r)).toList(),records);
    expect(db.select('SELECT COUNT(*) n FROM salary_ledger_entries').single['n'],ledger);
    expect(db.select('SELECT COUNT(*) n FROM user_rule_packages').single['n'],copies);
    print('Official binding restored through a new revision; parameters, salary records, ledger, and saved user package preserved. Backup: ${backup.path}/data.db');
  }finally{officialRuleCache=null;rulesFrameworkProbe=null;db.dispose();}
});}
