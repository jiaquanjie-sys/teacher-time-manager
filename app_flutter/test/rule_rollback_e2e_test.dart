import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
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
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';
import 'package:teacher_time_manager/domain/salary_framework/student_reclassification.dart';
import 'package:teacher_time_manager/domain/services/data_pack_service.dart';
import 'package:teacher_time_manager/domain/services/record_sync_store.dart';
import 'package:teacher_time_manager/domain/services/rule_package_signature.dart';
import 'package:teacher_time_manager/domain/services/session_salary_sync.dart';
import 'package:teacher_time_manager/domain/services/update_version.dart';

/// 回退与兼容期端到端演练（任务 12）：实库副本 + 本机真实服务器（server/tool/rule-migration-e2e-server.mjs，临时数据目录、测试签名密钥）。
/// 切换 → 规则模式记课 → 结算一节 → 回退（改回旧算法）→ 回退期间按旧算法记课 → 再次切换 → 再结算一节 →
/// 第二台电脑（另一份实库副本，只从服务器取资料）用服务器快照回退（保持原账，部分回退）→ 服务器时钟拨到兼容期结束后强制切换（D24）。
/// 需要 TTM_MIGRATION_E2E_CONFIG 与 TTM_MIGRATION_E2E_DB（实库副本）。默认跳过；临时副本在结束时删除。
void main() {
  final config = Platform.environment['TTM_MIGRATION_E2E_CONFIG'];
  final source = Platform.environment['TTM_MIGRATION_E2E_DB'];

  test('rehearsal: switch, rules lessons, settle, rollback (revert), re-switch, cross-device partial rollback, forced switch', () async {
    final e2e = jsonDecode(File(config!).readAsStringSync()) as Map;
    final root = Directory.systemTemp.createTempSync('ttm-rollback-e2e-');
    final out = <String, Object?>{};
    final opened = <Database>[];
    final migrations = await FilesystemMigrationSource(findRepoRoot()!).loadAll();
    Database openCopy(String name) {
      final path = p.join(root.path, name, 'data.db');
      Directory(p.dirname(path)).createSync(recursive: true);
      File(source!).copySync(path);
      final db = sqlite3.open(path)..execute('PRAGMA foreign_keys=ON');
      opened.add(db);
      const MigrationRunner().run(db, migrations);
      for (final sql in [
        'UPDATE sync_meta SET generation=NULL,cursor=0 WHERE id=1',
        'DELETE FROM sync_base', 'DELETE FROM sync_journal', 'DELETE FROM sync_pending', 'DELETE FROM sync_conflicts',
      ]) {
        try {
          db.execute(sql);
        } on SqliteException {/* 副本可能从未启用逐条同步 */}
      }
      return db;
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
    StudentReclassificationService.studentMoveEventsDeclared = () => true;
    String zoneDate(Object? utc) => salaryLocalParts(normalizeSalaryUtc(utc)!, 'Asia/Shanghai').date;

    try {
      // 设备 A：实库副本整包上云并建立逐条同步；对照库：同一副本只按旧算法记课。
      final a = openCopy('device-a');
      final control = openCopy('control');
      final packFile = p.join(root.path, 'pack.json');
      DataPackService(a, dataDir: p.join(root.path, 'device-a'))
          .exportToPath(packFile, const DataPackExportOptions(includeNotifications: true, includeSkinFiles: false));
      await client.request('PUT', '/v1/snapshot', {'revision': 0, 'pack': jsonDecode(File(packFile).readAsStringSync())});
      File(packFile).deleteSync();
      Future<({RecordSyncStore store, File columns})> connect(Database db, String dir, {required bool localClean}) async {
        final revision = (await client.request('GET', '/v1/snapshot'))['revision'] as int;
        final boot = await client.request('POST', '/v2/sync/bootstrap', {'revision': revision, 'baseRevision': revision});
        final store = RecordSyncStore(db)
          ..install(Map<String, dynamic>.from(boot['keys'] as Map), serverColumns: Map<String, dynamic>.from(boot['columns'] as Map));
        store.reconcileBootstrap(boot, localClean: localClean);
        final columns = File(p.join(root.path, dir, 'record-sync-columns.json'))
          ..writeAsStringSync(jsonEncode({'schema': boot['schema'], 'columns': boot['columns']}));
        return (store: store, columns: columns);
      }

      final devA = await connect(a, 'device-a', localClean: true);
      Future<void> pull(RecordSyncStore store) async {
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

      Future<void> push(RecordSyncStore store) async {
        for (var body = store.prepare(); body != null; body = store.prepare()) {
          final response = await client.request('POST', '/v2/sync/push', body);
          store.accept(response);
          if (response['conflicts'] != null) fail('push conflict: ${response['conflicts']}');
        }
        await pull(store);
      }

      Future<Map<String, Object?>> report(Map<String, Object?> body) async {
        final uploaded = await api.report(body.cast<String, dynamic>());
        final names = [for (final r in a.select('SELECT name FROM tutoring_classes')) r['name'] as String].where((n) => n.trim().length >= 2);
        expect(names.where(jsonEncode(body).contains), isEmpty, reason: '报告不能含学生姓名');
        return {'id': uploaded['id'], 'result': body['result']};
      }

      Map<String, Object?> ledgerSummary(Database db) {
        final rules = RulesFramework(db);
        final ledger = rules.ledger();
        final active = rules.activeEntries();
        int sum(Iterable<Map<String, Object?>> rows) => rows.fold<int>(0, (n, e) => n + (e['amount_fen'] as int));
        return {
          'entries': ledger.length,
          'activeSessionYuan': migrationYuan(sum(active.values.where((e) => e['source_type'] == 'session'))),
          'activeSessions': active.values.where((e) => e['source_type'] == 'session').length,
          'settledActive': active.values.where((e) => e['status'] == 'settled').map((e) => e['source_id']).toList(),
          'rollbackAdjustments': [
            for (final e in ledger)
              if (e['source_type'] == 'migration') [e['entry_kind'], e['amount_fen'], e['reason']]
          ],
          'rollbackReversals': ledger.where((e) => e['entry_kind'] == 'reversal' && e['reason'] == '回退到旧算法').length,
          'openSuggestions': db.select("SELECT count(*) n FROM salary_adjustment_suggestions WHERE status = 'open'").single['n'],
        };
      }

      Map<String, String> states(Database db) => {
            for (final r in db.select('SELECT scope_type, scope_id, status, effective_path, effective_from FROM rule_migration_state ORDER BY scope_type, scope_id'))
              '${r['scope_type']}:${r['scope_id']}': '${r['status']}/${r['effective_path']}/${r['effective_from']}'
          };

      /// 生效日起每节已完成课的旧算法金额，按「学生 | 时间」对照（两个库的课次 ID 不同）。
      Map<String, int> legacyFrom(Database db, String from) => {
            for (final r in db.select(
                'SELECT s.class_id, s.actual_start, s.scheduled_at, COALESCE(r.adjusted_amount, r.calculated_amount) AS amount '
                "FROM tutoring_sessions s JOIN salary_records r ON r.session_id = s.id WHERE s.status = 'completed'"))
              if (zoneDate(r['actual_start'] ?? r['scheduled_at']).compareTo(from) >= 0)
                '${r['class_id']}|${r['actual_start'] ?? r['scheduled_at']}': ((r['amount'] as num) * 100).round()
          };

      /// 迁移助手的同一套服务：开始操作、加密快照上传、去向、归属、议价学生归类、副本试算、提交并应用回执。
      Future<Map<String, Object?>> runSwitch(Database db, RecordSyncStore store, File columns, String dir, {String? forcedFrom}) async {
        final need = await RuleMigrationNeed.evaluate(db: db, declaredColumns: columns, api: api);
        final status = (await api.status())!;
        final kind = forcedFrom != null ? 'forced_switch' : 'switch';
        final begun = await api.begin(idempotencyKey: randomMigrationToken(), stateVersion: status['stateVersion'] as int, device: dir, kind: kind);
        final operationId = (begun['operation'] as Map)['operationId'] as String;
        final copy = RuleMigrationService.createCopy(db, p.join(root.path, dir));
        try {
          final service = RuleMigrationService(
              real: db,
              copy: copy.db,
              pristine: copy.pristine,
              ensureOfficial: (id, v) async => (await OfficialRuleSync(db, cache, OfficialCatalogClient(client)).ensure(id, v)).content);
          final key = MigrationSnapshotCipher.newKey();
          await api.uploadBackup(
              operationId: operationId,
              keyId: MigrationSnapshotCipher.keyId(key),
              sealed: MigrationSnapshotCipher.seal(key, service.buildSnapshot(operationId: operationId)));
          final plans = service.analyze(forcedFrom: forcedFrom);
          final students = service.attributionCandidates(plans);
          for (final s in students) {
            s.confirmed = true;
          }
          final applied = await service.applyToCopy(
              plans: plans,
              students: students,
              operationId: operationId,
              extraDetails: {'snapshot': {'keyId': MigrationSnapshotCipher.keyId(key), 'key': base64Encode(key)}});
          final reclass = StudentReclassificationService(copy.db);
          for (final pl in plans.where((x) => x.switching && x.needsReclassification.isNotEmpty)) {
            final target = plans.firstWhere((x) => x.switching && x.id != pl.id && x.packageId!.startsWith('official.grade-hourly'));
            reclass.apply(reclass.plan(
                studentIds: [for (final r in pl.needsReclassification) r['studentId'] as String],
                targetInstitutionId: target.id,
                effectiveFrom: pl.effectiveFrom));
          }
          final comparison = service.compare(plans, applied);
          final receipt = await api.commit({'operationId': operationId, 'generation': store.generation, 'records': service.commitRecords(store)});
          store.accept({'generation': receipt['generation'], 'operationId': receipt['operationId'], 'records': receipt['records']});
          await pull(store);
          // 与迁移助手相同：旧代码已结算、新旧金额相同的课在新账本上同样标为已结算。
          for (final id in comparison.settledCarry) {
            await api.settleSession(id);
          }
          if (comparison.settledCarry.isNotEmpty) await pull(store);
          final uploaded = await report(RuleMigrationService.buildReport(
              reportId: 'rep-${randomMigrationToken(12)}',
              operationId: operationId,
              result: comparison.consistent ? 'consistent' : 'switched',
              choice: forcedFrom != null ? 'forced_switch' : 'switch',
              plans: plans,
              comparison: comparison,
              applied: applied,
              students: students,
              full: !comparison.consistent));
          return {
            'operationId': operationId,
            'needReason': need.reason,
            'plans': [for (final pl in plans) [pl.id, pl.effectivePath, pl.effectiveFrom, pl.previousStatus, pl.switching]],
            'lessons': comparison.lessonCount,
            'oldYuan': migrationYuan(comparison.oldTotalFen),
            'newYuan': migrationYuan(comparison.newTotalFen),
            'newSessionFen': comparison.totals.values.fold<int>(0, (n, t) => n + t.newFen),
            'diff': {for (final c in MigrationDiffCategory.values) c.name: comparison.count(c)},
            'items': [for (final i in comparison.items) i.toJson()],
            'settledCarried': comparison.settledCarry.length,
            'ledgerAdjustmentsInReceipt': [
              for (final r in receipt['records'] as List)
                if (r['table'] == 'salary_ledger_entries') [r['row']['entry_kind'], r['row']['reason']]
            ],
            'report': uploaded,
          };
        } finally {
          copy.db.dispose();
          copy.pristine.dispose();
        }
      }

      /// 回退到旧算法：服务器快照解密 → 副本恢复与旧代码重算 → 服务器原子确认（含 D18 冲销与调整）→ 应用回执 → 重放不重复记账。
      Future<Map<String, Object?>> runRollback(Database db, RecordSyncStore store, String dir, RollbackChoice choice) async {
        final status = (await api.status())!;
        final begun = await api.begin(idempotencyKey: randomMigrationToken(), stateVersion: status['stateVersion'] as int, device: dir, kind: 'rollback');
        final operationId = (begun['operation'] as Map)['operationId'] as String;
        final scope = RuleRollbackService.scope(db);
        final closure = scope.closeOver({for (final i in scope.institutions) i.id});
        expect(closure.blocked, isNull);
        final snapshots = await RuleRollbackService.fetchSnapshots(db, api, {for (final id in closure.institutions) scope.byId(id)!.switchOperationId});
        final copy = RuleMigrationService.createCopy(db, p.join(root.path, dir));
        try {
          final service = RuleRollbackService(real: db, copy: copy.db, pristine: copy.pristine, snapshots: snapshots);
          final items = service.frozenItems(closure.institutions, closure.groups);
          for (final i in items) {
            i.choice = choice;
          }
          final result = service.applyToCopy(institutions: closure.institutions, groups: closure.groups, items: items, operationId: operationId);
          service.finalize(result, operationId);
          final body = {
            'operationId': operationId,
            'generation': store.generation,
            'records': service.commitRecords(store),
            'rollback': RuleRollbackService.rollbackSpec(result),
          };
          final receipt = await api.commit(body);
          store.accept({'generation': receipt['generation'], 'operationId': receipt['operationId'], 'records': receipt['records']});
          await pull(store);
          final entries = db.select('SELECT count(*) n FROM salary_ledger_entries').single['n'];
          final replay = await api.commit(body);
          await pull(store);
          expect([replay['replayed'], db.select('SELECT count(*) n FROM salary_ledger_entries').single['n']], [true, entries],
              reason: '重复提交返回同一回执，不重复记账');
          final reportBody = RuleRollbackService.buildReport(
              reportId: 'rep-${randomMigrationToken(12)}', operationId: operationId, result: result, scope: scope);
          final keptInReport = [for (final k in (reportBody['details'] as Map)['kept'] as List) (k as Map)['sourceId']];
          expect(keptInReport, [for (final i in items) if (i.choice == RollbackChoice.keep) i.sourceId], reason: '回退报告列出全部保留项');
          expect(reportBody['result'], keptInReport.isEmpty ? 'rolled_back' : 'partial_rollback');
          final uploaded = await report(reportBody);
          return {
            'operationId': operationId,
            'snapshots': snapshots.length,
            'institutions': [...closure.institutions]..sort(),
            'rulesOnly': [for (final r in scope.rulesOnly) r.id],
            'items': [for (final i in items) i.toJson()],
            'checks': result.checks.length,
            'legacyYuan': migrationYuan(result.legacyFen),
            'mismatches': [for (final m in result.mismatches) m.toJson()],
            'addedAfterSwitch': result.addedAfterSwitch,
            'restoredSessions': result.restoredSessions,
            'reversedEvents': result.reversedEvents,
            'stopEvents': result.stopEvents,
            'legacyV0Invalidated': result.legacyV0Invalidated,
            'markersRestored': result.markersRestored,
            'warnings': result.warnings,
            'receiptRollback': receipt['rollback'],
            'replayed': replay['replayed'],
            'keptInReport': keptInReport,
            'report': uploaded,
          };
        } finally {
          copy.db.dispose();
          copy.pristine.dispose();
        }
      }

      // 记课用的学生：切换机构中的两名普通学生（不是待发转化奖励的目标，避免旧代码补发奖励课干扰对照）。
      final pendingTargets = {for (final m in legacyConversionMarkers(a)) if (m.pending) m.toClassId};
      final picks = <Map<String, Object?>>[];
      for (final r in a.select("SELECT id, grade_level, COALESCE(NULLIF(institution_id, ''), 'inst-default') AS inst FROM tutoring_classes "
          "WHERE subject <> '试听' AND custom_hourly_rate IS NULL AND institution_id IS NOT NULL ORDER BY created_at, id")) {
        if (pendingTargets.contains(r['id']) || picks.any((x) => x['inst'] == r['inst'])) continue;
        picks.add(Map<String, Object?>.of(r));
      }
      void record(Database db, Map<String, Object?> student, String utc, int minutes) {
        final repo = AgendaRepository(db);
        final session = withSalaryConsistency(
            repo,
            DateTime.now().toUtc().toIso8601String(),
            () => repo.upsertSession(
                classId: student['id'] as String,
                scheduledAt: utc,
                actualStart: utc,
                status: TutoringSessionStatus.completed,
                durationMinutes: minutes,
                lessonType: LessonType.regular,
                completionSnapshot: jsonEncode({'gradeLevel': student['grade_level']}),
                nowIso: DateTime.now().toUtc().toIso8601String()));
        syncSessionSalaryRecord(
            repo: repo, session: session, tutoringClass: repo.classById(student['id'] as String)!, nowIso: DateTime.now().toUtc().toIso8601String());
      }

      // 1. 切换。
      out['switch1'] = await runSwitch(a, devA.store, devA.columns, 'device-a');
      expect((out['switch1'] as Map)['diff'], {'must': 0, 'intended': 0, 'defect': 0});
      // 2. 规则模式记课（对照库按旧算法记同样的课）。
      final rulesLessons = [('2026-11-05T06:00:00.000Z', 60), ('2026-11-06T06:00:00.000Z', 90)];
      for (final s in picks) {
        for (final (utc, minutes) in rulesLessons) {
          record(a, s, utc, minutes);
          record(control, s, utc, minutes);
        }
      }
      expect(a.select("SELECT count(*) n FROM salary_records r JOIN tutoring_sessions s ON s.id = r.session_id WHERE s.actual_start = '2026-11-05T06:00:00.000Z'")
          .single['n'], 0, reason: '规则模式记课不写旧薪资记录');
      await push(devA.store);
      out['afterRulesLessons'] = ledgerSummary(a);
      // 3. 结算一节（服务器权威确认）。
      final settleId = RulesFramework(a).activeEntries().values.firstWhere((e) => e['source_type'] == 'session')['source_id'] as String;
      await api.settleSession(settleId);
      await pull(devA.store);
      out['settled1'] = {'sessionId': settleId, 'ledger': ledgerSummary(a)};

      // 4. 回退（D18 改回旧算法）。
      out['rollback1'] = await runRollback(a, devA.store, 'device-a', RollbackChoice.revert);
      final legacyA = legacyFrom(a, initialMigrationEffectiveDate), legacyControl = legacyFrom(control, initialMigrationEffectiveDate);
      int total(Map<String, int> m) => m.values.fold(0, (n, v) => n + v);
      out['afterRollback1'] = {
        'states': states(a),
        'calcModes': [for (final r in a.select('SELECT id, calc_mode FROM salary_institutions ORDER BY id')) '${r['id']}:${r['calc_mode']}'],
        'ledger': ledgerSummary(a),
        'legacyFrom20261101': {'lessons': legacyA.length, 'yuan': migrationYuan(total(legacyA))},
        'controlLegacyFrom20261101': {'lessons': legacyControl.length, 'yuan': migrationYuan(total(legacyControl))},
        'legacyRecordsAll': a.select('SELECT count(*) n, ROUND(SUM(COALESCE(adjusted_amount, calculated_amount)), 2) s FROM salary_records').single.values,
      };
      expect(legacyA, legacyControl, reason: '完全回退后生效日起的金额与旧算法一致');
      expect(RulesScope.of(a).isEmpty, isTrue);

      // 5. 回退期间按旧算法记一节课，6. 再次切换。
      record(a, picks.first, '2026-11-07T06:00:00.000Z', 60);
      record(control, picks.first, '2026-11-07T06:00:00.000Z', 60);
      await push(devA.store);
      out['switch2'] = await runSwitch(a, devA.store, devA.columns, 'device-a');
      final s2 = out['switch2'] as Map;
      expect((s2['plans'] as List).every((x) => (x as List)[2] == initialMigrationEffectiveDate), isTrue, reason: '再次切换沿用原生效日');
      expect(s2['diff'], {'must': 0, 'intended': 0, 'defect': 0});
      final rollbackLesson = a
          .select("SELECT id FROM tutoring_sessions WHERE class_id = ? AND actual_start = '2026-11-07T06:00:00.000Z'", [picks.first['id']])
          .single['id'];
      out['afterSwitch2'] = {
        'states': states(a),
        'ledger': ledgerSummary(a),
        'rollbackPeriodLessonPriced': RulesFramework(a).activeEntries().values.any((e) => e['source_id'] == rollbackLesson),
      };
      expect(ledgerSummary(a)['activeSessionYuan'], migrationYuan(s2['newSessionFen'] as int), reason: '服务器账本与再次切换的试算一致');
      // 7. 再结算一节。
      final settle2 = RulesFramework(a).activeEntries().values.firstWhere((e) => e['source_type'] == 'session' && e['status'] != 'settled')['source_id'] as String;
      await api.settleSession(settle2);
      await pull(devA.store);

      // 8. 第二台电脑：另一份实库副本，资料全部取自服务器；用服务器保存的迁移前快照回退，选择保持原账（部分回退）。
      final b = openCopy('device-b');
      final devB = await connect(b, 'device-b', localClean: true);
      expect(b.select("SELECT count(*) n FROM salary_institutions WHERE calc_mode = 'rules'").single['n'], greaterThan(0), reason: '第二台电脑拉到已切换的状态');
      out['rollback2DeviceB'] = await runRollback(b, devB.store, 'device-b', RollbackChoice.keep);
      final kept = RulesFramework.keptSessionAmounts(b);
      final legacyB = legacyFrom(b, initialMigrationEffectiveDate);
      final keptKeys = {
        for (final id in kept.keys)
          for (final r in b.select('SELECT class_id, actual_start FROM tutoring_sessions WHERE id = ?', [id])) '${r['class_id']}|${r['actual_start']}'
      };
      final legacyControl2 = legacyFrom(control, initialMigrationEffectiveDate);
      out['afterRollback2'] = {
        'states': states(b),
        'ledger': ledgerSummary(b),
        'kept': {for (final e in kept.entries) e.key: migrationYuan(e.value)},
        'legacyFrom20261101': {'lessons': legacyB.length, 'yuan': migrationYuan(total(legacyB))},
        'controlLegacyFrom20261101': {'lessons': legacyControl2.length, 'yuan': migrationYuan(total(legacyControl2))},
        'labels': institutionMigrationLabels(b),
      };
      expect(kept.keys, contains(settle2), reason: '保留项是第二次结算的那节');
      expect({for (final e in legacyB.entries) if (!keptKeys.contains(e.key)) e.key: e.value},
          {for (final e in legacyControl2.entries) if (!keptKeys.contains(e.key)) e.key: e.value},
          reason: '保留项以外的金额与旧算法一致');
      expect(states(b)['account:'], startsWith('partial_rollback'));
      await pull(devA.store);
      expect(states(a)['account:'], startsWith('partial_rollback'), reason: '设备 A 拉到部分回退结果');

      // 9. 兼容期结束：服务器时钟拨到结束日之后，回退入口关闭，强制切换从当月 1 日起（D24）。
      final control2 = File(p.join(e2e['control'] as String, 'control.json'));
      control2.writeAsStringSync(jsonEncode({'now': '2027-02-10T04:00:00.000Z', 'compatibilityEndsOn': '2027-01-31'}));
      final done = File(p.join(e2e['control'] as String, 'control.done.json'));
      for (var i = 0; i < 100 && control2.existsSync(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(jsonDecode(done.readAsStringSync())['error'], isNull);
      final login = e2e['login'] as Map;
      client.token = (await client.request('POST', '/v1/login', {'phone': login['phone'], 'password': login['password']}))['token'] as String;
      final status = (await api.status())!;
      out['compatibility'] = status['compatibility'];
      expect([status['compatibility']['ended'], status['compatibility']['forcedEffectiveFrom']], [true, '2027-02-01']);
      try {
        await api.begin(idempotencyKey: randomMigrationToken(), stateVersion: status['stateVersion'] as int, device: 'device-b', kind: 'rollback');
        fail('rollback must be closed after the compatibility end');
      } on CloudFailure catch (e) {
        out['rollbackAfterEnd'] = {'status': e.status, 'message': e.message};
        expect(e.status, 409);
      }
      final need = await RuleMigrationNeed.evaluate(db: b, declaredColumns: devB.columns, api: api);
      expect([need.needed, need.forcedFrom], [true, '2027-02-01']);
      legacyCompatibilityEnded = () => need.compatibilityEnded;
      final legacyStudent = b.select("SELECT c.id FROM tutoring_classes c JOIN salary_institutions i ON i.id = c.institution_id WHERE i.calc_mode = 'legacy' LIMIT 1")
          .single['id'] as String;
      Object? blocked;
      try {
        AgendaRepository(b).upsertSession(
            classId: legacyStudent,
            scheduledAt: '2027-02-10T02:00:00.000Z',
            actualStart: '2027-02-10T02:00:00.000Z',
            status: TutoringSessionStatus.completed,
            durationMinutes: 60,
            lessonType: LessonType.regular,
            nowIso: DateTime.now().toUtc().toIso8601String());
      } on AppException catch (e) {
        blocked = e.message;
      }
      out['legacyRecordingAfterEnd'] = blocked;
      expect(blocked, isNotNull, reason: '兼容期结束后旧算法机构只能查看、不能记课');
      out['forcedSwitch'] = await runSwitch(b, devB.store, devB.columns, 'device-b', forcedFrom: need.forcedFrom);
      final forcedEvents = b
          .select("SELECT DISTINCT e.effective_from FROM institution_rule_effective_events e WHERE e.stage = 'session' AND e.kind = 'apply' "
              'AND NOT EXISTS (SELECT 1 FROM institution_rule_effective_events x WHERE x.supersedes_event_id = e.id)')
          .map((r) => r['effective_from'])
          .toList();
      out['afterForced'] = {'states': states(b), 'ledger': ledgerSummary(b), 'validSessionApplyEvents': forcedEvents};
      expect(forcedEvents, ['2027-02-01'],
          reason: '强制切换从当月 1 日生效，不追溯到 2026-11-01：${jsonEncode([
                for (final r in b.select("SELECT e.institution_id, e.stage, e.kind, e.effective_from, e.reason FROM institution_rule_effective_events e "
                    'WHERE NOT EXISTS (SELECT 1 FROM institution_rule_effective_events x WHERE x.supersedes_event_id = e.id) ORDER BY 1, 2'))
                  r.values
              ])} ${jsonEncode(states(b))}');
      expect((ledgerSummary(b)['openSuggestions']), 0);
      // 强制切换后同一学生按规则可以记课。
      AgendaRepository(b).upsertSession(
          classId: legacyStudent,
          scheduledAt: '2027-02-10T02:00:00.000Z',
          actualStart: '2027-02-10T02:00:00.000Z',
          status: TutoringSessionStatus.completed,
          durationMinutes: 60,
          lessonType: LessonType.regular,
          completionSnapshot: '{"gradeLevel":"senior_1"}',
          nowIso: DateTime.now().toUtc().toIso8601String());
      out['recordingAfterForced'] = 'ok';
      // ignore: avoid_print
      print('ROLLBACK_E2E_RESULT ${const JsonEncoder.withIndent('  ').convert(out)}');
    } finally {
      officialRuleCache = null;
      rulesFrameworkProbe = null;
      legacyCompatibilityEnded = null;
      StudentReclassificationService.studentMoveEventsDeclared = () => false;
      for (final db in opened) {
        db.dispose();
      }
      root.deleteSync(recursive: true);
    }
  },
      timeout: const Timeout(Duration(minutes: 15)),
      skip: config == null || source == null
          ? 'Set TTM_MIGRATION_E2E_CONFIG and TTM_MIGRATION_E2E_DB (a copy of an account data.db)'
          : false);
}
