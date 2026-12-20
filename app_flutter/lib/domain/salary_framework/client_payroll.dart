import 'dart:async';
import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/data/db/transaction.dart';
import 'package:teacher_time_manager/domain/salary_framework/payroll_incremental.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_compute_coordinator.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_period_reconciliation.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_session_snapshot.dart';

/// 主设备在本地把未封账金额写入账本。界面不等待这次计算。
class ClientPayroll {
  static Timer? _timer;

  static void bind(Database db) {
    final coord = SalaryComputeCoordinator.of(db);
    recoverPayrollApplying(db);
    coord.applyLedger ??= (request, state) {
      final database = request.db;
      if (database == null) return null;
      if (!_primary(database)) return null;
      final readOnly =
          database.select('PRAGMA query_only').first.values.first == 1;
      if (readOnly) return null;
      applyComputed(
        database,
        state,
        settleIds: request.settleIds,
        seal: request.seal,
      );
      return salarySourceStamp(database);
    };
  }

  static void schedule(Database db) {
    _timer?.cancel();
    _timer = null;
    bind(db);
    SalaryComputeCoordinator.of(db).requestLedger(db);
    catchUpDuePeriods(db);
  }

  static void catchUpDuePeriods(Database db) {
    if (!_primary(db)) return;
    try {
      SalaryPeriodReconciliation.ensureSchema(db);
      db.execute(
          'INSERT OR IGNORE INTO salary_period_catchup(id) VALUES(1)');
      SalaryPeriodReconciliation.reconcileDuePeriods(db);
      final today = RulesFramework(db).today;
      final month = today.length >= 7 ? today.substring(0, 7) : today;
      final last = db
          .select('SELECT last_month FROM salary_period_catchup WHERE id=1')
          .first['last_month'] as String?;
      if (last != month) {
        SalaryPeriodReconciliation.reconcileDuePeriods(db);
        db.execute(
          'UPDATE salary_period_catchup SET last_month=?, updated_at=? WHERE id=1',
          [month, DateTime.now().toUtc().toIso8601String()],
        );
      }
    } catch (_) {}
  }

  static Future<void> ensureCurrentLedger(Database db) async {
    bind(db);
    await SalaryComputeCoordinator.of(db).ensureBaseline(db);
    if (!SalaryComputeCoordinator.of(db).ledgerReady(db)) {
      throw StateError('实际收入尚未核算完成');
    }
  }

  static bool ledgerReady(Database db) {
    bind(db);
    return SalaryComputeCoordinator.of(db).ledgerReady(db);
  }

  static Future<int> settleWhenReady(Database db, String sessionId) {
    bind(db);
    return SalaryComputeCoordinator.of(db)
        .settle(db, [sessionId])
        .then((_) => lastApplyCount);
  }

  static Future<int> sealWhenReady(Database db) {
    bind(db);
    return SalaryComputeCoordinator.of(db)
        .settle(db, const [], seal: true)
        .then((_) => lastApplyCount);
  }

  static int applyComputed(
    Database db,
    SalaryState state, {
    List<String> settleIds = const [],
    bool seal = false,
  }) {
    if (!_primary(db)) return 0;
    final readOnly = db.select('PRAGMA query_only').first.values.first == 1;
    if (readOnly) return 0;
    final today = RulesFramework(db).today;
    final count = inTransaction(db, () {
      setPayrollApplying(db, true);
      try {
        final written = _apply(db, state, today, settleIds.toSet());
        if (!seal) return written;
        return written + _seal(db, state, today);
      } finally {
        setPayrollApplying(db, false);
      }
    });
    lastApplyCount = count;
    writeSalarySessionSnapshots(db, state, source: 'official');
    return count;
  }

  static int lastApplyCount = 0;

  static int run(Database db, {List<String> settledSessionIds = const []}) {
    if (!_primary(db)) return 0;
    final rules = RulesFramework(db);
    final desired = rules.preview();
    final written = inTransaction(db, () {
      final count = _apply(db, desired, rules.today, settledSessionIds.toSet());
      return count;
    });
    return written;
  }

  static int settleSession(Database db, String sessionId) =>
      run(db, settledSessionIds: [sessionId]);

  static int settleSessions(Database db, List<String> sessionIds) =>
      run(db, settledSessionIds: sessionIds);

  /// 用户确认实际发放后，把已经到期的期间预览封成已发记录。已发金额不再改写。
  static int sealReady(Database db) {
    if (!_primary(db)) return 0;
    final rules = RulesFramework(db);
    final desired = rules.preview();
    return inTransaction(db, () {
      _apply(db, desired, rules.today, const {});
      return _seal(db, desired, rules.today);
    });
  }

  static bool _primary(Database db) {
    final columns = db.select('PRAGMA table_info(sync_meta)');
    if (!columns.any((row) => row['name'] == 'payroll_primary')) return false;
    final rows = db.select('SELECT payroll_primary FROM sync_meta WHERE id=1');
    return rows.isNotEmpty && rows.first['payroll_primary'] == 1;
  }
}

int _apply(Database db, dynamic desired, String today, Set<String> settleSessionIds) {
  final ledger = _rows(db, 'salary_ledger_entries');
  final periods = _rows(db, 'salary_period_records');
  final obligations = _rows(db, 'salary_obligations');
  final events = _rows(db, 'salary_obligation_events');
  final suggestions = _rows(db, 'salary_adjustment_suggestions');
  final institutions = _rows(db, 'salary_institutions');
  final legacy = {
    for (final row in institutions)
      if (row['calc_mode'] != 'rules') row['id'] as String
  };
  final locked = {
    for (final row in periods)
      if (row['status'] == 'locked' || row['status'] == 'settled')
        '${row['scope_id']}\u0000${row['period_key']}'
  };
  final reversed = {
    for (final row in ledger)
      if (row['reverses_entry_id'] != null) row['reverses_entry_id']
  };
  final active = <String, Map<String, Object?>>{};
  final counts = <String, int>{};
  for (final row in ledger) {
    final key = '${row['source_type']}\u0000${row['source_id']}\u0000${row['line_id']}';
    counts[key] = (counts[key] ?? 0) + 1;
    if (row['entry_kind'] == 'reversal' || reversed.contains(row['id'])) continue;
    active[key] = row;
  }
  final wanted = <String, Map<String, Object?>>{};
  void take(Map<String, Object?> source, String sourceType, Object? sourceId, Object? scopeId, Object? periodKey, Object? revisionId, Object? calculationHash, Object? outputHash) {
    for (final line in (source['lines'] as List).cast<Map<String, Object?>>()) {
      if (line['replaced'] == true) continue;
      wanted['$sourceType\u0000$sourceId\u0000${line['lineId']}'] = {
        'sourceType': sourceType,
        'sourceId': sourceId,
        'scopeId': scopeId,
        'periodKey': periodKey,
        'lineId': line['lineId'],
        'kind': line['kind'],
        'amountFen': line['amountFen'],
        'revisionId': revisionId,
        'calculationHash': calculationHash,
        'outputHash': outputHash,
      };
    }
  }
  for (final session in desired.sessions) {
    take(session, 'session', session['sessionId'], session['institutionId'], session['periodKey'], session['revisionId'], session['calculationHash'], session['outputHash']);
  }
  for (final redemption in desired.redemptions) {
    take(redemption, 'obligation', redemption['sourceId'], redemption['institutionId'], redemption['periodKey'], redemption['revisionId'], redemption['calculationHash'], redemption['outputHash']);
  }
  final blocked = {for (final row in desired.blocked) row['sessionId']};
  final stamp = DateTime.now().toUtc().toIso8601String();
  var writes = 0;
  String nextId(String key) {
    final n = (counts[key] ?? 0) + 1;
    counts[key] = n;
    return 'le:${key.replaceAll('\u0000', ':')}:$n';
  }
  Map<String, Object?> entry(String key, Map<String, Object?> fields) => {
        'calculation_scope': 'institution',
        'period_key': null,
        'reverses_entry_id': null,
        'reason': '',
        'calculation_hash': '',
        'output_hash': '',
        'revision_id': null,
        'status': 'confirmed',
        'settled_at': null,
        'server_revision': null,
        'confirmed_at': stamp,
        'created_at': stamp,
        'id': nextId(key),
        ...fields,
      };
  bool frozen(Map<String, Object?> row) =>
      row['status'] == 'settled' || (row['period_key'] != null && locked.contains('${row['scope_id']}\u0000${row['period_key']}'));
  void insertEntry(Map<String, Object?> row) {
    _upsert(db, 'salary_ledger_entries', const ['id'], row);
    writes++;
  }
  void suggest(String kind, String key, Map<String, Object?>? current, Map<String, Object?>? next, String reason) {
    final id = '$kind:${key.replaceAll('\u0000', ':')}:${current?['id'] ?? 'new'}:${next?['outputHash'] ?? 'none'}';
    if (suggestions.any((row) => row['id'] == id)) return;
    _upsert(db, 'salary_adjustment_suggestions', const ['id'], {
      'id': id,
      'source_type': current?['source_type'] ?? next?['sourceType'],
      'source_id': current?['source_id'] ?? next?['sourceId'],
      'scope_id': current?['scope_id'] ?? next?['scopeId'] ?? '',
      'period_key': current?['period_key'] ?? next?['periodKey'],
      'line_id': current?['line_id'] ?? next?['lineId'],
      'entry_id': current?['id'],
      'current_fen': current?['amount_fen'] ?? 0,
      'expected_fen': next?['amountFen'] ?? 0,
      'reason': reason,
      'status': 'open',
      'server_revision': null,
      'created_at': stamp,
      'updated_at': stamp,
    });
    writes++;
  }
  for (final item in wanted.entries) {
    final key = item.key;
    final next = item.value;
    final current = active[key];
    final settle = settleSessionIds.contains(next['sourceId']);
    if (current == null) {
      if (next['periodKey'] != null && locked.contains('${next['scopeId']}\u0000${next['periodKey']}')) {
        suggest('add', key, null, next, '期间已锁定后补记的课次');
      } else {
        insertEntry(entry(key, {
          'source_type': next['sourceType'],
          'source_id': next['sourceId'],
          'scope_id': next['scopeId'],
          'period_key': next['periodKey'],
          'line_id': next['lineId'],
          'entry_kind': _kind(next['kind']),
          'amount_fen': next['amountFen'],
          'revision_id': next['revisionId'],
          'reason': next['kind'] == 'base' ? '' : '规则明细',
          'calculation_hash': next['calculationHash'] ?? '',
          'output_hash': next['outputHash'] ?? '',
          'status': settle ? 'settled' : 'confirmed',
          'settled_at': settle ? stamp : null,
        }));
      }
      continue;
    }
    if (current['amount_fen'] == next['amountFen'] && current['output_hash'] == next['outputHash'] && current['revision_id'] == next['revisionId']) {
      if (settle && current['status'] != 'settled') {
        db.execute('UPDATE salary_ledger_entries SET status=?, settled_at=? WHERE id=? AND status=?', ['settled', stamp, current['id'], 'confirmed']);
        writes++;
      }
      continue;
    }
    if (frozen(current)) {
      if (current['amount_fen'] != next['amountFen']) {
        suggest('replace', key, current, next, current['status'] == 'settled' ? '已结算记录的源数据已变化' : '期间已锁定后源数据已变化');
      }
      continue;
    }
    insertEntry(entry(key, {
      'source_type': current['source_type'],
      'source_id': current['source_id'],
      'scope_id': current['scope_id'],
      'period_key': current['period_key'],
      'line_id': current['line_id'],
      'entry_kind': 'reversal',
      'amount_fen': -(current['amount_fen'] as int),
      'revision_id': current['revision_id'],
      'reverses_entry_id': current['id'],
      'reason': '源数据变化后重新计算',
    }));
    insertEntry(entry(key, {
      'source_type': next['sourceType'],
      'source_id': next['sourceId'],
      'scope_id': next['scopeId'],
      'period_key': next['periodKey'],
      'line_id': next['lineId'],
      'entry_kind': _kind(next['kind']),
      'amount_fen': next['amountFen'],
      'revision_id': next['revisionId'],
      'reason': next['kind'] == 'base' ? '' : '规则明细',
      'calculation_hash': next['calculationHash'] ?? '',
      'output_hash': next['outputHash'] ?? '',
      'status': settle ? 'settled' : 'confirmed',
      'settled_at': settle ? stamp : null,
    }));
  }
  for (final item in active.entries) {
    if (wanted.containsKey(item.key)) continue;
    final current = item.value;
    if (current['source_type'] != 'session' &&
        current['source_type'] != 'obligation' &&
        current['source_type'] != 'adjustment') continue;
    if (current['source_type'] == 'adjustment') {
      final sessionId = current['source_id'] as String?;
      if (sessionId == null) continue;
      final stillCompleted = db.select(
          "SELECT 1 FROM tutoring_sessions WHERE id=? AND status='completed' LIMIT 1",
          [sessionId]);
      if (stillCompleted.isNotEmpty) continue;
    }
    if (current['source_type'] == 'session' && blocked.contains(current['source_id'])) continue;
    final rolledBack = current['calculation_scope'] != 'group' && legacy.contains(current['scope_id']);
    if (frozen(current)) {
      if (!rolledBack) suggest('reverse', item.key, current, null, '期间已锁定后课次或权益已不存在');
      continue;
    }
    insertEntry(entry(item.key, {
      'source_type': current['source_type'],
      'source_id': current['source_id'],
      'scope_id': current['scope_id'],
      'period_key': current['period_key'],
      'line_id': current['line_id'],
      'entry_kind': 'reversal',
      'amount_fen': -(current['amount_fen'] as int),
      'revision_id': current['revision_id'],
      'reverses_entry_id': current['id'],
      'reason': rolledBack ? '回退到旧算法' : '课次或权益已不存在',
    }));
  }
  final previewIds = <String>{};
  for (final period in desired.periods) {
    for (final line in (period['lines'] as List).cast<Map<String, Object?>>()) {
      final id = 'pr:${period['scope']}:${period['scopeId']}:${period['periodKey']}:${line['lineId']}:preview';
      previewIds.add(id);
      final row = {
        'id': id,
        'calculation_scope': period['scope'],
        'scope_id': period['scopeId'],
        'period_type': period['periodType'],
        'period_key': period['periodKey'],
        'period_start': period['start'],
        'period_end': period['end'],
        'period_timezone': period['timezone'],
        'line_id': line['lineId'],
        'line_label': line['label'] ?? '',
        'settlement': line['settlement'],
        'amount_fen': line['amountFen'],
        'revision_id': period['revisionId'],
        'status': 'preview',
        'snapshot': jsonEncode({
          'calculationHash': period['calculationHash'],
          'outputHash': period['outputHash'],
          'mode': line['mode'],
          'kind': line['kind'],
          'lockOnOrAfter': line['lockOnOrAfter'],
        }),
        'calculation_hash': period['calculationHash'] ?? '',
        'locked_at': null,
        'settled_at': null,
        'created_at': periods.cast<Map<String, Object?>>().where((item) => item['id'] == id).map((item) => item['created_at']).firstOrNull ?? stamp,
        'updated_at': stamp,
      };
      final old = periods.cast<Map<String, Object?>>().where((item) => item['id'] == id);
      if (old.isEmpty || old.first['amount_fen'] != row['amount_fen'] || old.first['snapshot'] != row['snapshot']) {
        _upsert(db, 'salary_period_records', const ['id'], row);
        writes++;
      }
    }
  }
  for (final row in periods) {
    if (row['status'] == 'preview' && !previewIds.contains(row['id'])) {
      _upsert(db, 'salary_period_records', const ['id'], {...row, 'status': 'void', 'updated_at': stamp});
      writes++;
    }
  }
  final storedObligations = {for (final row in obligations) row['id']: row};
  for (final row in desired.obligations) {
    final old = storedObligations[row['id']];
    if (old == null) {
      _upsert(db, 'salary_obligations', const ['id'], {...row, 'created_at': stamp, 'updated_at': stamp});
      writes++;
      continue;
    }
    if (old['remaining'] != row['remaining'] || old['status'] != row['status'] || old['snapshot'] != row['snapshot']) {
      _upsert(db, 'salary_obligations', const ['id'], {
        ...old,
        'remaining': row['remaining'],
        'status': row['status'],
        'snapshot': row['snapshot'],
        'updated_at': stamp,
      });
      writes++;
    }
  }
  final storedEvents = {for (final row in events) row['id']};
  for (final row in desired.obligationEvents) {
    if (storedEvents.contains(row['id'])) continue;
    _upsert(db, 'salary_obligation_events', const ['id'], {
      'trigger_event_id': null,
      'session_id': null,
      'installment': null,
      'units': null,
      'pricing_revision_id': null,
      'pricing_context': null,
      ...row,
      'created_at': stamp,
    });
    writes++;
  }
  return writes;
}

int _seal(Database db, dynamic desired, String today) {
  final periods = _rows(db, 'salary_period_records');
  final sealed = {
    for (final row in periods)
      if (row['status'] == 'locked' || row['status'] == 'settled')
        '${row['calculation_scope']}\u0000${row['scope_id']}\u0000${row['period_key']}\u0000${row['line_id']}'
  };
  final stamp = DateTime.now().toUtc().toIso8601String();
  var count = 0;
  for (final period in desired.periods) {
    for (final line in (period['lines'] as List).cast<Map<String, Object?>>()) {
      final lockOn = line['lockOnOrAfter'];
      if (line['settlement'] != 'lock_on_period_end' || lockOn is! String || today.compareTo(lockOn) < 0) continue;
      final key = '${period['scope']}\u0000${period['scopeId']}\u0000${period['periodKey']}\u0000${line['lineId']}';
      if (sealed.contains(key)) continue;
      final id = 'pr:${period['scope']}:${period['scopeId']}:${period['periodKey']}:${line['lineId']}:settled';
      _upsert(db, 'salary_period_records', const ['id'], {
        'id': id,
        'calculation_scope': period['scope'],
        'scope_id': period['scopeId'],
        'period_type': period['periodType'],
        'period_key': period['periodKey'],
        'period_start': period['start'],
        'period_end': period['end'],
        'period_timezone': period['timezone'],
        'line_id': line['lineId'],
        'line_label': line['label'] ?? '',
        'settlement': line['settlement'],
        'amount_fen': line['amountFen'],
        'revision_id': period['revisionId'],
        'status': 'settled',
        'snapshot': jsonEncode({'lockOnOrAfter': lockOn, 'sealed': true}),
        'calculation_hash': period['calculationHash'] ?? '',
        'locked_at': stamp,
        'settled_at': stamp,
        'created_at': stamp,
        'updated_at': stamp,
      });
      _upsert(db, 'salary_ledger_entries', const ['id'], {
        'id': 'le:period:${period['scopeId']}|${period['periodKey']}:${line['lineId']}:sealed',
        'source_type': 'period',
        'source_id': '${period['scopeId']}|${period['periodKey']}',
        'calculation_scope': period['scope'],
        'scope_id': period['scopeId'],
        'period_key': period['periodKey'],
        'line_id': line['lineId'],
        'entry_kind': _kind(line['kind']),
        'amount_fen': line['amountFen'],
        'revision_id': period['revisionId'],
        'status': 'settled',
        'reverses_entry_id': null,
        'reason': line['kind'] == 'base' ? '确认发放' : '规则明细',
        'calculation_hash': period['calculationHash'] ?? '',
        'output_hash': period['outputHash'] ?? '',
        'server_revision': null,
        'confirmed_at': stamp,
        'settled_at': stamp,
        'created_at': stamp,
      });
      count++;
    }
  }
  return count;
}

String _kind(Object? kind) {
  if (kind == 'base') return 'normal';
  if (kind == 'deduction') return 'deduction';
  return 'adjustment';
}

List<Map<String, Object?>> _rows(Database db, String table) {
  final exists = db.select("SELECT 1 FROM sqlite_master WHERE type='table' AND name=?", [table]);
  if (exists.isEmpty) return const [];
  return [for (final row in db.select('SELECT * FROM "$table"')) Map<String, Object?>.from(row)];
}

void _upsert(Database db, String table, List<String> primaryKey, Map<String, Object?> row) {
  final columns = row.keys.toList();
  final updates = columns.where((column) => !primaryKey.contains(column)).map((column) => '"$column"=excluded."$column"').join(',');
  db.execute(
    'INSERT INTO "$table" (${columns.map((column) => '"$column"').join(',')}) VALUES (${List.filled(columns.length, '?').join(',')}) '
    'ON CONFLICT (${primaryKey.map((column) => '"$column"').join(',')}) DO ${updates.isEmpty ? 'NOTHING' : 'UPDATE SET $updates'}',
    [for (final column in columns) row[column]],
  );
}
