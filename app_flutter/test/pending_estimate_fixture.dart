import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';
import 'package:teacher_time_manager/domain/services/home_dashboard_service.dart';
import 'package:teacher_time_manager/domain/services/tutoring_commands.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';
import 'package:teacher_time_manager/official/salary/official_salary_operations.dart';
import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';

/// 隔离合成夹具：固定日期 2026-11-20、账号时区随库默认，规则包 cumulative。
class PendingEstimateEnv {
  PendingEstimateEnv(
    this.db,
    this.repo,
    this.service,
    this.home,
    this.clock,
    this.package, {
    this.tempDir,
  });

  final Database db;
  final AgendaRepository repo;
  final TutoringService service;
  final HomeDashboardService home;
  final FixedAppClock clock;
  final String package;
  final Directory? tempDir;

  void dispose() {
    rulesFrameworkProbe = null;
    db.dispose();
    final dir = tempDir;
    if (dir != null && dir.existsSync()) {
      dir.deleteSync(recursive: true);
    }
  }

  String get packageHash =>
      (localSalaryEngine({'op': 'canonical', 'package': package})['result']
          as Map)['contentHash'] as String;

  int count(String table) =>
      db.select('SELECT COUNT(*) AS n FROM $table').single['n'] as int;

  int ledgerFen(String sessionId) {
    final rows = db.select(
      "SELECT IFNULL(SUM(amount_fen), 0) AS n FROM salary_ledger_entries e "
      "WHERE source_id = ? AND entry_kind != 'reversal' "
      "AND NOT EXISTS (SELECT 1 FROM salary_ledger_entries r WHERE r.reverses_entry_id = e.id)",
      [sessionId],
    );
    return rows.single['n'] as int;
  }

  void addInstitution(String id, String name, {bool withRules = true}) {
    const t = '2026-11-01T00:00:00.000Z';
    db.execute(
      "INSERT INTO salary_institutions(id, name, created_at, updated_at, calc_mode) VALUES(?, ?, ?, ?, 'rules')",
      [id, name, t, t],
    );
    db.execute(
      "INSERT INTO salary_institution_grade_rates(institution_id, grade_level, hourly_rate, grade_label) VALUES(?, 'senior_1', 0, '高一')",
      [id],
    );
    if (!withRules) return;
    db.execute(
      "INSERT INTO institution_rule_revisions VALUES(?, ?, 'fixture.ledger.cumulative', '1.0.0', 'user', ?, '{}', '', ?)",
      ['r-$id', id, packageHash, t],
    );
    for (final stage in ['session', 'obligation', 'period']) {
      db.execute(
        "INSERT INTO institution_rule_effective_events(id, institution_id, stage, revision_id, effective_from, created_at) VALUES(?, ?, ?, ?, '2026-11-01', ?)",
        ['e-$id-$stage', id, stage, 'r-$id', t],
      );
    }
  }

  void stopInstitutionRules(String institutionId) {
    const t = '2026-11-15T00:00:00.000Z';
    for (final stage in ['session', 'obligation', 'period']) {
      db.execute(
        "INSERT INTO institution_rule_effective_events(id, institution_id, stage, kind, revision_id, effective_from, created_at) VALUES(?, ?, ?, 'stop', NULL, '2026-11-15', ?)",
        ['stop-$institutionId-$stage', institutionId, stage, t],
      );
    }
  }

  void joinGroup(String a, String b, String groupId) {
    const t = '2026-11-01T00:00:00.000Z';
    db.execute(
      'INSERT INTO salary_calculation_groups(id, name, created_at, updated_at) VALUES(?, ?, ?, ?)',
      [groupId, '跨机构组', t, t],
    );
    db.execute(
      'UPDATE salary_institutions SET calculation_group_id = ? WHERE id IN (?, ?)',
      [groupId, a, b],
    );
  }

  TutoringSession seedPending({
    String institutionId = 'inst-r',
    String scheduledAt = '2026-11-20T04:00:00.000Z',
    String name = '待上学生',
    int durationMinutes = 120,
  }) {
    final student = service.upsertStudent(
      name: name,
      subject: '数学',
      gradeLevel: 'senior_1',
      institutionId: institutionId,
    );
    return repo.upsertSession(
      classId: student.id,
      scheduledAt: scheduledAt,
      status: TutoringSessionStatus.scheduled,
      durationMinutes: durationMinutes,
      lessonType: LessonType.regular,
      nowIso: clock.now().toIso8601String(),
    );
  }

  void complete(TutoringSession session, {int minutes = 120}) {
    TutoringCommands(repo, salary: OfficialSalaryOperations(repo), clock: clock)
        .recordOrphanCompleted(
      sessionId: session.id,
      classId: session.classId,
      startIso: session.scheduledAt,
      endIso: DateTime.parse(session.scheduledAt)
          .add(Duration(minutes: minutes))
          .toUtc()
          .toIso8601String(),
    );
  }
}

Future<PendingEstimateEnv> openPendingEstimateEnv({bool fileDb = false}) async {
  final root = findRepoRoot()!;
  final package = File(p.join(
    root.path,
    'server',
    'test',
    'fixtures',
    'salary-ledger',
    'cumulative.ttmrule',
  )).readAsStringSync();
  Directory? tempDir;
  late final Database db;
  if (fileDb) {
    tempDir = Directory.systemTemp.createTempSync('ttm-pending-estimate-');
    db = sqlite3.open(p.join(tempDir.path, 'data.db'));
  } else {
    db = sqlite3.openInMemory();
  }
  const MigrationRunner()
      .run(db, await FilesystemMigrationSource(root).loadAll());
  rulesFrameworkProbe = () => true;
  db.execute('''
    CREATE TABLE IF NOT EXISTS sync_meta(
      id INTEGER PRIMARY KEY CHECK(id=1),
      generation TEXT,
      cursor INTEGER NOT NULL DEFAULT 0,
      capture INTEGER NOT NULL DEFAULT 1,
      payroll_primary INTEGER NOT NULL DEFAULT 1
    )
  ''');
  db.execute(
      'INSERT OR IGNORE INTO sync_meta(id, payroll_primary) VALUES(1, 1)');
  final clock = FixedAppClock(DateTime.utc(2026, 11, 20, 4));
  final repo =
      AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db));
  final service = TutoringService(repo,
      salary: OfficialSalaryOperations(repo), clock: clock);
  String hashOf(String text) =>
      (localSalaryEngine({'op': 'canonical', 'package': text})['result']
          as Map)['contentHash'] as String;
  const pkg = 'fixture.ledger.cumulative';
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
  return PendingEstimateEnv(
    db,
    repo,
    service,
    HomeDashboardService(repo,
        salary: OfficialSalaryOperations(repo), clock: clock),
    clock,
    package,
    tempDir: tempDir,
  );
}
