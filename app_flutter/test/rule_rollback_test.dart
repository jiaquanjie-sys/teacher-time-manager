import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/salary_framework/official_rule_cache.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_migration.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_migration_api.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_rollback.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';
import 'package:teacher_time_manager/domain/services/record_sync_store.dart';
import 'package:teacher_time_manager/domain/services/session_salary_sync.dart';
import 'package:teacher_time_manager/domain/services/trial_helpers.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';

import 'support/official_rule_fixture.dart';

/// 回退、部分回退与旧算法兼容期（任务 12）：副本上按迁移前快照恢复、旧代码重算并与迁移备份核对，
/// D18 的两种选择，状态不把部分回退称为完全回退，再次切换沿用原生效日，兼容期结束后旧算法机构不能记课。
void main() {
  late Database real;
  late Directory temp;
  late OfficialRulePackCache cache;
  late AgendaRepository repo;
  late TutoringService tutoring;
  final now = DateTime.utc(2026, 11, 6, 4);
  final clock = FixedAppClock(now);

  setUp(() async {
    real = sqlite3.openInMemory();
    const MigrationRunner().run(real, await FilesystemMigrationSource(findRepoRoot()!).loadAll());
    temp = Directory.systemTemp.createTempSync('ttm-rule-rollback-');
    final signer = TestRuleSigner();
    cache = OfficialRulePackCache(Directory(p.join(temp.path, 'rule-packs', 'official')), trustedKeys: [signer.trusted]);
    for (final id in ['official.wenxiaoxing-parttime', 'official.grade-hourly', 'official.grade-hourly-overtime', 'official.ruixue']) {
      cache.store(officialRelease(signer, officialPackText(id), institution: 'generic'));
    }
    officialRuleCache = cache;
    rulesFrameworkProbe = () => true;
    repo = AgendaRepository(real);
    tutoring = TutoringService(repo, clock: clock);
  });
  tearDown(() {
    officialRuleCache = null;
    rulesFrameworkProbe = null;
    legacyCompatibilityEnded = null;
    real.dispose();
    temp.deleteSync(recursive: true);
  });

  TutoringSession lesson(Database db, String classId, String utc, {int minutes = 60}) {
    final r = AgendaRepository(db);
    final session = withSalaryConsistency(
        r,
        now.toIso8601String(),
        () => r.upsertSession(
            classId: classId,
            scheduledAt: utc,
            actualStart: utc,
            status: TutoringSessionStatus.completed,
            durationMinutes: minutes,
            lessonType: LessonType.regular,
            completionSnapshot: '{"gradeLevel":"senior_1"}',
            nowIso: now.toIso8601String()));
    syncSessionSalaryRecord(repo: r, session: session, tutoringClass: r.classById(classId)!, nowIso: now.toIso8601String());
    return session;
  }

  RecordSyncStore syncedStore(Database db) {
    final keys = <String, List<String>>{};
    final columns = <String, List<String>>{};
    for (final t in {...rollbackTables, 'salary_ledger_entries'}) {
      final info = db.select('PRAGMA table_info("$t")');
      keys[t] = [for (final c in info.where((c) => (c['pk'] as int) > 0).toList()..sort((x, y) => (x['pk'] as int).compareTo(y['pk'] as int))) c['name'] as String];
      columns[t] = [for (final c in info) c['name'] as String];
    }
    final store = RecordSyncStore(db)..install(keys, serverColumns: columns);
    db.execute("UPDATE sync_meta SET generation = 'g1'");
    db.execute('DELETE FROM sync_journal');
    return store;
  }

  void accept(RecordSyncStore store, String op, List<Map<String, Object?>> records) {
    store.accept({'generation': 'g1', 'operationId': op, 'records': [for (final r in records) {...r, 'version': (r['baseVersion'] as int) + 1}]});
  }

  /// 旧算法账号（文小星，高一 90 元/小时）：生效日前一节、生效日后两节。
  String legacyAccount(Database db) {
    final t = TutoringService(AgendaRepository(db), clock: clock);
    final a = t.upsertStudent(name: '学生甲', subject: '数学', gradeLevel: 'senior_1', institutionId: 'inst-default');
    lesson(db, a.id, '2026-10-20T02:00:00.000Z');
    lesson(db, a.id, '2026-11-02T02:00:00.000Z', minutes: 90);
    lesson(db, a.id, '2026-11-03T02:00:00.000Z');
    return a.id;
  }

  /// 首次切换（迁移助手同一服务），回执写入真实库；返回切换操作 ID 与迁移前快照。
  Future<({String op, SnapshotTables snapshot})> switchAccount(RecordSyncStore store, {String op = 'mig-test-0000000000000001'}) async {
    final copy = RuleMigrationService.createCopy(real, temp.path);
    try {
      final service = RuleMigrationService(
          real: real, copy: copy.db, pristine: copy.pristine, now: () => now, ensureOfficial: (id, v) async => cache.load(id, v)!.content);
      final key = MigrationSnapshotCipher.newKey();
      final snapshot = RuleRollbackService.decodeSnapshot(
          MigrationSnapshotCipher.open(key, MigrationSnapshotCipher.seal(key, service.buildSnapshot(operationId: op))));
      final plans = service.analyze();
      final students = service.attributionCandidates(plans);
      for (final s in students) {
        s.confirmed = true;
      }
      await service.applyToCopy(plans: plans, students: students, operationId: op, extraDetails: {
        'snapshot': {'keyId': MigrationSnapshotCipher.keyId(key), 'key': base64Encode(key)}
      });
      accept(store, op, service.commitRecords(store));
      return (op: op, snapshot: snapshot);
    } finally {
      copy.db.dispose();
      copy.pristine.dispose();
    }
  }

  /// 模拟服务器确认的账本：每节规则计价课一条有效记录，[settledUtc] 那节标为已结算。
  void serverLedger(String settledUtc) {
    final state = RulesFramework(real, now: () => now).preview();
    for (final s in state.sessions) {
      final id = s['sessionId'] as String;
      final utc = real.select('SELECT actual_start FROM tutoring_sessions WHERE id = ?', [id]).single['actual_start'];
      for (final l in (s['lines'] as List).cast<Map<String, Object?>>()) {
        final settled = utc == settledUtc;
        real.execute(
            'INSERT INTO salary_ledger_entries (id, source_type, source_id, calculation_scope, scope_id, period_key, line_id, entry_kind, amount_fen, '
            "revision_id, status, reason, calculation_hash, output_hash, confirmed_at, settled_at, created_at) VALUES (?, 'session', ?, 'institution', ?, ?, ?, 'normal', ?, ?, ?, '', ?, ?, ?, ?, ?)",
            ['le:session:$id:${l['lineId']}:1', id, s['institutionId'], s['periodKey'], l['lineId'], l['amountFen'], s['revisionId'],
              settled ? 'settled' : 'confirmed', s['calculationHash'], s['outputHash'], now.toIso8601String(), settled ? now.toIso8601String() : null,
              now.toIso8601String()]);
      }
    }
  }

  Map<String, int> legacyFenByUtc(Database db, {String from = '2026-11-01'}) => {
        for (final r in db.select(
            'SELECT s.actual_start, COALESCE(r.adjusted_amount, r.calculated_amount) AS amount FROM tutoring_sessions s '
            "JOIN salary_records r ON r.session_id = s.id WHERE s.status = 'completed' AND s.actual_start >= ? ORDER BY s.actual_start",
            [from]))
          r['actual_start'] as String: ((r['amount'] as num) * 100).round()
      };

  ({RuleRollbackService service, Database copy, Database pristine}) rollbackService(Map<String, SnapshotTables> snapshots) {
    final copy = RuleMigrationService.createCopy(real, temp.path);
    return (
      service: RuleRollbackService(real: real, copy: copy.db, pristine: copy.pristine, snapshots: snapshots, now: () => now),
      copy: copy.db,
      pristine: copy.pristine
    );
  }

  test('full rollback: legacy recompute from the effective date equals the legacy algorithm; settled item reverted; re-switch keeps 2026-11-01',
      () async {
    final control = sqlite3.openInMemory();
    addTearDown(control.dispose);
    const MigrationRunner().run(control, await FilesystemMigrationSource(findRepoRoot()!).loadAll());
    final controlStudent = legacyAccount(control);
    lesson(control, controlStudent, '2026-11-05T02:00:00.000Z', minutes: 120);

    final studentId = legacyAccount(real);
    final store = syncedStore(real);
    final switched = await switchAccount(store);
    expect(RulesScope.of(real).institutionIds, {'inst-default'});
    serverLedger('2026-11-03T02:00:00.000Z');
    // 切换后按规则记的课：旧代码不写薪资记录。
    lesson(real, studentId, '2026-11-05T02:00:00.000Z', minutes: 120);
    store.atomic(() => real.execute('DELETE FROM sync_journal'));
    expect(legacyFenByUtc(real).containsKey('2026-11-05T02:00:00.000Z'), isFalse);

    final scope = RuleRollbackService.scope(real);
    expect([for (final i in scope.institutions) [i.id, i.effectiveFrom, i.switchOperationId]], [['inst-default', '2026-11-01', switched.op]]);
    final rb = rollbackService({switched.op: switched.snapshot});
    try {
      final items = rb.service.frozenItems({'inst-default'}, {});
      expect(items.map((i) => i.kind), ['session'], reason: '只有已结算的那节进入 D18 清单');
      final result = rb.service.applyToCopy(institutions: {'inst-default'}, groups: {}, items: items, operationId: 'mig-rollback-000000000001');
      expect(result.checks.length, 3);
      expect(result.mismatches, isEmpty, reason: '切换后没改过的课与迁移备份一致');
      expect(result.addedAfterSwitch, 1);
      expect(result.stopEvents, 3, reason: '三个阶段的生效事件各追加一条停用事件');
      expect(result.legacyV0Invalidated, 1);
      expect(items.single.legacyFen, 9000);
      rb.service.finalize(result, 'mig-rollback-000000000001');
      final records = rb.service.commitRecords(store);
      final tables = records.map((r) => r['table']).toSet();
      expect(tables, containsAll(['salary_institutions', 'institution_rule_effective_events', 'tutoring_sessions', 'salary_records', 'rule_migration_state']));
      expect(RuleRollbackService.rollbackSpec(result)['decisions'], [
        {'kind': 'session', 'sourceId': items.single.sourceId, 'choice': 'revert', 'legacyFen': 9000}
      ]);
      final report = RuleRollbackService.buildReport(reportId: 'report-0000000000001', operationId: 'mig-rollback-000000000001', result: result, scope: scope);
      expect([report['result'], (report['summary'] as Map)['kept']], ['rolled_back', 0]);
      expect(jsonEncode(report).contains('学生甲'), isFalse, reason: '报告不能含学生姓名');
      accept(store, 'mig-rollback-000000000001', records);
    } finally {
      rb.copy.dispose();
      rb.pristine.dispose();
    }
    expect(RulesScope.of(real).isEmpty, isTrue);
    expect(legacyFenByUtc(real).values.toList(), legacyFenByUtc(control).values.toList(),
        reason: '生效日起的金额与旧算法一致（含切换后新记的课）');
    expect(real.select("SELECT status FROM rule_migration_state WHERE scope_type = 'institution'").single['status'], 'rolled_back');
    expect(real.select("SELECT is_settled FROM salary_records r JOIN tutoring_sessions s ON s.id = r.session_id WHERE s.actual_start = '2026-11-03T02:00:00.000Z'")
        .single['is_settled'], 1);
    expect(RulesFramework(real).sessionSalaries(), isEmpty);
    expect(institutionMigrationLabels(real), {'inst-default': '已回退到旧算法'});
    expect(rollbackableInstitutions(real), isEmpty);

    // 再次切换：沿用首次迁移的路径与生效日，回退期间的停用事件被新修订逐个取代。
    final copy = RuleMigrationService.createCopy(real, temp.path);
    try {
      final service = RuleMigrationService(
          real: real, copy: copy.db, pristine: copy.pristine, now: () => now, ensureOfficial: (id, v) async => cache.load(id, v)!.content);
      final plan = service.analyze().singleWhere((x) => x.id == 'inst-default');
      expect([plan.effectivePath, plan.effectiveFrom, plan.previousStatus, plan.switching], ['initial', '2026-11-01', 'rolled_back', isTrue]);
      final students = service.attributionCandidates([plan]);
      for (final s in students) {
        s.confirmed = true;
      }
      await service.applyToCopy(plans: [plan], students: students, operationId: 'mig-test-0000000000000002');
      final index = SalaryRevisionIndex(
          [for (final r in copy.db.select('SELECT * FROM institution_rule_revisions')) Map<String, Object?>.of(r)],
          [for (final r in copy.db.select('SELECT * FROM institution_rule_effective_events')) Map<String, Object?>.of(r)]);
      final resolved = index.resolve('inst-default', 'session', '2026-11-05');
      expect([resolved.status, resolved.revision?['id']], ['ok', plan.revisionId]);
      final state = copy.db.select("SELECT status, effective_from, operation_kind FROM rule_migration_state WHERE scope_type = 'institution'").single;
      expect([state['status'], state['effective_from'], state['operation_kind']], ['active', '2026-11-01', 'switch']);
      final keys = RuleRollbackService.snapshotKeys(copy.db);
      expect(keys.keys, contains(switched.op), reason: '每次切换的快照密钥都保留，回退时按机构的切换操作取回');
    } finally {
      copy.db.dispose();
      copy.pristine.dispose();
    }
  });

  test('partial rollback: kept settled amounts stay in the ledger, state is partial_rollback and the kept lesson shows its settled amount', () async {
    legacyAccount(real);
    final store = syncedStore(real);
    final switched = await switchAccount(store);
    serverLedger('2026-11-03T02:00:00.000Z');
    // 已结算的这节在新框架中按 100 元结（与旧算法 90 元不同），便于区分保留金额与旧算法金额。
    real.execute("UPDATE salary_write_guard SET maintenance = 1");
    real.execute("UPDATE salary_ledger_entries SET amount_fen = 10000 WHERE status = 'settled'");
    real.execute("UPDATE salary_write_guard SET maintenance = 0");
    store.atomic(() => real.execute('DELETE FROM sync_journal'));
    final rb = rollbackService({switched.op: switched.snapshot});
    try {
      final items = rb.service.frozenItems({'inst-default'}, {});
      final result = rb.service.applyToCopy(institutions: {'inst-default'}, groups: {}, items: items, operationId: 'mig-rollback-000000000002');
      items.single.choice = RollbackChoice.keep;
      expect([items.single.newFen, items.single.legacyFen, items.single.diffFen], [10000, 9000, -1000]);
      rb.service.finalize(result, 'mig-rollback-000000000002');
      expect(result.partial, isTrue);
      final report = RuleRollbackService.buildReport(
          reportId: 'report-0000000000002', operationId: 'mig-rollback-000000000002', result: result, scope: RuleRollbackService.scope(real));
      expect([report['result'], (report['summary'] as Map)['kept'], ((report['details'] as Map)['kept'] as List).single['sourceId']],
          ['partial_rollback', 1, items.single.sourceId]);
      expect(RuleRollbackService.rollbackSpec(result)['decisions'], [
        {'kind': 'session', 'sourceId': items.single.sourceId, 'choice': 'keep'}
      ]);
      accept(store, 'mig-rollback-000000000002', rb.service.commitRecords(store));
    } finally {
      rb.copy.dispose();
      rb.pristine.dispose();
    }
    final states = {for (final r in real.select('SELECT scope_type, status FROM rule_migration_state')) r['scope_type']: r['status']};
    expect(states, {'account': 'partial_rollback', 'institution': 'partial_rollback'});
    expect(institutionMigrationLabels(real)['inst-default'], contains('部分回退'));
    final kept = RulesFramework.keptSessionAmounts(real);
    expect(kept.values.toList(), [10000]);
    final shown = RulesFramework.withRulesRecords(real, repo.listSalaryRecords());
    final keptId = kept.keys.single;
    expect([for (final r in shown) if (r.sessionId == keptId) [r.calculatedAmount, r.isSettled]], [[100.0, true]],
        reason: '保留项按原账金额显示，不用旧代码的 90 元');
    expect(rollbackableInstitutions(real), ['inst-default'], reason: '部分回退的机构以后可以再把保留项改回');
    final again = RuleRollbackService.scope(real).byId('inst-default')!;
    expect([again.status, again.switchOperationId], ['partial_rollback', switched.op]);
  });

  test('redemptions: official per_lesson rewards settle like lessons; rollback keeps the settled reward or re-records the legacy reward lesson (D18)',
      () async {
    // 旧算法账号：新签试听转化为学生乙（待发 2 小时），切换后学生乙的下一节正式课兑现奖励。
    real.execute("UPDATE salary_institution_grade_rates SET conversion_reward_hours = 2 WHERE institution_id = 'inst-default' AND grade_level = 'senior_1'");
    final pool = tutoring.upsertStudent(name: '试听池', subject: '试听', gradeLevel: 'senior_1', institutionId: 'inst-default');
    final target = tutoring.upsertStudent(name: '学生乙', subject: '数学', gradeLevel: 'senior_1', institutionId: 'inst-default');
    final trial = repo.upsertSession(
        classId: pool.id,
        scheduledAt: '2026-11-02T08:00:00.000Z',
        actualStart: '2026-11-02T08:00:00.000Z',
        status: TutoringSessionStatus.completed,
        durationMinutes: 40,
        lessonType: LessonType.trial,
        trialKind: 'new_sign',
        notes: appendTrialConversionMarker('试听', target.id, pendingRewardHours: 2),
        nowIso: now.toIso8601String());
    final store = syncedStore(real);
    final switched = await switchAccount(store);
    final next = lesson(real, target.id, '2026-11-05T02:00:00.000Z');
    // 模拟服务器确认：课次与兑现各一条有效账本记录，权益写入同步表。
    serverLedger('none');
    final state = RulesFramework(real, now: () => now).preview();
    final redemption = state.redemptions.single;
    expect([redemption['settlement'], redemption['totalFen'], redemption['sessionId']], ['per_lesson', 18000, next.id],
        reason: '官方规则包声明兑现单独结算；2 小时 × 90 元');
    for (final o in state.obligations) {
      real.execute(
          'INSERT INTO salary_obligations (${salaryObligationColumns.join(', ')}, created_at, updated_at) '
          'VALUES (${salaryObligationColumns.map((_) => '?').join(', ')}, ?, ?)',
          [for (final c in salaryObligationColumns) o[c], now.toIso8601String(), now.toIso8601String()]);
    }
    final sourceId = redemption['sourceId'] as String;
    for (final l in (redemption['lines'] as List).cast<Map<String, Object?>>()) {
      real.execute(
          'INSERT INTO salary_ledger_entries (id, source_type, source_id, calculation_scope, scope_id, period_key, line_id, entry_kind, amount_fen, '
          "revision_id, status, reason, calculation_hash, output_hash, confirmed_at, created_at) VALUES (?, 'obligation', ?, 'institution', ?, ?, ?, 'normal', ?, ?, "
          "'confirmed', '', ?, ?, ?, ?)",
          ['le:obligation:$sourceId:${l['lineId']}:1', sourceId, redemption['institutionId'], redemption['periodKey'], l['lineId'], l['amountFen'],
            redemption['revisionId'], redemption['calculationHash'], redemption['outputHash'], now.toIso8601String(), now.toIso8601String()]);
    }
    store.atomic(() => real.execute('DELETE FROM sync_journal'));

    final confirmed = RulesFramework(real, now: () => now).redemptionSalaries().single;
    expect([confirmed.sourceId, confirmed.status, confirmed.settleable, confirmed.displayFen, confirmed.label],
        [sourceId, 'confirmed', isTrue, 18000, '已确认']);
    final month = tutoring.loadMonthSummary('2026-11');
    expect([for (final r in month.rewards) [r.salary.sourceId, r.session.id, r.className]], [[sourceId, next.id, '学生乙']]);
    // 服务器结算后（本机收到已结算记录）：显示已结算，不能再结算。
    real.execute('UPDATE salary_write_guard SET maintenance = 1');
    real.execute("UPDATE salary_ledger_entries SET status = 'settled', settled_at = ? WHERE source_type = 'obligation'", [now.toIso8601String()]);
    real.execute('UPDATE salary_write_guard SET maintenance = 0');
    store.atomic(() => real.execute('DELETE FROM sync_journal'));
    final settled = RulesFramework(real, now: () => now).redemptionSalaries().single;
    expect([settled.status, settled.settleable, settled.label], ['settled', isFalse, '已结算']);

    // D18 改回：旧算法在触发课次另记一节奖励课（2 小时、180 元），标为已结算；试听备注标为「奖励已发」。
    final reverted = rollbackService({switched.op: switched.snapshot});
    try {
      final items = reverted.service.frozenItems({'inst-default'}, {});
      final item = items.singleWhere((i) => i.kind == 'obligation');
      final result = reverted.service.applyToCopy(institutions: {'inst-default'}, groups: {}, items: items, operationId: 'mig-rollback-000000000005');
      expect([item.sourceId, item.newFen, item.legacyFen, item.date, result.rewardLessons], [sourceId, 18000, 18000, '2026-11-05', 1]);
      reverted.service.finalize(result, 'mig-rollback-000000000005');
      final rewardLesson = reverted.copy.select(
          'SELECT s.scheduled_at, s.duration_minutes, s.notes, r.calculated_amount, r.is_settled FROM tutoring_sessions s '
          "JOIN salary_records r ON r.session_id = s.id WHERE s.class_id = ? AND s.notes LIKE '试听转化奖励｜%'",
          [target.id]).single;
      expect([rewardLesson['scheduled_at'], rewardLesson['duration_minutes'], rewardLesson['calculated_amount'], rewardLesson['is_settled']],
          ['2026-11-05T02:00:00.000Z', 120, 180.0, 1]);
      expect(reverted.copy.select('SELECT notes FROM tutoring_sessions WHERE id = ?', [trial.id]).single['notes'], contains('奖励已发'));
      final rewardId = reverted.copy
          .select("SELECT id FROM tutoring_sessions WHERE class_id = ? AND notes LIKE '试听转化奖励｜%'", [target.id]).single['id'];
      final handedOver = jsonDecode(reverted.copy.select('SELECT completion_snapshot FROM tutoring_sessions WHERE id = ?', [trial.id])
          .single['completion_snapshot'] as String)['conversion'] as Map;
      expect(handedOver['legacyRewardSessionId'], rewardId, reason: '结构化转化记下奖励已交给哪节旧算法奖励课');
      expect(RuleRollbackService.rollbackSpec(result)['decisions'],
          contains(equals({'kind': 'obligation', 'sourceId': sourceId, 'choice': 'revert', 'legacyFen': 18000})));
    } finally {
      reverted.copy.dispose();
      reverted.pristine.dispose();
    }

    // D18 保留：不另记奖励课（旧算法不重复发放），这笔兑现按保留的原账计入本月并显示为保留项。
    final kept = rollbackService({switched.op: switched.snapshot});
    try {
      final items = kept.service.frozenItems({'inst-default'}, {});
      final result = kept.service.applyToCopy(institutions: {'inst-default'}, groups: {}, items: items, operationId: 'mig-rollback-000000000006');
      for (final i in items) {
        i.choice = RollbackChoice.keep;
      }
      kept.service.finalize(result, 'mig-rollback-000000000006');
      expect(kept.copy.select("SELECT 1 FROM tutoring_sessions WHERE class_id = ? AND notes LIKE '试听转化奖励｜%'", [target.id]), isEmpty);
      accept(store, 'mig-rollback-000000000006', kept.service.commitRecords(store));
    } finally {
      kept.copy.dispose();
      kept.pristine.dispose();
    }
    expect(real.select('SELECT notes FROM tutoring_sessions WHERE id = ?', [trial.id]).single['notes'], contains('奖励已发'),
        reason: '旧算法不会在下一节课再发这笔奖励');
    expect((jsonDecode(real.select('SELECT completion_snapshot FROM tutoring_sessions WHERE id = ?', [trial.id]).single['completion_snapshot'] as String)
            as Map)['conversion'],
        isNot(contains('legacyRewardSessionId')),
        reason: '保留原账的兑现不交给旧算法奖励课');
    expect(RulesFramework.keptRedemptions(real), {sourceId: (sessionId: next.id, fen: 18000)});
    final legacyOnly = tutoring.loadMonthSummary('2026-11');
    final keptRow = legacyOnly.rewards.single;
    expect([keptRow.salary.status, keptRow.salary.settled, keptRow.salary.displayFen, keptRow.salary.settleable], ['kept', isTrue, 18000, isFalse]);
    final legacyTotal = real
        .select("SELECT SUM(COALESCE(r.adjusted_amount, r.calculated_amount)) AS t FROM salary_records r JOIN tutoring_sessions s ON s.id = r.session_id "
            "WHERE s.status = 'completed' AND s.actual_start >= '2026-11-01'")
        .single['t'] as num;
    expect(legacyOnly.earnedSalary, closeTo(legacyTotal + 180, 0.001), reason: '保留的兑现原账计入本月已上薪资');
  });

  test('shared calculation groups roll back as a whole; rules-only institutions are listed and block their group', () async {
    real.execute("UPDATE salary_institutions SET calc_mode = 'rules', user_visible = 1 WHERE id = 'inst-ruixue'");
    real.execute("INSERT INTO salary_calculation_groups (id, name, created_at, updated_at) VALUES ('g1', '组', 't', 't')");
    real.execute("UPDATE salary_institutions SET calculation_group_id = 'g1' WHERE id IN ('inst-default', 'inst-ruixue')");
    real.execute("INSERT INTO rule_migration_state (id, scope_type, scope_id, status, effective_path, effective_from, migration_operation_id, details, updated_at) "
        "VALUES ('institution:inst-default', 'institution', 'inst-default', 'active', 'initial', '2026-11-01', 'mig-x', '{}', 't')");
    real.execute("INSERT INTO rule_migration_backup (id, migration_operation_id, entity_type, entity_id, institution_id, payload, created_at) "
        "VALUES ('b', 'mig-x', 'institution', 'inst-default', 'inst-default', '{}', 't')");
    final scope = RuleRollbackService.scope(real);
    expect(scope.rulesOnly.map((r) => r.id), ['inst-ruixue']);
    final closure = scope.closeOver({'inst-default'});
    expect(closure.groups, {'g1'});
    expect(closure.blocked, contains('不能回退'));
  });

  test('after the compatibility period ends, legacy institutions are read-only until bound (D24)', () {
    final s = tutoring.upsertStudent(name: '学生丁', subject: '数学', gradeLevel: 'senior_1', institutionId: 'inst-default');
    legacyCompatibilityEnded = () => true;
    expect(
        () => repo.upsertSession(
            classId: s.id,
            scheduledAt: '2027-02-08T02:00:00.000Z',
            actualStart: '2027-02-08T02:00:00.000Z',
            status: TutoringSessionStatus.completed,
            durationMinutes: 60,
            lessonType: LessonType.regular,
            nowIso: now.toIso8601String()),
        throwsA(isA<AppException>().having((e) => e.message, 'message', contains('兼容期已结束'))));
    expect(institutionMigrationLabels(real, compatibilityEnded: true)['inst-default'], contains('须绑定规则包'));
    legacyCompatibilityEnded = () => false;
    repo.upsertSession(
        classId: s.id,
        scheduledAt: '2027-02-08T02:00:00.000Z',
        actualStart: '2027-02-08T02:00:00.000Z',
        status: TutoringSessionStatus.completed,
        durationMinutes: 60,
        lessonType: LessonType.regular,
        nowIso: now.toIso8601String());
  });

  test('an institution kept on the legacy algorithm later binds a user-made package from the binding month (D17, D26)', () async {
    real.execute(
        "INSERT INTO salary_institutions (id, name, teacher_name, is_default, created_at, updated_at, salary_rule_kind) "
        "VALUES ('inst-own', '私课', '', 0, 't', 't', 'grade_hourly')");
    tutoring.upsertStudent(name: '自建生', subject: '数学', gradeLevel: 'senior_1', institutionId: 'inst-own');
    real.execute("INSERT INTO rule_migration_state (id, scope_type, scope_id, status, migration_operation_id, details, updated_at) "
        "VALUES ('institution:inst-own', 'institution', 'inst-own', 'legacy_retained', 'mig-old', '{}', 't')");
    expect(institutionMigrationLabels(real)['inst-own'], '旧规则 · 待制作规则包');
    final text = File(p.join(findRepoRoot()!.path, 'rule-packs', 'samples', 'ai-authored', 'monthly-overtime.ttmrule')).readAsStringSync();
    RulesInstitutionService(real).importUserPackage(text);
    final packageId = real.select('SELECT package_id FROM user_rule_packages').single['package_id'] as String;
    final december = DateTime.utc(2026, 12, 10, 4);
    final copy = RuleMigrationService.createCopy(real, temp.path);
    try {
      final service = RuleMigrationService(
          real: real, copy: copy.db, pristine: copy.pristine, now: () => december, ensureOfficial: (id, v) async => cache.load(id, v)!.content);
      final plan = service.analyze().singleWhere((x) => x.id == 'inst-own');
      expect([plan.effectivePath, plan.effectiveFrom, plan.userPackages.map((u) => u.id).toList()], ['deferred_binding', '2026-12-01', [packageId]]);
      service.bindUserPackage(plan, plan.userPackages.single);
      expect([plan.switching, plan.packageSource, plan.operationKind], [isTrue, 'user', 'rebind']);
      final others = service.analyze().where((x) => x.id != 'inst-own').toList();
      for (final o in others) {
        o.action = MigrationAction.keepLegacy;
      }
      await service.applyToCopy(plans: [plan, ...others], students: service.attributionCandidates([plan])..forEach((s) => s.confirmed = true),
          operationId: 'mig-test-0000000000000004');
      final revision = copy.db.select("SELECT package_id, package_source FROM institution_rule_revisions WHERE institution_id = 'inst-own'").single;
      expect([revision['package_id'], revision['package_source']], [packageId, 'user']);
      expect(copy.db.select("SELECT effective_from FROM institution_rule_effective_events WHERE institution_id = 'inst-own' AND stage = 'session'")
          .single['effective_from'], '2026-12-01', reason: '绑定当月 1 日起，不与首次迁移的 2026-11-01 混用');
      final state = copy.db.select("SELECT status, effective_path, operation_kind FROM rule_migration_state WHERE scope_id = 'inst-own'").single;
      expect(state.values, ['active', 'deferred_binding', 'rebind']);
    } finally {
      copy.db.dispose();
      copy.pristine.dispose();
    }
  });

  test('forced switch after the compatibility end takes effect from the forced month, not 2026-11-01 (D24)', () async {
    legacyAccount(real);
    final copy = RuleMigrationService.createCopy(real, temp.path);
    try {
      final service = RuleMigrationService(
          real: real, copy: copy.db, pristine: copy.pristine, now: () => now, ensureOfficial: (id, v) async => cache.load(id, v)!.content);
      final plan = service.analyze(forcedFrom: '2027-02-01').singleWhere((x) => x.id == 'inst-default');
      expect([plan.effectivePath, plan.effectiveFrom, plan.operationKind], ['forced', '2027-02-01', 'forced_switch']);
      await service.applyToCopy(plans: [plan], students: [], operationId: 'mig-test-0000000000000003');
      final events = copy.db.select("SELECT DISTINCT effective_from FROM institution_rule_effective_events WHERE stage = 'session'");
      expect(events.map((e) => e['effective_from']), ['2027-02-01']);
      final state = copy.db.select("SELECT effective_path, operation_kind FROM rule_migration_state WHERE scope_type = 'institution'").single;
      expect([state['effective_path'], state['operation_kind']], ['forced', 'forced_switch']);
    } finally {
      copy.db.dispose();
      copy.pristine.dispose();
    }
  });
}
