import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/domain/models/data_pack.dart';
import 'package:teacher_time_manager/domain/salary_framework/official_rule_cache.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_migration.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_migration_api.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/salary_framework/student_reclassification.dart';
import 'package:teacher_time_manager/domain/services/data_pack_service.dart';
import 'package:teacher_time_manager/domain/services/record_sync_store.dart';
import 'package:teacher_time_manager/domain/services/rule_package_signature.dart';
import 'package:teacher_time_manager/domain/services/update_version.dart';

/// 迁移助手端到端演练（任务 11）：实库副本 + 本机真实服务器（临时数据目录、测试签名密钥）。
/// 需要 TTM_MIGRATION_E2E_CONFIG（server/tool/rule-migration-e2e-server.mjs 打印的 e2e.json）与
/// TTM_MIGRATION_E2E_DB（实库的副本，测试再复制一份到临时目录，结束后删除）。默认跳过。
void main() {
  final config = Platform.environment['TTM_MIGRATION_E2E_CONFIG'];
  final source = Platform.environment['TTM_MIGRATION_E2E_DB'];

  test('rehearsal on a live database copy: wizard, compare, switch, receipt, ledger, retry, second device, report', () async {
    final e2e = jsonDecode(File(config!).readAsStringSync()) as Map;
    final work = Directory.systemTemp.createTempSync('ttm-migration-e2e-client-');
    final dbPath = p.join(work.path, 'data.db');
    File(source!).copySync(dbPath);
    final db = sqlite3.open(dbPath)..execute('PRAGMA foreign_keys=ON');
    Database? copyDb, pristineDb;
    final out = <String, Object?>{};
    try {
      final upgrade = const MigrationRunner().run(db, await FilesystemMigrationSource(findRepoRoot()!).loadAll());
      out['upgradedTo'] = upgrade.appliedVersions;
      final legacy = db.select('SELECT count(*) n, ROUND(SUM(COALESCE(adjusted_amount, calculated_amount)), 2) s FROM salary_records').single;
      out['legacyRecords'] = [legacy['n'], legacy['s']];

      final client = CloudClient(e2e['base'] as String)
        ..token = e2e['token'] as String
        ..appVersion = updateVersion
        ..schemaVersion = db.select('SELECT MAX(version) v FROM schema_version').single['v'] as int;
      final cache = OfficialRulePackCache(Directory(p.join(work.path, 'rule-packs', 'official')),
          trustedKeys: [RuleSigningKey(keyId: e2e['keyId'] as String, publicKey: e2e['publicKey'] as String)]);
      officialRuleCache = cache;
      rulesFrameworkProbe = () => true;
      StudentReclassificationService.studentMoveEventsDeclared = () => true;

      // 账号首次上云：整包写入，再按工作台的方式建立逐条同步（副本原有的正式服务器同步状态先清空）。
      for (final sql in [
        'UPDATE sync_meta SET generation=NULL,cursor=0 WHERE id=1',
        'DELETE FROM sync_base', 'DELETE FROM sync_journal', 'DELETE FROM sync_pending', 'DELETE FROM sync_conflicts',
      ]) {
        try {
          db.execute(sql);
        } on SqliteException {/* 副本可能从未启用逐条同步 */}
      }
      final packFile = p.join(work.path, 'pack.json');
      DataPackService(db, dataDir: work.path)
          .exportToPath(packFile, const DataPackExportOptions(includeNotifications: true, includeSkinFiles: false));
      await client.request('PUT', '/v1/snapshot', {'revision': 0, 'pack': jsonDecode(File(packFile).readAsStringSync())});
      final revision = (await client.request('GET', '/v1/snapshot'))['revision'] as int;
      final boot = await client.request('POST', '/v2/sync/bootstrap', {'revision': revision, 'baseRevision': revision});
      final store = RecordSyncStore(db)
        ..install(Map<String, dynamic>.from(boot['keys'] as Map), serverColumns: Map<String, dynamic>.from(boot['columns'] as Map));
      store.reconcileBootstrap(boot, localClean: true);
      final columnsFile = File(p.join(work.path, 'record-sync-columns.json'))
        ..writeAsStringSync(jsonEncode({'schema': boot['schema'], 'columns': boot['columns']}));
      expect(store.pendingCount, 0);

      final api = RuleMigrationApi(client);
      final need = await RuleMigrationNeed.evaluate(db: db, declaredColumns: columnsFile, api: api);
      expect([need.supported, need.needed], [true, true], reason: need.reason);

      // 第 1 步：开始操作、迁移前快照加密上传、复制副本。
      final status = (await api.status())!;
      final begun = await api.begin(idempotencyKey: randomMigrationToken(), stateVersion: status['stateVersion'] as int, device: 'e2e-A');
      final operationId = (begun['operation'] as Map)['operationId'] as String;
      final copy = RuleMigrationService.createCopy(db, work.path);
      copyDb = copy.db;
      pristineDb = copy.pristine;
      final service = RuleMigrationService(
          real: db,
          copy: copy.db,
          pristine: copy.pristine,
          ensureOfficial: (id, v) async => (await OfficialRuleSync(db, cache, OfficialCatalogClient(client)).ensure(id, v)).content);
      final key = MigrationSnapshotCipher.newKey();
      final sealed = MigrationSnapshotCipher.seal(key, service.buildSnapshot(operationId: operationId));
      await api.uploadBackup(operationId: operationId, keyId: MigrationSnapshotCipher.keyId(key), sealed: sealed);
      out['snapshotBytes'] = sealed.length;

      // 第 2～5 步：机构去向、生效日、课次归属（全部按当前机构）、业务标记。
      final plans = service.analyze();
      out['institutions'] = [
        for (final pl in plans)
          {
            'id': pl.id,
            'status': pl.conversion['status'],
            'package': pl.packageId,
            'effectiveFrom': pl.effectiveFrom,
            'switch': pl.switching,
            'needsReclassification': pl.needsReclassification.length,
            'warnings': [for (final w in pl.warnings) w['code']],
          }
      ];
      final students = service.attributionCandidates(plans);
      for (final s in students) {
        s.confirmed = true;
      }
      out['attribution'] = {'students': students.length, 'sessions': students.fold<int>(0, (n, s) => n + s.sessionIds.length)};
      final applied = await service.applyToCopy(
          plans: plans,
          students: students,
          operationId: operationId,
          extraDetails: {'snapshot': {'keyId': MigrationSnapshotCipher.keyId(key), 'key': base64Encode(key)}});
      out['applied'] = {
        'conversions': applied.conversions.map((c) => c['marker']).toList(),
        'skippedMarkers': applied.skippedMarkers.length,
        'seeds': applied.seeds.length,
        'legacyMarked': applied.legacyMarked,
        'stamped': applied.stamped,
        'attributed': applied.attributed,
        'backups': applied.backups,
      };
      // 议价学生（D49）：归到支持自定义时薪的切换机构（迁移助手中由「学生归类」页面完成，这里直接调用同一服务）。
      final reclass = StudentReclassificationService(copy.db);
      for (final pl in plans.where((x) => x.switching && x.needsReclassification.isNotEmpty)) {
        final target = plans.firstWhere((x) =>
            x.switching && x.id != pl.id && (x.packageId == 'official.grade-hourly' || x.packageId == 'official.grade-hourly-overtime'));
        final plan = reclass.plan(
            studentIds: [for (final r in pl.needsReclassification) r['studentId'] as String],
            targetInstitutionId: target.id,
            effectiveFrom: initialMigrationEffectiveDate);
        reclass.apply(plan);
        out['reclassified'] = {'from': pl.id, 'to': target.id, 'students': plan.studentIds.length};
      }

      // 第 6 步：副本上计算并按 D36 对比。
      final comparison = service.compare(plans, applied);
      out['comparison'] = {
        'lessons': comparison.lessonCount,
        'oldYuan': migrationYuan(comparison.oldTotalFen),
        'newYuan': migrationYuan(comparison.newTotalFen),
        'must': comparison.count(MigrationDiffCategory.must),
        'intended': comparison.count(MigrationDiffCategory.intended),
        'defect': comparison.count(MigrationDiffCategory.defect),
        'items': [for (final i in comparison.items) i.toJson()],
        'totals': {
          for (final t in comparison.totals.values)
            t.institutionId: {
              'lessons': t.lessons,
              'old': migrationYuan(t.oldFen),
              'new': migrationYuan(t.newFen),
              'periodOld': migrationYuan(t.periodOldFen),
              'periodNew': migrationYuan(t.periodNewFen),
              'pendingRewards': t.pendingRewards,
            }
        },
      };
      expect(comparison.count(MigrationDiffCategory.must), 0, reason: jsonEncode(out['comparison']));

      // 切换：服务器事务确认 → 本机一个事务应用回执 → 拉取服务器账本。
      final records = service.commitRecords(store);
      out['commitRecords'] = {
        for (final t in migrationTables) t: records.where((r) => r['table'] == t).length,
      }..removeWhere((_, v) => v == 0);
      final body = {'operationId': operationId, 'generation': store.generation, 'records': records};
      final receipt = await api.commit(body);
      expect(receipt['salary']?['status'], 'confirmed');
      store.accept({'generation': receipt['generation'], 'operationId': receipt['operationId'], 'records': receipt['records']});
      Future<int> pull() async {
        var count = 0;
        var more = true;
        while (more) {
          final response = await client.request('POST', '/v2/sync/pull', {'generation': store.generation, 'cursor': store.cursor});
          store.atomic(() {
            for (final raw in response['changes'] as List) {
              final change = Map<String, dynamic>.from(raw as Map);
              count += (change['records'] as List).length;
              store.accept({...change, 'generation': response['generation']}, pull: true);
            }
          });
          more = response['hasMore'] == true;
        }
        return count;
      }

      await pull();
      final state = db.select("SELECT status, server_revision, migration_operation_id FROM rule_migration_state WHERE scope_type='account'").single;
      expect([state['status'], state['server_revision'], state['migration_operation_id']], ['active', receipt['revision'], operationId]);
      final rules = RulesFramework(db);
      final salaries = rules.sessionSalaries();
      final statuses = <String, int>{};
      for (final s in salaries.values) {
        statuses[s.status] = (statuses[s.status] ?? 0) + 1;
      }
      final active = rules.activeEntries();
      final ledgerFen = active.values.where((e) => e['source_type'] == 'session').fold<int>(0, (n, e) => n + (e['amount_fen'] as int));
      out['afterSwitch'] = {
        'receiptRevision': receipt['revision'],
        'sessionStatuses': statuses,
        'ledgerActiveEntries': active.length,
        'ledgerSessionYuan': migrationYuan(ledgerFen),
        'obligations': [for (final o in db.select('SELECT id, status, remaining FROM salary_obligations')) [o['id'], o['status'], o['remaining']]],
        'periodRecords': [
          for (final r in db.select('SELECT scope_id, period_key, line_id, status, amount_fen FROM salary_period_records'))
            [r['scope_id'], r['period_key'], r['line_id'], r['status'], r['amount_fen']]
        ],
        'calcModes': [for (final r in db.select('SELECT id, calc_mode FROM salary_institutions ORDER BY id')) [r['id'], r['calc_mode']]],
        'legacyRecordsAfter': db.select('SELECT count(*) n, ROUND(SUM(COALESCE(adjusted_amount, calculated_amount)), 2) s FROM salary_records').single.values,
        'studentMoveEvents': db.select('SELECT count(*) n FROM student_institution_events').single['n'],
        'legacyV0': db.select("SELECT count(*) n FROM tutoring_sessions WHERE json_extract(completion_snapshot,'\$.ruleSnapshot.engine')='legacy-v0'").single['n'],
      };
      expect(ledgerFen, comparison.totals.values.fold<int>(0, (n, t) => n + t.newFen), reason: '服务器账本与本机试算一致');
      expect(statuses.keys.toSet().difference({'confirmed', 'frozen'}), isEmpty, reason: '$statuses');

      // 断线重试：同一操作重发得到同一回执，不重复记账。
      final before = db.select('SELECT count(*) n FROM salary_ledger_entries').single['n'];
      final replay = await api.commit(body);
      expect([replay['replayed'], replay['revision']], [true, receipt['revision']]);
      await pull();
      expect(db.select('SELECT count(*) n FROM salary_ledger_entries').single['n'], before);
      out['retry'] = {'replayed': replay['replayed'], 'ledgerEntries': before};

      // 另一台电脑：按旧状态版本开始迁移被拒绝，只能拉取已确认结果。
      try {
        await api.begin(idempotencyKey: randomMigrationToken(), stateVersion: status['stateVersion'] as int, device: 'e2e-B');
        fail('second device must be rejected');
      } on CloudFailure catch (e) {
        out['secondDevice'] = {'status': e.status, 'message': e.message};
        expect(e.status, 409);
      }

      // 迁移报告：一致时只传成功摘要。
      final reportMap = RuleMigrationService.buildReport(
          reportId: 'rep-${randomMigrationToken(12)}',
          operationId: operationId,
          result: comparison.consistent ? 'consistent' : 'switched',
          choice: 'switch',
          plans: plans,
          comparison: comparison,
          applied: applied,
          students: students,
          full: !comparison.consistent);
      final uploaded = await api.report(reportMap.cast<String, dynamic>());
      out['report'] = {'id': uploaded['id'], 'full': reportMap.containsKey('details'), 'summary': reportMap['summary']};
      final names = [for (final r in db.select('SELECT name FROM tutoring_classes')) r['name'] as String]
          .where((n) => n.trim().length >= 2);
      final text = jsonEncode(reportMap);
      expect(names.where(text.contains), isEmpty, reason: '报告不能含学生姓名');
      // ignore: avoid_print
      print('MIGRATION_E2E_RESULT ${const JsonEncoder.withIndent('  ').convert(out)}');
    } finally {
      officialRuleCache = null;
      rulesFrameworkProbe = null;
      StudentReclassificationService.studentMoveEventsDeclared = () => false;
      copyDb?.dispose();
      pristineDb?.dispose();
      db.dispose();
      work.deleteSync(recursive: true);
    }
  },
      timeout: const Timeout(Duration(minutes: 5)),
      skip: config == null || source == null
          ? 'Set TTM_MIGRATION_E2E_CONFIG and TTM_MIGRATION_E2E_DB (a copy of an account data.db)'
          : false);
}
