import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';

import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/domain/models/schedule_import.dart';
import 'package:teacher_time_manager/domain/models/user_preferences.dart';
import 'package:teacher_time_manager/domain/services/schedule_excel_import.dart';
import 'package:teacher_time_manager/domain/services/school_schedule_service.dart';
import 'package:teacher_time_manager/domain/services/user_settings_service.dart';

import 'fixtures/school_schedule_sample.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database db;
  late ScheduleExcelImportService importer;
  late SchoolScheduleService schedule;

  setUpAll(() async {
    await applyWorkaroundToOpenSqlite3OnOldAndroidVersions();
  });

  setUp(() async {
    final repoRoot = findRepoRoot();
    expect(repoRoot, isNotNull);
    final scripts = await FilesystemMigrationSource(repoRoot!).loadAll();
    db = sqlite3.openInMemory();
    const MigrationRunner().run(db, scripts);
    final agenda = AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db));
    schedule = SchoolScheduleService(agenda);
    importer = ScheduleExcelImportService(
      schedule: schedule,
      settings: UserSettingsRepository(db),
    );
    UserSettingsService(UserSettingsRepository(db)).upsertSemester(
      const UpsertSemesterInput(
        name: '2025-2026学年第2学期',
        startDate: '2026-03-09',
        endDate: '2026-07-25',
        totalTeachingWeeks: 20,
        week1StartDate: '2026-03-09',
        isActive: true,
      ),
    );
  });

  tearDown(() => db.dispose());

  test('sample matrix can be imported into the active semester', () {
    final preview = importer.parseMatrix(sampleTeacherScheduleMatrix(), sheetName: '张三');
    expect(preview.errors, isEmpty);
    expect(preview.rows, isNotEmpty);

    final result = importer.importParsed(preview, mode: ScheduleImportMode.merge);
    expect(result.entriesWritten, greaterThan(0));
    expect(result.coursesCreated, greaterThanOrEqualTo(2));
    expect(schedule.listCourses().any((course) => course.name == '机械基础'), isTrue);

    final week1 = schedule.getScheduleForWeek(1);
    expect(
      week1.any(
        (entry) =>
            entry.courseName == '机械基础' &&
            entry.dayOfWeek == 1 &&
            entry.startTime == '08:00',
      ),
      isTrue,
    );
  });

  test('same class in different rooms creates separate courses', () {
    final preview = importer.parseMatrix(
      sameClassDifferentRoomsMatrix(),
      sheetName: '课表',
    );
    expect(preview.errors, isEmpty);

    final class0006 = preview.rows
        .where((row) => row.courseName == '机械产品数字化设计' && row.className == '0006')
        .map((row) => row.location)
        .toSet();
    expect(class0006, containsAll(['2S321', '2S322']));

    final result = importer.importParsed(preview, mode: ScheduleImportMode.replace);
    expect(result.entriesWritten, greaterThan(0));

    final courses = schedule
        .listCourses()
        .where((course) => course.name == '机械产品数字化设计' && course.className == '0006')
        .map((course) => course.location)
        .toSet();
    expect(courses, containsAll(['2S321', '2S322']));

    final week1Class0006 = schedule
        .getScheduleForWeek(1)
        .where(
          (entry) =>
              entry.courseName == '机械产品数字化设计' && entry.className == '0006',
        );
    expect(
      week1Class0006.map((entry) => entry.location).toSet(),
      containsAll(['2S321', '2S322']),
    );
  });
}
