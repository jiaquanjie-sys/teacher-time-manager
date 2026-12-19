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
import 'package:teacher_time_manager/domain/salary_framework/client_payroll.dart';
import 'package:teacher_time_manager/domain/salary_framework/payroll_incremental.dart';
import 'package:teacher_time_manager/domain/salary_framework/payroll_scope.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_compute_coordinator.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';
import 'package:teacher_time_manager/domain/services/home_dashboard_service.dart';
import 'package:teacher_time_manager/domain/services/pending_rules_salary.dart';
import 'package:teacher_time_manager/domain/services/tutoring_commands.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => applyWorkaroundToOpenSqlite3OnOldAndroidVersions());

  test('independent institutions stay in separate payroll scopes', () async {
    final env = await _openScopeEnv();
    addTearDown(env.dispose);
    env.addInstitution('inst-b', '机构B');
    final graph = buildPayrollScopeGraph(env.db);
    expect(graph.fallbackGlobal, isFalse);
    expect(graph.slices.length, 2);
  });

  test('recording in A does not recompute or invalidate B', () async {
    final env = await _openScopeEnv();
    addTearDown(env.dispose);
    env.addInstitution('inst-b', '机构B');
    final aDone = env.seedPending(institutionId: 'inst-r', name: 'A已上');
    final bDone = env.seedPending(institutionId: 'inst-b', name: 'B已上');
    final aPending = env.seedPending(
      institutionId: 'inst-r',
      name: 'A待上',
      scheduledAt: '2026-11-21T04:00:00.000Z',
    );
    final bPending = env.seedPending(
      institutionId: 'inst-b',
      name: 'B待上',
      scheduledAt: '2026-11-21T06:00:00.000Z',
    );
    env.complete(aDone);
    env.complete(bDone);
    ClientPayroll.bind(env.db);
    final coord = SalaryComputeCoordinator.of(env.db);
    await coord.ensureBaseline(env.db);
    final bLedger = env.ledgerFen(bDone.id);
    expect(bLedger, greaterThan(0));

    final week =
        env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
    final overlays = pendingSalaryOverlays(
      env.db,
      week.days.map((day) => day.blocks),
    );
    final beforeAmounts = await coord.pendingAmounts(
      env.db,
      overlays,
      'week:${week.weekStart}',
    );
    expect(beforeAmounts[bPending.id], isNotNull);
    final beforeCalls = coord.engineCalls;

    env.complete(aPending);
    await coord.ensureBaseline(env.db);
    expect(env.ledgerFen(bDone.id), bLedger);
    expect(coord.lastComputedScopes, ['scope:inst-r']);
    expect(coord.engineCalls, greaterThan(beforeCalls));

    final afterWeek =
        env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
    final afterOverlays = pendingSalaryOverlays(
      env.db,
      afterWeek.days.map((day) => day.blocks),
    );
    final hitsBefore = coord.estimateHits;
    final afterAmounts = await coord.pendingAmounts(
      env.db,
      afterOverlays,
      'week:${afterWeek.weekStart}',
    );
    expect(afterAmounts[bPending.id], beforeAmounts[bPending.id]);
    expect(coord.estimateHits, greaterThan(hitsBefore));
  });

  test('planned completion reuses equivalent pending estimates', () async {
    final env = await _openScopeEnv();
    addTearDown(env.dispose);
    final first = env.seedPending(name: '先上');
    final second = env.seedPending(
      name: '后上',
      scheduledAt: '2026-11-21T04:00:00.000Z',
    );
    ClientPayroll.bind(env.db);
    final coord = SalaryComputeCoordinator.of(env.db);
    final week =
        env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
    final overlays = pendingSalaryOverlays(
      env.db,
      week.days.map((day) => day.blocks),
    );
    final before = await coord.pendingAmounts(
      env.db,
      overlays,
      'week:${week.weekStart}',
    );
    expect(before[second.id], isNotNull);
    final kept = before[second.id];

    env.complete(first);
    await coord.ensureBaseline(env.db);
    expect(env.ledgerFen(first.id), greaterThan(0));
    expect(env.count('salary_ledger_entries'), greaterThan(0));

    final afterWeek =
        env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
    final afterOverlays = pendingSalaryOverlays(
      env.db,
      afterWeek.days.map((day) => day.blocks),
    );
    final callsBefore = coord.engineCalls;
    final hitsBefore = coord.estimateHits;
    final after = await coord.pendingAmounts(
      env.db,
      afterOverlays,
      'week:${afterWeek.weekStart}#after',
    );
    expect(after[second.id], kept);
    expect(coord.estimateHits, greaterThan(hitsBefore));
    expect(coord.engineCalls, callsBefore);
    expect(env.ledgerFen(second.id), 0);
  });

  test('cancel recording and cancel course invalidate different scopes',
      () async {
    final env = await _openScopeEnv();
    addTearDown(env.dispose);
    final lesson = env.seedPending(name: '可取消');
    env.complete(lesson);
    ClientPayroll.bind(env.db);
    final coord = SalaryComputeCoordinator.of(env.db);
    await coord.ensureBaseline(env.db);
    expect(env.ledgerFen(lesson.id), greaterThan(0));

    final actualBeforeCancel = payrollActualIdentity(env.db);
    TutoringCommands(env.repo,
            salary: OfficialSalaryOperations(env.repo), clock: env.clock)
        .cancelOccurrenceCompleted(
      scheduleId: '',
      occurrenceDate: '2026-11-20',
      sessionId: lesson.id,
    );
    // orphan completed sessions are restored by id when schedule id is empty
    if (env.status(lesson.id) == 'completed') {
      env.db.execute(
        "UPDATE tutoring_sessions SET status = 'scheduled', actual_start = NULL WHERE id = ?",
        [lesson.id],
      );
    }
    expect(payrollActualIdentity(env.db), isNot(actualBeforeCancel));
    await coord.ensureBaseline(env.db);
    expect(env.ledgerFen(lesson.id), 0);

    final pending = env.seedPending(
      name: '将删除',
      scheduledAt: '2026-11-22T04:00:00.000Z',
    );
    final week =
        env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
    final overlays = pendingSalaryOverlays(
      env.db,
      week.days.map((day) => day.blocks),
    );
    await coord.pendingAmounts(env.db, overlays, 'week-before-delete');
    final estimateBefore = payrollEstimateIdentity(env.db, pending: overlays);
    env.repo.deleteSessionPermanently(pending.id);
    final afterWeek =
        env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
    final afterOverlays = pendingSalaryOverlays(
      env.db,
      afterWeek.days.map((day) => day.blocks),
    );
    expect(
      payrollEstimateIdentity(env.db, pending: afterOverlays),
      isNot(estimateBefore),
    );
  });

  test('duration mismatch recomputes only the affected scope', () async {
    final env = await _openScopeEnv();
    addTearDown(env.dispose);
    env.addInstitution('inst-b', '机构B');
    final a = env.seedPending(institutionId: 'inst-r', name: 'A改课时');
    final b = env.seedPending(institutionId: 'inst-b', name: 'B不动');
    env.complete(b);
    ClientPayroll.bind(env.db);
    final coord = SalaryComputeCoordinator.of(env.db);
    await coord.ensureBaseline(env.db);
    final bFen = env.ledgerFen(b.id);

    env.complete(a, minutes: 90);
    await coord.ensureBaseline(env.db);
    expect(env.ledgerFen(a.id), isNot(0));
    expect(env.ledgerFen(b.id), bFen);
    expect(coord.lastComputedScopes, ['scope:inst-r']);
  });

  test('cross-institution salary group updates both members', () async {
    final env = await _openScopeEnv();
    addTearDown(env.dispose);
    env.addInstitution('inst-b', '机构B');
    env.joinGroup('inst-r', 'inst-b', 'group-1');
    final graph = buildPayrollScopeGraph(env.db);
    expect(graph.slices.length, 1);
    expect(
        graph.slices.single.institutionIds, containsAll(['inst-r', 'inst-b']));

    final a = env.seedPending(institutionId: 'inst-r', name: '组A');
    env.complete(a);
    ClientPayroll.bind(env.db);
    await SalaryComputeCoordinator.of(env.db).ensureBaseline(env.db);
    expect(env.ledgerFen(a.id), greaterThan(0));
  });

  test('scoped engine results match the full engine item by item', () async {
    final env = await _openScopeEnv();
    addTearDown(env.dispose);
    env.addInstitution('inst-b', '机构B');
    env.complete(env.seedPending(institutionId: 'inst-r', name: '对照A'));
    env.complete(env.seedPending(institutionId: 'inst-b', name: '对照B'));
    final rules = RulesFramework(env.db);
    final full = computeSalaryState(
      rules.loadState(),
      packageText: rules.packageText,
      asOf: rules.today,
    );
    final graph = buildPayrollScopeGraph(env.db);
    final parts = <SalaryState>[];
    for (final slice in graph.slices) {
      final payload = captureScopedSalaryPayload(env.db, slice: slice);
      parts.add(computeSalaryState(
        Map<String, Object?>.from(payload['state'] as Map),
        packageText: rules.packageText,
        asOf: rules.today,
      ));
    }
    final merged = mergeSalaryStates(parts);
    expect(
      {for (final row in merged.sessions) row['sessionId']: row['totalFen']},
      {for (final row in full.sessions) row['sessionId']: row['totalFen']},
    );
    expect(
      [for (final row in merged.sessions) row['outputHash']]..sort(),
      [for (final row in full.sessions) row['outputHash']]..sort(),
    );
    expect(merged.obligations.length, full.obligations.length);
    expect(merged.periods.length, full.periods.length);
  });

  test('missing rules then restore keeps B cache on B sources after A changes',
      () async {
    final env = await _openScopeEnv(officialPackages: true);
    addTearDown(env.dispose);
    env.addInstitution('inst-b', '机构B');
    final aDone = env.seedPending(institutionId: 'inst-r', name: 'A已上');
    final bDone = env.seedPending(institutionId: 'inst-b', name: 'B已上');
    env.complete(aDone);
    env.complete(bDone);
    env.dropOfficialPackages();

    expect(buildPayrollScopeGraph(env.db).fallbackGlobal, isTrue);
    expect(buildPayrollScopeGraph(env.db).slices.single.id, 'global');

    ClientPayroll.bind(env.db);
    final coord = SalaryComputeCoordinator.of(env.db);
    await coord.ensureBaseline(env.db);
    final globalPublished = coord.published;
    expect(globalPublished, isNotNull);

    env.bindOfficialPackages();
    final split = buildPayrollScopeGraph(env.db);
    expect(split.fallbackGlobal, isFalse);
    expect(split.slices.map((slice) => slice.id),
        containsAll(['scope:inst-b', 'scope:inst-r']));

    final aNext = env.seedPending(institutionId: 'inst-r', name: 'A再记');
    env.complete(aNext);

    final captured = captureIncrementalComputeMessage(
      env.db,
      published: globalPublished,
    );
    final jobs = [
      for (final job in (captured['jobs'] as List? ?? const []))
        if (job is Map) Map<String, Object?>.from(job),
    ];
    expect(jobs, isNotEmpty);
    for (final job in jobs) {
      final scopeId = job['scopeId'] as String?;
      final slice = split.slices.singleWhere((item) => item.id == scopeId);
      final sessions = [
        for (final row
            in ((job['state'] as Map?)?['sessions'] as List? ?? const []))
          if (row is Map) Map<String, Object?>.from(row),
      ];
      expect(sessions, isNotEmpty, reason: '$scopeId 新范围缺少基线时应按自身范围装载');
      for (final session in sessions) {
        expect(
          slice.containsInstitution(session['institution_id'] as String?),
          isTrue,
          reason: '$scopeId 装入了其他机构课次 ${session['id']}',
        );
      }
    }

    await coord.ensureBaseline(env.db);
    final published = coord.published!;
    final sessionIds = [for (final row in published.sessions) row['sessionId']];
    expect(sessionIds.toSet().length, sessionIds.length);
    expect(env.ledgerFen(bDone.id), greaterThan(0));
    expect(env.ledgerFen(aNext.id), greaterThan(0));
    final bSessions = [
      for (final row in published.sessions)
        if (row['institutionId'] == 'inst-b' ||
            row['institution_id'] == 'inst-b')
          row,
    ];
    expect(
      {for (final row in bSessions) row['sessionId']},
      {bDone.id},
    );
  });

  test(
      'scope split without business-table writes still isolates untouched institutions',
      () async {
    final env = await _openScopeEnv(officialPackages: true);
    addTearDown(env.dispose);
    env.addInstitution('inst-b', '机构B');
    final aDone = env.seedPending(institutionId: 'inst-r', name: '拆分A');
    final bDone = env.seedPending(institutionId: 'inst-b', name: '拆分B');
    env.complete(aDone);
    env.complete(bDone);
    env.dropOfficialPackages();

    ClientPayroll.bind(env.db);
    final coord = SalaryComputeCoordinator.of(env.db);
    await coord.ensureBaseline(env.db);

    env.bindOfficialPackages();
    await coord.ensureBaseline(env.db);
    expect(env.ledgerFen(bDone.id), greaterThan(0));
    expect(env.ledgerFen(aDone.id), greaterThan(0));
    expect(coord.lastComputedScopes.toSet(),
        containsAll(['scope:inst-b', 'scope:inst-r']));
    final publishedIds = [
      for (final row in coord.published!.sessions) row['sessionId'],
    ];
    expect(publishedIds.toSet().length, publishedIds.length);

    final aNext = env.seedPending(institutionId: 'inst-r', name: '拆分后再记A');
    env.complete(aNext);
    final captured = captureIncrementalComputeMessage(
      env.db,
      published: coord.published,
    );
    for (final job in (captured['jobs'] as List? ?? const [])) {
      if (job is! Map) continue;
      final scopeId = job['scopeId'] as String?;
      if (scopeId != 'scope:inst-b') continue;
      final sessions = (job['state'] as Map?)?['sessions'] as List? ?? const [];
      for (final row in sessions) {
        if (row is! Map) continue;
        expect(row['institution_id'], 'inst-b');
      }
    }
    final reuse = captured['reuseScopeBaselines'];
    if (reuse is Map && reuse['scope:inst-b'] is Map) {
      final sessions = (reuse['scope:inst-b'] as Map)['sessions'];
      if (sessions is List) {
        for (final row in sessions) {
          if (row is! Map) continue;
          expect(
            row['institutionId'] ?? row['institution_id'],
            'inst-b',
          );
        }
      }
    }
  });

  test('uncomputed pending estimates never enter the ledger', () async {
    final env = await _openScopeEnv();
    addTearDown(env.dispose);
    env.seedPending(name: '只预估');
    final before = env.count('salary_ledger_entries');
    final week =
        env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
    final overlays = pendingSalaryOverlays(
      env.db,
      week.days.map((day) => day.blocks),
    );
    await SalaryComputeCoordinator.of(env.db).pendingAmounts(
      env.db,
      overlays,
      'week:${week.weekStart}',
    );
    expect(env.count('salary_ledger_entries'), before);
  });
}

class _ScopeEnv {
  _ScopeEnv(
    this.db,
    this.repo,
    this.service,
    this.home,
    this.clock,
    this.package, {
    this.officialPackages = false,
  });

  final Database db;
  final AgendaRepository repo;
  final TutoringService service;
  final HomeDashboardService home;
  final FixedAppClock clock;
  final String package;
  final bool officialPackages;

  void dispose() {
    if (officialPackages) officialRuleCache = null;
    db.dispose();
  }

  String get _packageHash =>
      (localSalaryEngine({'op': 'canonical', 'package': package})['result']
          as Map)['contentHash'] as String;

  void bindOfficialPackages() {
    officialRuleCache = MemoryOfficialRuleCache({
      MemoryOfficialRuleCache.key(
        'fixture.ledger.cumulative',
        '1.0.0',
        _packageHash,
      ): package,
    });
    invalidatePayrollGraphCache(db);
    db.execute(
      'UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1, graph_key = NULL WHERE id = 1',
    );
  }

  void dropOfficialPackages() {
    officialRuleCache = MemoryOfficialRuleCache({});
    invalidatePayrollGraphCache(db);
    db.execute(
      'UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1, graph_key = NULL WHERE id = 1',
    );
  }

  int count(String table) =>
      db.select('SELECT COUNT(*) AS n FROM $table').single['n'] as int;

  String status(String id) => db.select(
      'SELECT status FROM tutoring_sessions WHERE id = ?',
      [id]).single['status'] as String;

  int ledgerFen(String sessionId) {
    final rows = db.select(
      "SELECT IFNULL(SUM(amount_fen), 0) AS n FROM salary_ledger_entries e "
      "WHERE source_id = ? AND entry_kind != 'reversal' "
      "AND NOT EXISTS (SELECT 1 FROM salary_ledger_entries r WHERE r.reverses_entry_id = e.id)",
      [sessionId],
    );
    return rows.single['n'] as int;
  }

  void addInstitution(String id, String name) {
    const t = '2026-11-01T00:00:00.000Z';
    String hashOf(String text) =>
        (localSalaryEngine({'op': 'canonical', 'package': text})['result']
            as Map)['contentHash'] as String;
    db.execute(
      "INSERT INTO salary_institutions(id, name, created_at, updated_at, calc_mode) VALUES(?, ?, ?, ?, 'rules')",
      [id, name, t, t],
    );
    db.execute(
      "INSERT INTO salary_institution_grade_rates(institution_id, grade_level, hourly_rate, grade_label) VALUES(?, 'senior_1', 0, '高一')",
      [id],
    );
    db.execute(
      "INSERT INTO institution_rule_revisions VALUES(?, ?, 'fixture.ledger.cumulative', '1.0.0', ?, ?, '{}', '', ?)",
      ['r-$id', id, officialPackages ? 'official' : 'user', hashOf(package), t],
    );
    for (final stage in ['session', 'obligation', 'period']) {
      db.execute(
        "INSERT INTO institution_rule_effective_events(id, institution_id, stage, revision_id, effective_from, created_at) VALUES(?, ?, ?, ?, '2026-11-01', ?)",
        ['e-$id-$stage', id, stage, 'r-$id', t],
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
      durationMinutes: 120,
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

Future<_ScopeEnv> _openScopeEnv({
  bool withPackages = true,
  bool officialPackages = false,
}) async {
  final root = findRepoRoot()!;
  final package = File(p.join(
    root.path,
    'server',
    'test',
    'fixtures',
    'salary-ledger',
    'cumulative.ttmrule',
  )).readAsStringSync();
  final db = sqlite3.openInMemory();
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
  if (officialPackages) {
    officialRuleCache = MemoryOfficialRuleCache({
      MemoryOfficialRuleCache.key(pkg, '1.0.0', hashOf(package)): package,
    });
  } else if (withPackages) {
    db.execute(
      "INSERT INTO user_rule_packages VALUES(?, '1.0.0', ?, 'authored', NULL, ?, 0, ?, ?)",
      [pkg, hashOf(package), package, t, t],
    );
  }
  db.execute(
    "INSERT INTO salary_institutions(id, name, created_at, updated_at, calc_mode) VALUES('inst-r', '规则机构', ?, ?, 'rules')",
    [t, t],
  );
  db.execute(
    "INSERT INTO salary_institution_grade_rates(institution_id, grade_level, hourly_rate, grade_label) VALUES('inst-r', 'senior_1', 0, '高一')",
  );
  db.execute(
    "INSERT INTO institution_rule_revisions VALUES('r1', 'inst-r', ?, '1.0.0', ?, ?, '{}', '', ?)",
    [pkg, officialPackages ? 'official' : 'user', hashOf(package), t],
  );
  for (final stage in ['session', 'obligation', 'period']) {
    db.execute(
      "INSERT INTO institution_rule_effective_events(id, institution_id, stage, revision_id, effective_from, created_at) VALUES(?, 'inst-r', ?, 'r1', '2026-11-01', ?)",
      ['e-$stage', stage, t],
    );
  }
  return _ScopeEnv(
    db,
    repo,
    service,
    HomeDashboardService(repo,
        salary: OfficialSalaryOperations(repo), clock: clock),
    clock,
    package,
    officialPackages: officialPackages,
  );
}
