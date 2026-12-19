import 'package:teacher_time_manager/official/salary/official_salary_operations.dart';
import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:salary_rules/salary_rules.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/salary_framework/custom_fields.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_groups.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';
import 'package:teacher_time_manager/domain/salary_framework/student_reclassification.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';

/// 任务 13：自定义字段（命名空间、别名、迁移与映射、停用）、计薪组（加入/移出历史、组级规则、
/// 唯一归属、锁定期间不重分组）与学生归类（年级映射、生效日、以前月份与已结算不变、组级差异、旧服务器）。
void main() {
  late Database db;
  late AgendaRepository repo;
  late TutoringService tutoring;
  late Directory fixtures;
  final now = DateTime.utc(2026, 11, 20, 4);
  const t = '2026-11-01T00:00:00.000Z';
  const cum = 'fixture.ledger.cumulative', fields = 'fixture.ledger.fields';
  const fieldsB = 'fixture.ledger.fields-b', groupPkg = 'fixture.ledger.group';

  String file(String id) => File(p.join(fixtures.path, '${id.split('.').last}.ttmrule')).readAsStringSync();
  String hashOf(String text) =>
      (localSalaryEngine({'op': 'canonical', 'package': text})['result'] as Map)['contentHash'] as String;

  setUp(() async {
    final root = findRepoRoot()!;
    fixtures = Directory(p.join(root.path, 'server', 'test', 'fixtures', 'salary-ledger'));
    db = sqlite3.openInMemory();
    const MigrationRunner().run(db, await FilesystemMigrationSource(root).loadAll());
    repo = AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db));
    tutoring = TutoringService(repo, salary: OfficialSalaryOperations(repo), clock: FixedAppClock(now));
    rulesFrameworkProbe = () => true;
    for (final id in [cum, fields, fieldsB, groupPkg]) {
      db.execute("INSERT INTO user_rule_packages VALUES(?, '1.0.0', ?, 'authored', NULL, ?, 0, ?, ?)",
          [id, hashOf(file(id)), file(id), t, t]);
    }
  });
  tearDown(() {
    rulesFrameworkProbe = null;
    db.dispose();
  });

  RuleTarget target(String id, [Map<String, Object?> params = const {}]) => RuleTarget(
      packageId: id, version: '1.0.0', source: 'user', contentHash: hashOf(file(id)), text: file(id), params: params);

  void institution(String id, String pkg, {List<String> grades = const ['senior_1'], bool rules = true}) {
    db.execute(
        'INSERT INTO salary_institutions(id, name, created_at, updated_at, calc_mode) VALUES(?, ?, ?, ?, ?)',
        [id, '机构$id', t, t, rules ? 'rules' : 'legacy']);
    for (final (i, g) in grades.indexed) {
      db.execute(
          'INSERT INTO salary_institution_grade_rates(institution_id, grade_level, hourly_rate, grade_label, sort_order) VALUES(?, ?, 90, ?, ?)',
          [id, g, g == 'senior_1' ? '高一' : '高二', i + 1]);
    }
    if (!rules) return;
    db.execute("INSERT INTO institution_rule_revisions VALUES(?, ?, ?, '1.0.0', 'user', ?, '{}', '', ?)",
        ['r-$id', id, pkg, hashOf(file(pkg)), t]);
    for (final stage in ['session', 'obligation', 'period']) {
      db.execute(
          "INSERT INTO institution_rule_effective_events(id, institution_id, stage, revision_id, effective_from, created_at) VALUES(?, ?, ?, ?, '2026-11-01', ?)",
          ['e-$id-$stage', id, stage, 'r-$id', t]);
    }
  }

  String seedGroup(String name) {
    final id = 'grp-$name';
    db.execute(
        'INSERT INTO salary_calculation_groups (id, name, official_institution_id, archived, created_at, updated_at) '
        'VALUES (?, ?, NULL, 0, ?, ?)',
        [id, name, t, t]);
    return id;
  }

  void seedJoin(String groupId, String institutionId) {
    db.execute(
        'INSERT INTO salary_group_membership_events (id, group_id, institution_id, action, effective_from, '
        'effective_timezone, supersedes_event_id, reason, created_at) VALUES (?,?,?,?,?,?,?,?,?)',
        ['evt-$groupId-$institutionId', groupId, institutionId, 'join', '2026-11-01', 'Asia/Shanghai', null, '历史加入', t]);
    db.execute('UPDATE salary_institutions SET calculation_group_id = ? WHERE id = ?', [groupId, institutionId]);
  }

  TutoringClass student(String name, String institutionId, {String grade = 'senior_1'}) =>
      tutoring.upsertStudent(name: name, subject: '数学', gradeLevel: grade, institutionId: institutionId);

  TutoringSession lesson(String classId, String utc, int minutes, {String grade = 'senior_1'}) => repo.upsertSession(
      classId: classId,
      scheduledAt: utc,
      actualStart: utc,
      status: TutoringSessionStatus.completed,
      durationMinutes: minutes,
      lessonType: LessonType.regular,
      completionSnapshot: '{"gradeLevel":"$grade"}',
      nowIso: now.toIso8601String());

  RulesFramework rules() => RulesFramework(db, now: () => now);
  int? fen(String sessionId) => rules().sessionSalaries()[sessionId]?.previewFen;
  String? blocked(String sessionId) =>
      rules().preview().blocked.where((b) => b['sessionId'] == sessionId).map((b) => b['code'] as String).firstOrNull;

  void retiredDefinition(String id, String owner, String type) {
    final parts = id.split(':');
    db.execute(
        "INSERT INTO custom_field_definitions VALUES(?, ?, ?, ?, ?, ?, '', '{}', 'retired', ?, ?)",
        [id, parts[0], parts[1], int.parse(parts[2]), owner, type, t, t]);
  }

  void rawValue(String definition, String owner, String ownerId, String? value) => db.execute(
      'INSERT INTO custom_field_values VALUES(?, ?, ?, ?, ?)', [definition, owner, ownerId, value, t]);

  group('custom fields', () {
    test('namespaced IDs, alias reads, type changes need explicit mapping, other packages never mix', () {
      institution('inst-f', fields);
      institution('inst-g', fieldsB);
      final s1 = student('甲', 'inst-f');
      final s3 = student('丙', 'inst-g');
      final f1 = lesson(s1.id, '2026-11-02T02:00:00.000Z', 60);
      final g1 = lesson(s3.id, '2026-11-02T03:00:00.000Z', 60);
      final svc = CustomFieldService(db, now: () => now)..syncDefinitions();
      expect(
          db.select("SELECT id FROM custom_field_definitions WHERE status = 'active' ORDER BY id").map((r) => r['id']),
          containsAll(['$fields:renewed:1', '$fields:allowance:2', '$fieldsB:renewed:1']));

      final studentDecls = svc.declsFor('inst-f', 'student').map((x) => x.decl).toList();
      expect(studentDecls.map((d) => d.id), ['$fields:renewed:1', '$fields:allowance:2', '$fields:studentLevel:1']);
      // 字段改名：旧 key level 的值通过 aliases 读给 studentLevel。
      retiredDefinition('$fields:level:1', 'student', 'enum');
      rawValue('$fields:level:1', 'student', s1.id, '"A"');
      expect(svc.values('student', s1.id, studentDecls)['$fields:studentLevel:1'], 'A');
      svc.save('student', s1.id, {studentDecls.first: true});
      expect(() => svc.save('student', s1.id, {studentDecls[1]: Rational.tryParseDecimal('1.234')}),
          throwsA(isA<AppException>()));
      expect(fen(f1.id), 9000 + 1000 + 500);

      // 改类型（allowance:1 文本 → allowance:2 金额）：未迁移前该生的课停止计算，旧值保留。
      retiredDefinition('$fields:allowance:1', 'student', 'text');
      rawValue('$fields:allowance:1', 'student', s1.id, '"高"');
      expect(blocked(f1.id), 'E_FIELD_MIGRATION');
      final pending = svc.pendingMigrations(svc.institutionScope('inst-f')!);
      expect(pending.map((m) => [m.decl.id, m.ownerId, m.suggestion]), [
        ['$fields:allowance:2', s1.id, null]
      ]);
      svc.applyMappings([(item: pending.single, value: Rational.tryParseDecimal('12.5'))]);
      expect(blocked(f1.id), isNull);
      expect(fen(f1.id), 9000 + 1000 + 1250 + 500);
      expect(db.select("SELECT value FROM custom_field_values WHERE definition_id = '$fields:allowance:1'").single['value'], '"高"');

      // 另一个规则包的同名字段：互不影响。
      final bDecls = svc.declsFor('inst-g', 'student').map((x) => x.decl).toList();
      svc.save('student', s3.id, {bDecls.first: false});
      rawValue('$fields:renewed:1', 'student', s3.id, 'true');
      expect(fen(g1.id), 9000);

      // 机构换用另一个规则包：旧字段只停用、值保留；同名旧值必须显式映射（D34），映射为空也算明确。
      RulesInstitutionService(db, now: () => now)
          .apply(institutionId: 'inst-f', target: target(fieldsB), choice: RuleEffectiveChoice.monthStart);
      expect(db.select("SELECT status FROM custom_field_definitions WHERE id = '$fields:renewed:1'").single['status'], 'retired');
      expect(db.select("SELECT COUNT(*) AS n FROM custom_field_values WHERE definition_id LIKE '$fields:%'").single['n'], 5);
      expect(blocked(f1.id), 'E_FIELD_MIGRATION');
      final cross = svc.pendingMigrations(svc.institutionScope('inst-f')!);
      expect(cross.map((m) => m.decl.id).toSet(),
          {'$fieldsB:renewed:1', '$fieldsB:allowance:2', '$fieldsB:studentLevel:1'});
      expect(cross.firstWhere((m) => m.decl.key == 'studentLevel').suggestion, 'A');
      expect(cross.firstWhere((m) => m.decl.key == 'renewed').suggestion, true);
      svc.applyMappings([for (final m in cross) (item: m, value: m.decl.key == 'renewed' ? m.suggestion : null)]);
      expect(blocked(f1.id), isNull);
      expect(fen(f1.id), 9000 + 1000);
    });

    test('rules-only fields are not written when the server does not declare the framework', () {
      institution('inst-f', fields);
      final s1 = student('甲', 'inst-f');
      rulesFrameworkProbe = () => false;
      final svc = CustomFieldService(db, now: () => now)..syncDefinitions();
      expect(db.select('SELECT 1 FROM custom_field_definitions'), isEmpty);
      final decl = customFieldDecls(file(fields)).first;
      expect(() => svc.save('student', s1.id, {decl: true}),
          throwsA(isA<AppException>().having((e) => e.message, 'message', rulesUnsupportedReason)));
    });
  });

  group('calculation groups', () {
    test('membership history with D20 dates, group-level rules and a single owner per line', () {
      institution('inst-1', cum);
      institution('inst-2', cum);
      final u1 = student('乙', 'inst-1');
      final u2 = student('丁', 'inst-2');
      lesson(u1.id, '2026-11-03T02:00:00.000Z', 600);
      lesson(u2.id, '2026-11-04T02:00:00.000Z', 180);
      final svc = SalaryGroupService(db, now: () => now);
      expect(() => svc.create('文小星主合同'),
          throwsA(isA<AppException>().having((e) => e.message, 'message', '不能再新建计薪组')));
      final g = seedGroup('文小星主合同');
      expect(svc.candidates().map((c) => c.id), ['inst-1', 'inst-2']);
      final preview = svc.previewMembership(
          groupId: g, institutionId: 'inst-1', join: true, choice: RuleEffectiveChoice.monthStart);
      expect(preview.effectiveFrom, '2026-11-01');
      expect(
          () => svc.changeMembership(groupId: g, institutionId: 'inst-1', join: true, choice: RuleEffectiveChoice.monthStart),
          throwsA(isA<AppException>().having((e) => e.message, 'message', '不能再加入计薪组')));
      seedJoin(g, 'inst-1');
      seedJoin(g, 'inst-2');
      expect(svc.group(g)!.members.keys, ['inst-1', 'inst-2']);

      expect(() => svc.applyRule(groupId: g, target: target(cum), choice: RuleEffectiveChoice.monthStart),
          throwsA(isA<AppException>()));
      expect(() => RulesInstitutionService.requireInstitutionPackage(file(groupPkg)), throwsA(isA<AppException>()));
      final ruleDiff = svc.previewRule(groupId: g, target: target(groupPkg), choice: RuleEffectiveChoice.monthStart);
      expect(ruleDiff.effectiveFrom, '2026-11-01');
      expect(
          ruleDiff.diff.periods.where((d) => d.group).map((d) => [d.scopeName, d.lineId, d.beforeFen, d.afterFen]),
          [['文小星主合同', 'overtime_bonus', 0, 20000]]);
      svc.applyRule(groupId: g, target: target(groupPkg), choice: RuleEffectiveChoice.monthStart);
      final periods = rules().preview().periods;
      expect(periods.where((x) => x['scope'] == 'group').single['scopeId'], g);
      expect(
          periods.where((x) => x['scope'] == 'institution').expand((x) => (x['lines'] as List).cast<Map>()).map((l) => l['lineId']),
          everyElement('lesson_count_bonus'));
      expect(db.select("SELECT status FROM custom_field_definitions WHERE id = '$groupPkg:level:1'").single['status'], 'active');

      // 已锁定期间不重新分组：11 月组级期间已锁定，移出从 12 月 1 日起。
      db.execute(
          "INSERT INTO salary_period_records(id, calculation_scope, scope_id, period_type, period_key, period_start, period_end, period_timezone, "
          "line_id, settlement, amount_fen, status, locked_at, created_at, updated_at) VALUES('pr', 'group', ?, 'calendar_month', '2026-11', "
          "'2026-11-01', '2026-12-01', 'Asia/Shanghai', 'overtime_bonus', 'lock_on_period_end', 20000, 'locked', ?, ?, ?)",
          [g, t, t, t]);
      final date = svc.membershipDate(g, 'inst-2', RuleEffectiveChoice.monthStart);
      expect(date.from, '2026-12-01');
      expect(date.note, contains('已锁定'));
      svc.changeMembership(groupId: g, institutionId: 'inst-2', join: false, choice: RuleEffectiveChoice.monthStart);
      expect([svc.groupAt('inst-2', '2026-11-30'), svc.groupAt('inst-2', '2026-12-01')], [g, null]);
      expect(svc.history(g).map((h) => [h.institutionName, h.join, h.effectiveFrom]), [
        ['机构inst-2', false, '2026-12-01'],
        ['机构inst-2', true, '2026-11-01'],
        ['机构inst-1', true, '2026-11-01'],
      ]);
      expect(() => svc.archive(g), throwsA(isA<AppException>()));
    });

    test('groups are disabled with the same reason on a server without the framework', () {
      rulesFrameworkProbe = () => false;
      expect(() => SalaryGroupService(db, now: () => now).create('组'),
          throwsA(isA<AppException>().having((e) => e.message, 'message', rulesUnsupportedReason)));
    });
  });

  group('student reclassification', () {
    test('grade mapping is required; earlier lessons, settled lessons and locked periods stay; group diff is shown', () {
      institution('inst-a', cum, grades: ['senior_1', 'senior_2']);
      institution('inst-b', cum);
      final v1 = student('戊', 'inst-a', grade: 'senior_2');
      final w1 = student('己', 'inst-b');
      final early = lesson(v1.id, '2026-11-05T02:00:00.000Z', 60, grade: 'senior_2');
      final later = lesson(v1.id, '2026-11-12T02:00:00.000Z', 60, grade: 'senior_2');
      final settled = lesson(v1.id, '2026-11-15T02:00:00.000Z', 60, grade: 'senior_2');
      lesson(w1.id, '2026-11-06T02:00:00.000Z', 180);
      final groups = SalaryGroupService(db, now: () => now);
      final g = seedGroup('文小星');
      seedJoin(g, 'inst-b');
      groups.applyRule(groupId: g, target: target(groupPkg), choice: RuleEffectiveChoice.monthStart);
      final s = rules().preview().sessions.firstWhere((x) => x['sessionId'] == settled.id);
      db.execute(
          "INSERT INTO salary_ledger_entries(id, source_type, source_id, scope_id, period_key, line_id, amount_fen, revision_id, status, "
          "output_hash, confirmed_at, settled_at, created_at) VALUES('le', 'session', ?, 'inst-a', '2026-11', 'regular', ?, 'r-inst-a', 'settled', ?, ?, ?, ?)",
          [settled.id, s['totalFen'], s['outputHash'], t, t, t]);
      final earlyFen = fen(early.id);

      final svc = StudentReclassificationService(db, now: () => now);
      expect(svc.effectiveDate(ReclassEffectiveChoice.monthStart), '2026-11-01');
      expect(svc.studentsByInstitution()['inst-a']!.map((x) => x.id), [v1.id]);
      final unmapped = svc.plan(studentIds: [v1.id], targetInstitutionId: 'inst-b', effectiveFrom: '2026-11-10');
      expect([unmapped.missingGrades, unmapped.ready], [['senior_2'], false]);
      expect(() => svc.apply(unmapped), throwsA(isA<AppException>()));

      final plan = svc.plan(
          studentIds: [v1.id], targetInstitutionId: 'inst-b', effectiveFrom: '2026-11-10', gradeMapping: {'senior_2': 'senior_1'});
      expect([plan.ready, plan.frameworkMode, plan.moved, plan.kept], [true, true, [later.id], [settled.id]]);
      expect(plan.diff!.sessions.map((d) => [d.sessionId, d.beforeInstitution, d.afterInstitution]), [
        [later.id, 'inst-a', 'inst-b']
      ]);
      // 目标机构属于计薪组：组级金额差异一起展示（组内 3 小时 → 4 小时，超出 1 小时 × 20）。
      expect(plan.diff!.periods.where((d) => d.group).map((d) => [d.lineId, d.beforeFen, d.afterFen]), [
        ['overtime_bonus', 0, 2000]
      ]);
      svc.apply(plan);
      Map<String, Object?> row(String id) =>
          Map.of(db.select('SELECT institution_id, completion_snapshot FROM tutoring_sessions WHERE id = ?', [id]).single);
      expect([row(early.id)['institution_id'], row(later.id)['institution_id'], row(settled.id)['institution_id']],
          ['inst-a', 'inst-b', 'inst-a']);
      expect(row(later.id)['completion_snapshot'], contains('"gradeLevel":"senior_1"'));
      expect(repo.classById(v1.id)!.institutionId, 'inst-b');
      expect(repo.classById(v1.id)!.gradeLevel, 'senior_1');
      expect(fen(early.id), earlyFen);
      expect(rules().sessionSalaries()[settled.id]!.status, 'settled');
      expect(svc.history(v1.id).map((h) => [h.institutionId, h.from, h.to, h.lessons]), [
        ['inst-a', '2026-11-05', '2026-11-05', 1],
        ['inst-b', '2026-11-12', '2026-11-12', 1],
        ['inst-a', '2026-11-15', '2026-11-15', 1],
      ]);
    });

    test('legacy institutions cannot take new students; historical students may move to a rules institution', () {
      institution('legacy-a', cum, rules: false);
      institution('legacy-b', cum, rules: false);
      institution('inst-r', cum);
      expect(
        () => tutoring.upsertStudent(
            name: '庚', subject: '数学', gradeLevel: 'senior_1', institutionId: 'legacy-a'),
        throwsA(isA<AppException>()),
      );
      final x = repo.upsertClass(
        name: '庚',
        subject: '数学',
        gradeLevel: 'senior_1',
        institutionId: 'legacy-a',
        nowIso: now.toIso8601String(),
      );
      final xLesson = repo.upsertSession(
          classId: x.id,
          scheduledAt: '2026-11-12T02:00:00.000Z',
          actualStart: '2026-11-12T02:00:00.000Z',
          status: TutoringSessionStatus.completed,
          durationMinutes: 60,
          lessonType: LessonType.regular,
          nowIso: now.toIso8601String());
      repo.upsertUnsettledSalaryRecord(
        sessionId: xLesson.id,
        calculatedAmount: 90,
        nowIso: now.toIso8601String(),
      );
      final svc = StudentReclassificationService(db, now: () => now);
      expect(() => svc.plan(studentIds: [x.id], targetInstitutionId: 'legacy-b', effectiveFrom: '2026-11-01'),
          throwsA(isA<AppException>()));
      expect(svc.plan(studentIds: [x.id], targetInstitutionId: 'inst-r', effectiveFrom: '2026-11-01').ready, true);
      expect(repo.listSalaryRecords().single.calculatedAmount, 90);
      rulesFrameworkProbe = () => false;
      expect(() => svc.plan(studentIds: [x.id], targetInstitutionId: 'inst-r', effectiveFrom: '2026-11-01'),
          throwsA(isA<AppException>().having((e) => e.message, 'message', contains(rulesUnsupportedReason))));
      rulesFrameworkProbe = () => true;
      final rate = tutoring.upsertStudent(name: '辛', subject: '数学', gradeLevel: 'senior_1', customHourlyRate: 150);
      expect(() => svc.plan(studentIds: [rate.id], targetInstitutionId: 'legacy-b', effectiveFrom: '2026-11-01'),
          throwsA(isA<AppException>()));
      expect(svc.plan(studentIds: [rate.id], targetInstitutionId: 'inst-r', effectiveFrom: '2026-11-01').ready, true);
    });
  });
}
