import 'package:teacher_time_manager/official/salary/official_salary_operations.dart';
import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:salary_rules/salary_rules.dart';
import 'package:sqlite3/sqlite3.dart' hide Row;
import 'package:teacher_time_manager/official/cloud_workspace.dart';
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/salary_framework/official_rule_cache.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_params.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/institution_salary_panel.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/rule_param_form.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/rules_institution_dialogs.dart';

import 'support/official_rule_fixture.dart';

/// 规则界面：参数表单按声明生成、机构规则设置（来源、说明、生效日期、副本差异）、新账号引导、
/// 目录不可用时的提示、机构列表中旧算法与规则模式的入口。
void main() {
  late Database db;
  late Directory temp;
  late OfficialRulePackCache cache;
  late Map<String, Object?> release;
  const wxx = 'official.wenxiaoxing-parttime';

  setUp(() async {
    db = sqlite3.openInMemory();
    const MigrationRunner().run(db, await FilesystemMigrationSource(findRepoRoot()!).loadAll());
    temp = Directory.systemTemp.createTempSync('ttm-rules-ui-');
    final signer = TestRuleSigner();
    cache = OfficialRulePackCache(Directory(p.join(temp.path, 'official')),
        trustedKeys: [signer.trusted]);
    release = officialRelease(signer, officialPackText(wxx), institution: 'wenxiaoxing');
    cache.store(release);
    officialRuleCache = cache;
    rulesFrameworkProbe = () => true;
  });
  tearDown(() {
    officialRuleCache = null;
    rulesFrameworkProbe = null;
    db.dispose();
    temp.deleteSync(recursive: true);
  });

  RuleTarget target() {
    final text = release['content'] as String;
    return RuleTarget(
        packageId: wxx,
        version: '1.0.0',
        source: 'official',
        contentHash: release['contentHash'] as String,
        text: text,
        params: ruleParamsWithDefaults(ruleParamDecls(text), const {}));
  }

  String join() => RulesInstitutionService(db).createInstitution(
      id: 'inst-server',
      name: '文小星',
      officialInstitutionId: 'wenxiaoxing',
      target: target(),
      grades: const [(key: 'senior_1', label: '高一'), (key: 'senior_2', label: '高二')]);

  Future<void> pump(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(1600, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
    await tester.pumpAndSettle();
  }

  testWidgets('the parameter form is generated from the package declarations and round-trips values',
      (tester) async {
    final text = release['content'] as String;
    final decls = ruleParamDecls(text);
    final form = RuleParamFormController(decls, ruleParamsWithDefaults(decls, const {}),
        const [(key: 'senior_1', label: '高一')]);
    addTearDown(form.dispose);
    await pump(tester, SingleChildScrollView(child: RuleParamForm(controller: form)));
    for (final label in ['年级价格表', '正式课时薪', '试听课单价', '正式课鸽子课计薪比例', '启用超课时奖励',
      '超课时月配额（小时）', '超课时计算方式']) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    expect(find.text('仅超出部分'), findsOneWidget);
    final values = form.values();
    expect(canonicalJson(values['grades']),
        '{"senior_1":{"hourly":90,"rewardHours":0,"trial":30}}');
    expect(values['overtimeEnabled'], isTrue);
    await tester.enterText(find.byKey(const ValueKey('rule-param-monthlyQuota')), '60');
    expect(form.values()['monthlyQuota'], Rational.tryParseDecimal('60'));
    expect(ruleChangeOnlyAffectsPeriod(text, values, form.values()), isTrue);
    await tester.enterText(find.byKey(const ValueKey('rule-param-正式课时薪')), '95');
    expect(ruleChangeOnlyAffectsPeriod(text, values, form.values()), isFalse);

    final ruixue = ruleParamDecls(officialPackText('official.ruixue'));
    final tiers = RuleParamFormController(ruixue, ruleParamsWithDefaults(ruixue, const {}), const []);
    addTearDown(tiers.dispose);
    await pump(tester, SingleChildScrollView(child: RuleParamForm(controller: tiers)));
    expect(find.text('累计课时加价档位'), findsOneWidget);
    expect((tiers.values()['bonusTiers'] as List).length, 2);
    await tester.tap(find.text('加一档'));
    await tester.pump();
    expect(() => tiers.values(), throwsFormatException, reason: '新增档位缺起点');
  });

  testWidgets('settings show the source and explanation; period-only edits disable “from today”',
      (tester) async {
    final id = join();
    await pump(
        tester,
        RulesInstitutionSettingsDialog(ui: RulesUi(db, null), institutionId: id));
    expect(find.text('规则来源：官方 · 文小星（兼职） 1.0.0'), findsOneWidget);
    expect(find.textContaining('高一：正式课 90 元/小时'), findsOneWidget);
    expect(find.textContaining('超过 50 小时的部分每小时加 10 元'), findsOneWidget);
    RadioListTile<RuleEffectiveChoice> today() => tester.widget(find.byWidgetPredicate(
        (w) => w is RadioListTile<RuleEffectiveChoice> && w.value == RuleEffectiveChoice.today));
    expect(today().enabled, isTrue);

    await tester.enterText(find.byKey(const ValueKey('rule-param-monthlyQuota')), '60');
    await tester.pumpAndSettle();
    expect(today().enabled, isFalse);
    expect(find.textContaining('不能从今天起'), findsOneWidget);
    expect(find.textContaining('期间汇总：'), findsWidgets);

    final before = db.select('SELECT COUNT(*) AS n FROM institution_rule_revisions').single['n'];
    await tester.tap(find.text('预览差异并保存'));
    await tester.pumpAndSettle();
    expect(find.text('确认规则修改'), findsOneWidget);
    expect(find.textContaining('单节课与延迟权益：'), findsWidgets);
    expect(db.select('SELECT COUNT(*) AS n FROM institution_rule_revisions').single['n'], before);
    await tester.tap(find.text('确认保存'));
    await tester.pumpAndSettle();
    expect(db.select('SELECT COUNT(*) AS n FROM institution_rule_revisions').single['n'], (before as int) + 1);
    expect(find.textContaining('超过 60 小时的部分每小时加 10 元'), findsOneWidget);
  });

  testWidgets('a missing rule cache is shown and editing is offered to be completed online', (tester) async {
    final id = join();
    cache.prune(const {});
    await pump(
        tester, RulesInstitutionSettingsDialog(ui: RulesUi(db, null), institutionId: id));
    expect(find.textContaining('规则未就绪'), findsOneWidget);
    expect(find.text('联网补齐规则'), findsOneWidget);
    expect(find.text('预览差异并保存'), findsNothing);
  });

  testWidgets('new accounts are asked to join an institution; without the catalog only custom packages work',
      (tester) async {
    late BuildContext ctx;
    await pump(tester, Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    }));
    final result = ensureRulesOnboarding(ctx, db);
    await tester.pumpAndSettle();
    expect(find.text('先选择机构与计薪规则'), findsOneWidget);
    await tester.tap(find.text('加入官方机构'));
    await tester.pumpAndSettle();
    expect(find.textContaining('官方规则目录暂不可用'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(await result, isFalse);

    join();
    expect(await ensureRulesOnboarding(ctx, db), isTrue, reason: '已有机构时不再提示');
  });

  testWidgets('legacy institutions cannot be edited; rules institutions show their source', (tester) async {
    final repo = AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db));
    final service = TutoringService(repo, salary: OfficialSalaryOperations(repo), clock: FixedAppClock(DateTime.utc(2026, 11, 20)));
    final id = join();
    await pump(
        tester,
        SingleChildScrollView(
            child: InstitutionSalaryPanel(
                service: service,
                institutions: repo.listSalaryInstitutions(visibleOnly: true),
                onChanged: () {})));
    expect(find.textContaining('官方 · 文小星（兼职） 1.0.0'), findsOneWidget);
    expect(find.text('规则设置'), findsOneWidget);
    expect(find.text('新建机构'), findsNothing, reason: '没有旧算法机构的账号只走规则包流程');
    expect(find.text('加入官方机构'), findsOneWidget);

    const t = '2026-01-01T00:00:00.000Z';
    db.execute("INSERT INTO salary_institutions(id, name, created_at, updated_at) VALUES('inst-own', '私课', ?, ?)", [t, t]);
    await pump(
        tester,
        SingleChildScrollView(
            child: InstitutionSalaryPanel(
                service: service,
                institutions: repo.listSalaryInstitutions(visibleOnly: true),
                onChanged: () {})));
    expect(find.text('编辑'), findsNothing);
    expect(find.text('新建机构'), findsNothing);
    expect(id, 'inst-server', reason: '新建机构使用服务器分配的实例编号，不复用隐藏的旧预置机构');
  });

  Future<void> pumpPanel(WidgetTester tester, CloudClient? client) async {
    final repo = AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db));
    final service = TutoringService(repo, salary: OfficialSalaryOperations(repo), clock: FixedAppClock(DateTime.utc(2026, 11, 20)));
    tester.view.physicalSize = const Size(1600, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(CloudAccountScope(
      panel: const SizedBox.shrink(),
      client: client,
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: InstitutionSalaryPanel(
              service: service,
              institutions: repo.listSalaryInstitutions(visibleOnly: true),
              onChanged: () {},
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('deletion asks the server to finish even when the local switch is off', (tester) async {
    join();
    final client = _DeletionClient(steps: const [
      {'state': 'locked'},
      {'state': 'verifying'},
      {'state': 'converting'},
      {'state': 'completed'},
    ]);
    await pumpPanel(tester, client);
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(find.text('提交删除'), findsOneWidget);
    await tester.tap(find.text('提交删除'));
    await tester.pumpAndSettle();
    final deletions = client.calls.where((call) => call.$2 == '/v1/institution-deletions').toList();
    expect(deletions.map((call) => call.$3?['action']).toList(), [null, 'advance', 'advance', 'advance']);
    expect(deletions.every((call) => call.$3?['institutionId'] == 'inst-server'), isTrue);
    expect(find.textContaining('这个机构已删除'), findsOneWidget);
    expect(db.select('SELECT 1 FROM institution_deletion_jobs'), isEmpty);
  });

  testWidgets('deletion does not call the server when nobody is logged in', (tester) async {
    join();
    await pumpPanel(tester, null);
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('提交删除'));
    await tester.pumpAndSettle();
    expect(find.textContaining('请登录并联网后再提交删除任务'), findsOneWidget);
    expect(db.select('SELECT 1 FROM institution_deletion_jobs'), isEmpty);
  });
}

class _DeletionClient extends CloudClient {
  _DeletionClient({this.steps = const []}) : super('https://example.com') {
    token = 'test-token';
  }

  final List<Map<String, dynamic>> steps;
  var index = 0;
  final calls = <(String, String, Map<String, dynamic>?)>[];

  @override
  Future<Map<String, dynamic>> request(String method, String path,
      [Map<String, dynamic>? payload]) async {
    calls.add((method, path, payload));
    if (path != '/v1/institution-deletions') return {};
    final result = steps[index < steps.length ? index : steps.length - 1];
    index++;
    return result;
  }
}
