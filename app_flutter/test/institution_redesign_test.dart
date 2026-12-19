import 'package:teacher_time_manager/official/salary/official_salary_operations.dart';
import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_groups.dart';
import 'package:teacher_time_manager/domain/services/institution_deletion.dart';
import 'package:teacher_time_manager/domain/services/institution_salary.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';

void main() {
  late Database db;
  late AgendaRepository repo;
  late TutoringService tutoring;

  setUp(() async {
    final root = findRepoRoot()!;
    db = sqlite3.openInMemory();
    const MigrationRunner().run(db, await FilesystemMigrationSource(root).loadAll());
    repo = AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db));
    tutoring = TutoringService(repo, salary: OfficialSalaryOperations(repo), clock: FixedAppClock(DateTime.utc(2026, 11, 20)));
  });

  tearDown(() {
    rulesFrameworkProbe = null;
    db.dispose();
  });

  test('new salary groups and new joins are refused', () {
    rulesFrameworkProbe = () => true;
    final service = SalaryGroupService(db);
    expect(() => service.create('新组'),
        throwsA(isA<AppException>().having((e) => e.message, 'message', '不能再新建计薪组')));
  });

  test('a rules-mode trial does not create a hidden grade class', () {
    rulesFrameworkProbe = () => true;
    const now = '2026-11-01T00:00:00.000Z';
    db.execute(
        "INSERT INTO salary_institutions(id, name, created_at, updated_at, calc_mode, user_visible) "
        "VALUES('inst-x', '文小星', ?, ?, 'rules', 1)",
        [now, now]);
    final session = tutoring.recordTrialSession(
      studentName: '试听生',
      gradeLevel: 'senior_1',
      scheduledAt: '2026-11-04T02:00:00.000Z',
      institutionId: 'inst-x',
    );
    expect(repo.listClasses().any((item) => item.name.startsWith('试听课·')), isFalse);
    expect(repo.listClasses().any((item) => item.name == '试听记录'), isFalse);
    expect(session.classId, isEmpty);
    final stored = db.select(
        'SELECT class_id, institution_id FROM tutoring_sessions WHERE id = ?',
        [session.id]).single;
    expect(stored['class_id'], isNull);
    expect(stored['institution_id'], 'inst-x');
    expect(db.select('SELECT student_name FROM trial_lessons').single['student_name'], '试听生');
  });

  test('a custom rate lets an unassigned student be scheduled', () {
    final student = tutoring.upsertStudent(
      name: '议价生',
      subject: '数学',
      gradeLevel: 'senior_1',
      customHourlyRate: 80,
    );
    expect(student.institutionId, isNull);
    final schedule = tutoring.upsertSchedule(
      classId: student.id,
      startTime: '10:00',
      endTime: '11:00',
      effectiveFrom: '2026-03-02',
      recurrence: TutoringRecurrence.weekly,
      skipSchoolCheck: true,
    );
    expect(schedule.classId, student.id);
  });

  test('deletion and automatic cleanup stay off', () {
    expect(InstitutionDeletion.enabled(db), isFalse);
    expect(InstitutionDeletion.autoCleanEnabled(db), isFalse);
    expect(InstitutionDeletion.run(db, DateTime.parse('2027-02-01T00:00:00+08:00')), 0);
    expect(() => InstitutionDeletion.start(db, 'inst-default', DateTime.utc(2027, 2, 1)),
        throwsA(isA<AppException>().having((e) => e.message, 'message', '机构删除尚未开放')));
  });

  test('a completed deletion hides the old name and code', () {
    db.execute('UPDATE institution_deletion_control SET enabled = 1 WHERE id = 1');
    db.execute(
        "UPDATE salary_institutions SET public_code = 'ABCD2345', user_visible = 1 WHERE id = 'inst-default'");
    InstitutionDeletion.start(db, 'inst-default', DateTime.utc(2027, 2, 1));
    for (var i = 0; i < 4; i++) {
      InstitutionDeletion.advance(db, 'inst-default', DateTime.utc(2027, 2, 1));
    }
    final shown = repo.listSalaryInstitutions().singleWhere((item) => item.id == 'inst-default');
    expect(shown.deletionState, 'completed');
    expect(shown.name, '已删除机构');
    expect(formatInstitutionLabel(shown), '已删除机构');
    expect(shown.publicCode, isEmpty);
  });
}
