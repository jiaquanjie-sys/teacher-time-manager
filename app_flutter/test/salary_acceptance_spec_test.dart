import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/domain/salary_framework/client_payroll.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_compute_coordinator.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_history_migration.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_period_reconciliation.dart';
import 'package:teacher_time_manager/domain/services/tutoring_commands.dart';
import 'package:teacher_time_manager/domain/services/tutoring_dashboard_metrics.dart';
import 'package:teacher_time_manager/domain/services/tutoring_stats_period.dart';
import 'package:teacher_time_manager/official/salary/official_salary_operations.dart';

import 'pending_estimate_fixture.dart';

const _replacePackage = '''
{
  "format": "ttm-salary-rule",
  "language": 1,
  "id": "fixture.accept.replace",
  "name": "验收：期间替代与追加",
  "version": "1.0.0",
  "source": "user",
  "parameters": [],
  "definitions": {
    "itemRegular": { "and": [ { "==": [ { "var": "item.lesson.type" }, "regular" ] }, { "not": { "var": "item.lesson.noShow" } } ] }
  },
  "periodDefinition": { "type": "calendar_month", "timezone": "account_frozen" },
  "session": {
    "regular": { "lineId": "regular", "line": "正式课", "amount": 75 },
    "trial": { "lineId": "trial", "line": "试听课", "amount": 0 },
    "noShow": { "lineId": "no_show", "line": "鸽子课", "amount": 0 }
  },
  "period": {
    "lines": [
      { "lineId": "regular_month", "line": "期间替代", "mode": "replace",
        "settlement": "realtime", "amount": 900 },
      { "lineId": "extra_bonus", "line": "独立奖励", "mode": "add",
        "settlement": "realtime", "amount": 30 }
    ],
    "replaces": [ { "sessionLineIds": [ "regular" ], "when": { "ref": "itemRegular" } } ]
  }
}
''';

const _rewardPackage = '''
{
  "format": "ttm-salary-rule",
  "language": 1,
  "id": "fixture.accept.reward",
  "name": "验收：满课时奖励",
  "version": "1.0.0",
  "source": "user",
  "parameters": [],
  "definitions": {
    "itemRegular": { "and": [ { "==": [ { "var": "item.lesson.type" }, "regular" ] }, { "not": { "var": "item.lesson.noShow" } } ] },
    "monthHours": { "sum": [ { "var": "month.lessons" }, { "ref": "itemRegular" }, { "var": "item.lesson.hours" } ] }
  },
  "periodDefinition": { "type": "calendar_month", "timezone": "account_frozen" },
  "session": {
    "regular": { "lineId": "regular", "line": "正式课",
      "amount": { "*": [ 10, { "var": "lesson.hours" } ] } },
    "trial": { "lineId": "trial", "line": "试听课", "amount": 0 },
    "noShow": { "lineId": "no_show", "line": "鸽子课", "amount": 0 }
  },
  "monthly": [
    { "lineId": "hour_bonus", "line": "满课时奖励", "mode": "add", "settlement": "realtime",
      "amount": { "if": [ { ">=": [ { "ref": "monthHours" }, 20 ] }, 200, 0 ] } }
  ]
}
''';

void _applyPackage(PendingEstimateEnv env, String id, String package,
    {String revisionId = 'r-accept', String hash = ''}) {
  final contentHash = hash.isNotEmpty
      ? hash
      : (localSalaryEngine({'op': 'canonical', 'package': package})['result']
          as Map)['contentHash'] as String;
  const t = '2026-11-01T00:00:00.000Z';
  final created =
      '2026-11-02T00:00:00.000Z-${revisionId.hashCode.abs()}';
  env.db.execute(
    "INSERT OR REPLACE INTO user_rule_packages VALUES(?, '1.0.0', ?, 'authored', NULL, ?, 0, ?, ?)",
    [id, contentHash, package, t, t],
  );
  env.db.execute(
    "INSERT INTO institution_rule_revisions VALUES(?, 'inst-r', ?, '1.0.0', 'user', ?, '{}', '', ?)",
    [revisionId, id, contentHash, created],
  );
  for (final stage in ['session', 'obligation', 'period']) {
    final previous = env.db.select(
      "SELECT id FROM institution_rule_effective_events e WHERE institution_id='inst-r' AND stage=? AND NOT EXISTS (SELECT 1 FROM institution_rule_effective_events s WHERE s.supersedes_event_id=e.id) ORDER BY created_at DESC, id DESC LIMIT 1",
      [stage],
    );
    env.db.execute(
      "INSERT INTO institution_rule_effective_events(id, institution_id, stage, revision_id, effective_from, supersedes_event_id, created_at) VALUES(?, 'inst-r', ?, ?, '2026-11-01', ?, ?)",
      [
        'e-accept-$revisionId-$stage',
        stage,
        revisionId,
        previous.isEmpty ? null : previous.first['id'],
        created,
      ],
    );
  }
}

int _periodFen(PendingEstimateEnv env, String lineId) {
  return env.db.select(
        "SELECT IFNULL(SUM(amount_fen),0) AS n FROM salary_ledger_entries e "
        "WHERE source_type='period' AND line_id=? AND entry_kind != 'reversal' "
        "AND NOT EXISTS (SELECT 1 FROM salary_ledger_entries r WHERE r.reverses_entry_id=e.id)",
        [lineId],
      ).single['n'] as int;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => applyWorkaroundToOpenSqlite3OnOldAndroidVersions());

  test('period replace keeps timetable original and stats net total', () async {
    final env = await openPendingEstimateEnv();
    addTearDown(env.dispose);
    _applyPackage(env, 'fixture.accept.replace', _replacePackage);
    ClientPayroll.bind(env.db);
    final sessions = [
      for (var i = 0; i < 10; i++)
        env.seedPending(
          name: '替代课$i',
          scheduledAt:
              '2026-11-${(10 + i).toString().padLeft(2, '0')}T04:00:00.000Z',
          durationMinutes: 60,
        ),
    ];
    for (final session in sessions) {
      env.complete(session, minutes: 60);
    }
    await SalaryComputeCoordinator.of(env.db).ensureBaseline(env.db);
    SalaryPeriodReconciliation.reconcileDuePeriods(env.db);

    final month =
        env.home.loadMonth(yearMonth: '2026-11', computeSalary: false);
    var timetable = 0.0;
    for (final day in month.days) {
      for (final block in day.blocks) {
        if (sessions.any((session) => session.id == block.meta?.sessionId)) {
          timetable += block.meta?.salaryAmount ?? 0;
        }
      }
    }
    expect(timetable, closeTo(750, 0.01));

    final metrics = buildTutoringDashboardMetrics(
      repo: env.repo,
      period: const TutoringStatsPeriod(
        scope: TutoringStatsScope.month,
        value: '2026-11',
      ),
    );
    expect(metrics.earnedSalary, closeTo(930, 0.01));
  });

  test('shared hour reward appends -200 once and keeps amount on failure',
      () async {
    final env = await openPendingEstimateEnv();
    addTearDown(env.dispose);
    _applyPackage(env, 'fixture.accept.reward', _rewardPackage);
    ClientPayroll.bind(env.db);
    final lessons = [
      for (var i = 0; i < 10; i++)
        env.seedPending(
          name: '满课$i',
          scheduledAt:
              '2026-11-${(10 + i).toString().padLeft(2, '0')}T04:00:00.000Z',
          durationMinutes: 120,
        ),
    ];
    for (final lesson in lessons) {
      env.complete(lesson, minutes: 120);
    }
    await SalaryComputeCoordinator.of(env.db).ensureBaseline(env.db);
    SalaryPeriodReconciliation.reconcileDuePeriods(env.db);
    expect(_periodFen(env, 'hour_bonus'), 20000);

    TutoringCommands(env.repo,
            salary: OfficialSalaryOperations(env.repo), clock: env.clock)
        .cancelOrphanCompleted(lessons.last.id);
    SalaryPeriodReconciliation.markPostedRewardsPending(env.db);
    expect(_periodFen(env, 'hour_bonus'), 20000);

    _applyPackage(env, 'fixture.accept.reward', _rewardPackage,
        revisionId: 'r-broken', hash: 'broken');
    SalaryPeriodReconciliation.reconcileDuePeriods(env.db);
    expect(_periodFen(env, 'hour_bonus'), 20000);

    _applyPackage(env, 'fixture.accept.reward', _rewardPackage,
        revisionId: 'r-restored');
    SalaryPeriodReconciliation.reconcileDuePeriods(env.db);
    expect(_periodFen(env, 'hour_bonus'), 0);
    SalaryPeriodReconciliation.reconcileDuePeriods(env.db);
    expect(_periodFen(env, 'hour_bonus'), 0);
    expect(
      env.db
          .select(
              "SELECT COUNT(*) AS n FROM salary_ledger_entries WHERE source_type='period' AND line_id='hour_bonus' AND amount_fen=-20000")
          .single['n'],
      1,
    );
  });

  test('completed snapshot amount is not rewritten after later preview change',
      () async {
    final env = await openPendingEstimateEnv();
    addTearDown(env.dispose);
    ClientPayroll.bind(env.db);
    final done = env.seedPending(name: '快照不改', durationMinutes: 120);
    env.complete(done, minutes: 120);
    await SalaryComputeCoordinator.of(env.db).ensureBaseline(env.db);
    final original = env.db
        .select(
            "SELECT amount_fen FROM salary_session_snapshots WHERE session_id=? AND status='active'",
            [done.id])
        .single['amount_fen'] as int;
    env.db.execute(
        "UPDATE salary_institution_grade_rates SET hourly_rate=999 WHERE institution_id='inst-r'");
    await SalaryComputeCoordinator.of(env.db).ensureBaseline(env.db);
    expect(
      env.db
          .select(
              "SELECT amount_fen FROM salary_session_snapshots WHERE session_id=? AND status='active'",
              [done.id])
          .single['amount_fen'],
      original,
    );
  });

  test('history migration keeps corrected 90 and skips unknown amounts',
      () async {
    final env = await openPendingEstimateEnv();
    addTearDown(env.dispose);
    env.db.execute('UPDATE sync_meta SET payroll_primary=0 WHERE id=1');
    ClientPayroll.bind(env.db);
    final known = env.seedPending(name: '已更正', durationMinutes: 60);
    env.complete(known, minutes: 60);
    env.db.execute(
      "INSERT INTO salary_ledger_entries(id, source_type, source_id, calculation_scope, scope_id, period_key, line_id, entry_kind, amount_fen, revision_id, status, reverses_entry_id, reason, calculation_hash, output_hash, server_revision, confirmed_at, settled_at, created_at) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
      [
        'hist-90',
        'session',
        known.id,
        'institution',
        'inst-r',
        '2026-11',
        'regular',
        'normal',
        9000,
        null,
        'confirmed',
        null,
        '历史更正为90',
        '',
        '',
        null,
        '2026-11-20T04:00:00.000Z',
        null,
        '2026-11-20T04:00:00.000Z',
      ],
    );
    final unknown = env.seedPending(
      name: '未知金额',
      scheduledAt: '2026-11-18T04:00:00.000Z',
      durationMinutes: 60,
    );
    env.complete(unknown, minutes: 60);

    expect(migrateSalaryHistorySnapshots(env.db), 1);
    expect(migrateSalaryHistorySnapshots(env.db), 0);
    expect(
      env.db
          .select(
              "SELECT amount_fen FROM salary_session_snapshots WHERE session_id=?",
              [known.id])
          .single['amount_fen'],
      9000,
    );
    expect(
      env.db.select(
          "SELECT 1 FROM salary_session_snapshots WHERE session_id=?",
          [unknown.id]),
      isEmpty,
    );
    final months = reconcileSalaryHistoryMonths(env.db);
    expect(months, isNotEmpty);
    expect(
      months.every((row) => row.ledgerFen == row.snapshotFen),
      isTrue,
    );
  });

  test('isolated copy of live account can migrate without changing source',
      () async {
    final accounts = Directory(
        r'C:\Users\Administrator\Documents\TeacherTimeManager\accounts');
    if (!accounts.existsSync()) return;
    File? newest;
    DateTime? newestTime;
    for (final file in accounts
        .listSync(recursive: true)
        .whereType<File>()
        .where((item) => p.basename(item.path) == 'data.db')) {
      final time = file.lastModifiedSync();
      if (newestTime == null || time.isAfter(newestTime)) {
        newest = file;
        newestTime = time;
      }
    }
    if (newest == null) return;
    final before = newest.lastModifiedSync();
    final temp = Directory.systemTemp.createTempSync('ttm-salary-copy-');
    addTearDown(() {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });
    final copy = p.join(temp.path, 'data.db');
    newest.copySync(copy);
    final db = sqlite3.open(copy);
    addTearDown(db.dispose);
    final root = findRepoRoot()!;
    const MigrationRunner().run(db, await FilesystemMigrationSource(root).loadAll());
    migrateSalaryHistorySnapshots(db);
    expect(migrateSalaryHistorySnapshots(db), 0);
    reconcileSalaryHistory(db);
    reconcileSalaryHistoryMonths(db);
    expect(newest.lastModifiedSync(), before);
  });
}
