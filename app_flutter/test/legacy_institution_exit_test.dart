import 'package:teacher_time_manager/official/salary/official_salary_operations.dart';
import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';
import 'package:teacher_time_manager/domain/services/legacy_institution_exit.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';

void main() {
  late Database db;
  late Directory temp;
  late AgendaRepository repo;
  const pkg = 'fixture.ledger.cumulative';
  const t = '2026-03-01T00:00:00.000Z';

  setUp(() async {
    final root = findRepoRoot()!;
    db = sqlite3.openInMemory();
    const MigrationRunner().run(db, await FilesystemMigrationSource(root).loadAll());
    repo = AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db));
    temp = Directory.systemTemp.createTempSync('ttm-legacy-exit-');
    rulesFrameworkProbe = () => true;
    final package = File(p.join(root.path, 'server', 'test', 'fixtures', 'salary-ledger',
            'cumulative.ttmrule'))
        .readAsStringSync();
    final hash =
        (localSalaryEngine({'op': 'canonical', 'package': package})['result'] as Map)['contentHash']
            as String;
    db.execute(
      "INSERT INTO user_rule_packages VALUES(?, '1.0.0', ?, 'authored', NULL, ?, 0, ?, ?)",
      [pkg, hash, package, t, t],
    );
    db.execute(
      "INSERT INTO salary_institutions(id, name, created_at, updated_at, calc_mode, user_visible) "
      "VALUES('inst-rules', '目标规则机构', ?, ?, 'rules', 1)",
      [t, t],
    );
    db.execute(
      "INSERT INTO salary_institution_grade_rates(institution_id, grade_level, hourly_rate, grade_label) "
      "VALUES('inst-rules', 'senior_1', 0, '高一')",
    );
    db.execute(
      "INSERT INTO institution_rule_revisions VALUES('r-rules', 'inst-rules', ?, '1.0.0', 'user', ?, '{}', '', ?)",
      [pkg, hash, t],
    );
    for (final stage in ['session', 'obligation', 'period']) {
      db.execute(
        "INSERT INTO institution_rule_effective_events(id, institution_id, stage, revision_id, effective_from, created_at) "
        "VALUES(?, 'inst-rules', ?, 'r-rules', '2026-03-01', ?)",
        ['e-$stage', stage, t],
      );
    }
  });

  tearDown(() {
    rulesFrameworkProbe = null;
    db.dispose();
    temp.deleteSync(recursive: true);
  });

  String seedLegacyAccount({bool pendingReward = false}) {
    final student = repo.upsertClass(
      name: '历史学生',
      subject: '数学',
      gradeLevel: 'senior_1',
      institutionId: 'inst-default',
      nowIso: t,
    );
    final done = repo.upsertSession(
      classId: student.id,
      scheduledAt: '2026-02-01T02:00:00.000Z',
      actualStart: '2026-02-01T02:00:00.000Z',
      actualEnd: '2026-02-01T03:00:00.000Z',
      status: TutoringSessionStatus.completed,
      durationMinutes: 60,
      lessonType: LessonType.regular,
      institutionId: 'inst-default',
      nowIso: t,
    );
    repo.upsertUnsettledSalaryRecord(
      sessionId: done.id,
      calculatedAmount: 90,
      nowIso: t,
    );
    db.execute(
      "UPDATE salary_records SET is_settled = 1, settled_at = ? WHERE session_id = ?",
      [t, done.id],
    );
    final open = repo.upsertSession(
      classId: student.id,
      scheduledAt: '2026-02-02T02:00:00.000Z',
      actualStart: '2026-02-02T02:00:00.000Z',
      actualEnd: '2026-02-02T03:00:00.000Z',
      status: TutoringSessionStatus.completed,
      durationMinutes: 60,
      lessonType: LessonType.regular,
      institutionId: 'inst-default',
      nowIso: t,
    );
    repo.upsertUnsettledSalaryRecord(
      sessionId: open.id,
      calculatedAmount: 90,
      nowIso: t,
    );
    repo.upsertSession(
      classId: student.id,
      scheduledAt: '2026-03-10T02:00:00.000Z',
      status: TutoringSessionStatus.scheduled,
      durationMinutes: 60,
      lessonType: LessonType.regular,
      institutionId: 'inst-default',
      nowIso: t,
    );
    repo.upsertSession(
      classId: student.id,
      scheduledAt: '2026-03-11T02:00:00.000Z',
      status: TutoringSessionStatus.cancelled,
      durationMinutes: 60,
      lessonType: LessonType.regular,
      institutionId: 'inst-default',
      nowIso: t,
    );
    if (pendingReward) {
      repo.upsertSession(
        classId: student.id,
        scheduledAt: '2026-02-03T02:00:00.000Z',
        actualStart: '2026-02-03T02:00:00.000Z',
        status: TutoringSessionStatus.completed,
        durationMinutes: 40,
        lessonType: LessonType.trial,
        notes: '历史学生｜转化→${student.id}｜奖励待:1.67',
        institutionId: 'inst-default',
        nowIso: t,
      );
    }
    return student.id;
  }

  test('preview does not auto-match by name and keeps unsettled history unsettled', () {
    seedLegacyAccount();
    db.execute("UPDATE salary_institutions SET name = '目标规则机构' WHERE id = 'inst-default'");
    db.execute("UPDATE salary_institutions SET calc_mode = 'rules' WHERE id = 'inst-ruixue'");
    final service = LegacyInstitutionExitService(db);
    expect(service.legacyInstitutions().map((row) => row['id']), contains('inst-default'));
    expect(service.rulesTargets().map((row) => row['id']), contains('inst-rules'));
    final preview = service.preview(
      sourceInstitutionId: 'inst-default',
      targetInstitutionId: 'inst-rules',
    );
    expect(preview.studentCount, 1);
    expect(preview.frozenRecordCount, 2);
    expect(preview.frozenAmount, 180);
    expect(preview.settledCount, 1);
    expect(preview.unsettledCount, 1);
    expect(preview.unrecordedCount, 1);
    expect(preview.canDelete, isTrue);
  });

  test('pending conversion reward blocks deletion and is not auto-paid', () {
    seedLegacyAccount(pendingReward: true);
    final service = LegacyInstitutionExitService(db);
    final preview = service.preview(
      sourceInstitutionId: 'inst-default',
      targetInstitutionId: 'inst-rules',
    );
    expect(preview.pendingRewards, isNotEmpty);
    expect(preview.canDelete, isFalse);
    expect(
      () => service.apply(
        sourceInstitutionId: 'inst-default',
        targetInstitutionId: 'inst-rules',
      ),
      throwsA(isA<AppException>()),
    );
    expect(
      db.select("SELECT deletion_state FROM salary_institutions WHERE id = 'inst-default'").first['deletion_state'],
      isNot('completed'),
    );
  });

  test('exit freezes amounts, transfers unrecorded lessons, and retry does not duplicate', () {
    seedLegacyAccount();
    final service = LegacyInstitutionExitService(db, now: () => DateTime.utc(2026, 3, 12));
    final backup = service.backupTo(temp.path);
    expect(File(backup).existsSync(), isTrue);
    final before = service.preview(
      sourceInstitutionId: 'inst-default',
      targetInstitutionId: 'inst-rules',
    );
    service.apply(
      sourceInstitutionId: 'inst-default',
      targetInstitutionId: 'inst-rules',
      backupPath: backup,
    );
    final records = db.select(
      'SELECT calculated_amount, is_settled, legacy_frozen FROM salary_records ORDER BY calculated_amount, is_settled',
    );
    expect(records, hasLength(2));
    expect(records.every((row) => row['legacy_frozen'] == 1), isTrue);
    expect(records.map((row) => row['calculated_amount']), [90, 90]);
    expect(records.where((row) => row['is_settled'] == 1), hasLength(1));
    expect(records.where((row) => row['is_settled'] == 0), hasLength(1));
    expect(
      db.select("SELECT institution_id FROM tutoring_classes WHERE name = '历史学生'").single['institution_id'],
      'inst-rules',
    );
    expect(
      db.select("SELECT COUNT(*) n FROM tutoring_sessions WHERE status = 'scheduled' AND institution_id = 'inst-rules'").single['n'],
      1,
    );
    expect(
      db.select("SELECT COUNT(*) n FROM tutoring_sessions WHERE status = 'cancelled'").single['n'],
      1,
    );
    expect(
      db.select("SELECT deletion_state FROM salary_institutions WHERE id = 'inst-default'").single['deletion_state'],
      'completed',
    );
    expect(
      db.select("SELECT calc_mode FROM salary_institutions WHERE id = 'inst-rules'").single['calc_mode'],
      'rules',
    );
    service.apply(
      sourceInstitutionId: 'inst-default',
      targetInstitutionId: 'inst-rules',
      backupPath: backup,
    );
    expect(db.select('SELECT COUNT(*) n FROM salary_records').single['n'], 2);
    expect(before.frozenAmount, 180);
    final rulesSessions = RulesFramework(db).loadState()['sessions'] as List;
    expect(
      rulesSessions.where((row) => (row as Map)['status'] == 'completed'),
      isEmpty,
      reason: '已记旧课次不能进入新机构规则计算',
    );
    expect(
      rulesSessions.where((row) => (row as Map)['status'] == 'scheduled'),
      hasLength(1),
    );
  });

  test('plain exit deletes pending rewards, unassigns leftover data, and freezes history', () {
    final leftoverId = seedLegacyAccount(pendingReward: true);
    final moved = repo.upsertClass(
      name: '已转学生',
      subject: '数学',
      gradeLevel: 'senior_1',
      institutionId: 'inst-rules',
      nowIso: t,
    );
    final movedDone = repo.upsertSession(
      classId: moved.id,
      scheduledAt: '2026-02-04T02:00:00.000Z',
      actualStart: '2026-02-04T02:00:00.000Z',
      actualEnd: '2026-02-04T03:00:00.000Z',
      status: TutoringSessionStatus.completed,
      durationMinutes: 60,
      lessonType: LessonType.regular,
      institutionId: 'inst-default',
      nowIso: t,
    );
    repo.upsertUnsettledSalaryRecord(
      sessionId: movedDone.id,
      calculatedAmount: 80,
      nowIso: t,
    );
    db.execute(
      "UPDATE tutoring_sessions SET institution_id = 'inst-default' WHERE id = ?",
      [movedDone.id],
    );
    final movedOpen = repo.upsertSession(
      classId: moved.id,
      scheduledAt: '2026-03-12T02:00:00.000Z',
      status: TutoringSessionStatus.scheduled,
      durationMinutes: 60,
      lessonType: LessonType.regular,
      institutionId: 'inst-default',
      nowIso: t,
    );
    db.execute(
      "UPDATE tutoring_sessions SET institution_id = 'inst-default' WHERE id = ?",
      [movedOpen.id],
    );
    db.execute("UPDATE salary_institutions SET calc_mode = 'rules' WHERE id = 'inst-ruixue'");
    db.execute(
      "INSERT INTO salary_rewards(id, institution_id, student_name, amount, hours, source_session_id, created_at, updated_at) "
      "VALUES('rw-keep', 'inst-default', '转化奖励', 125.25, 0, ?, ?, ?)",
      [movedDone.id, t, t],
    );
    final service = LegacyInstitutionExitService(db, now: () => DateTime.utc(2026, 3, 12));
    final preview = service.preview(
      sourceInstitutionId: 'inst-default',
      unassignRemaining: true,
      deletePendingRewards: true,
    );
    expect(preview.canDelete, isTrue);
    expect(preview.pendingRewards, isNotEmpty);
    expect(preview.frozenRecordCount, 3);
    expect(preview.frozenAmount, 260);
    service.applyPlainDataExit(sourceInstitutionId: 'inst-default');
    expect(
      db.select("SELECT institution_id FROM tutoring_classes WHERE id = ?", [leftoverId]).single['institution_id'],
      isNull,
    );
    expect(
      db.select("SELECT institution_id FROM tutoring_classes WHERE id = ?", [moved.id]).single['institution_id'],
      'inst-rules',
    );
    expect(
      db.select("SELECT institution_id FROM tutoring_sessions WHERE id = ?", [movedDone.id]).single['institution_id'],
      'inst-default',
    );
    expect(
      db.select("SELECT COUNT(*) n FROM tutoring_sessions WHERE class_id = ? AND status = 'scheduled' AND institution_id = 'inst-rules'", [moved.id]).single['n'],
      1,
    );
    expect(
      db.select("SELECT notes FROM tutoring_sessions WHERE lesson_type = 'trial' AND notes LIKE '%历史学生%'").single['notes'],
      contains('奖励禁用'),
    );
    expect(
      db.select("SELECT notes FROM tutoring_sessions WHERE lesson_type = 'trial' AND notes LIKE '%历史学生%'").single['notes'],
      isNot(contains('奖励待:')),
    );
    final records = db.select(
      'SELECT calculated_amount, is_settled, legacy_frozen FROM salary_records ORDER BY calculated_amount, is_settled',
    );
    expect(records, hasLength(3));
    expect(records.every((row) => row['legacy_frozen'] == 1), isTrue);
    expect(records.map((row) => row['calculated_amount']), [80, 90, 90]);
    expect(records.where((row) => row['is_settled'] == 1), hasLength(1));
    expect(
      db.select("SELECT amount FROM salary_rewards WHERE id = 'rw-keep'").single['amount'],
      125.25,
    );
    expect(
      db.select("SELECT name, deletion_state, user_visible FROM salary_institutions WHERE id = 'inst-default'").single,
      containsPair('deletion_state', 'completed'),
    );
    expect(RulesScope.hasLegacyPayroll(db), isFalse);
    service.applyPlainDataExit(sourceInstitutionId: 'inst-default');
    expect(db.select('SELECT COUNT(*) n FROM salary_records').single['n'], 3);
    expect(db.select('SELECT COUNT(*) n FROM salary_rewards').single['n'], 1);
  });

  test('legacy institution cannot take new students or new recording', () {
    expect(
      () => TutoringService(repo, salary: OfficialSalaryOperations(repo)).upsertInstitution(
        name: '新旧机构',
        gradeRates: const [],
      ),
      throwsA(isA<AppException>()),
    );
    expect(
      () => TutoringService(repo, salary: OfficialSalaryOperations(repo)).upsertStudent(
        name: '新学生',
        gradeLevel: 'senior_1',
        institutionId: 'inst-default',
      ),
      throwsA(isA<AppException>()),
    );
  });
}
