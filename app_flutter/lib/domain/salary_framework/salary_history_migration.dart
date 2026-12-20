import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_session_snapshot.dart';

class SalaryHistoryReconcileRow {
  const SalaryHistoryReconcileRow({
    required this.sessionId,
    required this.ledgerFen,
    required this.snapshotFen,
  });
  final String sessionId;
  final int ledgerFen;
  final int? snapshotFen;
}

/// Isolated-copy migration: turn reliable ledger nets into snapshots.
/// Unknown amounts stay unknown. Existing corrected nets are preserved.
int migrateSalaryHistorySnapshots(Database db) {
  ensureSalarySessionSnapshotSchema(db);
  final rules = RulesFramework(db);
  var written = 0;
  final sums = <String, int>{};
  for (final entry in rules.activeEntries().values) {
    if (entry['source_type'] != 'session' &&
        entry['source_type'] != 'adjustment') {
      continue;
    }
    final id = entry['source_id'] as String;
    sums[id] = (sums[id] ?? 0) + (entry['amount_fen'] as int);
  }
  for (final session in db.select(
      "SELECT id, pricing_order_key FROM tutoring_sessions WHERE status='completed'")) {
    final id = session['id'] as String;
    if (activeSalarySessionSnapshot(db, id) != null) continue;
    if (!sums.containsKey(id)) continue;
    final version = nextCompletionVersion(db, id);
    db.execute(
      'INSERT INTO salary_session_snapshots(id, session_id, completion_version, revision_id, engine_version, pricing_order_key, amount_fen, lines_json, source, status, computed_at) VALUES(?,?,?,?,?,?,?,?,?,?,?)',
      [
        'snap:$id:$version',
        id,
        version,
        null,
        'history-import',
        session['pricing_order_key'],
        sums[id],
        '[]',
        'history',
        'active',
        DateTime.now().toUtc().toIso8601String(),
      ],
    );
    written++;
  }
  return written;
}

class SalaryHistoryMonthRow {
  const SalaryHistoryMonthRow({
    required this.month,
    required this.ledgerFen,
    required this.snapshotFen,
  });
  final String month;
  final int ledgerFen;
  final int snapshotFen;
}

List<SalaryHistoryMonthRow> reconcileSalaryHistoryMonths(Database db) {
  final sessionMonth = <String, String>{};
  for (final row in db.select(
      "SELECT id, COALESCE(actual_start, scheduled_at) AS at FROM tutoring_sessions WHERE status='completed'")) {
    final at = row['at'] as String? ?? '';
    sessionMonth[row['id'] as String] =
        at.length >= 7 ? at.substring(0, 7) : 'unknown';
  }
  final ledger = <String, int>{};
  final snaps = <String, int>{};
  for (final row in reconcileSalaryHistory(db)) {
    final month = sessionMonth[row.sessionId] ?? 'unknown';
    ledger[month] = (ledger[month] ?? 0) + row.ledgerFen;
    snaps[month] = (snaps[month] ?? 0) + (row.snapshotFen ?? 0);
  }
  return [
    for (final month in {...ledger.keys, ...snaps.keys})
      SalaryHistoryMonthRow(
        month: month,
        ledgerFen: ledger[month] ?? 0,
        snapshotFen: snaps[month] ?? 0,
      ),
  ];
}

List<SalaryHistoryReconcileRow> reconcileSalaryHistory(Database db) {
  final rules = RulesFramework(db);
  final sums = <String, int>{};
  for (final entry in rules.activeEntries().values) {
    if (entry['source_type'] != 'session' &&
        entry['source_type'] != 'adjustment') {
      continue;
    }
    final id = entry['source_id'] as String;
    sums[id] = (sums[id] ?? 0) + (entry['amount_fen'] as int);
  }
  return [
    for (final id in sums.keys)
      SalaryHistoryReconcileRow(
        sessionId: id,
        ledgerFen: sums[id]!,
        snapshotFen: activeSalarySessionSnapshot(db, id)?['amount_fen'] as int?,
      ),
  ];
}
