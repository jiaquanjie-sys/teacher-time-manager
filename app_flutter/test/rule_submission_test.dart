import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:salary_rules/salary_rules.dart';
import 'package:sqlite3/sqlite3.dart' hide Row;
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/domain/salary_framework/official_rule_cache.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_params.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_sharing.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_submissions.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/rule_submission_dialogs.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/rules_institution_dialogs.dart';

class _Cloud extends CloudClient {
  _Cloud(this.failure) : super('http://127.0.0.1:9');
  final CloudFailure failure;
  @override
  Future<Map<String, dynamic>> request(String method, String path, [Map<String, dynamic>? payload]) async =>
      throw failure;
}

class _FakeSubmissionClient extends RuleSubmissionClient {
  _FakeSubmissionClient(this.rows) : super(CloudClient('http://127.0.0.1:9')..token = 't');
  List<RuleSubmissionSummary> rows;
  final submitted = <Map<String, Object?>>[];
  final seen = <String>[];
  final withdrawn = <String>[];

  @override
  Future<RuleSubmissionSummary> withdraw(String id) async {
    withdrawn.add(id);
    rows = [for (final r in rows) r.id == id ? RuleSubmissionSummary.fromJson({..._json(r.id, 'withdrawn'), 'unseen': false}) : r];
    return rows.firstWhere((r) => r.id == id);
  }

  @override
  Future<RuleSubmissionList> mine() async => RuleSubmissionList(rows: rows, institutions: const [
        RuleSubmissionInstitution(id: 'wenxiaoxing', name: '文小星'),
        RuleSubmissionInstitution(id: 'ruixue', name: '睿学'),
      ], pendingLimit: 3);

  @override
  Future<RuleSubmissionSummary> submit(
      {required String content,
      required String description,
      String? officialInstitutionId,
      String? proposedInstitution}) async {
    submitted.add({
      'content': content,
      'description': description,
      'officialInstitutionId': officialInstitutionId,
      'proposedInstitution': proposedInstitution,
    });
    return RuleSubmissionSummary.fromJson(
        {'id': 's1', 'packageId': 'x', 'version': '1.0.0', 'status': 'submitted', 'institution': null, 'proposedInstitution': 'p'});
  }

  @override
  Future<RuleSubmissionSummary> markSeen(String id) async {
    seen.add(id);
    rows = [for (final r in rows) r.id == id ? RuleSubmissionSummary.fromJson(_json(r.id, r.status, unseen: false)) : r];
    return rows.firstWhere((r) => r.id == id);
  }
}

Map<String, Object?> _json(String id, String status, {bool unseen = true}) => {
      'id': id,
      'packageId': 'sample.gate.grade-hourly',
      'version': '1.0.0',
      'name': '把关样例',
      'contentHash': 'h',
      'status': status,
      'description': '说明',
      'institution': {'id': 'wenxiaoxing', 'name': '文小星'},
      'proposedInstitution': null,
      if (status == 'rejected') 'rejectReason': '与已有官方规则重复',
      if (status == 'accepted') 'officialPackage': {'id': 'official.submitted.rule', 'version': '1.0.0'},
      'created': DateTime.utc(2026, 11, 5, 4).millisecondsSinceEpoch,
      'decidedAt': status == 'accepted' || status == 'rejected' ? DateTime.utc(2026, 11, 6).millisecondsSinceEpoch : null,
      'unseen': unseen && (status == 'accepted' || status == 'rejected'),
    };

/// 规则包投稿：本机投稿模式检查、接口解析、D55 停用、投稿对话框、我的投稿与结果通知。
void main() {
  late Database db;
  final root = findRepoRoot()!.path;
  final text = File(p.join(root, 'rule-packs', 'gate-samples', 'gate-grade-hourly.ttmrule')).readAsStringSync();
  final officialText =
      File(p.join(root, 'rule-packs', 'gate-samples', 'official-grade-hourly.ttmrule')).readAsStringSync();
  Map canonical(String source) =>
      (parseJson(handleJsonRequest(canonicalJson({'op': 'canonical', 'package': source}))) as Map)['result'] as Map;
  final good = canonical(text);
  final withoutParams = canonical(jsonEncode((jsonDecode(text) as Map)..remove('semanticParams')));

  void insert(Map c, String id) => db.execute(
      "INSERT INTO user_rule_packages VALUES (?, ?, ?, 'authored', NULL, ?, 0, '2026-11-01', '2026-11-01')",
      [id, c['version'], c['contentHash'], c['canonical']]);

  setUp(() async {
    db = sqlite3.openInMemory();
    const MigrationRunner().run(db, await FilesystemMigrationSource(findRepoRoot()!).loadAll());
  });
  tearDown(() {
    rulesFrameworkProbe = null;
    db.dispose();
  });

  test('local check uses the submission mode: semantic suite and semanticParams are required', () {
    final service = RuleSubmissionService(db);
    final ok = service.check(good['canonical'] as String);
    expect(ok.accepted, isTrue, reason: ok.aiText);
    expect(ok.translation.join('\n'), contains('超过 60 小时的部分每小时加 8 元'));
    final missing = service.check(withoutParams['canonical'] as String);
    expect(missing.accepted, isFalse);
    expect(missing.aiText, contains('semanticParams'));
    final official = service.check(officialText);
    expect(official.accepted, isFalse);
    expect(official.aiText, contains('E_IMPERSONATION'));
  });

  test('summaries parse status, results and the unread marker', () {
    final accepted = RuleSubmissionSummary.fromJson(_json('a', 'accepted'));
    expect(accepted.unseen, isTrue);
    expect(accepted.open, isFalse);
    expect(accepted.resultText, '你的投稿「把关样例」1.0.0 已被采纳，管理员已发布为官方规则包 official.submitted.rule 1.0.0');
    final rejected = RuleSubmissionSummary.fromJson(_json('r', 'rejected'));
    expect(rejected.resultText, '你的投稿「把关样例」1.0.0 未通过：与已有官方规则重复');
    final open = RuleSubmissionSummary.fromJson({..._json('o', 'in_review'), 'institution': null, 'proposedInstitution': '新机构'});
    expect([open.open, open.unseen, open.targetLabel, open.statusLabel], [true, false, '建议新增机构「新机构」', '正在审核']);
    expect(RuleSubmissionList(rows: [accepted, rejected, open], institutions: const [], pendingLimit: 3).unseen.map((r) => r.id),
        ['a', 'r']);
  });

  test('an old server without the endpoint is reported as unsupported; login is required', () async {
    final old = RuleSubmissionClient(_Cloud(CloudFailure('接口不存在', 404))..token = 't');
    await expectLater(
        old.mine(),
        throwsA(isA<RuleSubmissionFailure>()
            .having((e) => e.unsupported, 'unsupported', isTrue)
            .having((e) => e.message, 'message', ruleSubmissionUnsupportedReason)));
    final rejected = RuleSubmissionClient(_Cloud(CloudFailure('每个账号同时最多有 3 份待审核的投稿', 429))..token = 't');
    await expectLater(rejected.mine(), throwsA(isA<RuleSubmissionFailure>().having((e) => e.status, 'status', 429)));
    await expectLater(RuleSubmissionClient(_Cloud(CloudFailure('x', 500))).mine(),
        throwsA(isA<RuleSubmissionFailure>().having((e) => e.message, 'message', '请登录云端账号后使用规则包投稿')));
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

  testWidgets('entries are disabled with the framework reason on an old server (D55)', (tester) async {
    rulesFrameworkProbe = () => false;
    insert(good, good['id'] as String);
    final ui = RuleSubmissionUi.withClient(db, _FakeSubmissionClient(const []));
    await open(tester, (context) => showRuleSubmissionCenter(context, db, ui: ui));
    expect(find.text(rulesUnsupportedReason), findsOneWidget);
    expect(
        tester.widget<TextButton>(find.byKey(ValueKey('rule-submission-package-${good['id']}@${good['version']}'))).onPressed,
        isNull);
  });

  testWidgets('without a cloud login the entries ask to sign in', (tester) async {
    rulesFrameworkProbe = () => true;
    insert(good, good['id'] as String);
    await open(tester, (context) => showRuleSubmissionCenter(context, db));
    expect(find.text('请登录云端账号后使用规则包投稿'), findsOneWidget);
    expect(
        tester.widget<TextButton>(find.byKey(ValueKey('rule-submission-package-${good['id']}@${good['version']}'))).onPressed,
        isNull);
  });

  testWidgets('submit a package: local check, choose an institution, description, upload only the package',
      (tester) async {
    rulesFrameworkProbe = () => true;
    insert(good, good['id'] as String);
    final client = _FakeSubmissionClient(const []);
    final ui = RuleSubmissionUi.withClient(db, client);
    final pkg = RuleSharingService(db).userPackages().single;
    await open(tester, (context) => showRuleSubmitDialog(context, db, pkg, ui: ui));
    expect(find.textContaining('本机投稿检查已通过'), findsOneWidget);
    FilledButton submit() => tester.widget<FilledButton>(find.byKey(const ValueKey('rule-submission-submit')));
    expect(submit().onPressed, isNull, reason: '还没有选机构和写说明');

    await tester.tap(find.byKey(const ValueKey('rule-submission-institution')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('睿学').last);
    await tester.pumpAndSettle();
    expect(submit().onPressed, isNull, reason: '说明必填');
    await tester.enterText(find.byKey(const ValueKey('rule-submission-description')), '睿学按年级时薪计薪，已与实发工资核对');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rule-submission-submit')));
    await tester.pumpAndSettle();
    expect(client.submitted, [
      {
        'content': good['canonical'],
        'description': '睿学按年级时薪计薪，已与实发工资核对',
        'officialInstitutionId': 'ruixue',
        'proposedInstitution': null,
      }
    ]);
    expect(find.textContaining('已投稿，等待管理员审核'), findsOneWidget);
  });

  testWidgets('a proposal for a new institution can be submitted', (tester) async {
    rulesFrameworkProbe = () => true;
    insert(good, good['id'] as String);
    final client = _FakeSubmissionClient(const []);
    final pkg = RuleSharingService(db).userPackages().single;
    await open(tester, (context) => showRuleSubmitDialog(context, db, pkg, ui: RuleSubmissionUi.withClient(db, client)));
    await tester.tap(find.text('目录中没有，建议新增机构'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('rule-submission-proposal')), '新机构');
    await tester.enterText(find.byKey(const ValueKey('rule-submission-description')), '说明');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rule-submission-submit')));
    await tester.pumpAndSettle();
    expect(client.submitted.single['proposedInstitution'], '新机构');
    expect(client.submitted.single['officialInstitutionId'], isNull);
  });

  testWidgets('a package that fails the submission check cannot be submitted and shows text for the AI',
      (tester) async {
    rulesFrameworkProbe = () => true;
    insert(withoutParams, withoutParams['id'] as String);
    final client = _FakeSubmissionClient(const []);
    final pkg = RuleSharingService(db).userPackages().single;
    await open(tester, (context) => showRuleSubmitDialog(context, db, pkg, ui: RuleSubmissionUi.withClient(db, client)));
    expect(find.textContaining('投稿检查未通过'), findsOneWidget);
    expect(tester.widget<SelectableText>(find.byKey(const ValueKey('rule-submission-ai-text'))).data,
        contains('semanticParams'));
    await tester.tap(find.byKey(const ValueKey('rule-submission-institution')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('文小星').last);
    await tester.enterText(find.byKey(const ValueKey('rule-submission-description')), '说明');
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.byKey(const ValueKey('rule-submission-submit'))).onPressed, isNull);
    expect(client.submitted, isEmpty);
  });

  testWidgets('my submissions show status and results; results can be marked as read', (tester) async {
    rulesFrameworkProbe = () => true;
    insert(good, good['id'] as String);
    final client = _FakeSubmissionClient([
      RuleSubmissionSummary.fromJson({..._json('a', 'accepted'), 'contentHash': good['contentHash']}),
      RuleSubmissionSummary.fromJson(_json('r', 'rejected')),
      RuleSubmissionSummary.fromJson(_json('o', 'submitted')),
    ]);
    await open(tester, (context) => showRuleSubmissionCenter(context, db, ui: RuleSubmissionUi.withClient(db, client)));
    expect(find.textContaining('已投稿：已采纳为官方规则包'), findsOneWidget, reason: '我的规则包中标出已投稿');
    expect(find.textContaining('官方规则包 official.submitted.rule 1.0.0'), findsOneWidget);
    expect(find.textContaining('原因：与已有官方规则重复'), findsOneWidget);
    expect(find.textContaining('已提交，等待审核'), findsOneWidget);
    expect(find.text('知道了'), findsNWidgets(2));
    await tester.tap(find.byKey(const ValueKey('rule-submission-seen-r')));
    await tester.pumpAndSettle();
    expect(client.seen, ['r']);
    expect(find.text('知道了'), findsOneWidget);
  });

  /// 一个用投稿规则包计薪的非官方规则机构。
  String bindInstitution(String name) => RulesInstitutionService(db).createInstitution(
      id: 'inst-$name',
      name: name,
      target: RuleTarget(
          packageId: good['id'] as String,
          version: good['version'] as String,
          source: 'user',
          contentHash: good['contentHash'] as String,
          text: good['canonical'] as String,
          params: ruleParamsWithDefaults(ruleParamDecls(good['canonical'] as String), const {})),
      grades: const [(key: 'senior_1', label: '高一')]);
  RuleSubmissionSummary acceptedOf(String packageId, {bool unseen = true}) =>
      RuleSubmissionSummary.fromJson({..._json('a', 'accepted', unseen: unseen), 'packageId': packageId});
  const officialEntry = OfficialPackageEntry(
      id: 'official.submitted.rule', version: '1.1.0', officialInstitutionId: 'wenxiaoxing',
      name: '投稿：年级时薪', contentHash: 'h', updatePolicy: 'optional');

  test('after acceptance, institutions still on the submitted package are switch candidates (never switched automatically)', () {
    rulesFrameworkProbe = () => true;
    insert(good, good['id'] as String);
    final id = bindInstitution('自己的机构');
    final service = RuleSubmissionService(db);
    expect(service.switchCandidates(acceptedOf(good['id'] as String)).map((b) => b.institutionId), [id]);
    expect(service.switchCandidates(acceptedOf('user.other')), isEmpty);
    expect(service.switchCandidates(RuleSubmissionSummary.fromJson({..._json('o', 'in_review'), 'packageId': good['id']})), isEmpty);
    final binding = service.switchCandidates(acceptedOf(good['id'] as String)).single;
    const catalog = OfficialCatalog(institutions: [], packages: [
      OfficialPackageEntry(id: 'official.submitted.rule', version: '1.0.0', officialInstitutionId: 'wenxiaoxing', name: 'x', contentHash: 'h0', updatePolicy: 'optional'),
      officialEntry,
    ]);
    final offer = service.switchOffer(binding, acceptedOf(good['id'] as String), catalog)!;
    expect([offer.entry.version, offer.required, offer.effectiveMonth, offer.binding.institutionId], ['1.1.0', false, null, id],
        reason: '沿用可选更新流程，取目录中的最新官方版本');
    expect(service.switchOffer(binding, acceptedOf(good['id'] as String), const OfficialCatalog(institutions: [], packages: [])), isNull);
    expect(RulesInstitutionService(db).binding(id)!.official, isFalse, reason: '没有自动更改');
  });

  testWidgets('an open submission can be withdrawn after confirmation', (tester) async {
    rulesFrameworkProbe = () => true;
    final client = _FakeSubmissionClient([
      RuleSubmissionSummary.fromJson(_json('o', 'in_review')),
      RuleSubmissionSummary.fromJson(_json('r', 'rejected', unseen: false)),
    ]);
    await open(tester, (context) => showRuleSubmissionCenter(context, db, ui: RuleSubmissionUi.withClient(db, client)));
    expect(find.byKey(const ValueKey('rule-submission-withdraw-r')), findsNothing, reason: '结案后不能撤回');
    await tester.tap(find.byKey(const ValueKey('rule-submission-withdraw-o')));
    await tester.pumpAndSettle();
    expect(find.textContaining('撤回后管理员不再审核'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(client.withdrawn, isEmpty);
    await tester.tap(find.byKey(const ValueKey('rule-submission-withdraw-o')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rule-submission-withdraw-confirm')));
    await tester.pumpAndSettle();
    expect(client.withdrawn, ['o']);
    expect(find.textContaining('已撤回'), findsOneWidget);
    expect(find.byKey(const ValueKey('rule-submission-withdraw-o')), findsNothing);
  });

  testWidgets('accepted: my submissions and the notice suggest switching, using the official update dialog', (tester) async {
    rulesFrameworkProbe = () => true;
    insert(good, good['id'] as String);
    final id = bindInstitution('自己的机构');
    final client = _FakeSubmissionClient([acceptedOf(good['id'] as String)]);
    await open(tester, (context) => showRuleSubmissionCenter(context, db, ui: RuleSubmissionUi.withClient(db, client)));
    expect(find.textContaining('你有 1 个机构仍在使用投稿的规则包'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('rule-submission-switch-a')));
    await tester.pumpAndSettle();
    // 测试环境没有官方规则缓存：说明取不到官方包，引导到机构规则设置；不改任何机构。
    expect(find.textContaining('暂时取不到官方规则包 official.submitted.rule'), findsOneWidget);
    expect(tester.widget<TextButton>(find.byKey(ValueKey('rule-submission-switch-institution-$id'))).onPressed, isNull);
    expect(RulesInstitutionService(db).binding(id)!.official, isFalse);
  });

  testWidgets('switch dialog opens the official update flow for the chosen institution', (tester) async {
    rulesFrameworkProbe = () => true;
    insert(good, good['id'] as String);
    final id = bindInstitution('自己的机构');
    await open(
        tester,
        (context) => showRuleSubmissionSwitchDialog(context, db, acceptedOf(good['id'] as String),
            catalog: const OfficialCatalog(institutions: [], packages: [officialEntry])));
    expect(find.textContaining('→ 官方 · 投稿：年级时薪 1.1.0'), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('rule-submission-switch-institution-$id')));
    await tester.pumpAndSettle();
    expect(find.byType(RuleUpdateDialog), findsOneWidget);
    expect(find.text('自己的机构：更新到 1.1.0（可选更新）'), findsOneWidget);
    await tester.tap(find.text('暂不更新'));
    await tester.pumpAndSettle();
    expect(RulesInstitutionService(db).binding(id)!.official, isFalse, reason: '用户不确认就不改');
  });

  testWidgets('the notice names the institutions that can switch', (tester) async {
    rulesFrameworkProbe = () => true;
    insert(good, good['id'] as String);
    bindInstitution('自己的机构');
    final client = _FakeSubmissionClient([acceptedOf(good['id'] as String)]);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: RuleSubmissionNotice(db: db, ui: RuleSubmissionUi.withClient(db, client)))));
    await tester.pumpAndSettle();
    expect(find.textContaining('你的机构「自己的机构」仍在使用投稿的规则包，可以改用官方规则包（不会自动更改）'), findsOneWidget);
    expect(find.byKey(const ValueKey('rule-submission-notice-switch-a')), findsOneWidget);
  });

  testWidgets('the notice shows unread results and hides them once read', (tester) async {
    rulesFrameworkProbe = () => true;
    final client = _FakeSubmissionClient([
      RuleSubmissionSummary.fromJson(_json('a', 'accepted')),
      RuleSubmissionSummary.fromJson(_json('a2', 'accepted', unseen: false)),
      RuleSubmissionSummary.fromJson(_json('o', 'in_review')),
    ]);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: RuleSubmissionNotice(db: db, ui: RuleSubmissionUi.withClient(db, client)))));
    await tester.pumpAndSettle();
    expect(find.textContaining('已被采纳'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('rule-submission-notice-seen-a')));
    await tester.pumpAndSettle();
    expect(client.seen, ['a']);
    expect(find.textContaining('已被采纳'), findsNothing);

    rulesFrameworkProbe = () => false;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: RuleSubmissionNotice(key: UniqueKey(), db: db, ui: RuleSubmissionUi.withClient(db, client)))));
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsNothing, reason: '不支持时不显示');
  });
}
