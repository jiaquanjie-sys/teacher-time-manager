import 'package:teacher_time_manager/official/salary/official_salary_operations.dart';
import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_compute_coordinator.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';
import 'package:teacher_time_manager/domain/services/agenda_day_stats.dart';
import 'package:teacher_time_manager/domain/services/home_dashboard_service.dart';
import 'package:teacher_time_manager/domain/services/pending_rules_salary.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';
import 'package:teacher_time_manager/domain/services/week_agenda_layout.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Database db;
  late AgendaRepository repo;
  late TutoringService service;
  late String package;
  final clock = FixedAppClock(DateTime.utc(2026, 11, 20, 4));
  const pkg = 'fixture.ledger.cumulative';

  setUpAll(() async => applyWorkaroundToOpenSqlite3OnOldAndroidVersions());

  setUp(() async {
    final root = findRepoRoot()!;
    package = File(p.join(
      root.path,
      'server',
      'test',
      'fixtures',
      'salary-ledger',
      'cumulative.ttmrule',
    )).readAsStringSync();
    db = sqlite3.openInMemory();
    const MigrationRunner().run(db, await FilesystemMigrationSource(root).loadAll());
    repo = AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db));
    service = TutoringService(repo, salary: OfficialSalaryOperations(repo), clock: clock);
    rulesFrameworkProbe = () => true;
  });

  tearDown(() {
    rulesFrameworkProbe = null;
    db.dispose();
  });

  String hashOf(String text) =>
      (localSalaryEngine({'op': 'canonical', 'package': text})['result'] as Map)['contentHash']
          as String;

  void rulesInstitution() {
    const t = '2026-11-01T00:00:00.000Z';
    db.execute(
      "INSERT INTO user_rule_packages VALUES(?, '1.0.0', ?, 'authored', NULL, ?, 0, ?, ?)",
      [pkg, hashOf(package), package, t, t],
    );
    db.execute(
      "INSERT INTO salary_institutions(id, name, created_at, updated_at, calc_mode) VALUES('inst-r', '规则机构', ?, ?, 'rules')",
      [t, t],
    );
    db.execute(
      "INSERT INTO salary_institution_grade_rates(institution_id, grade_level, hourly_rate, grade_label) VALUES('inst-r', 'senior_1', 0, '高一')",
    );
    db.execute(
      "INSERT INTO institution_rule_revisions VALUES('r1', 'inst-r', ?, '1.0.0', 'user', ?, '{}', '', ?)",
      [pkg, hashOf(package), t],
    );
    for (final stage in ['session', 'obligation', 'period']) {
      db.execute(
        "INSERT INTO institution_rule_effective_events(id, institution_id, stage, revision_id, effective_from, created_at) VALUES(?, 'inst-r', ?, 'r1', '2026-11-01', ?)",
        ['e-$stage', stage, t],
      );
    }
  }

  int countOf(String table) =>
      db.select('SELECT COUNT(*) AS n FROM $table').single['n'] as int;

  Future<void> paintHomeEstimate() async {
    final home = HomeDashboardService(repo, salary: OfficialSalaryOperations(repo), clock: clock);
    final week = home.loadWeek(anchor: clock.now(), computeSalary: false);
    final blocks = week.days.map((day) => day.blocks);
    final overlays = pendingSalaryOverlays(db, blocks);
    expect(overlays, isNotEmpty);
    final amounts = await SalaryComputeCoordinator.of(db).pendingAmounts(
      db,
      overlays,
      'week:${week.weekStart}',
    );
    paintPendingSalaryAmounts(blocks, amounts);
  }

  test('未上课在规则完整时显示预计金额，且不写入账本', () async {
    rulesInstitution();
    final student = service.upsertStudent(
      name: '待上学生',
      subject: '数学',
      gradeLevel: 'senior_1',
      institutionId: 'inst-r',
    );
    final pending = repo.upsertSession(
      classId: student.id,
      scheduledAt: '2026-11-20T04:00:00.000Z',
      status: TutoringSessionStatus.scheduled,
      durationMinutes: 120,
      lessonType: LessonType.regular,
      nowIso: clock.now().toIso8601String(),
    );
    final ledgerBefore = countOf('salary_ledger_entries');
    final obligationsBefore = countOf('salary_obligations');
    final home = HomeDashboardService(repo, salary: OfficialSalaryOperations(repo), clock: clock);
    final week = home.loadWeek(anchor: clock.now(), computeSalary: false);
    final month = home.loadMonth(yearMonth: '2026-11', computeSalary: false);
    final weekBlocks = week.days.map((day) => day.blocks).toList();
    final monthBlocks = month.days.map((day) => day.blocks).toList();
    final weekOverlays = pendingSalaryOverlays(db, weekBlocks);
    final monthOverlays = pendingSalaryOverlays(db, monthBlocks);
    final coord = SalaryComputeCoordinator.of(db);
    final weekAmounts = await coord.pendingAmounts(
      db,
      weekOverlays,
      'week:${week.weekStart}#${pending.id}',
    );
    final monthAmounts = await coord.pendingAmounts(
      db,
      monthOverlays,
      'month:2026-11#${pending.id}',
    );
    paintPendingSalaryAmounts(weekBlocks, weekAmounts);
    paintPendingSalaryAmounts(monthBlocks, monthAmounts);
    final weekly = week.days
        .expand((day) => day.blocks)
        .firstWhere((block) => block.meta?.sessionId == pending.id);
    final monthly = month.days
        .expand((day) => day.blocks)
        .firstWhere((block) => block.meta?.sessionId == pending.id);
    expect(weekAmounts[pending.id], 18000);
    expect(monthAmounts[pending.id], 18000);
    expect(weekly.meta?.salaryAmount, 180);
    expect(monthly.meta?.salaryAmount, 180);
    expect(blockSalaryLabel(weekly), '¥180.00');
    expect(blockSalaryLabel(monthly), '¥180.00');
    final stats = summarizeTutoringDayBlocks(
      week.days.expand((day) => day.blocks).toList(),
    );
    expect(stats.earnedSalary, 0);
    expect(stats.projectedSalary, 180);
    expect(stats.unknownSalaryCount, 0);
    expect(countOf('salary_ledger_entries'), ledgerBefore);
    expect(countOf('salary_obligations'), obligationsBefore);
    expect(RulesFramework(db).sessionSalaries().containsKey(pending.id), isFalse);
  });

  test('记课后再取消，未上课预计金额恢复，账本不被预估写入', () async {
    rulesInstitution();
    final student = service.upsertStudent(
      name: '待上学生',
      subject: '数学',
      gradeLevel: 'senior_1',
      institutionId: 'inst-r',
    );
    final pending = repo.upsertSession(
      classId: student.id,
      scheduledAt: '2026-11-20T04:00:00.000Z',
      status: TutoringSessionStatus.scheduled,
      durationMinutes: 120,
      lessonType: LessonType.regular,
      nowIso: clock.now().toIso8601String(),
    );
    await paintHomeEstimate();
    final ledgerBefore = countOf('salary_ledger_entries');
    repo.upsertSession(
      id: pending.id,
      classId: student.id,
      scheduledAt: pending.scheduledAt,
      actualStart: pending.scheduledAt,
      status: TutoringSessionStatus.completed,
      durationMinutes: 120,
      lessonType: LessonType.regular,
      nowIso: clock.now().toIso8601String(),
    );
    final completedWeek = HomeDashboardService(repo, salary: OfficialSalaryOperations(repo), clock: clock).loadWeek(
      anchor: clock.now(),
    );
    final completed = completedWeek.days
        .expand((day) => day.blocks)
        .firstWhere((block) => block.meta?.sessionId == pending.id);
    expect(completed.meta?.completionStatus, 'completed');
    expect(completed.meta?.salaryAmount, 180);
    expect(summarizeTutoringDayBlocks(
      completedWeek.days.expand((day) => day.blocks).toList(),
    ).earnedSalary, 180);
    repo.upsertSession(
      id: pending.id,
      classId: student.id,
      scheduledAt: pending.scheduledAt,
      status: TutoringSessionStatus.scheduled,
      durationMinutes: 120,
      lessonType: LessonType.regular,
      nowIso: clock.now().toIso8601String(),
    );
    final restoredWeek = HomeDashboardService(repo, salary: OfficialSalaryOperations(repo), clock: clock).loadWeek(
      anchor: clock.now(),
      computeSalary: false,
    );
    final restoredBlocks = restoredWeek.days.map((day) => day.blocks).toList();
    final overlays = pendingSalaryOverlays(db, restoredBlocks);
    final amounts = await SalaryComputeCoordinator.of(db).pendingAmounts(
      db,
      overlays,
      'week:${restoredWeek.weekStart}#restored',
    );
    paintPendingSalaryAmounts(restoredBlocks, amounts);
    final restored = restoredWeek.days
        .expand((day) => day.blocks)
        .firstWhere((block) => block.meta?.sessionId == pending.id);
    expect(restored.meta?.completionStatus, 'pending');
    expect(restored.meta?.salaryAmount, 180);
    expect(blockSalaryLabel(restored), '¥180.00');
    expect(summarizeTutoringDayBlocks(
      restoredWeek.days.expand((day) => day.blocks).toList(),
    ).earnedSalary, 0);
    expect(countOf('salary_ledger_entries'), ledgerBefore);
  });
}
