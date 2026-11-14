// Regression coverage for the October data-integrity audit.
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/domain/models/data_pack.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/models/schedule_import.dart';
import 'package:teacher_time_manager/domain/services/data_pack_service.dart';
import 'package:teacher_time_manager/domain/services/school_schedule_service.dart';
import 'package:teacher_time_manager/domain/services/schedule_excel_import.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';
import 'package:teacher_time_manager/domain/services/ai_schedule.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Database db;
  late Directory temp;
  setUp(() async {
    db = sqlite3.openInMemory();
    const MigrationRunner()
        .run(db, await FilesystemMigrationSource(findRepoRoot()!).loadAll());
    temp = Directory.systemTemp.createTempSync('ttm-audit-');
  });
  tearDown(() {
    db.dispose();
    temp.deleteSync(recursive: true);
  });
  String pack(Map<String, Object?> tables,
      {Map<String, Object?> options = const {}}) {
    final path = '${temp.path}/probe.ttmpack';
    File(path).writeAsStringSync(jsonEncode({
      'format': dataPackFormat,
      'version': 1,
      'options': options,
      'tables': tables
    }));
    return path;
  }

  test('history-free replacement retains historical student associations', () {
    db.execute(
        "INSERT INTO tutoring_classes (id,name,subject,created_at,updated_at) VALUES ('old','Old','math','t0','t0')");
    db.execute(
        "INSERT INTO tutoring_sessions (id,class_id,scheduled_at,status,duration_minutes,created_at,updated_at) VALUES ('done','old','2026-09-01T10:00:00Z','completed',60,'t0','t0')");
    DataPackService(db).importFromPath(pack(
        {'tutoring_classes': <Object?>[], 'tutoring_sessions': <Object?>[]},
        options: {'includeTutoring': true, 'includeTutoringHistory': false}));
    expect(db.select("SELECT * FROM tutoring_sessions WHERE id='done'"),
        hasLength(1));
    expect(db.select("SELECT * FROM tutoring_classes WHERE id='old'"),
        hasLength(1));
    expect(db.select('PRAGMA foreign_key_check'), isEmpty);
  });
  test('normal hex-prefixed text roundtrips', () {
    db.execute(
        "INSERT INTO semesters (id,name,start_date,end_date,total_teaching_weeks,week1_start_date,is_active) VALUES ('s','hex:hello','2026-09-01','2027-01-01',18,'2026-08-31',1)");
    final path = '${temp.path}/text.ttmpack';
    final service = DataPackService(db);
    service.exportToPath(path, const DataPackExportOptions());
    service.importFromPath(path);
    expect(db.select('SELECT name FROM semesters').single['name'], 'hex:hello');
  });
  test('full export includes lesson prep', () {
    db.execute("INSERT INTO lesson_prep VALUES ('probe',1,'t0')");
    final service = DataPackService(db);
    final path = '${temp.path}/all.ttmpack';
    service.exportToPath(
        path, const DataPackExportOptions(includeNotifications: true));
    final tables =
        (jsonDecode(File(path).readAsStringSync()) as Map)['tables'] as Map;
    expect(tables.containsKey('lesson_prep'), isTrue);
  });
  test('partial migration completes remaining statements', () {
    db.execute('CREATE TABLE audit_partial (a TEXT)');
    const MigrationRunner().run(db, [
      const MigrationScript(
          relativePath: '998_probe.sql',
          version: 998,
          sql:
              'ALTER TABLE audit_partial ADD COLUMN a TEXT; ALTER TABLE audit_partial ADD COLUMN b TEXT;')
    ]);
    expect(db.select('SELECT version FROM schema_version WHERE version=998'),
        hasLength(1));
    expect(
        db
            .select('PRAGMA table_info(audit_partial)')
            .any((r) => r['name'] == 'b'),
        isTrue);
  });
  test('cancelling earlier lesson recalculates later bonus salary', () {
    final repo = AgendaRepository(db);
    final service = TutoringService(repo);
    final student = service.upsertStudent(
        name: 'Bonus', gradeLevel: 'junior_high', institutionId: 'inst-ruixue');
    for (var i = 0; i < 20; i++) {
      final start = DateTime.utc(2026, 9, 1 + i, 10);
      service.recordSession(
          classId: student.id,
          scheduledAt: start.toIso8601String(),
          actualStart: start.toIso8601String(),
          actualEnd: start.add(const Duration(hours: 1)).toIso8601String(),
          status: TutoringSessionStatus.completed,
          durationMinutes: 60);
    }
    final start = DateTime.utc(2026, 9, 21, 10);
    final later = service.recordSession(
        classId: student.id,
        scheduledAt: start.toIso8601String(),
        actualStart: start.toIso8601String(),
        actualEnd: start.add(const Duration(hours: 1)).toIso8601String(),
        status: TutoringSessionStatus.completed,
        durationMinutes: 60);
    final earlier = repo
        .listSessions(classId: student.id)
        .firstWhere((s) => s.scheduledAt.startsWith('2026-09-01'));
    service.commands.cancelOrphanCompleted(earlier.id);
    expect(
        repo.sumCompletedRegularHoursBefore(
            classId: student.id, beforeIso: later.scheduledAt),
        19);
    expect(
        repo
            .listSalaryRecords()
            .firstWhere((r) => r.sessionId == later.id)
            .calculatedAmount,
        80);
  });
  test('conflicting replacement rows preserve original', () {
    db.execute(
        "INSERT INTO semesters (id,name,start_date,end_date,total_teaching_weeks,week1_start_date,is_active) VALUES ('s','S','2026-08-31','2027-01-01',18,'2026-08-31',1)");
    final school = SchoolScheduleService(AgendaRepository(db));
    final course = school.upsertCourse(name: 'Original');
    school.upsertScheduleEntry(
        teachingWeek: 1,
        courseId: course.id,
        dayOfWeek: 1,
        startTime: '09:00',
        endTime: '10:00');
    final preview =
        ScheduleImportPreview(meta: const ScheduleImportMeta(), rows: [
      ParsedScheduleRow(
          teachingWeek: 1,
          dayOfWeek: 1,
          startTime: '09:00',
          endTime: '10:00',
          courseName: 'Conflict',
          className: '',
          location: '',
          rawCell: '',
          hasConflict: true)
    ], warnings: [], errors: []);
    final result = ScheduleExcelImportService(
            schedule: school, settings: UserSettingsRepository(db))
        .importParsed(preview, mode: ScheduleImportMode.replace);
    expect(result.entriesDeleted, 0);
    expect(result.entriesWritten, 0);
    expect(school.getScheduleForWeek(1), hasLength(1));
  });
  test('failed AI batch rolls back all students and schedules', () async {
    final repo = AgendaRepository(db);
    final service = TutoringService(repo);
    ResolvedScheduleDraft draft(String name) => ResolvedScheduleDraft(
        item: AiScheduleItem(
            studentName: name,
            newStudent: true,
            gradeLevel: 'junior_high',
            startTime: '09:00',
            endTime: '10:00',
            effectiveFrom: '2026-10-12',
            recurrence: TutoringRecurrence.once));
    await expectLater(
        applyAiScheduleDrafts(
            tutoring: service, drafts: [draft('First'), draft('Second')]),
        throwsA(anything));
    expect(repo.listSchedules(), isEmpty);
    expect(service.listActiveStudents(), isEmpty);
  });
}
