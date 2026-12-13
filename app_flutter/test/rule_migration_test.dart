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
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/salary_framework/student_reclassification.dart';
import 'package:teacher_time_manager/domain/services/record_sync_store.dart';
import 'package:teacher_time_manager/domain/services/session_salary_sync.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';

import 'support/official_rule_fixture.dart';

/// 迁移助手（任务 11）：在副本上转换与计算、对比分类、提交记录与回执应用、备注标记转换为权益、
/// 迁移前快照加密、报告不含个人信息，以及服务器不支持时不运行（D55）。
void main() {
  late Database real;
  late Directory temp;
  late OfficialRulePackCache cache;
  late AgendaRepository repo;
  late TutoringService tutoring;
  final now = DateTime.utc(2026, 11, 6, 4);
  final clock = FixedAppClock(now);
  const wxx = 'official.wenxiaoxing-parttime';

  setUp(() async {
    real = sqlite3.openInMemory();
    const MigrationRunner().run(real, await FilesystemMigrationSource(findRepoRoot()!).loadAll());
    temp = Directory.systemTemp.createTempSync('ttm-rule-migration-');
    final signer = TestRuleSigner();
    cache = OfficialRulePackCache(Directory(p.join(temp.path, 'rule-packs', 'official')),
        trustedKeys: [signer.trusted]);
    for (final id in [wxx, 'official.grade-hourly', 'official.grade-hourly-overtime', 'official.ruixue']) {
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
    real.dispose();
    temp.deleteSync(recursive: true);
  });

  TutoringSession lesson(String classId, String utc,
      {int minutes = 60, LessonType type = LessonType.regular, String notes = '', String? status, String? trialKind}) {
    final session = withSalaryConsistency(
        repo,
        now.toIso8601String(),
        () => repo.upsertSession(
            classId: classId,
            scheduledAt: utc,
            actualStart: utc,
            status: status == 'cancelled' ? TutoringSessionStatus.cancelled : TutoringSessionStatus.completed,
            durationMinutes: minutes,
            lessonType: type,
            notes: notes,
            trialKind: trialKind,
            completionSnapshot: status == 'cancelled' ? null : '{"gradeLevel":"senior_1"}',
            nowIso: now.toIso8601String()));
    // 旧算法写入单节薪资记录（与记课路径相同）。
    syncSessionSalaryRecord(
        repo: repo, session: session, tutoringClass: repo.classById(classId)!, nowIso: now.toIso8601String());
    return session;
  }

  /// 旧算法账号：文小星（开启超课时：月配额 2 小时、超出每小时 10 元），生效日前后都有课；
  /// 一笔待兑现的转化奖励、一笔已发奖励、一笔挂在已取消试听课上的待发奖励。
  /// 这些学生是迁移前的历史数据，不按新规则的“必须先绑定规则包”来创建。
  ({String a, String b, String pendingTrial, String grantedTrial, String cancelledTrial}) legacyAccount() {
    final previous = rulesFrameworkProbe;
    rulesFrameworkProbe = null;
    try {
    real.execute(
        "UPDATE salary_institutions SET overtime_bonus_enabled = 1, monthly_hour_quota = 2, overtime_bonus_per_hour = 10 WHERE id = 'inst-default'");
    real.execute(
        "UPDATE salary_institution_grade_rates SET conversion_reward_hours = 1.67 WHERE institution_id = 'inst-default' AND grade_level = 'senior_1'");
    final a = tutoring.upsertStudent(name: '学生甲', subject: '数学', gradeLevel: 'senior_1', institutionId: 'inst-default');
    final b = tutoring.upsertStudent(name: '学生乙', subject: '数学', gradeLevel: 'senior_1', institutionId: 'inst-default');
    final c = tutoring.upsertStudent(name: '学生丙', subject: '数学', gradeLevel: 'senior_1', institutionId: 'inst-default');
    final pool = tutoring.upsertStudent(name: '试听课·高一', subject: '试听', gradeLevel: 'senior_1', institutionId: 'inst-default');
    lesson(a.id, '2026-10-20T02:00:00.000Z');
    lesson(a.id, '2026-11-02T02:00:00.000Z', minutes: 90);
    lesson(a.id, '2026-11-03T02:00:00.000Z');
    lesson(c.id, '2026-10-28T02:00:00.000Z');
    final pending = lesson(pool.id, '2026-10-25T02:00:00.000Z',
        minutes: 40, type: LessonType.trial, notes: '学生乙｜转化→${b.id}｜奖励待:1.67', trialKind: 'new_sign');
    final granted = lesson(pool.id, '2026-10-26T02:00:00.000Z',
        minutes: 40, type: LessonType.trial, notes: '学生丙｜转化→${c.id}｜奖励已发', trialKind: 'new_sign');
    final cancelled = lesson(pool.id, '2026-10-27T02:00:00.000Z',
        minutes: 40, type: LessonType.trial, notes: '学生甲｜转化→${a.id}｜奖励待:1.67', status: 'cancelled');
    return (a: a.id, b: b.id, pendingTrial: pending.id, grantedTrial: granted.id, cancelledTrial: cancelled.id);
    } finally {
      rulesFrameworkProbe = previous;
    }
  }

  RecordSyncStore syncedStore(Database db) {
    final keys = <String, List<String>>{};
    final columns = <String, List<String>>{};
    for (final t in migrationTables) {
      final info = db.select('PRAGMA table_info("$t")');
      keys[t] = [for (final c in info.where((c) => (c['pk'] as int) > 0).toList()..sort((x, y) => (x['pk'] as int).compareTo(y['pk'] as int))) c['name'] as String];
      columns[t] = [for (final c in info) c['name'] as String];
    }
    final store = RecordSyncStore(db)..install(keys, serverColumns: columns);
    db.execute("UPDATE sync_meta SET generation = 'g1'");
    db.execute('DELETE FROM sync_journal');
    return store;
  }

  test('converts on a copy, compares by D36, commits only differences and applies the receipt', () async {
    final ids = legacyAccount();
    real.execute("UPDATE salary_records SET is_settled = 1, settled_at = 't' WHERE session_id = "
        "(SELECT id FROM tutoring_sessions WHERE scheduled_at = '2026-11-03T02:00:00.000Z')");
    final legacyTotal = real.select('SELECT ROUND(SUM(calculated_amount), 2) AS s FROM salary_records').first['s'];
    final store = syncedStore(real);
    final copy = RuleMigrationService.createCopy(real, temp.path);
    final service = RuleMigrationService(
        real: real, copy: copy.db, pristine: copy.pristine, now: () => now, ensureOfficial: (id, v) async => cache.load(id, v)!.content);
    try {
      final plans = service.analyze();
      final wenxiaoxing = plans.singleWhere((p) => p.id == 'inst-default');
      expect([wenxiaoxing.packageId, wenxiaoxing.effectivePath, wenxiaoxing.effectiveFrom, wenxiaoxing.switching],
          [wxx, 'initial', '2026-11-01', isTrue]);
      expect(plans.any((p) => p.id == 'inst-ruixue'), isFalse, reason: '没有资料的隐藏种子机构不参与');

      final students = service.attributionCandidates(plans);
      expect(students.map((s) => s.id), containsAll([ids.a]));
      await expectLater(
          service.applyToCopy(plans: plans, students: students, operationId: 'mig-test-0000000000000001'),
          throwsA(isA<AppException>()),
          reason: '课次归属必须逐个学生确认（D39）');
      for (final s in students) {
        s.confirmed = true;
      }
      final applied =
          await service.applyToCopy(plans: plans, students: students, operationId: 'mig-test-0000000000000001');
      expect(real.select("SELECT calc_mode FROM salary_institutions WHERE id = 'inst-default'").single['calc_mode'],
          'legacy', reason: '真实资料在服务器确认前不变');
      expect(applied.conversions.map((c) => [c['trialSessionId'], c['marker']]),
          unorderedEquals([[ids.pendingTrial, 'pending'], [ids.grantedTrial, 'granted']]));
      expect(applied.skippedMarkers.single['trialSessionId'], ids.cancelledTrial);
      expect(applied.seeds.single['id'], 'conversion_reward:conv:${ids.pendingTrial}');
      expect(applied.legacyMarked, greaterThan(0));
      final marked = jsonDecode(copy.db
          .select("SELECT completion_snapshot FROM tutoring_sessions WHERE scheduled_at = '2026-10-20T02:00:00.000Z'")
          .single['completion_snapshot'] as String) as Map;
      expect(marked['ruleSnapshot']['engine'], 'legacy-v0');
      final trialSnapshot = jsonDecode(copy.db
          .select('SELECT completion_snapshot, notes FROM tutoring_sessions WHERE id = ?', [ids.pendingTrial])
          .single['completion_snapshot'] as String) as Map;
      expect([trialSnapshot['conversion']['toClassId'], trialSnapshot['conversion']['legacyMarker']], [ids.b, 'pending']);
      expect(copy.db.select('SELECT notes FROM tutoring_sessions WHERE id = ?', [ids.pendingTrial]).single['notes'],
          contains('奖励待:1.67'), reason: '原备注保留');

      final comparison = service.compare(plans, applied);
      expect(comparison.count(MigrationDiffCategory.must), 0, reason: comparison.items.map((i) => i.toJson()).join('\n'));
      expect(comparison.count(MigrationDiffCategory.defect), 1, reason: '已取消试听课上的待发奖励');
      final totals = comparison.totals['inst-default']!;
      expect([totals.lessons, totals.periodOldFen, totals.periodNewFen, totals.pendingRewards], [2, 500, 500, 1]);
      expect(totals.newFen, totals.oldFen);
      expect(comparison.settledCarry, hasLength(1), reason: '旧代码已结算、金额相同的课切换后在新账本上同样结算');

      final records = service.commitRecords(store);
      final tables = records.map((r) => r['table']).toSet();
      expect(tables, containsAll(['salary_institutions', 'institution_rule_revisions', 'institution_rule_effective_events',
        'tutoring_sessions', 'rule_migration_state', 'rule_migration_backup']));
      expect(tables.contains('salary_records'), isFalse);
      expect(records.every((r) => r['baseVersion'] == 0), isTrue);
      final account = records.singleWhere((r) => r['table'] == 'rule_migration_state' && r['key'] == '["account"]');
      expect((account['row'] as Map)['status'], 'active');
      expect(jsonDecode((account['row'] as Map)['details'] as String)['obligationSeeds'], hasLength(1));

      // 回执：服务器接受后按同一批记录写入真实库（一个本地事务）。
      store.accept({
        'generation': 'g1',
        'operationId': 'mig-test-0000000000000001',
        'records': [for (final r in records) {...r, 'version': 1}],
      });
      expect(real.select("SELECT calc_mode FROM salary_institutions WHERE id = 'inst-default'").single['calc_mode'], 'rules');
      expect(store.pendingCount, 0, reason: '回执写入不再排队');
      expect(() => service.commitRecords(store), throwsA(isA<AppException>()),
          reason: '真实库在复制之后有变化的行不能用副本的旧值覆盖');
      final preview = RulesFramework(real, now: () => now).preview();
      final newSessions = preview.sessions.fold<int>(0, (s, x) => s + (x['totalFen'] as int));
      expect(newSessions, totals.newFen);
      expect(preview.obligations.single['status'], 'active');
      expect(real.select('SELECT ROUND(SUM(calculated_amount), 2) AS s FROM salary_records').first['s'], legacyTotal,
          reason: '旧薪资记录原样保留');

      // 报告：成功摘要不含明细；完整报告只用内部 ID。
      final summary = RuleMigrationService.buildReport(
          reportId: 'report-0000000000001', operationId: 'mig-test-0000000000000001', result: 'consistent',
          choice: 'switch', plans: plans, comparison: comparison, applied: applied, students: students, full: false);
      expect(summary.containsKey('details'), isFalse);
      final full = RuleMigrationService.buildReport(
          reportId: 'report-0000000000002', operationId: 'mig-test-0000000000000001', result: 'switched',
          choice: 'switch', plans: plans, comparison: comparison, applied: applied, students: students, full: true);
      final text = jsonEncode(full);
      for (final name in ['学生甲', '学生乙', '学生丙', '试听课·高一']) {
        expect(text.contains(name), isFalse, reason: '报告不能含学生姓名');
      }
      expect((full['details'] as Map)['items'], hasLength(1));
    } finally {
      copy.db.dispose();
      copy.pristine.dispose();
    }
  });

  test('pre-migration snapshot is compressed and sealed; tampering is detected', () async {
    legacyAccount();
    final copy = RuleMigrationService.createCopy(real, temp.path);
    try {
      final service = RuleMigrationService(
          real: real, copy: copy.db, pristine: copy.pristine, now: () => now, ensureOfficial: (id, v) async => cache.load(id, v)!.content);
      final plain = service.buildSnapshot(operationId: 'mig-test-0000000000000002');
      final key = MigrationSnapshotCipher.newKey();
      final sealed = MigrationSnapshotCipher.seal(key, plain);
      final opened = MigrationSnapshotCipher.open(key, sealed);
      final json = jsonDecode(utf8.decode(gzip.decode(opened))) as Map;
      expect(json['format'], 'ttm-migration-snapshot-v1');
      expect((json['tables'] as Map)['salary_records'], isNotEmpty);
      final tampered = [...sealed]..[40] ^= 1;
      expect(() => MigrationSnapshotCipher.open(key, tampered), throwsFormatException);
      expect(() => MigrationSnapshotCipher.open(MigrationSnapshotCipher.newKey(), sealed), throwsFormatException);
    } finally {
      copy.db.dispose();
      copy.pristine.dispose();
    }
  });

  test('custom-rate students need reclassification; fulltime has no official package; same-name institution can link', () async {
    final previous = rulesFrameworkProbe;
    rulesFrameworkProbe = null;
    tutoring.upsertStudent(name: '议价生', subject: '数学', gradeLevel: 'senior_3', customHourlyRate: 100);
    real.execute(
        "INSERT INTO salary_institutions (id, name, teacher_name, is_default, created_at, updated_at, salary_rule_kind) "
        "VALUES ('inst-own', '文小星', '', 0, 't', 't', 'grade_hourly')");
    tutoring.upsertStudent(name: '自建生', subject: '数学', gradeLevel: 'senior_1', institutionId: 'inst-own');
    rulesFrameworkProbe = previous;
    final copy = RuleMigrationService.createCopy(real, temp.path);
    try {
      final service = RuleMigrationService(
          real: real, copy: copy.db, pristine: copy.pristine, now: () => now, ensureOfficial: (id, v) async => cache.load(id, v)!.content);
      final plans = service.analyze();
      final builtin = plans.singleWhere((p) => p.id == 'inst-default');
      expect(builtin.needsReclassification.single['studentId'], isNotNull, reason: 'D49：文小星规则不使用自定义时薪');
      final own = plans.singleWhere((p) => p.id == 'inst-own');
      expect([own.packageId, own.possibleOfficialMatch?['institutionId'], own.officialInstitutionId],
          ['official.grade-hourly', 'inst-default', null]);
      service.setLinkOfficial(own, true);
      expect([own.packageId, own.officialInstitutionId, own.linkOfficial], [wxx, 'wenxiaoxing', isTrue], reason: 'D52');
      service.setLinkOfficial(own, false);
      expect(own.packageId, 'official.grade-hourly');

      copy.db.execute(
          "UPDATE salary_institutions SET complex_salary_rule_json = ? WHERE id = 'inst-own'",
          [jsonEncode({'enabled': true, 'taskHours': 50, 'baseTiers': [{'minRatio': 0, 'amount': 3500}]})]);
      final again = service.analyze().singleWhere((p) => p.id == 'inst-own');
      expect([again.conversion['status'], again.action, again.switching], ['no_official_package', MigrationAction.keepLegacy, isFalse],
          reason: 'D50：开启全职没有官方规则包，默认暂时保留旧算法');
    } finally {
      copy.db.dispose();
      copy.pristine.dispose();
    }
  });

  test('student moves append a student_institution_events row only when the server declares the table (D56)', () {
    final previous = rulesFrameworkProbe;
    rulesFrameworkProbe = null;
    final s = tutoring.upsertStudent(name: '移动生', subject: '数学', gradeLevel: 'senior_1', institutionId: 'inst-default');
    rulesFrameworkProbe = previous;
    real.execute(
        "INSERT INTO salary_institution_grade_rates (institution_id, grade_level, grade_label, hourly_rate, trial_rate, conversion_reward_hours, sort_order) "
        "SELECT 'inst-ruixue', 'senior_1', '高一', 90, 30, 0, 1 WHERE NOT EXISTS (SELECT 1 FROM salary_institution_grade_rates WHERE institution_id = 'inst-ruixue' AND grade_level = 'senior_1')");
    real.execute("UPDATE salary_institutions SET user_visible = 1 WHERE id = 'inst-ruixue'");
    final service = StudentReclassificationService(real, now: () => now);
    StudentReclassificationService.studentMoveEventsDeclared = () => false;
    service.apply(service.plan(studentIds: [s.id], targetInstitutionId: 'inst-ruixue', effectiveFrom: '2026-11-01'));
    expect(real.select('SELECT count(*) n FROM student_institution_events').single['n'], 0, reason: '旧服务器不写（D55）');
    StudentReclassificationService.studentMoveEventsDeclared = () => true;
    addTearDown(() => StudentReclassificationService.studentMoveEventsDeclared = () => false);
    service.apply(service.plan(studentIds: [s.id], targetInstitutionId: 'inst-default', effectiveFrom: '2026-11-01'));
    final row = real.select('SELECT * FROM student_institution_events').single;
    expect([row['kind'], row['mode'], row['from_institution_id'], row['to_institution_id'], row['session_changes'], row['reason']],
        ['move', 'legacy', 'inst-ruixue', 'inst-default', '[]', '学生归类']);
  });

  test('the assistant does not run without server support (D55)', () async {
    legacyAccount();
    final missing = File(p.join(temp.path, 'record-sync-columns.json'));
    final need = await RuleMigrationNeed.evaluate(db: real, declaredColumns: missing, api: null);
    expect([need.supported, need.needed], [false, false]);
  });
}
