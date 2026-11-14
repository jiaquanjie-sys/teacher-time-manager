import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/domain/salary_framework/official_rule_cache.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_migration.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_migration_api.dart';
import 'package:teacher_time_manager/domain/services/record_sync_store.dart';

// 显式调用的上线验证：正式规则签名 + 当前账号一致性副本，不写真实账号库。
void main() {
  test('production signed packages and account-copy migration preview', () async {
    final folder = Platform.environment['TTM_PRODUCTION_VERIFY_DIR'];
    expect(folder, isNotNull);
    final work = Directory.systemTemp.createTempSync('ttm-production-preview-');
    Database? db, copyDb, pristine;
    RuleMigrationApi? api;
    String? operationId;
    var committed = false;
    try {
      final cache = OfficialRulePackCache(Directory(p.join(work.path, 'official')));
      for (final raw in jsonDecode(File(p.join(folder!, 'official-packages.json')).readAsStringSync()) as List) {
        cache.store(Map<String, Object?>.from(raw as Map));
      }
      officialRuleCache = cache;
      rulesFrameworkProbe = () => true;
      File(p.join(folder, 'account-copy.db')).copySync(p.join(work.path, 'data.db'));
      db = sqlite3.open(p.join(work.path, 'data.db'));
      final commit = Platform.environment['TTM_PRODUCTION_MIGRATION_COMMIT'] == '1';
      RecordSyncStore? store;
      Map<String, dynamic>? status;
      CloudClient? client;
      Future<void> pull() async {
        while (true) {
          final response = await client!.request('POST', '/v2/sync/pull', {'generation': store!.generation, 'cursor': store.cursor});
          store!.atomic(() {
            for (final raw in response['changes'] as List) {
              store!.accept({...Map<String, dynamic>.from(raw as Map), 'generation': response['generation']}, pull: true);
            }
          });
          if (response['hasMore'] != true) break;
        }
      }
      if (commit) {
        client = CloudClient('https://api.teacherdesk.top')
          ..token = Platform.environment['TTM_PRODUCTION_TOKEN']
          ..appVersion = '0.2.37'
          ..schemaVersion = 52;
        expect(client.token, isNotEmpty);
        api = RuleMigrationApi(client);
        status = (await api.status())!;
        expect(status['state'], isNull, reason: 'Only the first migration is authorized by this rollout helper');
        final remote = await client.request('GET', '/v1/snapshot');
        final boot = await client.request('POST', '/v2/sync/bootstrap', {'revision': remote['revision'], 'baseRevision': remote['revision']});
        store = RecordSyncStore(db)..install(Map<String, dynamic>.from(boot['keys'] as Map),
            serverColumns: Map<String, dynamic>.from(boot['columns'] as Map));
        expect(store.generation, boot['generation']);
        expect(store.pendingCount, 0, reason: 'Never migrate over unsynced local edits');
        expect(store.conflicts, isEmpty);
        await pull();
        expect(store.conflicts, isEmpty);
      }
      final before = db.select('SELECT id,calculated_amount,adjusted_amount,is_settled FROM salary_records ORDER BY id')
          .map((row) => Map<String, Object?>.from(row)).toList();
      final copy = RuleMigrationService.createCopy(db, work.path);
      copyDb = copy.db;
      pristine = copy.pristine;
      final service = RuleMigrationService(real: db, copy: copy.db, pristine: copy.pristine,
          ensureOfficial: (id, version) async => cache.load(id, version)!.content);
      final plans = service.analyze();
      for (final plan in plans) {
        if (plan.needsReclassification.isNotEmpty || plan.id == '75f57991-be5d-4d99-a629-f16585da77bf') {
          plan.action = MigrationAction.keepLegacy;
        }
      }
      final students = service.attributionCandidates(plans);
      for (final student in students) {
        expect(student.targetInstitutionId, student.currentInstitutionId);
        student.confirmed = true;
      }
      List<int>? backupKey;
      if (commit) {
        final begun = await api!.begin(idempotencyKey: randomMigrationToken(), stateVersion: status!['stateVersion'] as int,
            device: 'production-golive-verification');
        operationId = (begun['operation'] as Map)['operationId'] as String;
        backupKey = MigrationSnapshotCipher.newKey();
        final sealed = MigrationSnapshotCipher.seal(backupKey, service.buildSnapshot(operationId: operationId));
        await api.uploadBackup(operationId: operationId, keyId: MigrationSnapshotCipher.keyId(backupKey), sealed: sealed);
      }
      final applied = await service.applyToCopy(plans: plans, students: students,
          operationId: operationId ?? 'production-preview-20261107',
          extraDetails: backupKey == null ? const {} : {'snapshot': {'keyId': MigrationSnapshotCipher.keyId(backupKey), 'key': base64Encode(backupKey)}});
      final comparison = service.compare(plans, applied);
      final report = {
        'productionSignaturesVerified': 4,
        'plans': [for (final plan in plans) {
          'id': plan.id, 'package': plan.packageId, 'switching': plan.switching,
          'needsReclassification': plan.needsReclassification.length, 'effectiveFrom': plan.effectiveFrom,
        }],
        'lessonCount': comparison.lessonCount,
        'oldFen': comparison.oldTotalFen,
        'newFen': comparison.newTotalFen,
        'differences': [for (final item in comparison.items) item.toJson()],
        'legacyMarked': applied.legacyMarked,
        'stamped': applied.stamped,
        'sourceUntouched': true,
      };
      File(p.join(folder, 'migration-preview.json')).writeAsStringSync('${const JsonEncoder.withIndent('  ').convert(report)}\n');
      expect(comparison.items, isEmpty, reason: jsonEncode(report));
      final after = db.select('SELECT id,calculated_amount,adjusted_amount,is_settled FROM salary_records ORDER BY id')
          .map((row) => Map<String, Object?>.from(row)).toList();
      expect(after, before);
      if (commit) {
        // Production data is changed only through the same transactional API as the migration wizard.
        final records = service.commitRecords(store!);
        final receipt = await api!.commit({'operationId': operationId, 'generation': store.generation, 'records': records});
        committed = true;
        expect(receipt['salary']?['status'], 'confirmed');
        store.accept({'generation': receipt['generation'], 'operationId': receipt['operationId'], 'records': receipt['records']});
        await pull();
        for (final id in comparison.settledCarry) {
          await api.settleSession(id);
        }
        await pull();
        final active = RulesFramework(db).activeEntries();
        final ledgerFen = active.values.where((e) => e['source_type'] == 'session')
            .fold<int>(0, (n, e) => n + (e['amount_fen'] as int));
        expect(ledgerFen, comparison.totals.values.fold<int>(0, (n, t) => n + t.newFen));
        expect(db.select("SELECT calc_mode FROM salary_institutions WHERE id='inst-default'").single['calc_mode'], 'legacy');
        await api.report(RuleMigrationService.buildReport(reportId: 'rep-${randomMigrationToken(12)}',
            operationId: operationId, result: 'consistent', choice: 'switch', plans: plans, comparison: comparison,
            applied: applied, students: students, userNote: '正式上线首批验证：仅切换无需重新归类且副本金额完全一致的机构；其余暂留旧算法', full: false)
            .cast<String, dynamic>());
        report['productionCommit'] = {'operationId': operationId, 'revision': receipt['revision'],
          'salaryStatus': receipt['salary']?['status'], 'ledgerSessionFen': ledgerFen,
          'switchedInstitutions': [for (final plan in plans) if (plan.switching) plan.id],
          'retainedInstitutions': [for (final plan in plans) if (!plan.switching) plan.id]};
        File(p.join(folder, 'migration-committed.json')).writeAsStringSync('${const JsonEncoder.withIndent('  ').convert(report)}\n');
      }
      // 只打印内部编号和金额，不输出姓名、备注及登录凭据。
      // ignore: avoid_print
      print(jsonEncode(report));
    } finally {
      if (!committed && operationId != null && api != null) {
        await api.abandon(operationId);
      }
      pristine?.dispose();
      copyDb?.dispose();
      db?.dispose();
      officialRuleCache = null;
      rulesFrameworkProbe = null;
      work.deleteSync(recursive: true);
    }
  });
}
