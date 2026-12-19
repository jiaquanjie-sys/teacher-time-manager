import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' hide Row;
import 'package:teacher_time_manager/official/cloud_workspace.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/domain/salary_framework/ai_rule_authoring.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/ai_rule_authoring_dialog.dart';

class _CodeClient extends CloudClient {
  _CodeClient() : super('https://example.com') {
    token = 'test-token';
  }

  @override
  Future<Map<String, dynamic>> request(String method, String path,
      [Map<String, dynamic>? payload]) async {
    return {'instanceId': 'inst-ai-server', 'code': 'AI234567'};
  }
}

/// 「用 AI 制作规则」（任务 14）：软件内文档副本与仓库文档一致；复制内容、提取 JSON、把关、试算、
/// 保存为自制规则包并新建机构；云端不支持规则框架时只能检查和试算（D55）。
void main() {
  final rootDir = findRepoRoot()!;
  final root = rootDir.path;
  String sample(String name) =>
      File(p.join(root, 'rule-packs', 'samples', 'ai-authored', name)).readAsStringSync();
  RuleDocsBundle bundleFromAssets() => RuleDocsBundle(
        guide: File(ruleDocsGuideAsset).readAsStringSync(),
        schema: File(ruleDocsSchemaAsset).readAsStringSync(),
        promptTemplate: File(ruleDocsPromptAsset).readAsStringSync(),
      );

  late Database db;
  setUp(() async {
    // 资源缓存里的读取任务属于上一个测试的假时钟，必须清掉，否则下一个对话框永远等不到文档。
    rootBundle.clear();
    db = sqlite3.openInMemory();
    const MigrationRunner().run(db, await FilesystemMigrationSource(rootDir).loadAll());
  });
  tearDown(() {
    rulesFrameworkProbe = null;
    db.dispose();
  });

  test('the bundled docs are byte-identical to docs/salary-rules/v1', () {
    final docs = Directory(p.join(root, 'docs', 'salary-rules', 'v1'))
        .listSync()
        .whereType<File>()
        .map((f) => p.basename(f.path))
        .toSet();
    final assets =
        Directory(ruleDocsAssetDir).listSync().whereType<File>().map((f) => p.basename(f.path)).toSet();
    expect(assets, docs);
    for (final name in docs) {
      expect(File(p.join(ruleDocsAssetDir, name)).readAsBytesSync(),
          File(p.join(root, 'docs', 'salary-rules', 'v1', name)).readAsBytesSync(),
          reason: '$name 与仓库文档不一致：在 packages/salary_rules 下运行 dart run tool/generate_rule_docs.dart');
    }
  });

  test('the copied prompt carries the docs, the machine data and the rules placeholder', () {
    final bundle = bundleFromAssets();
    final machine = machineDataText(db);
    expect(machine, contains('规则语言版本：1'));
    expect(machine, contains('junior_high（初中）'), reason: '本机机构的年级代号');
    final lite = bundle.buildPrompt(machine: machine);
    expect(lite, contains('时间工作台计薪规则包官方文档'));
    expect(lite, isNot(contains('"id": "official.wenxiaoxing-parttime"')), reason: '默认是精简版，不含完整范例');
    expect(lite, contains('此处省略官方规则包全文'));
    expect(lite, isNot(contains('"\$schema"')), reason: '默认不附 Schema');
    expect(lite, contains(machine));
    expect(lite, contains('请在这里用中文完整描述'));
    expect(lite, isNot(contains('{{')));
    final full = bundle.buildPrompt(
        machine: machine, includeExamples: true, includeSchema: true, rules: '正式课每小时 100 元');
    expect(full, contains('"id": "official.wenxiaoxing-parttime"'));
    expect(full, contains('"\$schema"'));
    expect(full, contains('正式课每小时 100 元'));

    final sizes = bundle.promptSizes(machine);
    expect(sizes.lite, lite.length);
    expect(sizes.lite, inInclusiveRange(60000, 100000), reason: '精简版约 8 万字');
    expect(sizes.examples, greaterThan(20000));
    expect(sizes.schema, greaterThan(10000));
    expect(bundle.buildPrompt(machine: machine, includeExamples: true).length, sizes.lite + sizes.examples);
    expect(approxChars(80123), '约 8.0 万字');
    expect(approxChars(900), '约 900 字');
    expect(bundle.buildFixPrompt('1. 规则包错误（E_COVERAGE）'), contains('E_COVERAGE'));
  });

  test('JSON is extracted from a chatty AI reply', () {
    const reply = '好的，下面是规则包：\n```json\n{"a": {"b": 1}}\n```\n如有问题请告诉我。';
    expect(extractRulePackageJson(reply), '{"a": {"b": 1}}');
    expect(extractRulePackageJson('说明 {"a": 1} 结束'), '{"a": 1}');
    expect(extractRulePackageJson('请问试听课怎么算？'), '请问试听课怎么算？');
  });

  test('an AI-authored package passes the gates and can be trialled', () {
    final check = checkRulePackage('```json\n${sample('monthly-overtime.ttmrule')}\n```');
    expect(check.accepted, isTrue, reason: check.aiText);
    expect(check.testCount, 10);
    expect(check.coverageCovered, check.coverageRequired);
    expect(check.translation.join('\n'), contains('超课时奖励'));
    final session = runRuleTrial(check.text, const {}, 'session',
        sessionTrialInput(type: 'regular', minutes: 90, gradeKey: 'senior_1'));
    expect(session, contains('正式课（regular）：¥142.50'));
    final month = runRuleTrial(check.text, const {}, 'month', {
      'period': {'key': '2026-11'},
      'timezone': 'Asia/Shanghai',
      'lessons': [
        for (var i = 0; i < 25; i++)
          {
            'id': 'l$i',
            'studentId': 's1',
            'type': 'regular',
            'minutes': 120,
            'date': '2026-11-${(i + 1).toString().padLeft(2, '0')}',
            'utc': '2026-11-${(i + 1).toString().padLeft(2, '0')}T02:00:00Z',
            'gradeKey': 'junior_high',
          }
      ],
    });
    expect(month.last, contains('本期合计 ¥4400.00'), reason: '25 × 2 × 85 = 4250，超出 10 小时 × 15 = 150');
  });

  test('failures come back as copyable Chinese problems', () {
    final broken = sample('monthly-overtime.ttmrule').replaceFirst('"source": "user"', '"source": "official"');
    final check = checkRulePackage(broken);
    expect(check.accepted, isFalse);
    expect(check.problems.map((p) => p.code), contains('E_IMPERSONATION'));
    expect(check.aiText, contains('请逐条修改'));
    final empty = checkRulePackage('  ');
    expect(empty.accepted, isFalse);
    expect(empty.problems.single.code, 'E_JSON');
  });

  test('saving creates a user package with a fresh id and binds a new rules institution', () {
    rulesFrameworkProbe = () => true;
    final service = RulesInstitutionService(db);
    final check = checkRulePackage(sample('nth-lesson-reward.ttmrule'));
    expect(check.accepted, isTrue, reason: check.aiText);
    final target = service.importUserPackage(check.text);
    expect(target.packageId, matches(RegExp(r'^user\.[0-9a-f]{32}$')));
    final id = service.createInstitution(
        id: 'inst-server',
        name: 'AI 机构', target: target, grades: const [(key: 'senior_1', label: '高一')]);
    final binding = service.binding(id)!;
    expect(binding.sourceLabel, startsWith('非官方 · 验证样例 C'));
    expect(binding.available, isTrue);
  });

  Future<void> openDialog(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1600, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(CloudAccountScope(
      panel: const SizedBox.shrink(),
      client: _CodeClient(),
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showAiRuleAuthoringDialog(context, db),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    ButtonStyleButton copy() =>
        tester.widget<ButtonStyleButton>(find.byKey(const ValueKey('ai-rule-copy-docs')));
    for (var i = 0; i < 50 && copy().onPressed == null; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    expect(copy().onPressed, isNotNull, reason: '官方文档应已从软件资源读取');
  }

  testWidgets('old server: check and trial work, saving is disabled with the reason', (tester) async {
    rulesFrameworkProbe = () => false;
    await openDialog(tester);
    expect(find.text('用 AI 制作规则'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('ai-rule-paste')), sample('fixed-cycle-bonus.ttmrule'));
    await tester.tap(find.byKey(const ValueKey('ai-rule-check')));
    await tester.pumpAndSettle();
    expect(find.textContaining('已通过'), findsOneWidget);
    expect(find.textContaining(rulesUnsupportedReason), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byKey(const ValueKey('ai-rule-save'))).onPressed, isNull);
    await tester.tap(find.byKey(const ValueKey('ai-rule-trial')));
    await tester.pumpAndSettle();
    expect(find.textContaining('正式课（regular）：¥80.00'), findsOneWidget);
  });

  testWidgets('new server: a failing paste shows problems; a passing one creates the institution', (tester) async {
    rulesFrameworkProbe = () => true;
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied.add((call.arguments as Map)['text'] as String);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await openDialog(tester);
    final size = tester.widget<Text>(find.byKey(const ValueKey('ai-rule-copy-size'))).data!;
    expect(size, contains('万字'));
    expect(find.textContaining('包含完整范例（+约'), findsOneWidget);
    expect(find.textContaining('附 JSON Schema（+约'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ai-rule-copy-docs')));
    await tester.pumpAndSettle();
    expect(copied, hasLength(1));
    expect(find.textContaining('已复制'), findsOneWidget);
    expect(copied.single, contains('《官方规则文档》'));
    expect(copied.single, contains('时间工作台计薪规则包官方文档'));
    expect(copied.single, contains('《本机可用数据》'));
    expect(copied.single, isNot(contains('"id": "official.wenxiaoxing-parttime"')), reason: '默认复制精简版');

    await tester.tap(find.byKey(const ValueKey('ai-rule-include-examples')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const ValueKey('ai-rule-copy-size'))).data, isNot(size),
        reason: '勾选后显示的字数随之变大');
    await tester.tap(find.byKey(const ValueKey('ai-rule-copy-docs')));
    await tester.pumpAndSettle();
    expect(copied, hasLength(2));
    expect(copied.last, contains('"id": "official.wenxiaoxing-parttime"'));
    expect(copied.last.length, greaterThan(copied.first.length));

    final paste = find.byKey(const ValueKey('ai-rule-paste'));
    await tester.enterText(paste, sample('monthly-overtime.ttmrule').replaceFirst('"default": 40 }', '"default": 40 },'));
    await tester.tap(find.byKey(const ValueKey('ai-rule-check')));
    await tester.pumpAndSettle();
    expect(find.textContaining('未通过检查'), findsOneWidget);
    expect(find.byKey(const ValueKey('ai-rule-copy-problems')), findsOneWidget);

    await tester.enterText(paste, sample('monthly-overtime.ttmrule'));
    await tester.tap(find.byKey(const ValueKey('ai-rule-check')));
    await tester.pumpAndSettle();
    expect(find.textContaining('已通过'), findsOneWidget);
    final save = find.byKey(const ValueKey('ai-rule-save'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('用 AI 制作规则'), findsNothing, reason: '保存后关闭对话框');
    final service = RulesInstitutionService(db);
    expect(service.bindings().map((b) => b.institutionName), contains('验证样例 A：按月超课时（叠加两档）'));
  });
}
