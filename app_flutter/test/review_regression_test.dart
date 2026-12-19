import 'package:teacher_time_manager/official/salary/official_salary_operations.dart';
import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
// Regression coverage for the six defects found in the 2026-10-12 review.
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/agenda_edit_service.dart';
import 'package:teacher_time_manager/domain/services/agenda_conflict.dart';
import 'package:teacher_time_manager/domain/services/ai_schedule_context.dart';
import 'package:teacher_time_manager/domain/services/home_dashboard_service.dart';
import 'package:teacher_time_manager/domain/services/school_schedule_service.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';
import 'package:teacher_time_manager/domain/services/tutoring_commands.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Database db;
  late AgendaRepository repo;
  late TutoringService service;
  late TutoringCommands commands;
  late HomeDashboardService dashboard;
  String iso(int day, int hour) =>
      DateTime(2026, 8, day, hour).toUtc().toIso8601String();
  setUp(() async {
    db = sqlite3.openInMemory();
    const MigrationRunner()
        .run(db, await FilesystemMigrationSource(findRepoRoot()!).loadAll());
    repo = AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db));
    final settings = UserSettingsRepository(db)..ensureDefaultRow();
    settings.upsertSemester(
        name: 'audit',
        startDate: '2026-08-10',
        endDate: '2026-12-31',
        week1StartDate: '2026-08-10',
        totalTeachingWeeks: 20,
        isActive: true);
    service = TutoringService(repo, salary: OfficialSalaryOperations(repo));
    commands = TutoringCommands(repo, salary: OfficialSalaryOperations(repo));
    dashboard = HomeDashboardService(repo, salary: OfficialSalaryOperations(repo));
  });
  tearDown(() => db.dispose());
  TutoringClass student() => service.upsertStudent(
      name: 'audit',
      subject: 'math',
      gradeLevel: 'senior_1',
      customHourlyRate: 80);
  test('independent sessions participate in conflict checks', () {
    final klass = student();
    service.recordSession(
        classId: klass.id,
        scheduledAt: iso(10, 14),
        status: TutoringSessionStatus.scheduled,
        durationMinutes: 60);
    final busy = collectAgendaBusyIntervals(
        rangeStart: DateTime(2026, 8, 10),
        rangeEnd: DateTime(2026, 8, 11),
        sessions: repo.listSessions(),
        tutoringClasses: repo.listClasses());
    expect(busy, hasLength(1));
    expect(dashboard.loadWeek(teachingWeek: 1).days.expand((d) => d.blocks),
        hasLength(1));
    expect(
        () => service.upsertSchedule(
            classId: klass.id,
            startTime: '14:00',
            endTime: '15:00',
            effectiveFrom: '2026-08-10',
            recurrence: TutoringRecurrence.once),
        throwsA(isA<Exception>()));
  });
  test('school moves participate in AI and manual conflict checks', () {
    final schools = SchoolScheduleService(repo);
    final course = schools.upsertCourse(
        name: 'audit school', className: 'class', location: 'room');
    schools.upsertScheduleEntry(
        teachingWeek: 1,
        courseId: course.id,
        dayOfWeek: 1,
        startTime: '09:00',
        endTime: '10:00');
    final original =
        dashboard.loadWeek(teachingWeek: 1).days.expand((d) => d.blocks).single;
    AgendaEditService(repo, salary: OfficialSalaryOperations(repo)).moveSchool(original, DateTime(2026, 8, 11, 14));
    final occupied = collectOccupiedOnDate(
        date: DateTime(2026, 8, 11),
        students: [],
        schedules: [],
        schoolEntries: schools.loadActiveEntries(),
        customTasks: [],
        semester: schools.activeSemester,
        schoolOverrides: AgendaEditService(repo, salary: OfficialSalaryOperations(repo)).activeSchoolBlocks(),
        hiddenSchoolKeys: AgendaEditService(repo, salary: OfficialSalaryOperations(repo)).hiddenSchoolKeys());
    expect(occupied, hasLength(1));
    expect(occupied.single.start, '14:00');
    final klass = student();
    expect(
        () => service.upsertSchedule(
            classId: klass.id,
            startTime: '14:00',
            endTime: '15:00',
            effectiveFrom: '2026-08-11',
            recurrence: TutoringRecurrence.once),
        throwsA(isA<Exception>()));
  });
  test('course deletion removes moved tasks', () {
    final schools = SchoolScheduleService(repo);
    final course = schools.upsertCourse(
        name: 'audit school', className: 'class', location: 'room');
    schools.upsertScheduleEntry(
        teachingWeek: 1,
        courseId: course.id,
        dayOfWeek: 1,
        startTime: '09:00',
        endTime: '10:00');
    final original =
        dashboard.loadWeek(teachingWeek: 1).days.expand((d) => d.blocks).single;
    AgendaEditService(repo, salary: OfficialSalaryOperations(repo)).moveSchool(original, DateTime(2026, 8, 11, 14));
    schools.deleteCourse(course.id, cascade: true);
    expect(repo.listCourses(), isEmpty);
    expect(AgendaEditService(repo, salary: OfficialSalaryOperations(repo)).schoolOverrides(), isEmpty);
    expect(dashboard.loadWeek(teachingWeek: 1).days.expand((d) => d.blocks),
        isEmpty);
  });
  test('same-day rescheduling uses actual time and frees the old time', () {
    final klass = student();
    final schedule = service.upsertSchedule(
        classId: klass.id,
        startTime: '09:00',
        endTime: '10:00',
        effectiveFrom: '2026-08-10',
        recurrence: TutoringRecurrence.once);
    commands.updateOccurrenceTime(
        scheduleId: schedule.id,
        occurrenceDate: '2026-08-10',
        startIso: iso(10, 14),
        endIso: iso(10, 15));
    final busy = collectAgendaBusyIntervals(
        rangeStart: DateTime(2026, 8, 10),
        rangeEnd: DateTime(2026, 8, 11),
        tutoringSchedules: repo.listSchedules(),
        sessions: repo.listSessions(),
        tutoringClasses: repo.listClasses());
    expect(busy, hasLength(1));
    expect(busy.single.start, DateTime(2026, 8, 10, 14));
    expect(
        checkAgainstAgendaBusy(
                proposedStart: DateTime(2026, 8, 10, 9),
                proposedEnd: DateTime(2026, 8, 10, 10),
                busy: busy)
            .hasHardConflict,
        isFalse);
  });
  test('undo refuses a moved lesson that has subsequently been completed', () {
    final klass = student();
    service.upsertSchedule(
        classId: klass.id,
        startTime: '09:00',
        endTime: '10:00',
        effectiveFrom: '2026-08-10',
        recurrence: TutoringRecurrence.once);
    final original =
        dashboard.loadWeek(teachingWeek: 1).days.expand((d) => d.blocks).single;
    final change = AgendaEditService(repo, salary: OfficialSalaryOperations(repo))
        .changeTaskTime(original, iso(11, 14), iso(11, 15));
    final session = repo.listSessions().single;
    service.recordSession(
        id: session.id,
        classId: klass.id,
        scheduledAt: session.scheduledAt,
        actualStart: iso(11, 14),
        actualEnd: iso(11, 15),
        status: TutoringSessionStatus.completed,
        durationMinutes: 60,
        linkedScheduleId: session.linkedScheduleId,
        occurrenceKey: session.occurrenceKey);
    expect(change.undo, throwsA(isA<Exception>()));
    expect(repo.listSessions().single.status, TutoringSessionStatus.completed);
  });
  test('cancelled school source clears its moved occurrence atomically', () {
    final schools = SchoolScheduleService(repo);
    final course = schools.upsertCourse(
        name: 'audit school', className: 'class', location: 'room');
    final entry = schools.upsertScheduleEntry(
        teachingWeek: 1,
        courseId: course.id,
        dayOfWeek: 1,
        startTime: '09:00',
        endTime: '10:00');
    AgendaEditService(repo, salary: OfficialSalaryOperations(repo)).moveSchool(
        dashboard.loadWeek(teachingWeek: 1).days.expand((d) => d.blocks).single,
        DateTime(2026, 8, 11, 14));
    repo.setEntryCancelled(id: entry.id, isCancelled: true, nowIso: iso(10, 8));
    expect(AgendaEditService(repo, salary: OfficialSalaryOperations(repo)).schoolOverrides(), isEmpty);
    expect(dashboard.loadWeek(teachingWeek: 1).days.expand((d) => d.blocks),
        isEmpty);
  });
  test('moving one selected-date lesson preserves all other dates', () {
    final klass = student();
    final schedule = service.upsertSchedule(
        classId: klass.id,
        startTime: '09:00',
        endTime: '10:00',
        effectiveFrom: '2026-08-10',
        recurrence: TutoringRecurrence.dates,
        selectedDates: ['2026-08-10', '2026-08-17']);
    commands.updateOccurrenceTime(
        scheduleId: schedule.id,
        occurrenceDate: '2026-08-10',
        startIso: iso(11, 14),
        endIso: iso(11, 15));
    final other =
        dashboard.loadWeek(teachingWeek: 2).days.expand((d) => d.blocks).single;
    expect(DateTime.parse(other.start).toLocal(), DateTime(2026, 8, 17, 9));
  });
  for (final recurrence in [
    TutoringRecurrence.once,
    TutoringRecurrence.dates,
    TutoringRecurrence.weekly
  ]) {
    test('cross-week undo and redo preserves $recurrence templates', () {
      final klass = student();
      service.upsertSchedule(
          classId: klass.id,
          startTime: '09:00',
          endTime: '10:00',
          effectiveFrom: '2026-08-10',
          recurrence: recurrence,
          selectedDates: recurrence == TutoringRecurrence.dates
              ? ['2026-08-10', '2026-08-17']
              : []);
      final original = dashboard
          .loadWeek(teachingWeek: 1)
          .days
          .expand((d) => d.blocks)
          .single;
      final change = AgendaEditService(repo, salary: OfficialSalaryOperations(repo))
          .changeTaskTime(original, iso(18, 14), iso(18, 15));
      expect(dashboard.loadWeek(teachingWeek: 1).days.expand((d) => d.blocks),
          isEmpty);
      change.undo();
      expect(dashboard.loadWeek(teachingWeek: 1).days.expand((d) => d.blocks),
          hasLength(1));
      expect(repo.listSessions(), isEmpty);
      change.redo();
      expect(dashboard.loadWeek(teachingWeek: 1).days.expand((d) => d.blocks),
          isEmpty);
      final weekTwo = dashboard
          .loadWeek(teachingWeek: 2)
          .days
          .expand((d) => d.blocks)
          .toList();
      expect(weekTwo, hasLength(recurrence == TutoringRecurrence.once ? 1 : 2));
      expect(repo.listSchedules().single.startTime, '09:00');
    });
  }
  test('moving and undoing a once lesson preserves its count and template', () {
    final klass = student();
    final schedule = service.upsertSchedule(
        classId: klass.id,
        startTime: '09:00',
        endTime: '10:00',
        effectiveFrom: '2026-08-10',
        recurrence: TutoringRecurrence.once);
    final original =
        dashboard.loadWeek(teachingWeek: 1).days.expand((d) => d.blocks).single;
    final change = AgendaEditService(repo, salary: OfficialSalaryOperations(repo))
        .changeTaskTime(original, iso(11, 14), iso(11, 15));
    expect(dashboard.loadWeek(teachingWeek: 1).days.expand((d) => d.blocks),
        hasLength(1));
    change.undo();
    final blocks = dashboard
        .loadWeek(teachingWeek: 1)
        .days
        .expand((d) => d.blocks)
        .toList();
    expect(blocks, hasLength(1));
    expect(DateTime.parse(blocks.single.start).toLocal(),
        DateTime(2026, 8, 10, 9));
    expect(repo.listSessions(), isEmpty);
    expect(repo.listSchedules().single.id, schedule.id);
    change.redo();
    expect(dashboard.loadWeek(teachingWeek: 1).days.expand((d) => d.blocks),
        hasLength(1));
    expect(
        DateTime.parse(dashboard
                .loadWeek(teachingWeek: 1)
                .days
                .expand((d) => d.blocks)
                .single
                .start)
            .toLocal(),
        DateTime(2026, 8, 11, 14));
  });
}
