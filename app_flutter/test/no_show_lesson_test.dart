import 'package:teacher_time_manager/official/salary/official_salary_operations.dart';
import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/agenda_day_stats.dart';
import 'package:teacher_time_manager/domain/services/tutoring_commands.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';
import 'package:teacher_time_manager/domain/services/tutoring_dashboard_metrics.dart';
import 'package:teacher_time_manager/domain/services/tutoring_breakdown_format.dart';
import 'package:teacher_time_manager/domain/services/tutoring_stats_period.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Database db;
  late AgendaRepository repo;
  late TutoringService service;
  late TutoringCommands commands;
  setUpAll(() async => applyWorkaroundToOpenSqlite3OnOldAndroidVersions());
  setUp(() async {
    final scripts = await FilesystemMigrationSource(findRepoRoot()!).loadAll();
    db = sqlite3.openInMemory();
    const MigrationRunner().run(db, scripts);
    repo = AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db));
    service = TutoringService(repo, salary: OfficialSalaryOperations(repo));
    commands = TutoringCommands(repo, salary: OfficialSalaryOperations(repo));
  });
  tearDown(() => db.dispose());

  test(
      'absence is finalized, pays half, counts zero hours and has salary details',
      () {
    final student = service.upsertStudent(
        name: '未出勤学生',
        subject: '数学',
        gradeLevel: 'senior_1',
        customHourlyRate: 90);
    final schedule = service.upsertSchedule(
        classId: student.id,
        startTime: '10:00',
        endTime: '11:30',
        effectiveFrom: '2026-08-10',
        recurrence: TutoringRecurrence.once,
        skipSchoolCheck: true);
    final start = DateTime(2026, 8, 10, 10).toUtc().toIso8601String();
    final end = DateTime(2026, 8, 10, 11, 30).toUtc().toIso8601String();
    final absent = commands.markOccurrenceCompleted(
        scheduleId: schedule.id,
        occurrenceDate: '2026-08-10',
        startIso: start,
        endIso: end,
        noShow: true);
    expect(absent.isNoShow, isTrue);
    expect(absent.status, TutoringSessionStatus.completed);
    expect(absent.durationMinutes, 90);
    expect(repo.listSalaryRecords().single.calculatedAmount, 67.5);
    expect(
        repo.sumCompletedRegularHoursBefore(
            classId: student.id,
            beforeIso: DateTime(2026, 8, 11).toUtc().toIso8601String()),
        0);

    final metrics = buildTutoringDashboardMetrics(
        repo: repo,
        period: const TutoringStatsPeriod(
            scope: TutoringStatsScope.month, value: '2026-08'));
    expect(metrics.earnedHours, 0);
    expect(metrics.projectedHours, 0);
    expect(metrics.earnedSalary, 67.5);
    expect(metrics.projectedSalary, 67.5);
    final lines = buildBreakdownLines(
        metrics.earnedSalaryBreakdown, TutoringBreakdownMode.salary, 'CNY');
    final line = lines.singleWhere((line) => line.label.contains('鸽子课'));
    expect(line.value, '¥67.50');
    expect(line.rewardDetails.single, contains('未出勤学生'));
    expect(line.rewardDetails.single, contains('2026-08-10'));
    // Repeated completion is idempotent and preserves the attendance and amount.
    commands.markOccurrenceCompleted(
        scheduleId: schedule.id,
        occurrenceDate: '2026-08-10',
        startIso: start,
        endIso: end);
    expect(
        repo
            .listSessions()
            .where((s) => s.status == TutoringSessionStatus.completed),
        hasLength(1));
    expect(repo.sessionById(absent.id)!.isNoShow, isTrue);
    expect(repo.listSalaryRecords().single.calculatedAmount, 67.5);
    expect(
        () => commands.updateOccurrenceTime(
            scheduleId: schedule.id,
            occurrenceDate: '2026-08-10',
            startIso: DateTime(2026, 8, 10, 12).toUtc().toIso8601String(),
            endIso: DateTime(2026, 8, 10, 13).toUtc().toIso8601String()),
        throwsException);
    expect(repo.sessionById(absent.id)!.scheduledAt, start);
  });

  test(
      'absence metadata locks time/deletion, suppresses feedback and keeps half salary in day totals',
      () {
    const block = AgendaBlock(
        id: 'absent',
        title: '学生',
        start: '2026-08-10T02:00:00Z',
        end: '2026-08-10T03:30:00Z',
        category: AgendaCategory.tutoring,
        meta: AgendaBlockMeta(
            completionStatus: 'completed',
            sessionStatus: 'no_show',
            lessonType: 'regular',
            sessionId: 's',
            orphanSession: true,
            classId: 'c',
            toggleable: true,
            durationMinutes: 90,
            salaryAmount: 67.5));
    expect(canEditOccurrenceTime(block), isFalse);
    expect(canDeleteLesson(block), isFalse);
    expect(canWriteFeedback(block), isFalse);
    expect(canCancelComplete(block), isTrue);
    final totals = summarizeTutoringDayBlocks([block]);
    expect(totals.earnedHours, 0);
    expect(totals.projectedHours, 0);
    expect(totals.earnedSalary, 67.5);
    expect(totals.projectedSalary, 67.5);
  });

  test(
      'orphan absence cancellation removes pay and restores pending attendance',
      () {
    final student = service.upsertStudent(
        name: '游离学生',
        subject: '英语',
        gradeLevel: 'senior_1',
        customHourlyRate: 80);
    final start = DateTime(2026, 8, 10, 14).toUtc().toIso8601String();
    final end = DateTime(2026, 8, 10, 15).toUtc().toIso8601String();
    final pending = service.recordSession(
        classId: student.id,
        scheduledAt: start,
        status: TutoringSessionStatus.scheduled,
        durationMinutes: 60);
    final absent = commands.recordOrphanCompleted(
        sessionId: pending.id,
        classId: student.id,
        startIso: start,
        endIso: end,
        noShow: true);
    expect(absent.isNoShow, isTrue);
    expect(repo.listSalaryRecords().single.calculatedAmount, 40);
    expect(
        () => service.recordSession(
            id: absent.id,
            classId: student.id,
            scheduledAt: start,
            status: TutoringSessionStatus.completed,
            actualStart: start,
            actualEnd: end),
        throwsException);
    commands.cancelOrphanCompleted(absent.id);
    expect(repo.sessionById(absent.id)!.isNoShow, isFalse);
    expect(
        repo.sessionById(absent.id)!.status, TutoringSessionStatus.scheduled);
    expect(repo.listSalaryRecords(), isEmpty);
  });
}
