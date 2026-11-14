import 'package:salary_rules/salary_rules.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';

/// 一节课在副本试算前后的金额（被期间替代的明细不计）。
class SalarySessionChange {
  const SalarySessionChange({
    required this.sessionId,
    required this.date,
    required this.student,
    required this.beforeInstitution,
    required this.afterInstitution,
    required this.beforeFen,
    required this.afterFen,
    required this.settled,
  });
  final String sessionId;
  final String date;
  final String student;
  final String? beforeInstitution;
  final String? afterInstitution;
  final int? beforeFen;
  final int? afterFen;
  final bool settled;
}

/// 一条机构级或计薪组级期间明细在副本试算前后的金额。
class SalaryPeriodChange {
  const SalaryPeriodChange({
    required this.scope,
    required this.scopeId,
    required this.scopeName,
    required this.periodKey,
    required this.lineId,
    required this.label,
    required this.beforeFen,
    required this.afterFen,
    required this.locked,
  });
  final String scope;
  final String scopeId;
  final String scopeName;
  final String periodKey;
  final String lineId;
  final String label;
  final int beforeFen;
  final int afterFen;
  final bool locked;
  bool get group => scope == 'group';
}

class SalaryStateDiff {
  const SalaryStateDiff(this.sessions, this.periods, this.problems);
  final List<SalarySessionChange> sessions;
  final List<SalaryPeriodChange> periods;

  /// 试算后新出现的计算问题（例如字段未迁移、组级明细重复归属）。
  final List<Map<String, Object?>> problems;

  bool get isEmpty => sessions.isEmpty && periods.isEmpty;
  int get deltaFen =>
      sessions.fold<int>(0, (s, d) => s + (d.afterFen ?? 0) - (d.beforeFen ?? 0)) +
      periods.fold<int>(0, (s, d) => s + d.afterFen - d.beforeFen);
  int get frozenCount =>
      sessions.where((d) => d.settled).length + periods.where((d) => d.locked).length;
}

/// 比较同一账号资料在改动前后两次计算的结果（只读本机库取名称、结算与锁定状态）。
SalaryStateDiff salaryStateDiff(Database db, SalaryState before, SalaryState after) {
  final names = {
    for (final r in db.select('SELECT id, name FROM tutoring_classes')) r['id']: r['name'],
  };
  final scopeNames = {
    for (final r in db.select('SELECT id, name FROM salary_institutions')) r['id']: r['name'],
    for (final r in db.select('SELECT id, name FROM salary_calculation_groups')) r['id']: r['name'],
  };
  final settled = {
    for (final r in db.select(
        "SELECT source_id FROM salary_ledger_entries WHERE source_type = 'session' AND status = 'settled'"))
      r['source_id'],
  };
  final locked = {
    for (final r in db.select(
        "SELECT calculation_scope, scope_id, period_key, line_id FROM salary_period_records WHERE status IN ('locked', 'settled')"))
      '${r['calculation_scope']}\u0000${r['scope_id']}\u0000${r['period_key']}\u0000${r['line_id']}',
  };
  int paid(Map<String, Object?> s) => (s['lines'] as List)
      .cast<Map<String, Object?>>()
      .where((l) => l['replaced'] != true)
      .fold<int>(0, (sum, l) => sum + (l['amountFen'] as int));
  final b = {for (final s in before.sessions) s['sessionId'] as String: s};
  final a = {for (final s in after.sessions) s['sessionId'] as String: s};
  final sessions = <SalarySessionChange>[];
  for (final id in {...b.keys, ...a.keys}) {
    final x = b[id], y = a[id];
    final bf = x == null ? null : paid(x), af = y == null ? null : paid(y);
    if (bf == af && x?['institutionId'] == y?['institutionId']) continue;
    final row = y ?? x!;
    sessions.add(SalarySessionChange(
        sessionId: id,
        date: row['date'] as String,
        student: (names[row['studentId']] ?? '') as String,
        beforeInstitution: x?['institutionId'] as String?,
        afterInstitution: y?['institutionId'] as String?,
        beforeFen: bf,
        afterFen: af,
        settled: settled.contains(id)));
  }
  sessions.sort((x, y) => x.date.compareTo(y.date));

  Map<String, ({int fen, String label, Map<String, Object?> period})> lines(SalaryState s) => {
        for (final p in s.periods)
          for (final l in (p['lines'] as List).cast<Map<String, Object?>>())
            '${p['scope']}\u0000${p['scopeId']}\u0000${p['periodKey']}\u0000${l['lineId']}': (
              fen: l['amountFen'] as int,
              label: (l['label'] ?? l['lineId']) as String,
              period: p,
            ),
      };
  final pb = lines(before), pa = lines(after);
  final periods = <SalaryPeriodChange>[];
  for (final key in {...pb.keys, ...pa.keys}) {
    final x = pb[key]?.fen ?? 0, y = pa[key]?.fen ?? 0;
    if (x == y) continue;
    final parts = key.split('\u0000');
    periods.add(SalaryPeriodChange(
        scope: parts[0],
        scopeId: parts[1],
        scopeName: (scopeNames[parts[1]] ?? parts[1]) as String,
        periodKey: parts[2],
        lineId: parts[3],
        label: (pa[key] ?? pb[key])!.label,
        beforeFen: x,
        afterFen: y,
        locked: locked.contains(key)));
  }
  periods.sort((x, y) {
    final c = x.periodKey.compareTo(y.periodKey);
    return c != 0 ? c : '${x.scope}${x.scopeName}'.compareTo('${y.scope}${y.scopeName}');
  });
  final known = {for (final p in before.problems) canonicalJson(p)};
  final problems = [
    for (final p in after.problems)
      if (!known.contains(canonicalJson(p))) p
  ];
  return SalaryStateDiff(sessions, periods, problems);
}
