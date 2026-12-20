import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';

bool localSalaryPreviewReady(Database db) {
  try {
    return db
        .select(
            "SELECT 1 FROM sqlite_master WHERE type='table' AND name='local_salary_preview'")
        .isNotEmpty;
  } on SqliteException {
    return false;
  }
}

void ensureLocalSalaryPreviewSchema(Database db) {
  db.execute('''
    CREATE TABLE IF NOT EXISTS local_salary_preview (
      session_id TEXT PRIMARY KEY,
      amount_fen INTEGER NOT NULL,
      status TEXT NOT NULL DEFAULT 'local',
      source_stamp INTEGER,
      updated_at TEXT NOT NULL
    )
  ''');
}

/// Persist computed session amounts for local display only.
void writeLocalSalaryPreview(
  Database db,
  SalaryState state, {
  int? sourceStamp,
}) {
  try {
    ensureLocalSalaryPreviewSchema(db);
    final salaries = RulesFramework(db).sessionSalaries(state);
    final stamp = DateTime.now().toUtc().toIso8601String();
    db.execute('DELETE FROM local_salary_preview');
    for (final item in salaries.values) {
      final fen = item.displayFen;
      if (fen == null || item.status == 'frozen') continue;
      db.execute(
        'INSERT INTO local_salary_preview(session_id, amount_fen, status, source_stamp, updated_at) VALUES(?,?,?,?,?)',
        [item.sessionId, fen, item.status, sourceStamp, stamp],
      );
    }
  } on SqliteException {
    return;
  }
}

Map<String, int> readLocalSalaryPreview(Database db) {
  if (!localSalaryPreviewReady(db)) return const {};
  try {
    return {
      for (final row in db.select(
          'SELECT session_id, amount_fen FROM local_salary_preview'))
        row['session_id'] as String: row['amount_fen'] as int,
    };
  } on SqliteException {
    return const {};
  }
}

List<SalaryRecord> localPreviewSalaryRecords(
  Database db, {
  required Set<String> occupied,
}) {
  return [
    for (final entry in readLocalSalaryPreview(db).entries)
      if (!occupied.contains(entry.key))
        SalaryRecord(
          id: 'local:${entry.key}',
          sessionId: entry.key,
          calculatedAmount: entry.value / 100,
          adjustedAmount: null,
          isSettled: false,
        ),
  ];
}
