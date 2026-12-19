import 'package:teacher_time_manager/official/salary/official_salary_operations.dart';
import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'dart:convert';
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
import 'package:teacher_time_manager/domain/services/rule_package_signature.dart';
import 'package:teacher_time_manager/domain/services/session_salary_sync.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';

/// 与真实服务端联调：发布 → 目录 → 客户端下载验签 → 参数表单 → 修订与生效事件 → 必须更新。
/// 需要先运行 `node server/tool/rule-catalog-e2e-server.mjs`，再把它打印的配置路径放进
/// 环境变量 TTM_RULE_E2E_CONFIG；没有该变量时跳过。
void main() {
  final configPath = Platform.environment['TTM_RULE_E2E_CONFIG'];
  final skip = configPath == null ? '未设置 TTM_RULE_E2E_CONFIG（见 server/tool/rule-catalog-e2e-server.mjs）' : null;

  test('publish, catalog, verified download, parameter revision and required update against the real server',
      () async {
    final config = jsonDecode(File(configPath!).readAsStringSync()) as Map<String, dynamic>;
    final now = DateTime.now();
    final db = sqlite3.openInMemory();
    final temp = Directory.systemTemp.createTempSync('ttm-rule-e2e-client-');
    addTearDown(() {
      officialRuleCache = null;
      rulesFrameworkProbe = null;
      db.dispose();
      temp.deleteSync(recursive: true);
    });
    const MigrationRunner().run(db, await FilesystemMigrationSource(findRepoRoot()!).loadAll());
    final key = RuleSigningKey(keyId: config['keyId'] as String, publicKey: config['publicKey'] as String);
    final cache = OfficialRulePackCache(Directory(p.join(temp.path, 'rule-packs', 'official')), trustedKeys: [key]);
    officialRuleCache = cache;
    rulesFrameworkProbe = () => true;
    final client = OfficialCatalogClient(CloudClient(config['base'] as String)..token = config['token'] as String);
    final sync = OfficialRuleSync(db, cache, client);

    final catalog = await sync.refreshCatalog();
    expect(catalog.institutions.map((i) => i.id), containsAll(['wenxiaoxing', 'ruixue', 'generic']));
    expect(catalog.packages.map((e) => '${e.id}@${e.version}'), containsAll([
      'official.wenxiaoxing-parttime@1.0.0', 'official.wenxiaoxing-parttime@1.0.1', 'official.ruixue@1.0.0',
      'official.grade-hourly@1.0.0', 'official.grade-hourly-overtime@1.0.0']));
    expect(cache.readAssignments().map((a) => '${a.packageId}@${a.version}'),
        contains('official.wenxiaoxing-parttime@1.0.1'), reason: '服务器为引用过该规则包的账号自动分配生效月');

    // 不信任该测试密钥的客户端拒绝同一份下载。
    final untrusted = OfficialRulePackCache(Directory(p.join(temp.path, 'untrusted')), trustedKeys: const []);
    await expectLater(OfficialRuleSync(db, untrusted, client).ensure('official.ruixue', '1.0.0'),
        throwsA(isA<FormatException>()));

    final v1 = await sync.ensure('official.wenxiaoxing-parttime', '1.0.0');
    final decls = ruleParamDecls(v1.content);
    final service = RulesInstitutionService(db, now: () => now);
    final params = ruleParamsWithDefaults(decls, const {});
    final id = service.createInstitution(
        id: 'inst-server',
        name: '文小星', officialInstitutionId: 'wenxiaoxing',
        target: RuleTarget(packageId: v1.entry.id, version: '1.0.0', source: 'official',
            contentHash: v1.entry.contentHash, text: v1.content, params: params),
        grades: const [(key: 'senior_1', label: '高一')]);
    final repo = AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db));
    final tutoring = TutoringService(repo, salary: OfficialSalaryOperations(repo), clock: FixedAppClock(now));
    final student = tutoring.upsertStudent(name: '甲', subject: '数学', gradeLevel: 'senior_1', institutionId: id);
    TutoringSession lesson(String utc) => withSalaryConsistency(repo, now.toUtc().toIso8601String(),
        () => repo.upsertSession(classId: student.id, scheduledAt: utc, actualStart: utc,
            status: TutoringSessionStatus.completed, durationMinutes: 60, lessonType: LessonType.regular,
            completionSnapshot: '{"gradeLevel":"senior_1"}', nowIso: now.toUtc().toIso8601String()));
    final monthStart = DateTime.utc(now.year, now.month, 1, 2).toIso8601String();

    // 必须更新已分配：确认前暂停记课。
    final offer = service.updateOffers(cache.readCatalog(), cache.readAssignments()).single;
    expect([offer.required, offer.entry.version], [true, '1.0.1']);
    expect(() => lesson(monthStart), throwsA(isA<AppException>()));

    final v11 = await sync.ensure('official.wenxiaoxing-parttime', '1.0.1');
    final nextDecls = ruleParamDecls(v11.content);
    final edited = {
      ...ruleParamsForDecls(nextDecls, ruleParamsWithDefaults(nextDecls, params)),
      'grades': {'senior_1': {'hourly': Rational.tryParseDecimal('100'), 'trial': Rational.tryParseDecimal('30'), 'rewardHours': Rational.zero}},
    };
    service.apply(
        institutionId: id,
        target: RuleTarget(packageId: v11.entry.id, version: '1.0.1', source: 'official',
            contentHash: v11.entry.contentHash, text: v11.content, params: edited),
        choice: RuleEffectiveChoice.requiredMonth,
        requiredMonth: offer.effectiveMonth);
    final a = lesson(monthStart);
    expect(RulesFramework(db, now: () => now).sessionSalaries()[a.id]!.previewFen, 10000);
    expect(db.select('SELECT COUNT(*) AS n FROM institution_rule_revisions').single['n'], 2);
    expect(db.select('SELECT COUNT(*) AS n FROM institution_rule_effective_events').single['n'], 6);
    expect(service.binding(id)!.sourceLabel, '官方 · 文小星（兼职） 1.0.1');

    final report = await sync.syncReferenced();
    expect(report.failed, isEmpty);
    expect(cache.load('official.wenxiaoxing-parttime', '1.0.0'), isNotNull, reason: '历史修订仍引用 1.0.0');
  }, skip: skip);
}
