import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/data/db/transaction.dart';
import 'package:teacher_time_manager/domain/salary_framework/payroll_incremental.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';

/// 主设备按计薪周期自动核算差额。失败时保留原金额并标待核对。
class SalaryPeriodReconciliation {
  static int lastApplied = 0;

  static void ensureSchema(Database db) {
    db.execute('''
      CREATE TABLE IF NOT EXISTS salary_period_catchup (
        id INTEGER PRIMARY KEY CHECK(id=1),
        last_month TEXT,
        updated_at TEXT
      )
    ''');
    db.execute('''
      CREATE TABLE IF NOT EXISTS salary_reconciliation_batches (
        id TEXT PRIMARY KEY,
        scope_id TEXT NOT NULL,
        period_key TEXT NOT NULL,
        input_seq INTEGER NOT NULL,
        engine_version TEXT NOT NULL,
        status TEXT NOT NULL,
        reason TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL,
        applied_at TEXT
      )
    ''');
    db.execute('''
      CREATE TABLE IF NOT EXISTS salary_reconciliation_notes (
        id TEXT PRIMARY KEY,
        batch_id TEXT NOT NULL,
        source_type TEXT NOT NULL,
        source_id TEXT NOT NULL,
        line_id TEXT,
        before_fen INTEGER NOT NULL,
        after_fen INTEGER NOT NULL,
        delta_fen INTEGER NOT NULL,
        reason TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');
    db.execute('''
      CREATE TABLE IF NOT EXISTS salary_period_review (
        scope_id TEXT NOT NULL,
        period_key TEXT NOT NULL,
        line_id TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'pending',
        updated_at TEXT NOT NULL,
        PRIMARY KEY (scope_id, period_key, line_id)
      )
    ''');
  }

  static void markPostedRewardsPending(Database db) {
    ensureSchema(db);
    final stamp = DateTime.now().toUtc().toIso8601String();
    try {
      for (final row in db.select(
          "SELECT DISTINCT scope_id, period_key, line_id FROM salary_ledger_entries WHERE source_type='period'")) {
        db.execute(
          'INSERT INTO salary_period_review(scope_id, period_key, line_id, status, updated_at) VALUES(?,?,?,?,?) '
          'ON CONFLICT(scope_id, period_key, line_id) DO UPDATE SET status=excluded.status, updated_at=excluded.updated_at',
          [row['scope_id'], row['period_key'], row['line_id'], 'pending', stamp],
        );
      }
    } on SqliteException {
      return;
    }
  }

  static int reconcileDuePeriods(Database db) {
    if (!_primary(db)) return 0;
    if (db.select('PRAGMA query_only').first.values.first == 1) return 0;
    ensureSchema(db);
    recoverPayrollApplying(db);
    final captured = payrollChangeSeq(db);
    late final SalaryState desired;
    try {
      final rules = RulesFramework(db);
      desired = computeSalaryState(
        rules.loadState(),
        packageText: rules.packageText,
        asOf: rules.today,
      );
    } catch (_) {
      markPostedRewardsPending(db);
      lastApplied = 0;
      return 0;
    }
    if (desired.blocked.isNotEmpty && desired.sessions.isEmpty) {
      markPostedRewardsPending(db);
      lastApplied = 0;
      return 0;
    }
    final today = RulesFramework(db).today;
    final stamp = DateTime.now().toUtc().toIso8601String();
    late final int written;
    try {
      written = inTransaction(db, () {
      setPayrollApplying(db, true);
      try {
        if (payrollChangeSeq(db) != captured) {
          return 0;
        }
        var count = 0;
        for (final period in desired.periods) {
          final scopeId = period['scopeId'] as String;
          final periodKey = period['periodKey'] as String;
          final batchId =
              'rb:$scopeId:$periodKey:$captured:$salaryCoreVersion';
          final existing = db.select(
            'SELECT status, input_seq FROM salary_reconciliation_batches WHERE id=?',
            [batchId],
          );
          if (existing.isNotEmpty && existing.first['status'] == 'applied') {
            continue;
          }
          db.execute(
            'INSERT INTO salary_reconciliation_batches(id, scope_id, period_key, input_seq, engine_version, status, reason, created_at) VALUES(?,?,?,?,?,?,?,?) '
            'ON CONFLICT(id) DO UPDATE SET status=excluded.status, reason=excluded.reason',
            [
              batchId,
              scopeId,
              periodKey,
              captured,
              salaryCoreVersion,
              'pending',
              '',
              stamp,
            ],
          );
          for (final line
              in (period['lines'] as List).cast<Map<String, Object?>>()) {
            if (!_due(line, today)) continue;
            final lineId = line['lineId'] as String;
            final after = line['amountFen'] as int;
            final before = _postedFen(db, scopeId, periodKey, lineId) ?? 0;
            final delta = after - before;
            if (delta == 0) {
              _clearReview(db, scopeId, periodKey, lineId, stamp);
              continue;
            }
            final entryId =
                'le:period:$scopeId|$periodKey:$lineId:$captured:${delta > 0 ? 'add' : 'sub'}';
            final already = db.select(
              'SELECT 1 FROM salary_ledger_entries WHERE id=?',
              [entryId],
            );
            if (already.isEmpty) {
              db.execute(
                'INSERT INTO salary_ledger_entries(id, source_type, source_id, calculation_scope, scope_id, period_key, line_id, entry_kind, amount_fen, revision_id, status, reverses_entry_id, reason, calculation_hash, output_hash, server_revision, confirmed_at, settled_at, created_at) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
                [
                  entryId,
                  'period',
                  '$scopeId|$periodKey',
                  period['scope'] ?? 'institution',
                  scopeId,
                  periodKey,
                  lineId,
                  'adjustment',
                  delta,
                  period['revisionId'],
                  'confirmed',
                  null,
                  before == 0 ? '周期核算入账' : '周期核算差额',
                  period['calculationHash'] ?? '',
                  period['outputHash'] ?? '',
                  null,
                  stamp,
                  null,
                  stamp,
                ],
              );
              count++;
            }
            db.execute(
              'INSERT OR IGNORE INTO salary_reconciliation_notes(id, batch_id, source_type, source_id, line_id, before_fen, after_fen, delta_fen, reason, created_at) VALUES(?,?,?,?,?,?,?,?,?,?)',
              [
                'note:$entryId',
                batchId,
                'period',
                '$scopeId|$periodKey',
                lineId,
                before,
                after,
                delta,
                before == 0 ? '周期核算入账' : '周期核算差额',
                stamp,
              ],
            );
            _clearReview(db, scopeId, periodKey, lineId, stamp);
          }
          db.execute(
            'UPDATE salary_reconciliation_batches SET status=?, applied_at=? WHERE id=?',
            ['applied', stamp, batchId],
          );
        }
        if (payrollChangeSeq(db) != captured) {
          throw StateError('stale-reconciliation');
        }
        return count;
      } finally {
        setPayrollApplying(db, false);
      }
      });
    } on StateError {
      lastApplied = 0;
      return 0;
    }
    lastApplied = written;
    return written;
  }

  static bool _due(Map<String, Object?> line, String today) {
    final settlement = line['settlement'];
    if (settlement == 'realtime' || settlement == null) return true;
    final lockOn = line['lockOnOrAfter'];
    if (settlement == 'lock_on_period_end' && lockOn is String) {
      return today.compareTo(lockOn) >= 0;
    }
    return true;
  }

  static int? _postedFen(
      Database db, String scopeId, String periodKey, String lineId) {
    final rows = db.select(
      "SELECT IFNULL(SUM(amount_fen), 0) AS n, COUNT(*) AS c FROM salary_ledger_entries e "
      "WHERE source_type='period' AND source_id=? AND line_id=? AND entry_kind != 'reversal' "
      "AND NOT EXISTS (SELECT 1 FROM salary_ledger_entries r WHERE r.reverses_entry_id = e.id)",
      ['$scopeId|$periodKey', lineId],
    );
    if (rows.isEmpty || (rows.first['c'] as int) == 0) return null;
    return rows.first['n'] as int;
  }

  static void _clearReview(Database db, String scopeId, String periodKey,
      String lineId, String stamp) {
    db.execute(
      'INSERT INTO salary_period_review(scope_id, period_key, line_id, status, updated_at) VALUES(?,?,?,?,?) '
      'ON CONFLICT(scope_id, period_key, line_id) DO UPDATE SET status=excluded.status, updated_at=excluded.updated_at',
      [scopeId, periodKey, lineId, 'cleared', stamp],
    );
  }

  static bool _primary(Database db) {
    final columns = db.select('PRAGMA table_info(sync_meta)');
    if (!columns.any((row) => row['name'] == 'payroll_primary')) return false;
    final rows = db.select('SELECT payroll_primary FROM sync_meta WHERE id=1');
    return rows.isNotEmpty && rows.first['payroll_primary'] == 1;
  }
}
