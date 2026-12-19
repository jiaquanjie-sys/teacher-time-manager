import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_time_manager/domain/salary_framework/client_payroll.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_compute_coordinator.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_params.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/modules/home/ui/tutoring_stats_card.dart';
import 'support/official_rule_fixture.dart';

class _Cache extends OfficialRuleCache {
  _Cache(this.text);
  final String text;
  @override
  String? read(String id, String version, String hash) => text;
}

void main() {
  testWidgets('incomplete projection is visible and explains the code in Chinese', (tester) async {
    final db=sqlite3.openInMemory();
    addTearDown(() {db.dispose();officialRuleCache=null;rulesFrameworkProbe=null;});
    final scripts=await tester.runAsync(() => FilesystemMigrationSource(findRepoRoot()!).loadAll());
    const MigrationRunner().run(db,scripts!);
    final text=officialPackText('official.wenxiaoxing-parttime');
    final canonical=localSalaryEngine({'op':'canonical','package':text})['result'] as Map;
    officialRuleCache=_Cache(text);
    rulesFrameworkProbe=()=>true;
    final now=DateTime.utc(2026,11,20,4);
    final id=RulesInstitutionService(db,now:()=>now).createInstitution(id:'inst-server', name:'测试机构',
      target:RuleTarget(packageId:canonical['id'] as String,version:'1.0.0',source:'official',
        contentHash:canonical['contentHash'] as String,text:text,
        params:ruleParamsWithDefaults(ruleParamDecls(text),const {})),
      grades:const [(key:'senior_1',label:'高一')]);
    final repo=AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db));
    final student=repo.upsertClass(name:'缺价学生',subject:'数学',gradeLevel:'missing',
      institutionId:id,nowIso:now.toIso8601String());
    repo.upsertSession(classId:student.id,scheduledAt:'2026-11-25T02:00:00.000Z',
      status:TutoringSessionStatus.scheduled,durationMinutes:60,
      lessonType:LessonType.regular,nowIso:now.toIso8601String());
    ClientPayroll.bind(db);
    await tester.runAsync(() => SalaryComputeCoordinator.of(db).ensureBaseline(db));
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SizedBox(width:450,
      child:TutoringStatsCard(repo:repo,clock:FixedAppClock(now))))));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 800)));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('预估不完整'),findsOneWidget);
    await tester.tap(find.text('部分待上课程无法估算，点击查看原因'));
    await tester.pumpAndSettle();
    expect(find.text('部分待上课程无法估算'),findsOneWidget);
    expect(find.textContaining('E_LOOKUP_MISSING'),findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
