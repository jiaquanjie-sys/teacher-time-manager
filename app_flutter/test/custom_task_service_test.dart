import 'package:teacher_time_manager/official/salary/official_salary_operations.dart';
import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';

import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/domain/models/user_preferences.dart';
import 'package:teacher_time_manager/domain/services/custom_task_service.dart';
import 'package:teacher_time_manager/domain/services/home_dashboard_service.dart';
import 'package:teacher_time_manager/domain/services/user_settings_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database db;
  late AgendaRepository repo;
  late CustomTaskService custom;
  late HomeDashboardService dashboard;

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
    final clock = FixedAppClock(DateTime(2026, 3, 10, 9));
    custom = CustomTaskService(repo, clock: clock);
    dashboard = HomeDashboardService(repo, salary: OfficialSalaryOperations(repo), clock: clock);
    UserSettingsService(UserSettingsRepository(db), clock: clock).upsertSemester(
      const UpsertSemesterInput(
        name: '2026春',
        startDate: '2026-03-09',
        endDate: '2026-07-25',
        totalTeachingWeeks: 20,
        week1StartDate: '2026-03-09',
        isActive: true,
      ),
    );
  });

  tearDown(() => db.dispose());

  test('created custom task appears on the home week agenda', () {
    custom.upsert(
      typeLabel: '学习',
      title: '批改实训报告',
      scheduledAt: combineLocalDateAndTime('2026-03-10', '19:30'),
      durationMinutes: 60,
    );

    final week = dashboard.loadWeek(teachingWeek: 1);
    final blocks = [
      for (final day in week.days) ...day.blocks,
    ];
    expect(
      blocks.any((block) => block.title.contains('批改实训报告')),
      isTrue,
    );
    expect(dashboard.summarizeCustomTasks(week).taskCount, 1);
  });

  test('createOnDates writes one independent task per date', () {
    final created = custom.createOnDates(
      typeLabel: '健身',
      title: '晨跑',
      dates: const ['2026-03-10', '2026-03-12'],
      startTime: '06:30',
      durationMinutes: 40,
    );
    expect(created, hasLength(2));
    expect(custom.listTypeLabels(), contains('健身'));
  });
}
