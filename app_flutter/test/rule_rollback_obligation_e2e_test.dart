import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/data_pack.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/salary_framework/official_rule_cache.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_migration.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_migration_api.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_rollback.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_settlement.dart';
import 'package:teacher_time_manager/domain/services/data_pack_service.dart';
import 'package:teacher_time_manager/domain/services/record_sync_store.dart';
import 'package:teacher_time_manager/domain/services/rule_package_signature.dart';
import 'package:teacher_time_manager/domain/services/session_salary_sync.dart';
import 'package:teacher_time_manager/domain/services/update_version.dart';

/// 转化奖励兑现的结算与回退（任务 12、D18）：实库副本 + 本机服务器（server/tool/rule-migration-e2e-server.mjs），全程使用官方规则包。
/// 切换 → 目标学生的下一节正式课兑现奖励 → 按官方包声明（per_lesson）单独结算这笔兑现 → 部分回退并保留原账
/// → 再次切换（保留的兑现照常由规则重放，不形成调整建议）→ 再次回退并改回旧算法（旧算法在触发课次另记奖励课并标为已结算）。
/// 需要 TTM_MIGRATION_E2E_CONFIG 与 TTM_MIGRATION_E2E_DB（实库副本），用一个新启动的演练服务器。默认跳过；临时副本在结束时删除。
void main() {
  final config = Platform.environment['TTM_MIGRATION_E2E_CONFIG'];
  final source = Platform.environment['TTM_MIGRATION_E2E_DB'];

  test('rehearsal: official per_lesson redemption settles, partial rollback keeps it, re-switch replays it, rollback reverts it', () async {
    final e2e = jsonDecode(File(config!).readAsStringSync()) as Map;
    final root = Directory.systemTemp.createTempSync('ttm-rollback-obl-e2e-');
    final out = <String, Object?>{};
    Database? a;
    try {
      final path = p.join(root.path, 'device-a', 'data.db');
      Directory(p.dirname(path)).createSync(recursive: true);
      File(source!).copySync(path);
      a = sqlite3.open(path)..execute('PRAGMA foreign_keys=ON');
      final db = a;
      const MigrationRunner().run(db, await FilesystemMigrationSource(findRepoRoot()!).loadAll());
      for (final sql in ['UPDATE sync_meta SET generation=NULL,cursor=0 WHERE id=1', 'DELETE FROM sync_base', 'DELETE FROM sync_journal',
        'DELETE FROM sync_pending', 'DELETE FROM sync_conflicts']) {
        try {
          db.execute(sql);
        } on SqliteException {/* 副本可能从未启用逐条同步 */}
      }
      final client = CloudClient(e2e['base'] as String)
        ..token = e2e['token'] as String
        ..appVersion = updateVersion
        ..schemaVersion = 52;
      final api = RuleMigrationApi(client);
      final cache = OfficialRulePackCache(Directory(p.join(root.path, 'rule-packs', 'official')),
          trustedKeys: [RuleSigningKey(keyId: e2e['keyId'] as String, publicKey: e2e['publicKey'] as String)]);
      officialRuleCache = cache;
      rulesFrameworkProbe = () => true;

      final packFile = p.join(root.path, 'pack.json');
      DataPackService(db, dataDir: p.join(root.path, 'device-a'))
          .exportToPath(packFile, const DataPackExportOptions(includeNotifications: true, includeSkinFiles: false));
      await client.request('PUT', '/v1/snapshot', {'revision': 0, 'pack': jsonDecode(File(packFile).readAsStringSync())});
      File(packFile).deleteSync();
      final revision = (await client.request('GET', '/v1/snapshot'))['revision'] as int;
      final boot = await client.request('POST', '/v2/sync/bootstrap', {'revision': revision, 'baseRevision': revision});
      final store = RecordSyncStore(db)
        ..install(Map<String, dynamic>.from(boot['keys'] as Map), serverColumns: Map<String, dynamic>.from(boot['columns'] as Map));
      store.reconcileBootstrap(boot, localClean: true);
      Future<void> pull() async {
        var more = true;
        while (more) {
          final response = await client.request('POST', '/v2/sync/pull', {'generation': store.generation, 'cursor': store.cursor});
          store.atomic(() {
            for (final raw in response['changes'] as List) {
              store.accept({...Map<String, dynamic>.from(raw as Map), 'generation': response['generation']}, pull: true);
            }
          });
          more = response['hasMore'] == true;
        }
      }

      Future<void> push() async {
        for (var body = store.prepare(); body != null; body = store.prepare()) {
          final response = await client.request('POST', '/v2/sync/push', body);
          store.accept(response);
          if (response['conflicts'] != null) fail('push conflict: ${response['conflicts']}');
        }
        await pull();
      }

      /// 迁移助手的同一套服务：开始操作、上传加密快照、全部机构按官方包切换（含再次切换）、提交并应用回执。
      Future<Map<String, Object?>> runSwitch() async {
        final status = (await api.status())!;
        final begun = await api.begin(idempotencyKey: randomMigrationToken(), stateVersion: status['stateVersion'] as int, device: 'device-a', kind: 'switch');
        final op = (begun['operation'] as Map)['operationId'] as String;
        final copy = RuleMigrationService.createCopy(db, p.join(root.path, 'device-a'));
        try {
          final service = RuleMigrationService(
              real: db,
              copy: copy.db,
              pristine: copy.pristine,
              ensureOfficial: (id, v) async => (await OfficialRuleSync(db, cache, OfficialCatalogClient(client)).ensure(id, v)).content);
          final key = MigrationSnapshotCipher.newKey();
          await api.uploadBackup(
              operationId: op, keyId: MigrationSnapshotCipher.keyId(key), sealed: MigrationSnapshotCipher.seal(key, service.buildSnapshot(operationId: op)));
          final plans = service.analyze();
          final students = service.attributionCandidates(plans);
          for (final s in students) {
            s.confirmed = true;
          }
          final applied = await service.applyToCopy(
              plans: plans, students: students, operationId: op, extraDetails: {'snapshot': {'keyId': MigrationSnapshotCipher.keyId(key), 'key': base64Encode(key)}});
          final comparison = service.compare(plans, applied);
          final receipt = await api.commit({'operationId': op, 'generation': store.generation, 'records': service.commitRecords(store)});
          store.accept({'generation': receipt['generation'], 'operationId': receipt['operationId'], 'records': receipt['records']});
          await pull();
          for (final id in comparison.settledCarry) {
            await api.settleSession(id);
          }
          if (comparison.settledCarry.isNotEmpty) await pull();
          return {
            'operationId': op,
            'plans': [for (final pl in plans) [pl.id, pl.packageId, pl.effectivePath, pl.effectiveFrom, pl.previousStatus]],
            'lessons': comparison.lessonCount,
            'oldYuan': migrationYuan(comparison.oldTotalFen),
            'newYuan': migrationYuan(comparison.newTotalFen),
            'diff': {for (final c in MigrationDiffCategory.values) c.name: comparison.count(c)},
            'serverHash': (receipt['salary'] as Map?)?['resultHash'],
          };
        } finally {
          copy.db.dispose();
          copy.pristine.dispose();
        }
      }

      /// 回退全部可回退的机构；D18 各项统一按 [choice]。
      Future<({Map<String, dynamic> receipt, Map<String, Object?> report, String op, List<RollbackItem> items, RollbackResult result})> runRollback(
          RollbackChoice choice) async {
        final status = (await api.status())!;
        final begun = await api.begin(idempotencyKey: randomMigrationToken(), stateVersion: status['stateVersion'] as int, device: 'device-a', kind: 'rollback');
        final op = (begun['operation'] as Map)['operationId'] as String;
        final scope = RuleRollbackService.scope(db);
        final closure = scope.closeOver({for (final i in scope.institutions) i.id});
        final snapshots = await RuleRollbackService.fetchSnapshots(db, api, {for (final id in closure.institutions) scope.byId(id)!.switchOperationId});
        final copy = RuleMigrationService.createCopy(db, p.join(root.path, 'device-a'));
        try {
          final service = RuleRollbackService(real: db, copy: copy.db, pristine: copy.pristine, snapshots: snapshots);
          final items = service.frozenItems(closure.institutions, closure.groups);
          final result = service.applyToCopy(institutions: closure.institutions, groups: closure.groups, items: items, operationId: op);
          for (final i in items) {
            i.choice = choice;
          }
          service.finalize(result, op);
          final receipt = await api.commit({
            'operationId': op,
            'generation': store.generation,
            'records': service.commitRecords(store),
            'rollback': RuleRollbackService.rollbackSpec(result),
          });
          store.accept({'generation': receipt['generation'], 'operationId': receipt['operationId'], 'records': receipt['records']});
          await pull();
          final report = RuleRollbackService.buildReport(reportId: 'rep-${randomMigrationToken(12)}', operationId: op, result: result, scope: scope);
          await api.report(report.cast<String, dynamic>());
          return (receipt: receipt, report: report, op: op, items: items, result: result);
        } finally {
          copy.db.dispose();
          copy.pristine.dispose();
        }
      }

      // 待兑现奖励：试听已完成、目标学生属于会切换的机构。
      final marker = legacyConversionMarkers(db).where((m) => m.pending && m.status == 'completed').firstOrNull;
      expect(marker, isNotNull, reason: '实库副本中需要一条已完成试听的待兑现转化奖励');
      final target = db.select("SELECT id, grade_level, COALESCE(NULLIF(institution_id, ''), 'inst-default') AS inst FROM tutoring_classes WHERE id = ?",
          [marker!.toClassId]).single;

      // 1. 切换（全部官方包）。
      out['switch1'] = await runSwitch();
      final obligation = db.select("SELECT * FROM salary_obligations WHERE student_id = ? AND status = 'active'", [target['id']]).firstOrNull;
      expect(obligation, isNotNull, reason: '迁移种子应在服务器生成待兑现的权益');
      final obligationId = obligation!['id'] as String;

      // 2. 目标学生的下一节正式课兑现奖励（官方包 next_regular）。
      final repo = AgendaRepository(db);
      final nowIso = DateTime.now().toUtc().toIso8601String();
      final lesson = withSalaryConsistency(
          repo,
          nowIso,
          () => repo.upsertSession(
              classId: target['id'] as String,
              scheduledAt: '2026-11-06T06:00:00.000Z',
              actualStart: '2026-11-06T06:00:00.000Z',
              status: TutoringSessionStatus.completed,
              durationMinutes: 60,
              lessonType: LessonType.regular,
              completionSnapshot: jsonEncode({'gradeLevel': target['grade_level']}),
              nowIso: nowIso));
      await push();
      final redemptionSource = '$obligationId@lesson:${lesson.id}';
      Map<String, Object?>? entry() => RulesFramework(db)
          .activeEntries()
          .values
          .where((e) => e['source_type'] == 'obligation' && e['source_id'] == redemptionSource)
          .firstOrNull;
      final before = RulesFramework(db).redemptionSalaries().singleWhere((r) => r.sourceId == redemptionSource);
      expect([before.settlement, before.status, before.settleable], ['per_lesson', 'confirmed', isTrue], reason: '官方包声明兑现可单独结算');
      final redeemedFen = entry()!['amount_fen'] as int;

      // 3. 像单节课一样单独结算这笔兑现（服务器复算后标为已结算）。
      out['settle'] = await RulesSettlementClient(client).settleRedemption(redemptionSource);
      await pull();
      final settled = RulesFramework(db).redemptionSalaries().singleWhere((r) => r.sourceId == redemptionSource);
      expect([settled.status, settled.settleable, entry()!['status']], ['settled', isFalse, 'settled']);
      final trial = marker.trialSessionId;
      String trialNotes() => db.select('SELECT notes FROM tutoring_sessions WHERE id = ?', [trial]).single['notes'] as String;
      List<List<Object?>> events() => [
            for (final r in db.select('SELECT id, event_type, reason FROM salary_obligation_events WHERE obligation_id = ? ORDER BY id', [obligationId]))
              [(r['id'] as String).replaceFirst(obligationId, '<obligation>'), r['event_type'], r['reason']]
          ];
      List<String> rewardLessons() => [
            for (final r in db.select(
                'SELECT s.scheduled_at, r.calculated_amount, r.is_settled FROM tutoring_sessions s JOIN salary_records r ON r.session_id = s.id '
                "WHERE s.class_id = ? AND s.notes LIKE '试听转化奖励｜%' AND s.scheduled_at >= '2026-11-01'",
                [target['id']]))
              '${r['scheduled_at']} ¥${r['calculated_amount']} settled=${r['is_settled']}'
          ];
      final rewardBefore = rewardLessons();
      out['afterSettle'] = {'redemptionFen': redeemedFen, 'events': events(), 'trialNotesGranted': trialNotes().contains('奖励已发')};

      // 4. 部分回退：保留这笔已结算的兑现。
      final rb1 = await runRollback(RollbackChoice.keep);
      expect(rb1.items.map((i) => '${i.kind}:${i.sourceId}'), contains('obligation:$redemptionSource'));
      out['rollback1'] = {
        'items': [for (final i in rb1.items) '${i.kind}:${i.choice.name}:new=${migrationYuan(i.newFen)}:legacy=${migrationYuan(i.legacyFen)}'],
        'receipt': rb1.receipt['rollback'],
        'reportResult': rb1.report['result'],
        'events': events(),
        'trialNotesGranted': trialNotes().contains('奖励已发'),
        'rewardLessons': rewardLessons(),
        'kept': {for (final e in RulesFramework.keptRedemptions(db).entries) e.key.replaceFirst(obligationId, '<obligation>'): e.value.fen},
        'states': {for (final r in db.select('SELECT scope_type, scope_id, status FROM rule_migration_state ORDER BY 1, 2')) '${r['scope_type']}:${r['scope_id']}': r['status']},
      };
      expect(rb1.report['result'], 'partial_rollback');
      expect(events().where((e) => e[1] == 'revoked' || e[1] == 'cancelled'), isEmpty);
      expect(events().where((e) => (e[0] as String).endsWith(':rollback:${rb1.op}')).single[1], 'retained');
      expect(trialNotes(), contains('奖励已发'), reason: '旧算法不再发这笔奖励');
      expect(rewardLessons(), rewardBefore, reason: '保留原账时旧算法不另记奖励课');
      expect(RulesFramework.keptRedemptions(db)[redemptionSource]?.fen, redeemedFen);
      expect(entry()?['status'], 'settled', reason: '保留项原账不变');

      // 5. 再次切换：保留的兑现照常由规则重放，原账不变，不形成调整建议。
      out['switch2'] = await runSwitch();
      final replayed = RulesFramework(db).redemptionSalaries().singleWhere((r) => r.sourceId == redemptionSource);
      final openSuggestions = db.select("SELECT source_type, source_id FROM salary_adjustment_suggestions WHERE status = 'open'").map((r) => r.values).toList();
      out['afterSwitch2'] = {
        'redemption': [replayed.status, replayed.displayFen],
        'openSuggestions': openSuggestions,
        'obligation': db.select('SELECT status, remaining FROM salary_obligations WHERE id = ?', [obligationId]).single.values,
        'previewHash': RulesFramework(db).preview().resultHash,
      };
      expect([replayed.status, replayed.displayFen], ['settled', redeemedFen]);
      expect(openSuggestions, isEmpty);
      expect(RulesFramework(db).preview().resultHash, (out['switch2'] as Map)['serverHash'], reason: '本机预览与服务器确认的结果哈希相同');

      // 6. 再次回退并改回旧算法：追加冲销；旧算法在触发课次另记奖励课并标为已结算。
      final rb2 = await runRollback(RollbackChoice.revert);
      final item = rb2.items.singleWhere((i) => i.kind == 'obligation');
      out['rollback2'] = {
        'items': [for (final i in rb2.items) '${i.kind}:${i.choice.name}:new=${migrationYuan(i.newFen)}:legacy=${migrationYuan(i.legacyFen)}'],
        'receipt': rb2.receipt['rollback'],
        'reportResult': rb2.report['result'],
        'events': events(),
        'rewardLessons': rewardLessons(),
        'redemptionActive': entry() != null,
        'reversals': [
          for (final r in db.select("SELECT amount_fen, reason FROM salary_ledger_entries WHERE source_id = ? AND entry_kind = 'reversal'", [redemptionSource]))
            r.values
        ],
        'states': {for (final r in db.select('SELECT scope_type, scope_id, status FROM rule_migration_state ORDER BY 1, 2')) '${r['scope_type']}:${r['scope_id']}': r['status']},
      };
      expect(rb2.report['result'], 'rolled_back');
      expect(item.legacyFen, greaterThan(0));
      expect(entry(), isNull, reason: '改回时原兑现追加等额冲销');
      expect(events().where((e) => (e[0] as String).endsWith(':rollback:${rb2.op}')).single[1], 'reversed');
      expect(events().where((e) => e[1] == 'revoked' || e[1] == 'cancelled'), isEmpty);
      expect(rewardLessons().length, rewardBefore.length + 1);
      expect(rewardLessons().last, endsWith('settled=1'), reason: '改回的已结算兑现，旧算法奖励课同样标为已结算');
      expect(RulesFramework.keptRedemptions(db), isEmpty);

      // 7. 改回后再次切换：奖励已交给旧算法奖励课，规则只按单节课给那节奖励课计价一次；
      //    权益与事件保持原状（不取消、不撤销、不再兑现），没有调整建议。
      final rewardId = db
          .select("SELECT id FROM tutoring_sessions WHERE class_id = ? AND notes LIKE '试听转化奖励｜%' AND scheduled_at >= '2026-11-01'", [target['id']])
          .single['id'] as String;
      final eventsBeforeSwitch3 = events();
      out['switch3'] = await runSwitch();
      Map<String, Object?>? sessionEntry(String id) => RulesFramework(db)
          .activeEntries()
          .values
          .where((e) => e['source_type'] == 'session' && e['source_id'] == id)
          .firstOrNull;
      final conversion3 = (jsonDecode(db.select('SELECT completion_snapshot FROM tutoring_sessions WHERE id = ?', [trial]).single['completion_snapshot']
          as String) as Map)['conversion'] as Map;
      final suggestions3 = db.select("SELECT source_type, source_id FROM salary_adjustment_suggestions WHERE status = 'open'").map((r) => r.values).toList();
      out['afterSwitch3'] = {
        'handover': conversion3['legacyRewardSessionId'] == rewardId,
        'rewardLessonEntry': [sessionEntry(rewardId)?['line_id'], sessionEntry(rewardId)?['amount_fen'], sessionEntry(rewardId)?['status']],
        'redemptionActive': entry() != null,
        'redemptionRows': RulesFramework(db).redemptionSalaries().where((r) => r.sourceId.startsWith(obligationId)).length,
        'obligation': db.select('SELECT status, remaining FROM salary_obligations WHERE id = ?', [obligationId]).single.values,
        'events': events(),
        'openSuggestions': suggestions3,
        'previewHash': RulesFramework(db).preview().resultHash,
      };
      expect(conversion3['legacyRewardSessionId'], rewardId, reason: '再次切换保留交接');
      expect([sessionEntry(rewardId)?['line_id'], sessionEntry(rewardId)?['amount_fen'], sessionEntry(rewardId)?['status']],
          ['conversion_reward', redeemedFen, 'settled'], reason: '旧算法奖励课按单节课计价一次，沿用已结算');
      expect(entry(), isNull, reason: '原兑现不再入账');
      expect(RulesFramework(db).redemptionSalaries().where((r) => r.sourceId.startsWith(obligationId)), isEmpty);
      expect(db.select('SELECT status FROM salary_obligations WHERE id = ?', [obligationId]).single['status'], 'fulfilled');
      expect(events(), eventsBeforeSwitch3, reason: '权益事件不变：不取消、不撤销');
      expect(suggestions3, isEmpty);
      expect(RulesFramework(db).preview().resultHash, (out['switch3'] as Map)['serverHash']);
      // ignore: avoid_print
      print('ROLLBACK_OBLIGATION_E2E_RESULT ${const JsonEncoder.withIndent('  ').convert(out)}');
    } finally {
      officialRuleCache = null;
      rulesFrameworkProbe = null;
      a?.dispose();
      root.deleteSync(recursive: true);
    }
  },
      timeout: const Timeout(Duration(minutes: 10)),
      skip: config == null || source == null
          ? 'Set TTM_MIGRATION_E2E_CONFIG and TTM_MIGRATION_E2E_DB (a copy of an account data.db)'
          : false);
}
