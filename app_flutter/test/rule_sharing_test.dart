import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:salary_rules/salary_rules.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_params.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_sharing.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/services/record_sync_store.dart';

/// 分享码导入（本机一侧）：四道把关、冒充官方拒绝、保存到 user_rule_packages 并记下分享码、
/// 试算、会员到期只读、D55 不支持时停用、新版本提示与机构切换。
void main() {
  late Database db;
  late RuleSharingService service;
  final now = DateTime.utc(2026, 11, 20, 4);
  final samples = p.join(findRepoRoot()!.path, 'rule-packs', 'gate-samples');
  final userText = File(p.join(samples, 'gate-grade-hourly.ttmrule')).readAsStringSync();
  final officialText = File(p.join(samples, 'official-grade-hourly.ttmrule')).readAsStringSync();
  String version(String v) => userText
      .replaceFirst('"version": "1.0.0"', '"version": "$v"')
      .replaceFirst('"description": "通过全部', '"description": "$v 更新说明。通过全部');
  SharedRulePackage shared(String text, {String code = 'ABCDE-FGHJK-MNPQR-STVWX', bool canRecord = true}) {
    final c = (localCanonical(text));
    return SharedRulePackage(
        code: code,
        packageId: c['id'] as String,
        version: c['version'] as String,
        name: '分享的规则',
        description: '',
        expiresAt: null,
        contentHash: c['contentHash'] as String,
        content: c['canonical'] as String,
        own: false,
        canRecord: canRecord);
  }

  setUp(() async {
    db = sqlite3.openInMemory();
    const MigrationRunner().run(db, await FilesystemMigrationSource(findRepoRoot()!).loadAll());
    rulesFrameworkProbe = () => true;
    service = RuleSharingService(db, now: () => now);
  });
  tearDown(() {
    rulesFrameworkProbe = null;
    db.dispose();
  });

  test('share codes are normalised exactly like the server', () {
    expect(normalizeRuleShareCode('abcde fghjk-mnpqr stvwx'), 'ABCDE-FGHJK-MNPQR-STVWX');
    expect(normalizeRuleShareCode('OOOOOIIIIILLLLL00000'), '00000-11111-11111-00000');
    expect(normalizeRuleShareCode('UUUUU-UUUUU-UUUUU-UUUUU'), isNull);
    expect(normalizeRuleShareCode('ABC'), isNull);
    expect(const RuleShareExpiry.days(30).toJson(), {'kind': 'days', 'days': 30});
    expect(RuleShareExpiry.date(DateTime(2026, 12, 1)).toJson(), {'kind': 'date', 'date': '2026-12-01'});
    expect(const RuleShareExpiry.never().toJson(), {'kind': 'never'});
    // 服务器把指定日期存为北京时间次日 0 点。
    expect(ruleShareExpiryText(DateTime.utc(2026, 11, 30, 16)), '2026-11-30 到期');
    expect(ruleShareExpiryText(null), '长期有效');
  });

  test('import runs the four gates, keeps the id, records the share code and never duplicates', () {
    final share = shared(userText);
    final check = service.check(share.content);
    expect(check.accepted, isTrue, reason: check.aiText);
    expect(check.translation.join('\n'), contains('超过 60 小时的部分每小时加 8 元'));

    final trial = service.trialSession(share.content,
        params: ruleParamsWithDefaults(ruleParamDecls(share.content), const {}),
        lessonType: 'regular', minutes: 90, gradeKey: 'senior_1');
    expect(trial['total'], '150.00');

    final result = service.importShared(share);
    expect([result.action, result.target.packageId, result.target.version], ['new', 'sample.gate.grade-hourly', '1.0.0']);
    final rows = db.select('SELECT source, share_code, content, content_hash FROM user_rule_packages');
    expect(rows.single['source'], 'share');
    expect(rows.single['share_code'], 'ABCDE-FGHJK-MNPQR-STVWX');
    expect(rows.single['content'], share.content);
    expect(service.importShared(share).action, 'duplicate');
    expect(db.select('SELECT 1 FROM user_rule_packages'), hasLength(1));
    expect(service.importedShares().single.version, '1.0.0');
    expect(service.userPackages().single.sourceLabel, '分享 · 非官方');
  });

  test('an official package arriving by share code is rejected as impersonation', () {
    final check = service.check(officialText);
    expect(check.accepted, isFalse);
    expect(check.aiText, contains('E_IMPERSONATION'));
    final share = SharedRulePackage(
        code: 'ABCDE-FGHJK-MNPQR-STVWX', packageId: 'official.sample.grade-hourly', version: '1.0.0',
        name: '', description: '', expiresAt: null, contentHash: '', content: officialText, own: false, canRecord: true);
    expect(() => service.importShared(share), throwsA(isA<AppException>()));
    expect(db.select('SELECT 1 FROM user_rule_packages'), isEmpty);
  });

  test('a conflicting id is imported as another package', () {
    service.importShared(shared(userText));
    final changed = userText.replaceFirst('"name": "把关样例', '"name": "别人的把关样例');
    final result = service.importShared(shared(changed, code: 'ZZZZZ-ZZZZZ-ZZZZZ-ZZZZZ'));
    expect(result.action, 'renamed');
    expect(result.target.packageId, startsWith('user.'));
    expect(db.select('SELECT package_id FROM user_rule_packages'), hasLength(2));
  });

  Map<String, int> counts() => {
        for (final t in db.select("SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'"))
          t['name'] as String: db.select('SELECT COUNT(*) AS n FROM "${t['name']}"').single['n'] as int
      };
  bool queryOnly() => db.select('PRAGMA query_only').single.values.first == 1;
  RecordSyncStore installSync() {
    List<String> columns(String table) =>
        [for (final r in db.select('PRAGMA table_info("$table")')) r['name'] as String];
    return RecordSyncStore(db)
      ..install({'user_rule_packages': ['package_id', 'version'], 'salary_institutions': ['id']},
          serverColumns: {
            'user_rule_packages': columns('user_rule_packages'),
            'salary_institutions': columns('salary_institutions'),
          });
  }

  test('without membership the package is saved to my packages through a narrow read-only exception (D12)', () {
    final sync = installSync();
    db.execute('PRAGMA query_only = ON');
    final share = shared(userText, canRecord: false);
    expect(service.check(share.content).accepted, isTrue);
    expect(
        service.trialSession(share.content,
            params: ruleParamsWithDefaults(ruleParamDecls(share.content), const {}),
            lessonType: 'trial', minutes: 40, gradeKey: 'junior_high')['total'],
        '30.00');
    final before = counts();
    final result = service.importShared(share);
    expect(result.message, contains(ruleShareMemberRecordingMessage));
    expect(queryOnly(), isTrue, reason: '写入后立即恢复只读');
    final after = counts();
    expect(after['user_rule_packages'], before['user_rule_packages']! + 1);
    expect(after['sync_journal'], before['sync_journal']! + 1, reason: '同步捕获随之记下，会员开通后推送');
    expect(after['salary_payroll_changes'], before['salary_payroll_changes']! + 1,
        reason: '规则包写入会留下增量日志');
    for (final t in before.keys.where((t) =>
        !{'user_rule_packages', 'sync_journal', 'salary_payroll_changes'}
            .contains(t))) {
      expect(after[t], before[t], reason: '$t 不得在只读例外中被写入');
    }
    expect(db.select('SELECT table_name FROM sync_journal').map((r) => r['table_name']), ['user_rule_packages']);
    expect(sync.pendingCount, 1);
    // 只读时其他写入照旧被拒绝。
    expect(() => db.execute("UPDATE salary_institutions SET name = 'x'"), throwsA(isA<SqliteException>()));

    // 不能绑定机构、不能记课。
    final target = RuleTarget(
        packageId: result.target.packageId, version: result.target.version, source: 'user',
        contentHash: result.target.contentHash, text: result.target.text,
        params: ruleParamsWithDefaults(ruleParamDecls(result.target.text), const {}));
    expect(() => service.createInstitution(name: '机构', target: target, grades: const [(key: 'senior_1', label: '高一')]),
        throwsA(isA<AppException>().having((e) => e.message, 'message', ruleShareMemberRecordingMessage)));
    expect(() => service.requireRecording(),
        throwsA(isA<AppException>().having((e) => e.message, 'message', ruleShareMemberRecordingMessage)));
    expect(counts()['salary_institutions'], before['salary_institutions']);
  });

  test('the read-only exception refuses when read-only is not caused by membership, conflicts or unknown triggers', () {
    installSync();
    db.execute('PRAGMA query_only = ON');
    // 服务器说是会员但本机只读：只读来自同步状态，不放行。
    expect(service.canSaveShare(shared(userText)), isFalse);
    expect(() => service.importShared(shared(userText)),
        throwsA(isA<AppException>().having((e) => e.code, 'code', 'READ_ONLY')));
    db.execute('PRAGMA query_only = OFF');
    db.execute("INSERT INTO sync_conflicts VALUES ('tasks', '[\"x\"]', 1, NULL)");
    db.execute('PRAGMA query_only = ON');
    expect(() => service.importShared(shared(userText, canRecord: false)),
        throwsA(isA<AppException>().having((e) => e.code, 'code', 'READ_ONLY')), reason: '有未处理的同步冲突');
    db.execute('PRAGMA query_only = OFF');
    db.execute('DELETE FROM sync_conflicts');
    db.execute("CREATE TRIGGER extra_user_rule_packages AFTER INSERT ON user_rule_packages BEGIN SELECT 1; END");
    db.execute('PRAGMA query_only = ON');
    expect(() => service.importShared(shared(userText, canRecord: false)), throwsA(isA<AppException>()));
    db.execute('PRAGMA query_only = OFF');
    db.execute('DROP TRIGGER extra_user_rule_packages');
    // 冒用同步触发器名称夹带其他写入：行数不符，整体回滚并恢复只读。
    db.execute('DROP TRIGGER sync_user_rule_packages_insert');
    db.execute("CREATE TRIGGER sync_user_rule_packages_insert AFTER INSERT ON user_rule_packages BEGIN "
        "UPDATE salary_institutions SET name = name || '!'; END");
    db.execute('PRAGMA query_only = ON');
    final before = counts();
    expect(() => service.importShared(shared(userText, canRecord: false)), throwsA(isA<StateError>()));
    expect(queryOnly(), isTrue);
    expect(counts(), before);
    expect(db.select("SELECT 1 FROM salary_institutions WHERE name LIKE '%!'"), isEmpty);
  });

  test('sharing is disabled with the same reason when the server lacks the framework (D55)', () {
    rulesFrameworkProbe = () => false;
    expect(RuleSharingService.supported, isFalse);
    expect(RuleSharingService.unsupportedReason, rulesUnsupportedReason);
    expect(() => service.importShared(shared(userText)),
        throwsA(isA<AppException>().having((e) => e.message, 'message', rulesUnsupportedReason)));
  });

  test('new version notice, upgrade import and switching an institution keeps its parameters', () {
    final first = service.importShared(shared(userText));
    final decls = ruleParamDecls(first.target.text);
    final params = {
      ...ruleParamsWithDefaults(decls, const {}),
      'grades': {
        'senior_1': {'hourly': Rational.tryParseDecimal('120'), 'trial': Rational.tryParseDecimal('40'), 'rewardHours': Rational.one}
      },
    };
    final id = service.institutions.createInstitution(
        id: 'inst-server',
        name: '分享机构',
        target: RuleTarget(
            packageId: first.target.packageId, version: '1.0.0', source: 'user',
            contentHash: first.target.contentHash, text: first.target.text, params: params),
        grades: const [(key: 'senior_1', label: '高一')]);

    final updates = service.updatesFrom(const [
      RuleShareRemoteStatus(code: 'ABCDE-FGHJK-MNPQR-STVWX', status: 'active', packageId: 'sample.gate.grade-hourly', version: '1.0.1'),
      RuleShareRemoteStatus(code: 'ZZZZZ-ZZZZZ-ZZZZZ-ZZZZZ', status: 'revoked'),
    ]);
    expect(updates.map((u) => '${u.localVersion}->${u.remoteVersion}'), ['1.0.0->1.0.1']);
    expect(service.updatesFrom(const [RuleShareRemoteStatus(code: 'ABCDE-FGHJK-MNPQR-STVWX', status: 'expired')]), isEmpty);

    final next = service.importShared(shared(version('1.0.1')));
    expect(next.action, 'upgrade');
    expect(service.importedShares().single.version, '1.0.1');
    final older = service.institutionsOnOlder(next.target.packageId, next.target.version);
    expect(older.map((b) => b.institutionId), [id]);
    final preview = service.previewSwitch(older.single, next.target);
    expect(preview.deltaFen, 0, reason: '只改说明文字，金额不变');
    service.applySwitch(older.single, next.target);
    final binding = service.institutions.binding(id)!;
    expect(binding.version, '1.0.1');
    expect(binding.sourceLabel, startsWith('非官方'));
    expect((binding.params['grades'] as Map)['senior_1'], {'hourly': Rational.tryParseDecimal('120'), 'trial': Rational.tryParseDecimal('40'), 'rewardHours': Rational.one});
    expect(service.institutionsOnOlder(next.target.packageId, next.target.version), isEmpty);
  });
}

Map<String, Object?> localCanonical(String text) =>
    ((parseJson(handleJsonRequest(canonicalJson({'op': 'canonical', 'package': text}))) as Map)['result'] as Map)
        .cast<String, Object?>();
