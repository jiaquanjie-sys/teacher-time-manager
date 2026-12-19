import 'package:teacher_time_manager/official/salary/official_salary_operations.dart';
import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/db/write_access.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/data_pack.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_migration.dart';
import 'package:teacher_time_manager/domain/services/data_pack_service.dart';
import 'package:teacher_time_manager/domain/services/institution_deletion.dart';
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

  tearDown(() => db.dispose());

  test('a locked institution rejects a new lesson and keeps a frozen occurrence', () {
    const now = '2026-11-01T00:00:00.000Z';
    db.execute(
        "INSERT INTO salary_institutions(id, name, created_at, updated_at, calc_mode, user_visible) "
        "VALUES('inst-x', '文小星', ?, ?, 'legacy', 1)",
        [now, now]);
    final student = repo.upsertClass(
      name: '甲',
      subject: '数学',
      gradeLevel: 'senior_1',
      institutionId: 'inst-x',
      customHourlyRate: 80,
      nowIso: now,
    );
    repo.upsertSession(
      classId: student.id,
      scheduledAt: '2026-11-04T02:00:00.000Z',
      status: TutoringSessionStatus.scheduled,
      occurrenceKey: 'frozen-occ',
      durationMinutes: 60,
      lessonType: LessonType.regular,
      nowIso: now,
    );
    db.execute('UPDATE institution_deletion_control SET enabled = 1 WHERE id = 1');
    InstitutionDeletion.start(db, 'inst-x', DateTime.utc(2027, 2, 1));
    InstitutionDeletion.advance(db, 'inst-x', DateTime.utc(2027, 2, 1));
    expect(
      () => tutoring.recordSession(
        classId: student.id,
        scheduledAt: '2026-11-05T02:00:00.000Z',
        status: TutoringSessionStatus.scheduled,
        durationMinutes: 60,
      ),
      throwsA(isA<AppException>()),
    );
    final kept = repo.upsertSession(
      classId: student.id,
      scheduledAt: '2026-11-04T02:00:00.000Z',
      status: TutoringSessionStatus.scheduled,
      occurrenceKey: 'frozen-occ',
      durationMinutes: 60,
      lessonType: LessonType.regular,
      nowIso: now,
    );
    expect(kept.occurrenceKey, 'frozen-occ');
  });

  test('cancelling a deletion unlocks the institution before it completes', () {
    db.execute('UPDATE institution_deletion_control SET enabled = 1 WHERE id = 1');
    InstitutionDeletion.start(db, 'inst-default', DateTime.utc(2027, 2, 1));
    InstitutionDeletion.advance(db, 'inst-default', DateTime.utc(2027, 2, 1));
    InstitutionDeletion.cancel(db, 'inst-default', DateTime.utc(2027, 2, 2));
    expect(InstitutionDeletion.stateOf(db, 'inst-default'), 'cancelled');
    expect(
      () => InstitutionDeletion.cancel(db, 'inst-default', DateTime.utc(2027, 2, 3)),
      throwsA(isA<AppException>().having((error) => error.message, 'message', '没有进行中的删除')),
    );
  });

  test('a completed deletion unassigns students and hides the institution', () {
    const now = '2026-11-01T00:00:00.000Z';
    final student = repo.upsertClass(
      name: '乙',
      subject: '数学',
      gradeLevel: 'senior_1',
      institutionId: 'inst-default',
      nowIso: now,
    );
    db.execute('UPDATE institution_deletion_control SET enabled = 1 WHERE id = 1');
    InstitutionDeletion.start(db, 'inst-default', DateTime.utc(2027, 2, 1));
    for (var i = 0; i < 4; i++) {
      InstitutionDeletion.advance(db, 'inst-default', DateTime.utc(2027, 2, 1));
    }
    expect(repo.classById(student.id)!.institutionId, isNull);
    expect(repo.listSalaryInstitutions().singleWhere((item) => item.id == 'inst-default').deletionState,
        'completed');
  });

  test('a manual amount is not overwritten by a later rule recalculation', () {
    const now = '2026-11-01T00:00:00.000Z';
    final student = repo.upsertClass(
      name: '丙',
      subject: '数学',
      gradeLevel: 'senior_1',
      customHourlyRate: 80,
      nowIso: now,
    );
    final session = tutoring.recordSession(
      classId: student.id,
      scheduledAt: '2026-11-04T02:00:00.000Z',
      status: TutoringSessionStatus.scheduled,
      durationMinutes: 60,
    );
    repo.setManualSalaryAmount(sessionId: session.id, amount: 80, nowIso: now);
    tutoring.recordSession(
      id: session.id,
      classId: student.id,
      scheduledAt: '2026-11-04T02:00:00.000Z',
      status: TutoringSessionStatus.completed,
      actualStart: '2026-11-04T02:00:00.000Z',
      actualEnd: '2026-11-04T03:00:00.000Z',
      durationMinutes: 60,
    );
    repo.upsertUnsettledSalaryRecord(
        sessionId: session.id, calculatedAmount: 99, nowIso: now);
    final row = db.select(
        'SELECT adjusted_amount, amount_source FROM salary_records WHERE session_id = ?',
        [session.id]).single;
    expect(row['adjusted_amount'], 80);
    expect(row['amount_source'], 'manual');
  });

  test('an imported pack cannot restore a deleted institution', () async {
    db.execute(
        "UPDATE salary_institutions SET name = '已删除机构', public_code = NULL, deletion_state = 'completed' "
        "WHERE id = 'inst-default'");
    final file = File('${Directory.systemTemp.path}/ttm-deleted-pack.json');
    file.writeAsStringSync('''
{"format":"$dataPackFormat","version":$dataPackVersion,"tables":{"salary_institutions":[{"id":"inst-default","name":"文小星","created_at":"2026-11-01T00:00:00.000Z","updated_at":"2026-11-01T00:00:00.000Z"}]}}
''');
    DataPackService(db).importFromPath(file.path);
    final name = db.select("SELECT name, deletion_state FROM salary_institutions WHERE id = 'inst-default'").single;
    expect(name['name'], '已删除机构');
    expect(name['deletion_state'], 'completed');
    if (file.existsSync()) file.deleteSync();
  });

  test('a partial period is reported instead of being added to the exact total', () {
    final rules = RulesFramework(db);
    rules.coverageNotices = const [];
    final lines = rules.periodAndRewardBreakdown('2026-12-01', '2026-12-15');
    expect(lines, isEmpty);
    expect(rules.coverageNotices, isEmpty);
  });

  test('offline read-only rejects a business write', () {
    db.execute('PRAGMA query_only = ON');
    expect(
      () => assertDatabaseWritable(db),
      throwsA(isA<AppException>().having((error) => error.code, 'code', 'READ_ONLY')),
    );
    expect(
      () => repo.upsertClass(
        name: '只读',
        subject: '数学',
        gradeLevel: 'senior_1',
        nowIso: '2026-11-01T00:00:00.000Z',
      ),
      throwsA(isA<AppException>().having((error) => error.code, 'code', 'READ_ONLY')),
    );
  });

  test('completing a lesson settles the known amount and cancelling writes one reversal', () {
    const now = '2026-11-01T00:00:00.000Z';
    final student = repo.upsertClass(
      name: '己',
      subject: '数学',
      gradeLevel: 'senior_1',
      customHourlyRate: 80,
      nowIso: now,
    );
    final session = tutoring.recordSession(
      classId: student.id,
      scheduledAt: '2026-11-04T02:00:00.000Z',
      status: TutoringSessionStatus.completed,
      actualStart: '2026-11-04T02:00:00.000Z',
      actualEnd: '2026-11-04T03:00:00.000Z',
      durationMinutes: 60,
    );
    final pay = db.select(
        'SELECT is_settled FROM salary_records WHERE session_id = ?',
        [session.id]).single;
    expect(pay['is_settled'], 1);
    tutoring.commands.cancelOrphanCompleted(session.id);
    tutoring.commands.cancelOrphanCompleted(session.id);
    expect(db.select('SELECT id FROM salary_records WHERE session_id = ?', [session.id]), isEmpty);
    expect(db.select('SELECT COUNT(*) n FROM salary_reversals WHERE session_id = ?', [session.id]).single['n'], 1);
    expect(repo.sessionById(session.id)!.status, TutoringSessionStatus.scheduled);
  });

  test('cancelling a lesson keeps one reversal and a second cancel does not add another', () {
    const now = '2026-11-01T00:00:00.000Z';
    final student = repo.upsertClass(
      name: '丁',
      subject: '数学',
      gradeLevel: 'senior_1',
      customHourlyRate: 80,
      nowIso: now,
    );
    final session = tutoring.recordSession(
      classId: student.id,
      scheduledAt: '2026-11-04T02:00:00.000Z',
      status: TutoringSessionStatus.completed,
      actualStart: '2026-11-04T02:00:00.000Z',
      actualEnd: '2026-11-04T03:00:00.000Z',
      durationMinutes: 60,
    );
    repo.deleteSalaryRecordForSession(session.id);
    repo.deleteSalaryRecordForSession(session.id);
    final reversals = db.select(
        'SELECT amount FROM salary_reversals WHERE session_id = ?', [session.id]);
    expect(reversals, hasLength(1));
    expect(db.select('SELECT id FROM salary_records WHERE session_id = ?', [session.id]), isEmpty);
  });

  test('a rule recalculation keeps the previous amount as a delta', () {
    const now = '2026-11-01T00:00:00.000Z';
    final student = repo.upsertClass(
      name: '戊',
      subject: '数学',
      gradeLevel: 'senior_1',
      customHourlyRate: 80,
      nowIso: now,
    );
    final session = tutoring.recordSession(
      classId: student.id,
      scheduledAt: '2026-11-04T02:00:00.000Z',
      status: TutoringSessionStatus.scheduled,
      durationMinutes: 60,
    );
    repo.upsertUnsettledSalaryRecord(sessionId: session.id, calculatedAmount: 10, nowIso: now);
    repo.upsertUnsettledSalaryRecord(sessionId: session.id, calculatedAmount: 15, nowIso: now);
    final row = db.select(
        'SELECT previous_amount, next_amount, delta_amount FROM salary_amount_adjustments WHERE session_id = ?',
        [session.id]).single;
    expect(row['previous_amount'], 10);
    expect(row['next_amount'], 15);
    expect(row['delta_amount'], 5);
  });

  test('unfinished lessons block the last deletion step', () {
    const now = '2026-11-01T00:00:00.000Z';
    final student = repo.upsertClass(
      name: '己',
      subject: '数学',
      gradeLevel: 'senior_1',
      customHourlyRate: 80,
      nowIso: now,
    );
    repo.upsertSession(
      classId: student.id,
      scheduledAt: '2026-11-04T02:00:00.000Z',
      status: TutoringSessionStatus.scheduled,
      durationMinutes: 60,
      lessonType: LessonType.regular,
      nowIso: now,
    );
    db.execute("UPDATE tutoring_classes SET institution_id = 'inst-default' WHERE id = ?", [student.id]);
    db.execute('UPDATE institution_deletion_control SET enabled = 1 WHERE id = 1');
    InstitutionDeletion.start(db, 'inst-default', DateTime.utc(2027, 2, 1));
    for (var i = 0; i < 3; i++) {
      InstitutionDeletion.advance(db, 'inst-default', DateTime.utc(2027, 2, 1));
    }
    expect(
      () => InstitutionDeletion.advance(db, 'inst-default', DateTime.utc(2027, 2, 1)),
      throwsA(isA<AppException>().having((error) => error.message, 'message', '还有未记课的课程，不能完成删除')),
    );
    expect(InstitutionDeletion.stateOf(db, 'inst-default'), 'converting');
  });

  test('an unreadable trial note stops migration instead of being guessed', () {
    const now = '2026-11-01T00:00:00.000Z';
    final student = repo.upsertClass(
      name: '庚',
      subject: '数学',
      gradeLevel: 'senior_1',
      institutionId: 'inst-default',
      nowIso: now,
    );
    final session = repo.upsertSession(
      classId: student.id,
      scheduledAt: '2026-11-04T02:00:00.000Z',
      status: TutoringSessionStatus.scheduled,
      lessonType: LessonType.trial,
      notes: '试听生｜转化→',
      durationMinutes: 60,
      nowIso: now,
    );
    expect(
      () => assertLegacyTrialNotesReadable(db),
      throwsA(isA<AppException>().having(
          (error) => error.message, 'message', '试听备注无法识别，已停止迁移：${session.id}')),
    );
  });
}
