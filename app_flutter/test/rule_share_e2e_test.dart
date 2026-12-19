import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:salary_rules/salary_rules.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_params.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_sharing.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/services/record_sync_store.dart';
import 'package:teacher_time_manager/domain/services/update_version.dart';

/// 与真实服务端联调：分享 → 另一账号读取 → 四道把关 → 试算 → 加入并建机构 → 换设备同步 →
/// 新版本提示与切换 → 撤销；分享内容不含参数。
/// 先运行 `node server/tool/rule-share-e2e-server.mjs`，再把它打印的配置路径放进
/// 环境变量 TTM_RULE_SHARE_E2E_CONFIG；没有该变量时跳过。
void main() {
  final configPath = Platform.environment['TTM_RULE_SHARE_E2E_CONFIG'];
  final skip = configPath == null ? '未设置 TTM_RULE_SHARE_E2E_CONFIG（见 server/tool/rule-share-e2e-server.mjs）' : null;

  test('share, import on another account, sync to a second device, new version and revocation against the real server',
      () async {
    final config = jsonDecode(File(configPath!).readAsStringSync()) as Map<String, dynamic>;
    final samples = p.join(findRepoRoot()!.path, 'rule-packs', 'gate-samples');
    final userText = File(p.join(samples, 'gate-grade-hourly.ttmrule')).readAsStringSync();
    final officialText = File(p.join(samples, 'official-grade-hourly.ttmrule')).readAsStringSync();
    final migrations = await FilesystemMigrationSource(findRepoRoot()!).loadAll();
    final dbs = <Database>[];
    Database device() {
      final db = sqlite3.openInMemory();
      const MigrationRunner().run(db, migrations);
      dbs.add(db);
      return db;
    }

    rulesFrameworkProbe = () => true;
    addTearDown(() {
      rulesFrameworkProbe = null;
      for (final db in dbs) {
        db.dispose();
      }
    });
    CloudClient cloud(Map who, Database db) => CloudClient(config['base'] as String)
      ..token = who['token'] as String
      ..appVersion = updateVersion
      ..schemaVersion = db.select('SELECT MAX(version) AS v FROM schema_version').single['v'] as int;
    Future<RecordSyncStore> connect(Database db, CloudClient c) async {
      final snapshot = await c.request('GET', '/v1/snapshot');
      final boot = await c.request('POST', '/v2/sync/bootstrap',
          {'revision': snapshot['revision'], 'baseRevision': snapshot['revision']});
      final columns = boot['columns'] as Map;
      expect(columns['user_rule_packages'], containsAll(['package_id', 'version', 'content_hash', 'source', 'share_code', 'content', 'hidden']),
          reason: '服务器声明了 user_rule_packages 的全部列，自制与导入的规则包随账号同步');
      final store = RecordSyncStore(db)
        ..install(Map<String, dynamic>.from(boot['keys'] as Map),
            serverColumns: Map<String, dynamic>.from(columns));
      store.reconcileBootstrap(boot, localClean: true);
      return store;
    }

    Future<void> push(RecordSyncStore store, CloudClient c) async {
      final op = store.prepare();
      expect(op, isNotNull);
      final receipt = await c.request('POST', '/v2/sync/push', op);
      store.accept({...receipt, 'operationId': op!['operationId']});
      expect(store.prepare(), isNull);
    }

    Future<void> pull(RecordSyncStore store, CloudClient c) async {
      var more = true;
      while (more) {
        final r = await c.request('POST', '/v2/sync/pull', {'generation': store.generation, 'cursor': store.cursor});
        store.atomic(() {
          for (final raw in r['changes'] as List) {
            store.accept({...Map<String, dynamic>.from(raw as Map), 'generation': r['generation']}, pull: true);
          }
        });
        more = r['hasMore'] == true;
      }
    }

    // 分享者：本机规则包 + 用它建的机构，参数里有个人单价 321.5。
    final dbA = device();
    final a = RuleShareClient(cloud(config['sharer'] as Map, dbA));
    final mineA = RulesInstitutionService(dbA);
    final own = mineA.importUserPackage(userText, channel: 'file');
    final decls = ruleParamDecls(own.text);
    mineA.createInstitution(
        id: 'inst-server',
        name: '我的机构',
        target: RuleTarget(
            packageId: own.packageId, version: own.version, source: 'user', contentHash: own.contentHash, text: own.text,
            params: {
              ...ruleParamsWithDefaults(decls, const {}),
              'grades': {'senior_1': {'hourly': Rational.tryParseDecimal('321.5'), 'trial': Rational.tryParseDecimal('40'), 'rewardHours': Rational.one}},
            }),
        grades: const [(key: 'senior_1', label: '高一')]);
    final shareA = RuleSharingService(dbA).userPackages().single;
    final created = await a.create(shareA.content, const RuleShareExpiry.days(30));
    expect(normalizeRuleShareCode(created.code), created.code);
    expect(created.status, 'active');

    // 冒充官方的规则包不能分享。
    await expectLater(a.create(officialText, const RuleShareExpiry.never()),
        throwsA(isA<RuleShareFailure>().having((e) => e.status, 'status', 422)));

    // 导入者设备 1：先连上同步，再读取、把关、试算、加入、建机构，然后推送。
    final dbB1 = device(), dbB2 = device();
    final cloudB1 = cloud(config['importer'] as Map, dbB1);
    final b = RuleShareClient(cloudB1);
    final syncB1 = await connect(dbB1, cloudB1);
    final shared = await b.read(created.code.toLowerCase().replaceAll('-', ' '));
    expect([shared.name, shared.version, shared.own, shared.canRecord], ['把关样例：年级时薪 + 转化奖励 + 月度超课时', '1.0.0', false, true]);
    expect(shared.content, shareA.content, reason: '分享的就是规则包本身');
    expect(shared.content.contains('321.5'), isFalse, reason: '分享内容不含个人参数');
    final serviceB1 = RuleSharingService(dbB1);
    expect(serviceB1.check(shared.content).accepted, isTrue);
    final trial = serviceB1.trialSession(shared.content,
        params: ruleParamsWithDefaults(ruleParamDecls(shared.content), const {}), lessonType: 'regular', minutes: 90, gradeKey: 'senior_1');
    expect(trial['total'], '150.00');
    final imported = serviceB1.importShared(shared);
    expect(imported.action, 'new');
    await b.confirmImport(shared.code, shared.version);
    final institution = serviceB1.institutions.createInstitution(
        id: 'inst-server',
        name: '分享来的机构',
        target: RuleTarget(
            packageId: imported.target.packageId, version: imported.target.version, source: 'user',
            contentHash: imported.target.contentHash, text: imported.target.text,
            params: ruleParamsWithDefaults(decls, const {})),
        grades: const [(key: 'senior_1', label: '高一')]);
    await push(syncB1, cloudB1);
    expect((await a.mine()).single.importCount, 1);

    // 换设备：设备 2 从云端拿到规则包（含分享码）和机构修订，规则可用。
    final cloudB2 = cloud(config['importer'] as Map, dbB2);
    final syncB2 = await connect(dbB2, cloudB2);
    final row = dbB2.select('SELECT source, share_code, content FROM user_rule_packages').single;
    expect([row['source'], row['share_code'], row['content']], ['share', shared.code, shared.content]);
    final onB2 = RulesInstitutionService(dbB2).binding(institution)!;
    expect(onB2.available, isTrue, reason: '另一台设备能读到规则包内容并通过摘要校验');
    expect(RulesFramework(dbB2).packageText(onB2.revision!), isNotNull);

    // 分享者发布新版本；导入者收到提示、更新并切换机构；设备 2 拉取到新版本。
    final next = mineA.importUserPackage(userText
        .replaceFirst('"version": "1.0.0"', '"version": "1.0.1"')
        .replaceFirst('"description": "通过全部', '"description": "1.0.1：补充说明。通过全部'), channel: 'file');
    expect(next.version, '1.0.1');
    expect((await a.newVersion(created.code, next.text)).version, '1.0.1');
    final updates = await serviceB1.checkUpdates(b);
    expect(updates.map((u) => '${u.localVersion}->${u.remoteVersion}'), ['1.0.0->1.0.1']);
    final upgrade = serviceB1.importShared(await b.read(created.code));
    expect(upgrade.action, 'upgrade');
    await b.confirmImport(created.code, '1.0.1');
    final older = serviceB1.institutionsOnOlder(upgrade.target.packageId, upgrade.target.version);
    serviceB1.applySwitch(older.single, upgrade.target);
    expect(await serviceB1.checkUpdates(b), isEmpty);
    await push(syncB1, cloudB1);
    await pull(syncB2, cloudB2);
    expect(dbB2.select('SELECT version FROM user_rule_packages ORDER BY version').map((r) => r['version']), ['1.0.0', '1.0.1']);
    expect(RulesInstitutionService(dbB2).binding(institution)!.version, '1.0.1');
    expect((await a.mine()).single.importCount, 1, reason: '同一账号只计一次');

    // 会员已到期的账号（D12）：本机只读，仍可把分享的规则包存入「我的规则包」并试算，不能建机构。
    final lapsed = config['lapsed'] as Map;
    final dbL = device();
    final cloudL = cloud(lapsed, dbL);
    final syncL = await connect(dbL, cloudL);
    dbL.execute('PRAGMA query_only = ON');
    final lShare = await RuleShareClient(cloudL).read(created.code);
    expect(lShare.canRecord, isFalse);
    final serviceL = RuleSharingService(dbL);
    final savedL = serviceL.importShared(lShare);
    expect(savedL.target.version, '1.0.1');
    expect(dbL.select('PRAGMA query_only').single.values.first, 1);
    expect(() => serviceL.createInstitution(name: '不能建', target: savedL.target, grades: const [(key: 'senior_1', label: '高一')]),
        throwsA(isA<AppException>().having((e) => e.message, 'message', ruleShareMemberRecordingMessage)));
    expect(syncL.pendingCount, 1, reason: '保存的规则包留在本机同步队列');
    // 非会员时客户端不推送（cloud_gate 在 canWrite 为假时跳过 push）；即使推送，服务器也拒绝且本机队列不丢。
    dbL.execute('PRAGMA query_only = OFF');
    final op = syncL.prepare()!;
    dbL.execute('PRAGMA query_only = ON');
    expect((op['records'] as List).map((r) => (r as Map)['table']), ['user_rule_packages']);
    await expectLater(cloudL.request('POST', '/v2/sync/push', op),
        throwsA(isA<CloudFailure>().having((e) => e.status, 'status', 403)));
    expect(syncL.pendingCount, 1);
    // 开通会员后同一操作推送成功，另一台设备拿到这份规则包。
    await cloudL.request('POST', '/v1/membership/redeem', {'code': lapsed['code']});
    final receipt = await cloudL.request('POST', '/v2/sync/push', op);
    dbL.execute('PRAGMA query_only = OFF');
    syncL.accept({...receipt, 'operationId': op['operationId']});
    expect(syncL.pendingCount, 0);
    final dbL2 = device();
    await connect(dbL2, cloud(lapsed, dbL2));
    expect(dbL2.select('SELECT version, share_code FROM user_rule_packages').map((r) => '${r['version']} ${r['share_code']}'),
        ['1.0.1 ${created.code}']);

    // 有效期与撤销：撤销后不能再导入，已导入的不受影响。
    expect((await a.setExpiry(created.code, const RuleShareExpiry.never())).expiresAt, isNull);
    expect((await a.revoke(created.code)).status, 'revoked');
    await expectLater(b.read(created.code),
        throwsA(isA<RuleShareFailure>().having((e) => e.status, 'status', 410).having((e) => e.message, 'message', contains('撤销'))));
    expect(await serviceB1.checkUpdates(b), isEmpty);
    expect(RulesInstitutionService(dbB1).binding(institution)!.available, isTrue);
    await expectLater(b.read('ZZZZZ-ZZZZZ-ZZZZZ-ZZZZZ'),
        throwsA(isA<RuleShareFailure>().having((e) => e.status, 'status', 404)));
  }, skip: skip);
}
