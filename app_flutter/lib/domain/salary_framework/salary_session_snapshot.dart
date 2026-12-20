import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_period_reconciliation.dart';

bool salarySessionSnapshotReady(Database db) {
  try {
    return db
        .select(
            "SELECT 1 FROM sqlite_master WHERE type='table' AND name='salary_session_snapshots'")
        .isNotEmpty;
  } on SqliteException {
    return false;
  }
}

void ensureSalarySessionSnapshotSchema(Database db) {
  db.execute('''
    CREATE TABLE IF NOT EXISTS salary_session_snapshots (
      id TEXT PRIMARY KEY,
      session_id TEXT NOT NULL,
      completion_version INTEGER NOT NULL,
      revision_id TEXT,
      engine_version TEXT NOT NULL,
      pricing_order_key TEXT,
      amount_fen INTEGER NOT NULL,
      lines_json TEXT NOT NULL DEFAULT '[]',
      source TEXT NOT NULL DEFAULT 'local',
      status TEXT NOT NULL DEFAULT 'active',
      computed_at TEXT NOT NULL,
      UNIQUE(session_id, completion_version)
    )
  ''');
}

int nextCompletionVersion(Database db, String sessionId) {
  if (!salarySessionSnapshotReady(db)) return 1;
  final rows = db.select(
    'SELECT MAX(completion_version) AS v FROM salary_session_snapshots WHERE session_id=?',
    [sessionId],
  );
  return ((rows.first['v'] as int?) ?? 0) + 1;
}

Map<String, Object?>? activeSalarySessionSnapshot(Database db, String sessionId) {
  if (!salarySessionSnapshotReady(db)) return null;
  final rows = db.select(
    "SELECT * FROM salary_session_snapshots WHERE session_id=? AND status='active' ORDER BY completion_version DESC LIMIT 1",
    [sessionId],
  );
  if (rows.isEmpty) return null;
  return Map<String, Object?>.from(rows.first);
}

void voidActiveSalarySessionSnapshot(Database db, String sessionId) {
  if (!salarySessionSnapshotReady(db)) return;
  db.execute(
    "UPDATE salary_session_snapshots SET status='void' WHERE session_id=? AND status='active'",
    [sessionId],
  );
}

/// Persist immutable completion snapshots for currently completed sessions.
void writeSalarySessionSnapshots(
  Database db,
  SalaryState state, {
  required String source,
}) {
  ensureSalarySessionSnapshotSchema(db);
  final salaries = RulesFramework(db).sessionSalaries(state);
  final stamp = DateTime.now().toUtc().toIso8601String();
  final sessions = {
    for (final row in db.select(
        "SELECT id, status, pricing_order_key FROM tutoring_sessions WHERE status='completed'"))
      row['id'] as String: row,
  };
  for (final item in salaries.values) {
    final session = sessions[item.sessionId];
    if (session == null) continue;
    final fen = item.displayFen;
    if (fen == null || item.status == 'frozen') continue;
    final existing = activeSalarySessionSnapshot(db, item.sessionId);
    if (existing != null) {
      // 已完成快照不可原地改写；正式金额到达后由账本覆盖显示，不改快照金额。
      continue;
    }
    final version = nextCompletionVersion(db, item.sessionId);
    final lines = [
      for (final sessionState in state.sessions)
        if (sessionState['sessionId'] == item.sessionId)
          ...(sessionState['lines'] as List? ?? const []),
    ];
    db.execute(
      'INSERT INTO salary_session_snapshots(id, session_id, completion_version, revision_id, engine_version, pricing_order_key, amount_fen, lines_json, source, status, computed_at) VALUES(?,?,?,?,?,?,?,?,?,?,?)',
      [
        'snap:${item.sessionId}:$version',
        item.sessionId,
        version,
        null,
        salaryCoreVersion,
        session['pricing_order_key'],
        fen,
        jsonEncode(lines),
        source,
        'active',
        stamp,
      ],
    );
  }
  for (final id in [
    for (final row in db.select(
        "SELECT session_id FROM salary_session_snapshots WHERE status='active'"))
      row['session_id'] as String,
  ]) {
    if (!sessions.containsKey(id)) {
      voidActiveSalarySessionSnapshot(db, id);
      SalaryPeriodReconciliation.markPostedRewardsPending(db);
    }
  }
}

Map<String, int> readActiveSalarySessionSnapshots(Database db) {
  if (!salarySessionSnapshotReady(db)) return const {};
  try {
    return {
      for (final row in db.select(
          "SELECT session_id, amount_fen FROM salary_session_snapshots WHERE status='active'"))
        row['session_id'] as String: row['amount_fen'] as int,
    };
  } on SqliteException {
    return const {};
  }
}

List<SalaryRecord> snapshotSalaryRecords(
  Database db, {
  required Set<String> occupied,
}) {
  return [
    for (final entry in readActiveSalarySessionSnapshots(db).entries)
      if (!occupied.contains(entry.key))
        SalaryRecord(
          id: 'snap:${entry.key}',
          sessionId: entry.key,
          calculatedAmount: entry.value / 100,
          adjustedAmount: null,
          isSettled: false,
        ),
  ];
}
