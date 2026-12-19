import 'package:teacher_time_manager/official/salary/official_salary_operations.dart';
import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/models/data_pack.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/agenda_edit_service.dart';
import 'package:teacher_time_manager/domain/services/agenda_shortcuts.dart';
import 'package:teacher_time_manager/domain/services/custom_task_service.dart';
import 'package:teacher_time_manager/domain/services/data_pack_service.dart';
import 'package:teacher_time_manager/domain/services/home_dashboard_service.dart';
import 'package:teacher_time_manager/domain/services/home_undo_stack.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';
import 'package:teacher_time_manager/domain/services/school_schedule_service.dart';
import 'package:teacher_time_manager/core/clock/app_clock.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Database db;
  late AgendaRepository repo;
  late AgendaEditService edits;
  setUp(() async {
    db = sqlite3.openInMemory();
    const MigrationRunner()
        .run(db, await FilesystemMigrationSource(findRepoRoot()!).loadAll());
    repo = AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db));
    edits = AgendaEditService(repo, salary: OfficialSalaryOperations(repo));
    UserSettingsRepository(db).ensureDefaultRow();
  });
  tearDown(() => db.dispose());
  AgendaBlock school(
          {String date = '2026-08-10', String id = 'school:entry'}) =>
      AgendaBlock(
          id: id,
          title: '学校课程',
          start: DateTime.parse('${date}T09:00:00').toUtc().toIso8601String(),
          end: DateTime.parse('${date}T10:00:00').toUtc().toIso8601String(),
          category: AgendaCategory.school,
          meta: const AgendaBlockMeta(
              courseId: 'course', className: '班级', location: 'B301'));
  test('school move crosses week, preserves source entry, next task and undo',
      () {
    final settings = UserSettingsRepository(db);
    settings.upsertSemester(
        name: '学期',
        startDate: '2026-08-10',
        endDate: '2026-12-31',
        week1StartDate: '2026-08-10',
        totalTeachingWeeks: 20,
        isActive: true);
    final schools = SchoolScheduleService(repo);
    final course =
        schools.upsertCourse(name: '学校课程', className: '班级', location: 'B301');
    final entry = schools.upsertScheduleEntry(
        teachingWeek: 1,
        courseId: course.id,
        dayOfWeek: 1,
        startTime: '09:00',
        endTime: '10:00');
    final dashboard = HomeDashboardService(repo, salary: OfficialSalaryOperations(repo),
        clock: FixedAppClock(DateTime(2026, 8, 10, 8)));
    final block =
        dashboard.loadWeek(teachingWeek: 1).days.expand((d) => d.blocks).single;
    final mutation = edits.moveSchool(block, DateTime(2026, 8, 18, 11, 12));
    expect(dashboard.loadWeek(teachingWeek: 1).days.expand((d) => d.blocks),
        isEmpty);
    final moved =
        dashboard.loadWeek(teachingWeek: 2).days.expand((d) => d.blocks).single;
    expect(
        DateTime.parse(moved.start).toLocal(), DateTime(2026, 8, 18, 11, 10));
    expect(moved.meta?.courseId, course.id);
    expect(DateTime.parse(dashboard.loadFocus().next!.startAt).toLocal(),
        DateTime(2026, 8, 18, 11, 10));
    expect(
        repo.db.select('SELECT start_time FROM schedule_entries WHERE id=?',
            [entry.id]).single['start_time'],
        '09:00');
    final again = edits.moveSchool(moved, DateTime(2026, 8, 20, 10));
    expect(edits.schoolOverrides(), hasLength(1));
    again.undo();
    mutation.undo();
    expect(edits.schoolOverrides(), isEmpty);
    expect(dashboard.loadWeek(teachingWeek: 1).days.expand((d) => d.blocks),
        hasLength(1));
    mutation.redo();
    expect(dashboard.loadWeek(teachingWeek: 2).days.expand((d) => d.blocks),
        hasLength(1));
  });
  test(
      'mixed paste keeps relative dates and times, creates pending tasks, undo and redo',
      () {
    final service = TutoringService(repo, salary: OfficialSalaryOperations(repo));
    final student = service.upsertStudent(
        name: '学生',
        subject: '数学',
        gradeLevel: 'senior_1',
        customHourlyRate: 90);
    final task = CustomTaskService(repo).upsert(
        typeLabel: '备课',
        title: '准备',
        scheduledAt: DateTime(2026, 8, 11, 11).toUtc().toIso8601String(),
        durationMinutes: 30);
    final session = service.recordSession(
        classId: student.id,
        scheduledAt: DateTime(2026, 8, 10, 10).toUtc().toIso8601String(),
        actualStart: DateTime(2026, 8, 10, 10).toUtc().toIso8601String(),
        actualEnd: DateTime(2026, 8, 10, 11).toUtc().toIso8601String(),
        status: TutoringSessionStatus.completed,
        durationMinutes: 60,
        noShow: true);
    final blocks = [
      school(),
      AgendaBlock(
          id: 't',
          title: '学生',
          start: session.scheduledAt,
          end: session.actualEnd!,
          category: AgendaCategory.tutoring,
          meta: AgendaBlockMeta(
              classId: student.id,
              sessionId: session.id,
              lessonType: 'regular',
              completionStatus: 'completed',
              sessionStatus: 'no_show')),
      AgendaBlock(
          id: 'c',
          title: '准备',
          start: task.scheduledAt,
          end: DateTime.parse(task.scheduledAt)
              .add(const Duration(minutes: 30))
              .toUtc()
              .toIso8601String(),
          category: AgendaCategory.custom,
          meta: AgendaBlockMeta(customTaskId: task.id))
    ];
    final action = edits.paste(blocks, DateTime(2026, 8, 20, 14, 3));
    expect(
        DateTime.parse(edits.schoolOverrides().single['target_start'] as String)
            .toLocal(),
        DateTime(2026, 8, 20, 14, 5));
    final copied = repo.listSessions().singleWhere((s) => s.id != session.id);
    expect(DateTime.parse(copied.scheduledAt).toLocal(),
        DateTime(2026, 8, 20, 15, 5));
    expect(copied.status, TutoringSessionStatus.scheduled);
    expect(copied.isNoShow, isFalse);
    expect(copied.linkedScheduleId, isNull);
    expect(copied.completionSnapshot, isNull);
    expect(
        DateTime.parse(repo
                .listCustomTasks()
                .singleWhere((t) => t.id != task.id)
                .scheduledAt)
            .toLocal(),
        DateTime(2026, 8, 21, 16, 5));
    expect(repo.listSalaryRecords(), hasLength(1));
    action.undo();
    expect(repo.listSessions(), hasLength(1));
    expect(repo.listCustomTasks(), hasLength(1));
    expect(edits.schoolOverrides(), isEmpty);
    action.redo();
    expect(repo.listSessions(), hasLength(2));
    expect(repo.listCustomTasks(), hasLength(2));
    expect(edits.schoolOverrides(), hasLength(1));
  });
  test('failed mixed paste rolls back all earlier inserts', () {
    final missing = AgendaBlock(
        id: 'missing',
        title: '已删除任务',
        start: school().start,
        end: school().end,
        category: AgendaCategory.custom,
        meta: const AgendaBlockMeta(customTaskId: 'missing'));
    expect(() => edits.paste([school(), missing], DateTime(2026, 8, 20, 9)),
        throwsException);
    expect(edits.schoolOverrides(), isEmpty);
  });
  test('changed pasted item rejects undo and leaves history entry available',
      () {
    final action = edits.paste([school()], DateTime(2026, 8, 20, 9));
    final stack = HomeUndoStack();
    stack
        .push(HomeUndoEntry(label: '粘贴', undo: action.undo, redo: action.redo));
    db.execute(
        "UPDATE school_agenda_overrides SET target_start='2026-08-21T00:00:00Z'");
    expect(stack.undo, throwsException);
    expect(stack.canUndo, isTrue);
    expect(stack.canRedo, isFalse);
    expect(edits.schoolOverrides(), hasLength(1));
  });
  test(
      'shortcuts and school overrides survive account snapshot export and restore',
      () async {
    final settings = UserSettingsRepository(db);
    AgendaShortcuts({'copy': 'Ctrl+Shift+C', 'paste': 'Ctrl+Shift+V'})
        .save(settings);
    edits.paste([school()], DateTime(2026, 8, 20, 9));
    final dir = await Directory.systemTemp.createTemp('agenda-sync-');
    try {
      final file = '${dir.path}/pack.json';
      DataPackService(db).exportToPath(file, const DataPackExportOptions());
      db.execute('DELETE FROM school_agenda_overrides');
      db.execute("UPDATE user_preferences SET agenda_shortcuts_json=''");
      DataPackService(db).importFromPath(file);
      expect(AgendaShortcuts.load(settings).bindings['copy'], 'Ctrl+Shift+C');
      expect(edits.schoolOverrides(), hasLength(1));
    } finally {
      await dir.delete(recursive: true);
    }
  });
  test(
      'shortcut conflicts and read-only account cannot change settings or paste',
      () {
    final settings = UserSettingsRepository(db);
    expect(() => AgendaShortcuts({'copy': 'Ctrl+V'}).save(settings),
        throwsException);
    expect(
        () => AgendaShortcuts({'copy': 'C'}).save(settings), throwsException);
    expect(AgendaShortcuts.load(settings).bindings['copy'], 'Ctrl+C');
    db.execute('PRAGMA query_only=1');
    expect(() => AgendaShortcuts({'copy': 'Ctrl+Shift+C'}).save(settings),
        throwsException);
    expect(() => edits.paste([school()], DateTime(2026, 8, 20, 9)),
        throwsException);
    expect(() => edits.moveSchool(school(), DateTime(2026, 8, 20, 9)),
        throwsException);
    db.execute('PRAGMA query_only=0');
    expect(edits.schoolOverrides(), isEmpty);
  });
  test('snap time rounds across midnight and completed lessons stay locked',
      () {
    expect(snapAgendaTime(DateTime(2026, 8, 10, 10, 2)),
        DateTime(2026, 8, 10, 10));
    expect(
        snapAgendaTime(DateTime(2026, 8, 10, 23, 59)), DateTime(2026, 8, 11));
    expect(
        canDragAgendaBlock(AgendaBlock(
            id: 's',
            title: '完成课',
            start: school().start,
            end: school().end,
            category: AgendaCategory.tutoring,
            meta: const AgendaBlockMeta(completionStatus: 'completed'))),
        isFalse);
    expect(canDragAgendaBlock(school()), isTrue);
  });
}
