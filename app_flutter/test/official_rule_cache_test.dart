import 'dart:convert';
import 'package:teacher_time_manager/domain/services/rule_package_signature.dart';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/domain/salary_framework/official_rule_cache.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_trust.dart';
import 'package:teacher_time_manager/domain/services/rule_package_trust.dart';

import 'support/official_rule_fixture.dart';

/// 官方规则缓存：目录拉取、下载验签、每次加载重新核对、篡改与撤销、旧版服务器、清理历史版本。
void main() {
  late Directory temp;
  late FakeCatalogServer server;
  late TestRuleSigner signer;
  late Map<String, Object?> v100;

  setUp(() async {
    temp = Directory.systemTemp.createTempSync('ttm-rule-cache-');
    server = await FakeCatalogServer.start();
    signer = TestRuleSigner();
    v100 = officialRelease(signer, officialPackText('official.wenxiaoxing-parttime'),
        institution: 'wenxiaoxing');
    server.releases.add(v100);
  });
  tearDown(() async {
    await server.close();
    temp.deleteSync(recursive: true);
  });

  OfficialRulePackCache cache({bool trusted = true}) => OfficialRulePackCache(
      Directory(p.join(temp.path, 'rule-packs', 'official')),
      trustedKeys: trusted ? [signer.trusted] : const []);
  OfficialCatalogClient client({bool login = true}) =>
      OfficialCatalogClient(CloudClient(server.base)..token = login ? 'token' : null);

  test('production keys are provisioned and debug-only test keys never apply to release builds', () {
    expect(trustedRuleSigningKeys, isNotEmpty);
    for (final key in trustedRuleSigningKeys) {
      expect(ruleKeyId(base64Decode(key.publicKey)), key.keyId);
    }
    final releaseKeys = activeRuleSigningKeys(debug: false, testKeys: signer.publicKey);
    expect(releaseKeys.map((key) => key.keyId), trustedRuleSigningKeys.map((key) => key.keyId));
    expect(releaseKeys.any((key) => key.keyId == signer.keyId), isFalse);
    expect(activeRuleSigningKeys(debug: true, testKeys: signer.publicKey).any((key) => key.keyId == signer.keyId),
        isTrue);
  });

  test('an old server without catalog endpoints reports the catalog as unavailable', () async {
    server.supported = false;
    await expectLater(
        client().catalog(),
        throwsA(isA<OfficialCatalogUnavailable>()
            .having((e) => e.message, 'message', contains('官方规则目录暂不可用'))));
    await expectLater(client(login: false).catalog(),
        throwsA(isA<OfficialCatalogUnavailable>()));
  });

  test('download verifies signature and digest; every load re-checks the cached bytes', () async {
    final c = cache();
    final sync = OfficialRuleSync(sqlite3.openInMemory(), c, client());
    final catalog = await sync.refreshCatalog();
    expect(catalog.latest('official.wenxiaoxing-parttime')!.version, '1.0.0');
    final cached = await sync.ensure('official.wenxiaoxing-parttime', '1.0.0');
    expect(cached.content, v100['content']);
    expect(c.read('official.wenxiaoxing-parttime', '1.0.0', v100['contentHash'] as String),
        v100['content']);
    expect(c.read('official.wenxiaoxing-parttime', '1.0.0', 'f' * 64), isNull);

    // 篡改缓存文件：多一个空格即视为缺失。
    final file = c.packageFile('official.wenxiaoxing-parttime', '1.0.0');
    final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    json['content'] = '${json['content']} ';
    file.writeAsStringSync(jsonEncode(json));
    String? problem;
    expect(c.load('official.wenxiaoxing-parttime', '1.0.0', problem: (x) => problem = x), isNull);
    expect(problem, contains('摘要不符'));

    // 同一份文件在没有配置公钥的软件里不能通过。
    await sync.ensure('official.wenxiaoxing-parttime', '1.0.0');
    expect(cache(trusted: false).read('official.wenxiaoxing-parttime', '1.0.0',
        v100['contentHash'] as String), isNull);
  });

  test('untrusted signatures are rejected before anything is written; revocations only grow', () async {
    final other = TestRuleSigner();
    server.releases
      ..clear()
      ..add(officialRelease(other, officialPackText('official.wenxiaoxing-parttime'),
          institution: 'wenxiaoxing'));
    final c = cache();
    final sync = OfficialRuleSync(sqlite3.openInMemory(), c, client());
    await expectLater(sync.ensure('official.wenxiaoxing-parttime', '1.0.0'),
        throwsA(isA<FormatException>()));
    expect(c.packageFile('official.wenxiaoxing-parttime', '1.0.0').existsSync(), isFalse);

    server.releases
      ..clear()
      ..add(v100);
    await sync.ensure('official.wenxiaoxing-parttime', '1.0.0');
    server.revoked.add(signer.keyId);
    await sync.refreshCatalog();
    expect(c.read('official.wenxiaoxing-parttime', '1.0.0', v100['contentHash'] as String), isNull);
    server.revoked.clear();
    await sync.refreshCatalog();
    expect(c.revokedKeyIds, contains(signer.keyId), reason: '撤销只增不减');
  });

  test('sync keeps referenced historical versions and the latest version; prunes the rest', () async {
    final db = sqlite3.openInMemory();
    addTearDown(db.dispose);
    const MigrationRunner().run(db, await FilesystemMigrationSource(findRepoRoot()!).loadAll());
    final v110 = officialRelease(signer, wenxiaoxingV110(),
        institution: 'wenxiaoxing', policy: 'required');
    final ruixue = officialRelease(signer, officialPackText('official.ruixue'), institution: 'ruixue');
    server.releases.addAll([v110, ruixue]);
    db.execute(
        "INSERT INTO institution_rule_revisions VALUES('r1', 'inst-x', 'official.wenxiaoxing-parttime', '1.0.0', 'official', ?, '{}', '', 't')",
        [v100['contentHash']]);
    final c = cache();
    final sync = OfficialRuleSync(db, c, client());
    await sync.ensure('official.ruixue', '1.0.0');
    final report = await sync.syncReferenced();
    expect(report.catalogProblem, isNull);
    expect(report.downloaded,
        unorderedEquals(['official.wenxiaoxing-parttime@1.0.0', 'official.wenxiaoxing-parttime@1.1.0']));
    expect(c.packageFile('official.ruixue', '1.0.0').existsSync(), isFalse, reason: '未被引用的版本被清理');
    expect(c.requiredUpdate('official.wenxiaoxing-parttime', '1.0.0'), '1.1.0');
    expect(c.requiredUpdate('official.wenxiaoxing-parttime', '1.1.0'), isNull);

    // 断网：目录读取失败时沿用本机目录与缓存，不清掉仍被引用的版本。
    server.supported = false;
    final offline = await sync.syncReferenced();
    expect(offline.catalogProblem, contains('暂不可用'));
    expect(c.read('official.wenxiaoxing-parttime', '1.0.0', v100['contentHash'] as String), isNotNull);
  });
}
