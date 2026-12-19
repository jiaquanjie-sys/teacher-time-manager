import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';

import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/data/repositories/notification_repository.dart';
import 'package:teacher_time_manager/data/repositories/stats_source_repository.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/domain/models/notification.dart';
import 'package:teacher_time_manager/domain/models/user_preferences.dart';
import 'package:teacher_time_manager/domain/services/notification_service.dart';
import 'package:teacher_time_manager/domain/services/school_schedule_service.dart';
import 'package:teacher_time_manager/domain/services/user_settings_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database db;
  late NotificationService service;
  late UserSettingsService settings;

  setUpAll(() async {
    await applyWorkaroundToOpenSqlite3OnOldAndroidVersions();
  });

  setUp(() async {
    final repoRoot = findRepoRoot();
    final scripts = await FilesystemMigrationSource(repoRoot!).loadAll();
    db = sqlite3.openInMemory();
    const MigrationRunner().run(db, scripts);
    settings = UserSettingsService(
      UserSettingsRepository(db),
      clock: FixedAppClock(DateTime(2026, 9, 7, 8)),
    );
    service = NotificationService(
      jobs: NotificationRepository(db),
      agenda: AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db)),
      settings: UserSettingsRepository(db),
      source: StatsSourceRepository(db),
    );
  });

  tearDown(() => db.dispose());

  test('N-001 does not create jobs when notifications disabled', () {
    settings.updatePreferences(const UpdatePreferencesInput(enableNotifications: false));
    settings.upsertSemester(
      const UpsertSemesterInput(
        name: '2026秋',
        startDate: '2026-08-31',
        endDate: '2027-01-17',
        totalTeachingWeeks: 18,
        week1StartDate: '2026-08-31',
        isActive: true,
      ),
    );
    service.scheduleJobs(
      from: DateTime(2026, 9, 7),
      to: DateTime(2026, 9, 9),
      now: DateTime(2026, 9, 7, 7),
    );
    expect(service.jobs.listJobs(), isEmpty);
  });

  test('N-011/N-014 class-before jobs skip cancelled and encode body', () {
    settings.updatePreferences(const UpdatePreferencesInput(enableNotifications: true));
    settings.upsertSemester(
      const UpsertSemesterInput(
        name: '2026秋',
        startDate: '2026-08-31',
        endDate: '2027-01-17',
        totalTeachingWeeks: 18,
        week1StartDate: '2026-08-31',
        isActive: true,
      ),
    );
    final school = SchoolScheduleService(AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db)));
    final course = school.upsertCourse(
      name: '语文',
      className: '高一(1)',
      location: 'A101',
    );
    school.upsertScheduleEntry(
      teachingWeek: 2,
      courseId: course.id,
      dayOfWeek: 1,
      startTime: '08:00',
      endTime: '08:45',
    );
    school.upsertScheduleEntry(
      teachingWeek: 2,
      courseId: course.id,
      dayOfWeek: 1,
      startTime: '10:00',
      endTime: '10:45',
      isCancelled: true,
    );
    service.scheduleJobs(
      from: DateTime(2026, 9, 7, 0),
      to: DateTime(2026, 9, 8, 0),
      now: DateTime(2026, 9, 6, 12),
    );
    final jobs = service.jobs.listJobs();
    expect(jobs, hasLength(1));
    expect(jobs.first.eventType, classBeforeEvent);
    expect(jobs.first.payload.body, contains('语文 · 高一(1) · A101 · 08:00，还有 30 分钟'));
  });

  test('N-002 mute lasts 24 hours in memory', () {
    final now = DateTime(2026, 9, 7, 10);
    service.mute.muteAllFor24Hours(now);
    expect(service.mute.isGloballyMuted(now.add(const Duration(hours: 23))), isTrue);
    expect(service.mute.isGloballyMuted(now.add(const Duration(hours: 24))), isFalse);
  });
}
