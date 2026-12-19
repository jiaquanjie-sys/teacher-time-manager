import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:salary_rules/salary_rules.dart';
import 'package:sqlite3/sqlite3.dart' hide Row;
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_sharing.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/rule_share_dialogs.dart';

class _FakeShareClient extends RuleShareClient {
  _FakeShareClient(this.share) : super(CloudClient('http://127.0.0.1:9')..token = 't');
  final SharedRulePackage share;
  final imports = <String>[];
  final created = <String>[];

  @override
  Future<SharedRulePackage> read(String code) async => share;
  @override
  Future<void> confirmImport(String code, String version) async => imports.add('$code@$version');
  @override
  Future<List<RuleShareSummary>> mine() async => const [];
  @override
  Future<List<RuleShareRemoteStatus>> status(List<String> codes) async => const [];
  @override
  Future<Map<String, dynamic>> assignInstitutionCode(
          {required String requestId, required String name}) async =>
      {'instanceId': 'inst-share-1', 'code': 'S001'};
  @override
  Future<RuleShareSummary> create(String content, RuleShareExpiry expiry) async {
    created.add(content);
    return RuleShareSummary(
        code: 'ABCDE-FGHJK-MNPQR-STVWX', packageId: share.packageId, version: share.version, name: share.name,
        status: 'active', expiresAt: DateTime.utc(2026, 12, 20, 4), importCount: 0, versions: 1);
  }
}

/// 分享界面：D55 停用、按分享码导入（预览、把关、试算、加入、新建机构）、生成分享码。
void main() {
  late Database db;
  final text = File(p.join(findRepoRoot()!.path, 'rule-packs', 'gate-samples', 'gate-grade-hourly.ttmrule'))
      .readAsStringSync();
  final canonical = ((parseJson(handleJsonRequest(canonicalJson({'op': 'canonical', 'package': text}))) as Map)['result']
      as Map);
  final share = SharedRulePackage(
      code: 'ABCDE-FGHJK-MNPQR-STVWX',
      packageId: canonical['id'] as String,
      version: canonical['version'] as String,
      name: '把关样例',
      description: '作者写的说明',
      expiresAt: DateTime.utc(2026, 12, 20, 4),
      contentHash: canonical['contentHash'] as String,
      content: canonical['canonical'] as String,
      own: false,
      canRecord: true);

  setUp(() async {
    db = sqlite3.openInMemory();
    const MigrationRunner().run(db, await FilesystemMigrationSource(findRepoRoot()!).loadAll());
  });
  tearDown(() {
    rulesFrameworkProbe = null;
    db.dispose();
  });

  Future<void> open(WidgetTester tester, Future<void> Function(BuildContext) show) async {
    tester.view.physicalSize = const Size(1600, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(onPressed: () => show(context), child: const Text('open'))))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('sharing entries are disabled with the framework reason on an old server (D55)', (tester) async {
    rulesFrameworkProbe = () => false;
    db.execute(
        "INSERT INTO user_rule_packages VALUES (?, ?, ?, 'authored', NULL, ?, 0, '2026-11-01', '2026-11-01')",
        [share.packageId, share.version, share.contentHash, share.content]);
    await open(tester, (context) => showRuleShareCenter(context, db));
    expect(find.text(rulesUnsupportedReason), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byKey(const ValueKey('rule-share-import'))).onPressed, isNull);
    expect(
        tester.widget<TextButton>(find.byKey(ValueKey('rule-share-package-${share.packageId}@${share.version}'))).onPressed,
        isNull);
  });

  testWidgets('without a cloud login the entries ask to sign in', (tester) async {
    rulesFrameworkProbe = () => true;
    await open(tester, (context) => showRuleShareCenter(context, db));
    expect(find.text('请登录云端账号后使用规则包分享'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byKey(const ValueKey('rule-share-import'))).onPressed, isNull);
  });

  testWidgets('import by code: preview, gates, trial, add to my packages, then create an institution',
      (tester) async {
    rulesFrameworkProbe = () => true;
    final client = _FakeShareClient(share);
    final ui = RuleShareUi.withClient(db, client);
    await open(tester, (context) => showRuleShareImportDialog(context, db, code: share.code, ui: ui));
    expect(find.text('把关样例 1.0.0'), findsOneWidget);
    expect(find.textContaining('来源：分享 · 非官方'), findsOneWidget);
    expect(find.textContaining('作者写的说明'), findsOneWidget);
    expect(find.textContaining('四道把关'), findsOneWidget);
    expect(find.text('中文回译（请核对）'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('rule-share-trial')));
    await tester.pumpAndSettle();
    // 默认年级为参数默认值中的第一个年级（初中 80 元/小时），60 分钟。
    expect(find.text('试算结果：合计 ¥80.00'), findsOneWidget);
    expect(db.select('SELECT 1 FROM user_rule_packages'), isEmpty, reason: '试算不写库');

    await tester.tap(find.byKey(const ValueKey('rule-share-add')));
    await tester.pumpAndSettle();
    expect(db.select('SELECT share_code FROM user_rule_packages').single['share_code'], share.code);
    expect(client.imports, ['${share.code}@1.0.0']);
    expect(find.text('用这份规则包新建机构'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, '机构名称'), '分享来的机构');
    await tester.tap(find.byKey(const ValueKey('rule-share-create-institution')));
    await tester.pumpAndSettle();
    final inst = db.select("SELECT id, calc_mode FROM salary_institutions WHERE name = '分享来的机构'").single;
    expect(inst['calc_mode'], 'rules');
    expect(RulesInstitutionService(db).binding(inst['id'] as String)!.sourceLabel, '非官方 · 把关样例：年级时薪 + 转化奖励 + 月度超课时 1.0.0');
  });

  testWidgets('a non-member can trial and add to my packages, but cannot create an institution (D12)', (tester) async {
    rulesFrameworkProbe = () => true;
    db.execute('PRAGMA query_only = ON');
    addTearDown(() => db.execute('PRAGMA query_only = OFF'));
    final client = _FakeShareClient(SharedRulePackage(
        code: share.code, packageId: share.packageId, version: share.version, name: share.name,
        description: share.description, expiresAt: share.expiresAt, contentHash: share.contentHash,
        content: share.content, own: false, canRecord: false));
    final ui = RuleShareUi.withClient(db, client);
    await open(tester, (context) => showRuleShareImportDialog(context, db, code: share.code, ui: ui));
    expect(find.textContaining('可以加入我的规则包并试算，开通会员后可用于记课'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('rule-share-trial')));
    await tester.pumpAndSettle();
    expect(find.textContaining('试算结果'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('rule-share-add')));
    await tester.pumpAndSettle();
    expect(db.select('SELECT share_code FROM user_rule_packages').single['share_code'], share.code);
    expect(db.select('PRAGMA query_only').single.values.first, 1);
    expect(client.imports, ['${share.code}@1.0.0']);
    final create = tester.widget<OutlinedButton>(find.byKey(const ValueKey('rule-share-create-institution')));
    expect(create.onPressed, isNull);
    expect(find.text('新建机构（开通会员后可用于记课）'), findsOneWidget);
  });

  testWidgets('read-only for a non-membership reason keeps the add button disabled', (tester) async {
    rulesFrameworkProbe = () => true;
    db.execute('PRAGMA query_only = ON');
    addTearDown(() => db.execute('PRAGMA query_only = OFF'));
    final ui = RuleShareUi.withClient(db, _FakeShareClient(share));
    await open(tester, (context) => showRuleShareImportDialog(context, db, code: share.code, ui: ui));
    expect(find.textContaining('当前资料为只读'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byKey(const ValueKey('rule-share-add'))).onPressed, isNull);
  });

  testWidgets('sharing a package uploads only its content and shows the code', (tester) async {
    rulesFrameworkProbe = () => true;
    final client = _FakeShareClient(share);
    final ui = RuleShareUi.withClient(db, client);
    final pkg = UserRulePackage(
        packageId: share.packageId, version: share.version, source: 'authored', shareCode: null,
        contentHash: share.contentHash, content: share.content);
    await open(tester, (context) => showRuleShareCreateDialog(context, db, pkg, ui: ui));
    await tester.tap(find.text('90 天'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rule-share-submit')));
    await tester.pumpAndSettle();
    expect(client.created, [share.content]);
    expect(find.text('ABCDE-FGHJK-MNPQR-STVWX'), findsOneWidget);
    expect(find.textContaining('2026-12-20 到期'), findsOneWidget);
  });
}
