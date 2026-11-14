import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';

import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/write_access.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/domain/models/user_preferences.dart';
import 'package:teacher_time_manager/domain/services/preferences_validation.dart';
import 'package:teacher_time_manager/domain/services/semester_calendar.dart';
import 'package:teacher_time_manager/domain/services/user_settings_service.dart';
import 'package:teacher_time_manager/domain/services/week_agenda_aggregator.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database db;
  late UserSettingsRepository repo;
  late UserSettingsService service;

  setUpAll(() async {
    await applyWorkaroundToOpenSqlite3OnOldAndroidVersions();
  });

  setUp(() async {
    final repoRoot = findRepoRoot();
    expect(repoRoot, isNotNull);
    final scripts = await FilesystemMigrationSource(repoRoot!).loadAll();
    db = sqlite3.openInMemory();
    const MigrationRunner().run(db, scripts);
    repo = UserSettingsRepository(db);
    service = UserSettingsService(
      repo,
      clock: FixedAppClock(DateTime(2025, 9, 15, 10)),
    );
  });

  tearDown(() => db.dispose());

  group('semester CRUD + U-001', () {
    test('upsert and set active keeps single active semester', () {
      final a = service.upsertSemester(
        const UpsertSemesterInput(
          name: '2025秋',
          startDate: '2025-09-01',
          endDate: '2026-01-18',
          totalTeachingWeeks: 18,
          week1StartDate: '2025-09-01',
        ),
      );
      expect(a.isActive, isFalse);

      service.setActiveSemester(a.id);
      expect(service.activeSemester?.id, a.id);

      final b = service.upsertSemester(
        const UpsertSemesterInput(
          name: '2026春',
          startDate: '2026-02-23',
          endDate: '2026-07-05',
          totalTeachingWeeks: 18,
          week1StartDate: '2026-02-23',
          isActive: true,
        ),
      );
      expect(b.isActive, isTrue);
      expect(service.activeSemester?.id, b.id);
      expect(repo.listSemesters().where((s) => s.isActive), hasLength(1));
    });

    test('edit preserves isActive when not specified', () {
      final a = service.upsertSemester(
        const UpsertSemesterInput(
          name: '2025秋',
          startDate: '2025-09-01',
          endDate: '2026-01-18',
          totalTeachingWeeks: 18,
          week1StartDate: '2025-09-01',
          isActive: true,
        ),
      );
      final edited = service.upsertSemester(
        UpsertSemesterInput(
          id: a.id,
          name: '2025秋（修订）',
          startDate: '2025-09-01',
          endDate: '2026-01-18',
          totalTeachingWeeks: 19,
          week1StartDate: '2025-09-01',
        ),
      );
      expect(edited.isActive, isTrue);
      expect(service.activeSemester?.name, '2025秋（修订）');
    });

    test('rejects week1 outside semester range U-002', () {
      expect(
        () => service.upsertSemester(
          const UpsertSemesterInput(
            name: '坏学期',
            startDate: '2025-09-01',
            endDate: '2025-12-01',
            totalTeachingWeeks: 12,
            week1StartDate: '2025-08-25',
          ),
        ),
        throwsA(isA<AppException>().having((e) => e.code, 'code', 'U-002')),
      );
    });

    test('snaps week1 to Monday when requested', () {
      // 2025-09-02 is Tuesday
      final semester = service.upsertSemester(
        const UpsertSemesterInput(
          name: '对齐',
          startDate: '2025-09-01',
          endDate: '2026-01-18',
          totalTeachingWeeks: 18,
          week1StartDate: '2025-09-02',
        ),
        snapWeek1ToMonday: true,
      );
      expect(semester.week1StartDate, '2025-09-01');
      expect(validateWeek1StartDate(semester.week1StartDate).valid, isTrue);
    });
  });

  group('teaching week vs home week index', () {
    test('within semester teaching week equals home week index', () {
      service.upsertSemester(
        const UpsertSemesterInput(
          name: '2025秋',
          startDate: '2025-09-01',
          endDate: '2026-01-18',
          totalTeachingWeeks: 20,
          week1StartDate: '2025-09-01',
          isActive: true,
        ),
      );

      final date = DateTime(2025, 9, 15);
      final teaching = service.getTeachingWeek(date);
      final home = service.getHomeWeekIndex(date);
      expect(teaching, 3);
      expect(home, 3);
      expect(teaching, home);

      final semester = service.activeSemester!;
      expect(computeWeekIndexFromDate(date, semester), teaching);
    });

    test('before week1 teaching week null but home index may be non-positive', () {
      service.upsertSemester(
        const UpsertSemesterInput(
          name: '2025秋',
          startDate: '2025-09-01',
          endDate: '2026-01-18',
          totalTeachingWeeks: 20,
          week1StartDate: '2025-09-01',
          isActive: true,
        ),
      );
      final before = DateTime(2025, 8, 25);
      expect(service.getTeachingWeek(before), isNull);
      // home index can be 0 or negative relative weeks; still computed from week1
      expect(service.getHomeWeekIndex(before), 0);
      // 周一前的周中（8/27 周三）仍属上一自然周，不能因朝零截断变成第 1 周
      expect(service.getHomeWeekIndex(DateTime(2025, 8, 27)), 0);
      expect(service.getHomeWeekIndex(DateTime(2025, 8, 18)), -1);
    });
  });

  group('preferences U-010/U-011/U-012/U-020', () {
    test('default preferences exist after ensure', () {
      final prefs = service.getPreferences();
      expect(prefs.id, 'default');
      expect(prefs.wakeTime, '06:30');
      expect(parseWorkDays(prefs.workDays), [1, 2, 3, 4, 5]);
    });

    test('rejects wake after sleep', () {
      expect(
        () => service.updatePreferences(
          const UpdatePreferencesInput(wakeTime: '23:00', sleepTime: '06:30'),
        ),
        throwsA(isA<AppException>().having((e) => e.code, 'code', 'U-010')),
      );
    });

    test('rejects empty work days', () {
      expect(
        () => service.updatePreferences(
          const UpdatePreferencesInput(workDays: ''),
        ),
        throwsA(isA<AppException>().having((e) => e.code, 'code', 'U-012')),
      );
    });

    test('saves valid preference update', () {
      final updated = service.updatePreferences(
        const UpdatePreferencesInput(
          wakeTime: '07:00',
          lunchStart: '12:30',
          lunchEnd: '13:30',
          workDays: '1,2,3,4,5,6',
          defaultReminderMinutes: 15,
          enableNotifications: false,
          clockSource: clockSourceNetwork,
        ),
      );
      expect(updated.wakeTime, '07:00');
      expect(updated.defaultReminderMinutes, 15);
      expect(updated.enableNotifications, isFalse);
      expect(updated.clockSource, clockSourceNetwork);
    });

    test('saves custom llm settings json', () {
      final updated = service.updatePreferences(
        const UpdatePreferencesInput(
          llmSettingsJson:
              '{"baseUrl":"https://example.local/v1","model":"demo","apiKey":"k"}',
        ),
      );
      expect(updated.llmSettingsJson, contains('example.local'));
      expect(updated.llmSettingsJson, contains('demo'));
    });

    test('available time slots skip non-workday', () {
      final prefs = service.getPreferences();
      // 2025-09-06 is Saturday
      final slots = computeAvailableTimeSlots(DateTime(2025, 9, 6), prefs);
      expect(slots, isEmpty);
    });
  });

  group('read-only database', () {
    test('getPreferences returns defaults without writing', () {
      db.execute('PRAGMA query_only=ON');
      final prefs = service.getPreferences();
      expect(prefs.id, 'default');
      expect(prefs.wakeTime, '06:30');
      expect(prefs.clockSource, clockSourceLocal);
      expect(
        db.select("SELECT 1 FROM user_preferences WHERE id = 'default'"),
        isEmpty,
      );
    });

    test('updatePreferences fails with friendly READ_ONLY error', () {
      db.execute('PRAGMA query_only=ON');
      expect(
        () => service.updatePreferences(
          const UpdatePreferencesInput(wakeTime: '07:00'),
        ),
        throwsA(isA<AppException>()
            .having((e) => e.code, 'code', 'READ_ONLY')
            .having((e) => e.message, 'message', readOnlyDataMessage)),
      );
    });

    test('preference row is created once writable again', () {
      db.execute('PRAGMA query_only=ON');
      expect(service.getPreferences().wakeTime, '06:30');
      db.execute('PRAGMA query_only=OFF');
      final prefs = service.getPreferences();
      expect(prefs.id, 'default');
      expect(
        db.select("SELECT 1 FROM user_preferences WHERE id = 'default'"),
        isNotEmpty,
      );
    });
  });

  group('week1 helpers', () {
    test('snap Tuesday to Monday', () {
      expect(snapWeek1StartToMonday('2025-09-02'), '2025-09-01');
    });
  });

  group('resolveAgendaGridHours', () {
    test('maps wake/sleep to home grid including 24:00', () {
      expect(
        resolveAgendaGridHours(startTime: '06:00', endTime: '23:00'),
        (startHour: 6, endHour: 23),
      );
      expect(
        resolveAgendaGridHours(startTime: '08:00', endTime: '24:00'),
        (startHour: 8, endHour: 24),
      );
      expect(
        resolveAgendaGridHours(startTime: '07:00', endTime: '23:59'),
        (startHour: 7, endHour: 24),
      );
    });
  });
}
