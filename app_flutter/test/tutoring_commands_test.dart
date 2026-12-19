import 'package:teacher_time_manager/official/salary/official_salary_operations.dart';
import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';

import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';
import 'package:teacher_time_manager/domain/services/occurrence_helpers.dart';
import 'package:teacher_time_manager/domain/services/tutoring_commands.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('canWriteFeedback only for completed tutoring with session', () {
    expect(
      canWriteFeedback(
        const AgendaBlock(
          id: 'p',
          title: '小明',
          start: '2026-03-02T00:00:00Z',
          end: '2026-03-02T01:00:00Z',
          category: AgendaCategory.tutoring,
          meta: AgendaBlockMeta(completionStatus: 'pending', sessionId: 's1'),
        ),
      ),
      isFalse,
    );
    expect(
      canWriteFeedback(
        const AgendaBlock(
          id: 'c',
          title: '小明',
          start: '2026-03-02T00:00:00Z',
          end: '2026-03-02T01:00:00Z',
          category: AgendaCategory.tutoring,
          meta: AgendaBlockMeta(completionStatus: 'completed', sessionId: 's1'),
        ),
      ),
      isTrue,
    );
  });

  test('canEditBlockColor covers school, tutoring and custom', () {
    expect(
      canEditBlockColor(
        const AgendaBlock(
          id: 's',
          title: '数学',
          start: '2026-03-02T00:00:00Z',
          end: '2026-03-02T01:00:00Z',
          category: AgendaCategory.school,
          meta: AgendaBlockMeta(courseId: 'c1'),
        ),
      ),
      isTrue,
    );
    expect(
      canEditBlockColor(
        const AgendaBlock(
          id: 't',
          title: '小明',
          start: '2026-03-02T00:00:00Z',
          end: '2026-03-02T01:00:00Z',
          category: AgendaCategory.tutoring,
          meta: AgendaBlockMeta(classId: 'cls1'),
        ),
      ),
      isTrue,
    );
    expect(
      canEditBlockColor(
        const AgendaBlock(
          id: 'c',
          title: '备课',
          start: '2026-03-02T00:00:00Z',
          end: '2026-03-02T01:00:00Z',
          category: AgendaCategory.custom,
          meta: AgendaBlockMeta(customTaskId: 'ct1'),
        ),
      ),
      isTrue,
    );
  });

  test('canDeleteLesson only for pending tutoring', () {
    const pending = AgendaBlock(
      id: 'p',
      title: '小明',
      start: '2026-03-02T10:00:00Z',
      end: '2026-03-02T11:00:00Z',
      category: AgendaCategory.tutoring,
      meta: AgendaBlockMeta(
        toggleable: true,
        completionStatus: 'pending',
        scheduleId: 'sch1',
        occurrenceDate: '2026-03-02',
      ),
    );
    expect(canDeleteLesson(pending), isTrue);

    const done = AgendaBlock(
      id: 'd',
      title: '小明',
      start: '2026-03-02T10:00:00Z',
      end: '2026-03-02T11:00:00Z',
      category: AgendaCategory.tutoring,
      meta: AgendaBlockMeta(
        toggleable: true,
        completionStatus: 'completed',
        scheduleId: 'sch1',
        occurrenceDate: '2026-03-02',
      ),
    );
    expect(canDeleteLesson(done), isFalse);

    const school = AgendaBlock(
      id: 's',
      title: '数学',
      start: '2026-03-02T08:00:00Z',
      end: '2026-03-02T08:45:00Z',
      category: AgendaCategory.school,
      meta: AgendaBlockMeta(courseId: 'c1'),
    );
    expect(canDeleteLesson(school), isFalse);
  });

  test('settled and schedule-missing blocks use safe action gates', () {
    const settled = AgendaBlock(
      id: 'settled',
      title: '小明',
      start: '2026-03-02T10:00:00Z',
      end: '2026-03-02T11:00:00Z',
      category: AgendaCategory.tutoring,
      meta: AgendaBlockMeta(
        toggleable: true,
        completionStatus: 'completed',
        sessionId: 'done',
        salarySettled: true,
      ),
    );
    expect(canCancelComplete(settled), isFalse);
    final settledOccurrence = AgendaBlock(
      id: 'settled-occurrence',
      title: '小明',
      start: '2026-03-02T10:00:00Z',
      end: '2026-03-02T11:00:00Z',
      category: AgendaCategory.tutoring,
      meta: AgendaBlockMeta(
        toggleable: true,
        completionStatus: 'completed',
        sessionId: 'done',
        scheduleId: 'sch1',
        occurrenceDate: '2026-03-02',
        salarySettled: true,
      ),
    );
    expect(canCancelComplete(settledOccurrence), isTrue);
    expect(canDeleteLesson(settledOccurrence), isFalse);

    const missing = AgendaBlock(
      id: 'missing',
      title: '小明',
      start: '2026-03-02T10:00:00Z',
      end: '2026-03-02T11:00:00Z',
      category: AgendaCategory.tutoring,
      meta: AgendaBlockMeta(
        toggleable: true,
        completionStatus: 'pending',
        scheduleId: 'deleted',
        occurrenceDate: '2026-03-02',
        scheduleMissing: true,
      ),
    );
    expect(canMarkComplete(missing), isFalse);
  });

  group('delete pending occurrence', () {
    late Database db;
    late AgendaRepository repo;
    late TutoringService service;
    late TutoringCommands commands;

    setUpAll(() async {
      await applyWorkaroundToOpenSqlite3OnOldAndroidVersions();
    });

    setUp(() async {
      final repoRoot = findRepoRoot();
      expect(repoRoot, isNotNull);
      final scripts = await FilesystemMigrationSource(repoRoot!).loadAll();
      db = sqlite3.openInMemory();
      const MigrationRunner().run(db, scripts);
      repo = AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db));
      service = TutoringService(repo, salary: OfficialSalaryOperations(repo));
      commands = TutoringCommands(repo, salary: OfficialSalaryOperations(repo));
    });

    tearDown(() => db.dispose());

    test('skip writes 单次取消 and hides that date only', () {
      final student = service.upsertStudent(
        name: '小明',
        subject: '数学',
        gradeLevel: 'senior_1',
        customHourlyRate: 80,
      );
      final schedule = service.upsertSchedule(
        classId: student.id,
        startTime: '10:00',
        endTime: '11:00',
        effectiveFrom: '2026-03-02',
        recurrence: TutoringRecurrence.weekly,
        skipSchoolCheck: true,
      );
      final start = DateTime(2026, 3, 2, 10);
      final end = DateTime(2026, 3, 2, 11);
      commands.deleteAgendaOccurrence(
        scheduleId: schedule.id,
        occurrenceDate: '2026-03-02',
        startIso: start.toUtc().toIso8601String(),
        endIso: end.toUtc().toIso8601String(),
      );

      final key = buildOccurrenceKey(schedule.id, '2026-03-02');
      expect(
        isOccurrenceSkipped(
            repo.listSessions(), key, schedule.id, '2026-03-02'),
        isTrue,
      );
      expect(
        isOccurrenceSkipped(
          repo.listSessions(),
          buildOccurrenceKey(schedule.id, '2026-03-09'),
          schedule.id,
          '2026-03-09',
        ),
        isFalse,
      );
    });

    test('weekly pending session is reused as the only skip record', () {
      final student = service.upsertStudent(
        name: '复用课次',
        subject: '数学',
        gradeLevel: 'senior_1',
        customHourlyRate: 80,
      );
      final schedule = service.upsertSchedule(
        classId: student.id,
        startTime: '10:00',
        endTime: '11:00',
        effectiveFrom: '2026-03-02',
        recurrence: TutoringRecurrence.weekly,
        skipSchoolCheck: true,
      );
      final start = DateTime(2026, 3, 2, 10);
      final end = DateTime(2026, 3, 2, 11);
      final pending = commands.updateOccurrenceTime(
        scheduleId: schedule.id,
        occurrenceDate: '2026-03-02',
        startIso: start.toUtc().toIso8601String(),
        endIso: end.toUtc().toIso8601String(),
      );

      commands.deleteAgendaOccurrence(
        scheduleId: schedule.id,
        occurrenceDate: '2026-03-02',
        startIso: start.toUtc().toIso8601String(),
        endIso: end.toUtc().toIso8601String(),
        sessionId: pending.id,
        occurrenceKey: pending.occurrenceKey,
      );

      final rows = repo
          .listSessions()
          .where((item) => item.linkedScheduleId == schedule.id)
          .toList();
      expect(rows, hasLength(1));
      expect(rows.single.id, pending.id);
      expect(rows.single.status, TutoringSessionStatus.cancelled);
      expect(rows.single.notes, contains(occurrenceSkipNote));
    });

    test('a completed lesson is settled and cancelling it reverses that salary', () {
      final student = service.upsertStudent(
        name: '已结算学生',
        subject: '数学',
        gradeLevel: 'senior_1',
        customHourlyRate: 80,
      );
      final schedule = service.upsertSchedule(
        classId: student.id,
        startTime: '16:00',
        endTime: '17:00',
        effectiveFrom: '2026-03-02',
        recurrence: TutoringRecurrence.weekly,
        skipSchoolCheck: true,
      );
      final start = DateTime(2026, 3, 2, 16);
      final end = DateTime(2026, 3, 2, 17);
      final completed = commands.markOccurrenceCompleted(
        scheduleId: schedule.id,
        occurrenceDate: '2026-03-02',
        startIso: start.toUtc().toIso8601String(),
        endIso: end.toUtc().toIso8601String(),
      );
      final salary = repo
          .listSalaryRecords()
          .singleWhere((item) => item.sessionId == completed.id);
      expect(salary.isSettled, isTrue);
      expect(salary.calculatedAmount, 80);

      final restored = commands.cancelOccurrenceCompleted(
        scheduleId: schedule.id,
        occurrenceDate: '2026-03-02',
        sessionId: completed.id,
        occurrenceKey: completed.occurrenceKey,
      );
      expect(restored?.status, isNot(TutoringSessionStatus.completed));
      expect(
        repo.listSalaryRecords().any((item) => item.sessionId == completed.id),
        isFalse,
      );
      expect(
        repo.db.select(
            'SELECT amount FROM salary_reversals WHERE session_id = ?',
            [completed.id]),
        hasLength(1),
      );
    });

    test('completed lesson cannot be deleted as pending', () {
      final student = service.upsertStudent(
        name: '小红',
        subject: '英语',
        gradeLevel: 'senior_1',
        customHourlyRate: 80,
      );
      final schedule = service.upsertSchedule(
        classId: student.id,
        startTime: '14:00',
        endTime: '15:00',
        effectiveFrom: '2026-03-02',
        recurrence: TutoringRecurrence.weekly,
        skipSchoolCheck: true,
      );
      final start = DateTime(2026, 3, 2, 14);
      final end = DateTime(2026, 3, 2, 15);
      commands.markOccurrenceCompleted(
        scheduleId: schedule.id,
        occurrenceDate: '2026-03-02',
        startIso: start.toUtc().toIso8601String(),
        endIso: end.toUtc().toIso8601String(),
      );

      expect(
        () => commands.deletePendingLesson(
          AgendaBlock(
            id: 'b',
            title: '小红',
            start: start.toUtc().toIso8601String(),
            end: end.toUtc().toIso8601String(),
            category: AgendaCategory.tutoring,
            meta: AgendaBlockMeta(
              toggleable: true,
              completionStatus: 'completed',
              scheduleId: schedule.id,
              occurrenceDate: '2026-03-02',
            ),
          ),
        ),
        throwsA(isA<AppException>()),
      );
    });
  });
}
