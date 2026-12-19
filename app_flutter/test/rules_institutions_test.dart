import 'package:teacher_time_manager/official/salary/official_salary_operations.dart';
import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:salary_rules/salary_rules.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/salary_framework/official_rule_cache.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_params.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/services/session_salary_sync.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';
import 'package:teacher_time_manager/domain/services/tutoring_dashboard_metrics.dart';
import 'package:teacher_time_manager/domain/services/tutoring_stats_period.dart';

import 'support/official_rule_fixture.dart';

/// 规则模式机构：加入官方机构、参数修订与生效日期、副本试算、必须更新、复制为自制规则包、
/// 只读账号、缓存缺失，以及旧算法账号不受影响。
void main() {
  // 不初始化 TestWidgetsFlutterBinding：它会拦截 HttpClient，本测试要连本机临时目录服务。
  late Database db;
  late Directory temp;
  late FakeCatalogServer server;
  late TestRuleSigner signer;
  late OfficialRulePackCache cache;
  late OfficialRuleSync sync;
  late RulesInstitutionService service;
  late AgendaRepository repo;
  late TutoringService tutoring;
  // 2026-11-20 12:00（北京时间）。
  final now = DateTime.utc(2026, 11, 20, 4);
  const wxx = 'official.wenxiaoxing-parttime';

  setUp(() async {
    db = sqlite3.openInMemory();
    const MigrationRunner().run(db, await FilesystemMigrationSource(findRepoRoot()!).loadAll());
    temp = Directory.systemTemp.createTempSync('ttm-rules-inst-');
    server = await FakeCatalogServer.start();
    signer = TestRuleSigner();
    server.releases.addAll([
      officialRelease(signer, officialPackText(wxx), institution: 'wenxiaoxing'),
      officialRelease(signer, officialPackText('official.grade-hourly'), institution: 'generic'),
    ]);
    cache = OfficialRulePackCache(Directory(p.join(temp.path, 'rule-packs', 'official')),
        trustedKeys: [signer.trusted]);
    officialRuleCache = cache;
    rulesFrameworkProbe = () => true;
    sync = OfficialRuleSync(db, cache, OfficialCatalogClient(CloudClient(server.base)..token = 't'));
    service = RulesInstitutionService(db, now: () => now);
    repo = AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db));
    tutoring = TutoringService(repo, salary: OfficialSalaryOperations(repo), clock: FixedAppClock(now));
  });
  tearDown(() async {
    officialRuleCache = null;
    rulesFrameworkProbe = null;
    RulesInstitutionService.readOnlyExplanation = null;
    db.dispose();
    await server.close();
    temp.deleteSync(recursive: true);
  });

  Future<RuleTarget> official(String id, String version,
      [Map<String, Object?> params = const {}]) async {
    final c = await sync.ensure(id, version);
    final decls = ruleParamDecls(c.content);
    return RuleTarget(
        packageId: id,
        version: version,
        source: 'official',
        contentHash: c.entry.contentHash,
        text: c.content,
        params: {...ruleParamsWithDefaults(decls, const {}), ...params});
  }

  TutoringSession lesson(String classId, String utc, {int minutes = 60}) => withSalaryConsistency(
      repo,
      now.toIso8601String(),
      () => repo.upsertSession(
          classId: classId,
          scheduledAt: utc,
          actualStart: utc,
          status: TutoringSessionStatus.completed,
          durationMinutes: minutes,
          lessonType: LessonType.regular,
          completionSnapshot: '{"gradeLevel":"senior_1"}',
          nowIso: now.toIso8601String()));

  int? fen(String sessionId) =>
      RulesFramework(db, now: () => now).sessionSalaries()[sessionId]?.previewFen;

  test('the new-rules suffix stays until both preset institutions are cleaned', () {
    SalaryInstitution item({
      required String id,
      required String name,
      String calcMode = 'legacy',
      String publicCode = '',
      String deletionState = '',
    }) => SalaryInstitution(
      id: id,
      name: name,
      teacherName: '',
      isDefault: false,
      gradeRates: const [],
      calcMode: calcMode,
      publicCode: publicCode,
      deletionState: deletionState,
    );
    final rules = item(id: 'inst-server', name: '文小星', calcMode: 'rules');
    final seeds = [
      item(id: 'inst-default', name: '文小星'),
      item(id: 'inst-ruixue', name: '睿学'),
      rules,
    ];
    expect(institutionDisplayName(rules, seeds), '文小星（新规则）');
    expect(institutionDisplayName(seeds.first, seeds), '文小星（旧算法）');
    final cleaned = [
      item(id: 'inst-default', name: '文小星', deletionState: 'completed'),
      item(id: 'inst-ruixue', name: '睿学', deletionState: 'completed'),
      rules,
    ];
    expect(institutionDisplayName(rules, cleaned), '文小星');
    expect(institutionDisplayName(cleaned.first, cleaned), '已删除机构');
  });

  test('a public code without a server instance id cannot create an institution', () async {
    final target = await official(wxx, '1.0.0');
    expect(
      () => service.createInstitution(
        publicCode: 'ABCDEFGH',
        name: '文小星',
        target: target,
        grades: const [(key: 'senior_1', label: '高一')],
      ),
      throwsA(isA<AppException>().having(
        (error) => error.message,
        'message',
        '请登录并联网后再新建机构，机构编号由服务器分配',
      )),
    );
  });

  test('failed pending grade batch cannot subtract completed salary', () async {
    final target = await official(wxx, '1.0.0');
    final id = service.createInstitution(id: 'inst-server', name: '文小星', target: target,
        grades: const [(key:'senior_1',label:'高一')]);
    final good = tutoring.upsertStudent(name:'正常学生',subject:'数学',gradeLevel:'senior_1',institutionId:id);
    expect(()=>tutoring.upsertStudent(name:'缺价新学生',subject:'数学',gradeLevel:'custom_missing',institutionId:id),
        throwsA(isA<AppException>()));
    expect(repo.listClasses().any((c)=>c.name=='缺价新学生'),isFalse);
    lesson(good.id,'2026-11-05T02:00:00.000Z');
    final bad = tutoring.upsertStudent(name:'缺价学生',subject:'数学',gradeLevel:'senior_1',institutionId:id);
    db.execute("UPDATE tutoring_classes SET grade_level='custom_missing' WHERE id=?",[bad.id]);
    repo.upsertSession(classId:bad.id,scheduledAt:'2026-11-25T02:00:00.000Z',
        status:TutoringSessionStatus.scheduled,durationMinutes:60,
        lessonType:LessonType.regular,nowIso:now.toIso8601String());
    final ledgerBefore = db.select('SELECT * FROM salary_ledger_entries').map((r)=>Map.of(r)).toList();
    final metrics = buildTutoringDashboardMetrics(repo:repo,
        period:const TutoringStatsPeriod(scope:TutoringStatsScope.month,value:'2026-11'));
    expect(metrics.earnedSalary,greaterThan(0));
    expect(metrics.projectedSalary,metrics.earnedSalary);
    expect(metrics.projectionWarnings.join(),contains('E_LOOKUP_MISSING'));
    expect(metrics.projectedSalaryBreakdown.any((r)=>r.formal.salary<0),isFalse);
    expect(db.select('SELECT * FROM salary_ledger_entries').map((r)=>Map.of(r)).toList(),ledgerBefore);
    final revisions = db.select('SELECT COUNT(*) n FROM institution_rule_revisions').single['n'];
    expect(()=>service.apply(institutionId:id,target:target,choice:RuleEffectiveChoice.monthStart),throwsA(isA<AppException>()));
    expect(db.select('SELECT COUNT(*) n FROM institution_rule_revisions').single['n'],revisions);
  });

  test('month start revision supersedes later apply events without rewriting history', () async {
    final target = await official(wxx,'1.0.0');
    final id = service.createInstitution(id: 'inst-server', name:'文小星',target:target,
        grades:const [(key:'senior_1',label:'高一')]);
    final rf = RulesFramework(db);
    rf.applyRuleRevision(institutionId:id,packageId:target.packageId,version:target.version,
        packageSource:target.source,contentHash:target.contentHash,params:target.params,
        choice:RuleEffectiveChoice.today,now:DateTime.utc(2026,11,8,4));
    final old = db.select('SELECT * FROM institution_rule_effective_events').map((r)=>Map.of(r)).toList();
    final revision = service.apply(institutionId:id,target:target,choice:RuleEffectiveChoice.monthStart);
    for (final row in old) {
      expect(Map.of(db.select('SELECT * FROM institution_rule_effective_events WHERE id=?',[row['id']]).single),row);
    }
    final plan=rf.planRuleRevision(institutionId:id,packageId:target.packageId,version:target.version,
        packageSource:target.source,contentHash:target.contentHash,params:target.params,
        choice:RuleEffectiveChoice.monthStart,now:now);
    expect(plan.events.where((e)=>e['stage']=='session').map((e)=>e['effective_from']),containsAll(['2026-11-01','2026-11-08']));
    final active = db.select("SELECT revision_id FROM institution_rule_effective_events e WHERE institution_id=? AND stage='session' AND effective_from='2026-11-08' AND NOT EXISTS(SELECT 1 FROM institution_rule_effective_events x WHERE x.supersedes_event_id=e.id)",[id]);
    expect(active.single['revision_id'],revision);
    db.execute("INSERT INTO institution_rule_effective_events (id,institution_id,stage,kind,effective_from,effective_timezone,reason,created_at) VALUES ('stop-test',?,'session','stop','2026-11-15','Asia/Shanghai','测试停止',?)",[id,now.toIso8601String()]);
    final stoppedPlan=rf.planRuleRevision(institutionId:id,packageId:target.packageId,version:target.version,
        packageSource:target.source,contentHash:target.contentHash,params:target.params,
        choice:RuleEffectiveChoice.monthStart,now:now);
    expect(stoppedPlan.events.any((e)=>e['supersedes_event_id']=='stop-test'),isFalse);
  });

  test('dashboard includes rules without legacy grade prices and period lines once', () async {
    final target = await official(wxx, '1.0.0', {'monthlyQuota': Rational.one});
    final id = service.createInstitution(id: 'inst-server', name: '文小星', officialInstitutionId: 'wenxiaoxing',
        target: target, grades: const [(key:'senior_1',label:'高一')]);
    final student = tutoring.upsertStudent(name:'规则学生',subject:'数学',gradeLevel:'senior_1',institutionId:id);
    lesson(student.id,'2026-11-05T02:00:00.000Z',minutes:120);
    repo.upsertSession(classId:student.id, scheduledAt:'2026-11-25T02:00:00.000Z',
        status:TutoringSessionStatus.scheduled, durationMinutes:90,
        lessonType:LessonType.regular,nowIso:now.toIso8601String());
    repo.upsertSchedule(classId:student.id, dayOfWeek:4,startTime:'10:00',endTime:'11:00',
        effectiveFrom:'2026-11-26', effectiveTo:'2026-11-26',
        recurrence:TutoringRecurrence.once,nowIso:now.toIso8601String());
    db.execute('DELETE FROM salary_institution_grade_rates WHERE institution_id=?',[id]);
    final recordsBefore = db.select('SELECT COUNT(*) n FROM salary_ledger_entries').single['n'];
    final metrics = buildTutoringDashboardMetrics(repo:repo,
        period:const TutoringStatsPeriod(scope:TutoringStatsScope.month,value:'2026-11'));
    expect(metrics.earnedSalary,190);
    expect(metrics.projectedSalary,440);
    expect(db.select('SELECT COUNT(*) n FROM salary_ledger_entries').single['n'],recordsBefore);
    expect(repo.listSessions().where((s)=>s.status==TutoringSessionStatus.scheduled),hasLength(1));
    expect(metrics.projectedSalaryBreakdown.fold<double>(0,(sum,r)=>sum+r.formal.salary+r.trial.salary+r.conversionReward.salary),440);
    expect(metrics.earnedHours,2);
    expect(metrics.projectedHours,4.5);
    expect(metrics.projectedHoursBreakdownByInstitution.single.grades
        .fold<double>(0,(sum,r)=>sum+r.formal.hours),4.5);
    final rows=metrics.earnedSalaryBreakdown;
    expect(rows.fold<double>(0,(sum,row)=>sum+row.formal.salary+row.trial.salary+row.conversionReward.salary+row.noShow.salary),190);
    expect(rows.where((row)=>row.label=='超课时奖励').single.formal.salary,10);
    expect(metrics.earnedSalaryBreakdownByInstitution.single.institutionId,id);
    expect(metrics.earnedSalaryBreakdownByInstitution.single.institutionName,'文小星（新规则）');
  });

  test('moving students to new rules preserves historical overtime and institution totals', () async {
    final student=repo.upsertClass(name:'历史学生',subject:'数学',gradeLevel:'senior_1',institutionId:'inst-default',nowIso:now.toIso8601String());
    final session=lesson(student.id,'2026-10-20T02:00:00.000Z',minutes:120);
    db.execute("UPDATE tutoring_sessions SET institution_id='inst-default' WHERE id=?",[session.id]);
    db.execute("UPDATE salary_institutions SET overtime_bonus_enabled=1,overtime_bonus_per_hour=10,monthly_hour_quota=1,overtime_bonus_scope='excess_only' WHERE id='inst-default'");
    const month=TutoringStatsPeriod(scope:TutoringStatsScope.month,value:'2026-10');
    final before=buildTutoringDashboardMetrics(repo:repo,period:month);
    final target=await official(wxx,'1.0.0');
    final newId=service.createInstitution(id: 'inst-server', name:'文小星新规则',officialInstitutionId:'wenxiaoxing',target:target,
        grades:const [(key:'junior_high',label:'初中')]);
    db.execute('UPDATE tutoring_classes SET institution_id=?,grade_level=? WHERE id=?',[newId,'junior_high',student.id]);
    final after=buildTutoringDashboardMetrics(repo:repo,period:month);
    expect(after.earnedSalary,before.earnedSalary);
    expect(after.projectedSalary,before.projectedSalary);
    expect(after.earnedSalaryBreakdownByInstitution.single.institutionId,'inst-default');
    expect(after.earnedSalaryBreakdownByInstitution.single.overtimeBonusSalary,10);
    expect(after.earnedHours,2);
  });

  test('deleting unused builtin archives it without deleting historical prices or revisions', () async {
    final target=await official(wxx,'1.0.0');
    final id=service.createInstitution(id: 'inst-server', name:'文小星',officialInstitutionId:'wenxiaoxing',target:target,
        grades:const [(key:'senior_1',label:'高一')]);
    final student=tutoring.upsertStudent(name:'原学生',subject:'数学',gradeLevel:'senior_1',institutionId:id);
    final session=lesson(student.id,'2026-11-05T02:00:00.000Z');
    expect(()=>repo.deleteSalaryInstitution(id),throwsA(isA<AppException>()));
    final other=repo.upsertSalaryInstitution(name:'改绑机构',gradeRates:const [],nowIso:now.toIso8601String());
    db.execute('UPDATE tutoring_classes SET institution_id=? WHERE id=?',[other.id,student.id]);
    repo.deleteSalaryInstitution(id);
    expect(repo.listSalaryInstitutions(visibleOnly:true).any((i)=>i.id==id),isFalse);
    expect(db.select('SELECT id FROM tutoring_sessions WHERE id=?',[session.id]),hasLength(1));
    expect(db.select('SELECT id FROM institution_rule_revisions WHERE institution_id=?',[id]),hasLength(1));
    expect(db.select('SELECT hourly_rate FROM salary_institution_grade_rates WHERE institution_id=?',[id]),isNotEmpty);
    expect(fen(session.id),9000);
  });

  test('inactive builtin students and unaffiliated negotiated students do not block archive', () {
    final old = repo.upsertClass(name:'历史学生',subject:'数学',gradeLevel:'senior_1',institutionId:'inst-default',nowIso:now.toIso8601String());
    repo.upsertClass(name:'议价学生',subject:'数学',gradeLevel:'senior_1',customHourlyRate:100,nowIso:now.toIso8601String());
    db.execute('UPDATE tutoring_classes SET is_active=0 WHERE id=?',[old.id]);
    repo.deleteSalaryInstitution('inst-default');
    expect(repo.listSalaryInstitutions(visibleOnly:true).any((i)=>i.id=='inst-default'),isFalse);
    expect(repo.classById(old.id),isNotNull);
  });

  test('a new account must join an institution first; joining does not reuse the hidden seed',
      () async {
    expect(RulesInstitutionService.needsOnboarding(db), isTrue);
    expect(repo.listSalaryInstitutions(visibleOnly: true), isEmpty, reason: '新账号不显示文小星、睿学');
    expect(repo.listSalaryInstitutions().map((i) => i.id), containsAll(['inst-default', 'inst-ruixue']));

    await sync.refreshCatalog();
    final target = await official(wxx, '1.0.0');
    final id = service.createInstitution(
        id: 'inst-server',
        name: '文小星',
        officialInstitutionId: 'wenxiaoxing',
        target: target,
        grades: RulesInstitutionService.defaultGrades(ruleParamDecls(target.text)));
    expect(id, isNot('inst-default'));
    expect(db.select("SELECT user_visible FROM salary_institutions WHERE id='inst-default'").single['user_visible'], 0);
    expect(RulesInstitutionService.needsOnboarding(db), isFalse);
    final visible = repo.listSalaryInstitutions(visibleOnly: true);
    expect(visible.map((i) => [i.id, i.calcMode]), [
      [id, 'rules']
    ]);
    expect(db.select('SELECT official_institution_id FROM salary_institutions WHERE id=?', [id])
        .single['official_institution_id'], 'wenxiaoxing');
    expect(
        [for (final r in db.select('SELECT stage, effective_from FROM institution_rule_effective_events ORDER BY stage')) [r['stage'], r['effective_from']]],
        [['obligation', '2026-11-01'], ['period', '2026-11-01'], ['session', '2026-11-01']]);

    final binding = service.binding(id)!;
    expect(binding.sourceLabel, '官方 · 文小星（兼职） 1.0.0');
    expect(service.explain(binding.text!, binding.params, service.grades(id)).join('\n'),
        allOf(contains('高一：正式课 90 元/小时'), contains('超过 50 小时的部分每小时加 10 元')));

    final s = tutoring.upsertStudent(name: '甲', subject: '数学', gradeLevel: 'senior_1', institutionId: id);
    final a = lesson(s.id, '2026-11-05T02:00:00.000Z');
    expect(fen(a.id), 9000);
  });

  test('parameter edits add immutable revisions; history keeps its snapshot; preview runs on a copy',
      () async {
    final target = await official(wxx, '1.0.0');
    final id = service.createInstitution(
        id: 'inst-server',
        name: '文小星', officialInstitutionId: 'wenxiaoxing', target: target,
        grades: const [(key: 'senior_1', label: '高一')]);
    final s = tutoring.upsertStudent(name: '甲', subject: '数学', gradeLevel: 'senior_1', institutionId: id);
    final early = lesson(s.id, '2026-11-05T02:00:00.000Z');
    final late = lesson(s.id, '2026-11-25T02:00:00.000Z');
    final params = {
      ...target.params,
      'grades': {
        'senior_1': {'hourly': Rational.tryParseDecimal('120'), 'trial': Rational.tryParseDecimal('30'),
          'rewardHours': Rational.zero}
      },
    };
    final changed = RuleTarget(packageId: wxx, version: '1.0.0', source: 'official',
        contentHash: target.contentHash, text: target.text, params: params);
    final revisionsBefore = db.select('SELECT COUNT(*) AS n FROM institution_rule_revisions').single['n'];

    final preview = service.preview(
        institutionId: id, target: changed, choice: RuleEffectiveChoice.today);
    expect(db.select('SELECT COUNT(*) AS n FROM institution_rule_revisions').single['n'], revisionsBefore,
        reason: '预览只在副本上计算');
    expect([preview.sessionFrom, preview.periodFrom], ['2026-11-20', '2026-12-01']);
    expect([for (final d in preview.sessions) [d.sessionId, d.beforeFen, d.afterFen]], [
      [late.id, 9000, 12000]
    ]);

    service.apply(institutionId: id, target: changed, choice: RuleEffectiveChoice.today);
    expect(fen(early.id), 9000, reason: '生效日前的课保持旧修订');
    expect(fen(late.id), 12000);
    final revs = db.select('SELECT params_snapshot FROM institution_rule_revisions ORDER BY created_at, rowid');
    expect(revs.length, 2);
    expect(revs.first['params_snapshot'], canonicalJson(target.params), reason: '原修订不被覆盖');

    // 只改期间阶段的参数（月配额）时，「从今天起」不可用。
    expect(ruleChangeOnlyAffectsPeriod(target.text, params, {...params, 'monthlyQuota': Rational.tryParseDecimal('60')}), isTrue);
    expect(ruleChangeOnlyAffectsPeriod(target.text, target.params, params), isFalse);
    expect(ruleChangeOnlyAffectsPeriod(target.text, params, {...params, 'noShowRate': Rational.hundred}), isFalse);

    expect(() => service.apply(institutionId: id,
        target: RuleTarget(packageId: wxx, version: '1.0.0', source: 'official',
            contentHash: target.contentHash, text: target.text, params: {...params, 'noShowRate': Rational.tryParseDecimal('120')}),
        choice: RuleEffectiveChoice.monthStart), throwsA(isA<AppException>().having((e) => e.message, 'message', contains('上限'))));
  });

  test('missing or tampered rule cache blocks editing that institution; confirmed amounts stay visible',
      () async {
    final target = await official(wxx, '1.0.0');
    final id = service.createInstitution(
        id: 'inst-server',
        name: '文小星', officialInstitutionId: 'wenxiaoxing', target: target,
        grades: const [(key: 'senior_1', label: '高一')]);
    final s = tutoring.upsertStudent(name: '甲', subject: '数学', gradeLevel: 'senior_1', institutionId: id);
    final a = lesson(s.id, '2026-11-05T02:00:00.000Z');
    cache.prune(const {});
    expect(service.binding(id)!.available, isFalse);
    expect(() => lesson(s.id, '2026-11-06T02:00:00.000Z'),
        throwsA(isA<AppException>().having((e) => e.message, 'message', contains('未下载或校验失败'))));
    expect(RulesFramework(db).sessionSalaries()[a.id]!.status, 'blocked');
    await sync.syncReferenced();
    expect(service.binding(id)!.available, isTrue);
    lesson(s.id, '2026-11-06T02:00:00.000Z');
  });

  test('required updates pause the institution until confirmed with the server-assigned month', () async {
    final target = await official(wxx, '1.0.0');
    final id = service.createInstitution(
        id: 'inst-server',
        name: '文小星', officialInstitutionId: 'wenxiaoxing', target: target,
        grades: const [(key: 'senior_1', label: '高一')]);
    final s = tutoring.upsertStudent(name: '甲', subject: '数学', gradeLevel: 'senior_1', institutionId: id);
    server.releases.add(officialRelease(signer, wenxiaoxingV110(), institution: 'wenxiaoxing', policy: 'required'));
    server.assignments.add({'packageId': wxx, 'version': '1.1.0', 'effectiveMonth': '2026-12'});
    await sync.refreshCatalog();
    final offer = service.updateOffers(cache.readCatalog(), cache.readAssignments()).single;
    expect([offer.required, offer.entry.version, offer.effectiveMonth], [true, '1.1.0', '2026-12']);
    expect(() => lesson(s.id, '2026-11-06T02:00:00.000Z'),
        throwsA(isA<AppException>().having((e) => e.message, 'message', contains('必须更新'))));

    final next = await official(wxx, '1.1.0', ruleParamsFromSnapshot(service.binding(id)!.revision!['params_snapshot'] as String));
    final newDecls = ruleParamDecls(next.text);
    final params = ruleParamsForDecls(newDecls, ruleParamsWithDefaults(newDecls, service.binding(id)!.params));
    final update = RuleTarget(packageId: wxx, version: '1.1.0', source: 'official',
        contentHash: next.contentHash, text: next.text, params: params);
    final preview = service.preview(institutionId: id, target: update,
        choice: RuleEffectiveChoice.requiredMonth, requiredMonth: offer.effectiveMonth);
    expect([preview.sessionFrom, preview.periodFrom], ['2026-12-01', '2026-12-01']);
    service.apply(institutionId: id, target: update,
        choice: RuleEffectiveChoice.requiredMonth, requiredMonth: offer.effectiveMonth);
    expect(service.updateOffers(cache.readCatalog(), cache.readAssignments()), isEmpty);
    lesson(s.id, '2026-11-06T02:00:00.000Z');
    expect(service.binding(id)!.sourceLabel, '官方 · 文小星（兼职） 1.1.0');
  });

  test('save as keeps official binding and current parameters in the independent copy', () async {
    final target=await official(wxx,'1.0.0');
    final id=service.createInstitution(id: 'inst-server', name:'文小星',officialInstitutionId:'wenxiaoxing',target:target,
      grades:const [(key:'senior_1',label:'高一')]);
    final revision=service.binding(id)!.revision!['id'];
    final events=db.select('SELECT COUNT(*) n FROM institution_rule_effective_events').single['n'];
    final copy=service.copyAsUserPackage(target.text,{'monthlyQuota':Rational.fromInt(75)});
    expect(service.binding(id)!.official,isTrue);
    expect(service.binding(id)!.revision!['id'],revision);
    expect(db.select('SELECT COUNT(*) n FROM institution_rule_effective_events').single['n'],events);
    expect(copy.packageId,startsWith('user.'));
    expect(ruleParamsWithDefaults(ruleParamDecls(copy.text),const {})['monthlyQuota'],Rational.fromInt(75));
  });

  test('explicitly rebinding a copied user package becomes non-official', () async {
    final target = await official(wxx, '1.0.0');
    final id = service.createInstitution(
        id: 'inst-server',
        name: '文小星', officialInstitutionId: 'wenxiaoxing', target: target,
        grades: const [(key: 'senior_1', label: '高一')]);
    final copy = service.copyAsUserPackage(target.text, target.params);
    expect(copy.packageId, startsWith('user.'));
    service.apply(institutionId: id, target: copy, choice: RuleEffectiveChoice.monthStart, reason: '复制为自制规则包');
    final binding = service.binding(id)!;
    expect(binding.official, isFalse);
    expect(binding.sourceLabel, '非官方 · 文小星（兼职）（自制副本） 1.0.0');
    server.releases.add(officialRelease(signer, wenxiaoxingV110(), institution: 'wenxiaoxing', policy: 'required'));
    await sync.refreshCatalog();
    expect(service.updateOffers(cache.readCatalog(), cache.readAssignments()), isEmpty);
    expect(db.select('SELECT source FROM user_rule_packages').single['source'], 'authored');
  });

  test('pasted packages pass the user gates; impersonating official packages is refused', () {
    final pasted = File(p.join(findRepoRoot()!.path, 'rule-packs', 'gate-samples', 'gate-grade-hourly.ttmrule'))
        .readAsStringSync();
    final target = service.importUserPackage(pasted);
    expect(target.packageId, startsWith('user.'));
    final id = service.createInstitution(
        id: 'inst-server',
        name: '私课', target: RuleTarget(packageId: target.packageId, version: target.version,
            source: 'user', contentHash: target.contentHash, text: target.text,
            params: ruleParamsWithDefaults(ruleParamDecls(target.text), const {})),
        grades: const [(key: 'senior_1', label: '高一')]);
    expect(service.binding(id)!.sourceLabel, startsWith('非官方 · '));
    expect(() => service.importUserPackage(officialPackText(wxx)),
        throwsA(isA<AppException>().having((e) => e.message, 'message', contains('官方'))));
  });

  test('read-only membership applies no upgrades or parameter changes', () async {
    final target = await official(wxx, '1.0.0');
    final id = service.createInstitution(
        id: 'inst-server',
        name: '文小星', officialInstitutionId: 'wenxiaoxing', target: target,
        grades: const [(key: 'senior_1', label: '高一')]);
    db.execute('PRAGMA query_only = 1');
    expect(service.readOnly, isTrue);
    expect(service.readOnlyMessage, isNot(contains('会员已到期')));
    expect(() => service.apply(institutionId: id, target: target, choice: RuleEffectiveChoice.monthStart),
        throwsA(isA<AppException>().having((e) => e.message, 'message', allOf(contains('资料只读'), isNot(contains('会员已到期'))))));
    RulesInstitutionService.readOnlyExplanation = () => institutionRulesReadOnlyMessage(
        updateDownload: false, authRequired: false, syncBlocked: true,
        syncDetail: '尚未保存到云端：关联资料不完整（错误代码：CLOUD_422）',
        suspended: false, membershipKnown: true, membershipDenied: false,
        membershipExpired: false, membershipMissing: false, offlineGraceExpired: false);
    expect(service.readOnlyMessage, contains('同步尚未恢复'));
    expect(service.readOnlyMessage, isNot(contains('会员已到期')));
    RulesInstitutionService.readOnlyExplanation = () => institutionRulesReadOnlyMessage(
        updateDownload: false, authRequired: false, syncBlocked: false, syncDetail: '',
        suspended: true, membershipKnown: true, membershipDenied: false,
        membershipExpired: false, membershipMissing: false, offlineGraceExpired: false);
    expect(service.readOnlyMessage, contains('账号已停用'));
    RulesInstitutionService.readOnlyExplanation = () => institutionRulesReadOnlyMessage(
        updateDownload: false, authRequired: false, syncBlocked: false, syncDetail: '',
        suspended: false, membershipKnown: false, membershipDenied: false,
        membershipExpired: false, membershipMissing: false, offlineGraceExpired: false);
    expect(service.readOnlyMessage, contains('尚未验证'));
    RulesInstitutionService.readOnlyExplanation = () => institutionRulesReadOnlyMessage(
        updateDownload: false, authRequired: false, syncBlocked: false, syncDetail: '',
        suspended: false, membershipKnown: true, membershipDenied: false,
        membershipExpired: true, membershipMissing: false, offlineGraceExpired: false);
    expect(service.readOnlyMessage, contains('会员已到期'));
    RulesInstitutionService.readOnlyExplanation = null;
    db.execute('PRAGMA query_only = 0');
  });

  test('accounts with legacy institutions see no onboarding and no list change', () {
    const t = '2026-01-01T00:00:00.000Z';
    db.execute("UPDATE salary_institutions SET user_visible = 1");
    db.execute("INSERT INTO salary_institutions(id, name, created_at, updated_at) VALUES('inst-own', '私课', ?, ?)", [t, t]);
    expect(RulesInstitutionService.needsOnboarding(db), isFalse);
    expect(repo.listSalaryInstitutions(visibleOnly: true).map((i) => i.id).toList(),
        repo.listSalaryInstitutions().map((i) => i.id).toList());
    expect(service.bindings(), isEmpty);
    expect(RulesScope.of(db).isEmpty, isTrue);
  });
}
