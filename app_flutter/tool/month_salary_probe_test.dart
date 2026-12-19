import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'package:teacher_time_manager/domain/salary_framework/official_rule_cache.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/services/tutoring_dashboard_metrics.dart';
import 'package:teacher_time_manager/domain/services/tutoring_stats_period.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
void main() {
 test('local snapshot salary probe', () {
  final root=Directory('../packaging');
  final override=Platform.environment['TTM_PROBE_DB'];
  if(override!=null && !override.replaceAll('\\','/').contains('/support-copies/')) {
    throw StateError('只允许对诊断副本执行就地修复');
  }
  final db=sqlite3.open(override ?? '${root.path}/month-salary-probe.sqlite');
  final source=Platform.environment['TTM_PROBE_ACCOUNT']!;
  officialRuleCache=OfficialRulePackCache(OfficialRulePackCache.under(source));
  rulesFrameworkProbe=()=>true;
  final rf=RulesFramework(db);
  Map<String,List<double>> history() => {
    for(final month in ['2026-06','2026-07','2026-08','2026-09','2026-10','2026-11'])
      month: () { final m=buildTutoringDashboardMetrics(repo:AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db)),period:TutoringStatsPeriod(scope:TutoringStatsScope.month,value:month)); return [m.earnedSalary,m.earnedHours]; }(),
  };
  final before=history();
  if(Platform.environment['TTM_PROBE_REPAIR']=='1') {
    final binding=RulesInstitutionService(db).binding('inst-default')!;
    RulesInstitutionService(db).apply(institutionId:'inst-default',
      target:RuleTarget(packageId:binding.packageId,version:binding.version,
        source:binding.official?'official':'user',contentHash:binding.revision!['content_hash'] as String,
        text:binding.text!,params:binding.params),choice:RuleEffectiveChoice.monthStart,
        reason:'修复本月配置被后续旧配置覆盖（诊断副本）');
    expect(history(),before,reason:'历史已上薪资和课时不能被修复改变');
  }
  final preview=rf.preview();
  final m=buildTutoringDashboardMetrics(repo:AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db)),period:const TutoringStatsPeriod(scope:TutoringStatsScope.month,value:'2026-11'));
  final pending=[for(final r in db.select("select * from tutoring_sessions where scheduled_at like '2026-11%' and status='scheduled'")) {...Map<String,Object?>.of(r),'status':'completed'}];
  final out={'earned':m.earnedSalary,'total':m.projectedSalary,'hours':m.projectedHours,'earnedHours':m.earnedHours,'blocked':preview.blocked,'directProjection':rf.projectedSalaryDeltas(pending,{for(final r in pending) r['id'] as String},'2026-11-01','2026-12-01'),'groups':[for(final g in m.projectedSalaryBreakdownByInstitution) {'name':g.institutionName,'rows':[for(final r in g.grades) {'label':r.label,'salary':r.formal.salary,'hours':r.formal.hours}]}]};
  File('${root.path}/month-salary-probe.json').writeAsStringSync(const JsonEncoder.withIndent('  ').convert(out));
  print(jsonEncode(out));
  db.dispose();officialRuleCache=null;rulesFrameworkProbe=null;
 });
}
