import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import '../models/salary_summary.dart';
import '../models/tutoring.dart';
import '../models/custom_task.dart';

/// Reads persisted results only. No rule engine, preview callback or writes.
class SalaryHistoryReader {
  const SalaryHistoryReader(this.repo);
  final AgendaRepository repo;

  MonthSalarySummary readMonth(String yearMonth) {
    if (!RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(yearMonth)) {
      throw ArgumentError.value(yearMonth, 'yearMonth');
    }
    final year = int.parse(yearMonth.substring(0, 4));
    final month = int.parse(yearMonth.substring(5));
    final start = DateTime(year, month);
    final end = DateTime(year, month + 1);
    final first = '$yearMonth-01';
    final after = '${end.year.toString().padLeft(4, '0')}-${end.month.toString().padLeft(2, '0')}-01';
    bool inMonth(String? value) {
      final stamp = DateTime.tryParse(value ?? '')?.toLocal();
      return stamp != null && !stamp.isBefore(start) && stamp.isBefore(end);
    }
    final classes = {for (final c in repo.listClasses()) c.id: c};
    final sessions = {for (final s in repo.listSessions()) s.id: s};
    final completed = sessions.values.where((s) =>
      s.status == TutoringSessionStatus.completed && inMonth(s.actualStart ?? s.scheduledAt)).toList();
    final ids = {for (final s in completed) s.id};
    final ledger = repo.db.select('SELECT * FROM salary_ledger_entries ORDER BY created_at, id');
    final reversed = {for (final row in ledger) if (row['reverses_entry_id'] != null) row['reverses_entry_id']};
    final active = <String, Map<String, Object?>>{};
    final managedSessions = <String>{};
    for (final row in ledger) {
      if (row['source_type'] == 'session') managedSessions.add(row['source_id'] as String);
      if (row['entry_kind'] == 'reversal' || reversed.contains(row['id'])) continue;
      final key = '${row['source_type']}\u0000${row['source_id']}\u0000${row['calculation_scope']}\u0000${row['scope_id']}\u0000${row['line_id']}';
      active[key] = Map<String, Object?>.of(row);
    }
    final records = {for (final r in repo.listSalaryRecords()) if (!managedSessions.contains(r.sessionId)) r.sessionId: r};
    final status = <String, RulesSessionSalary>{};
    for (final id in managedSessions) {
      final rows = active.values.where((r) => r['source_type'] == 'session' && r['source_id'] == id).toList();
      if (rows.isEmpty) {
        status[id] = RulesSessionSalary(sessionId: id, status: 'blocked');
        continue;
      }
      final fen = rows.fold<int>(0, (sum, r) => sum + (r['amount_fen'] as int));
      final settled = rows.every((r) => r['status'] == 'settled');
      records[id] = SalaryRecord(id: 'rules:$id', sessionId: id,
        calculatedAmount: fen / 100, adjustedAmount: null, isSettled: settled);
      status[id] = RulesSessionSalary(sessionId: id, status: settled ? 'settled' : 'confirmed',
        confirmedFen: fen, settled: settled);
    }
    final storedDetails = <Map<String, Object?>>[];
    final notices = <String>[];
    final periods = <String, Map<String, Object?>>{};
    String periodKey(Map<String, Object?> row) => '${row['calculation_scope']}\u0000${row['scope_id']}\u0000${row['period_key']}\u0000${row['line_id']}';
    for (final row in repo.db.select("SELECT * FROM salary_period_records WHERE status <> 'void' ORDER BY CASE status WHEN 'preview' THEN 0 ELSE 1 END, updated_at, id")) {
      periods[periodKey(row)] = Map<String, Object?>.of(row);
    }
    final periodLedgerKeys = {for (final row in ledger) if (row['source_type'] == 'period') periodKey(row)};
    final sessionRows = {for (final row in repo.db.select('SELECT id,institution_id FROM tutoring_sessions')) row['id']: row};
    final relevantPeriods = periods.values.where((p) =>
      (p['period_start'] as String).compareTo(after) < 0 && (p['period_end'] as String).compareTo(first) > 0).toList();
    var earned = 0.0;
    final details = <({SalaryRecord record, TutoringSession session, String className})>[];
    for (final s in completed) {
      final record = records[s.id];
      if (record == null) continue;
      final storedInstitution = sessionRows[s.id]?['institution_id'];
      final institution = storedInstitution == null || storedInstitution == ''
          ? classes[s.classId]?.institutionId : storedInstitution;
      final ambiguous = !managedSessions.contains(s.id) && institution != null && institution != '' && relevantPeriods.any((p) {
        if (p['calculation_scope'] == 'institution') return p['scope_id'] == institution;
        if (p['calculation_scope'] != 'group') return false;
        final date=(s.actualStart ?? s.scheduledAt).substring(0,10);
        final events=repo.db.select("SELECT e.action FROM salary_group_membership_events e WHERE e.group_id=? AND e.institution_id=? AND e.effective_from<=? AND NOT EXISTS (SELECT 1 FROM salary_group_membership_events newer WHERE newer.supersedes_event_id=e.id) ORDER BY effective_from DESC,created_at DESC,id DESC LIMIT 1",[p['scope_id'],institution,date]);
        return events.isNotEmpty && events.first['action']=='join';
      });
      if (ambiguous) {
        notices.add('课次 ${s.id} 与已存期间结果缺少替代关系，保留原明细但未重复计入精确小计');
      } else {
        earned += record.adjustedAmount ?? record.calculatedAmount;
      }
      details.add((record: record, session: s, className: classes[s.classId]?.name ?? '学生已删除'));
    }
    for (final row in periods.values) {
      final from = row['period_start'] as String;
      final to = row['period_end'] as String;
      if (from.compareTo(after) >= 0 || to.compareTo(first) <= 0) continue;
      if (from.compareTo(first) < 0 || to.compareTo(after) > 0) {
        notices.add('期间 ${row['period_key']} 的总额不能按所选日期拆开，未计入精确小计');
        continue;
      }
      storedDetails.add(Map<String, Object?>.unmodifiable({'table': 'salary_period_records', ...row}));
      final key = periodKey(row);
      if (periodLedgerKeys.contains(key)) {
        final entries = active.values.where((e) => e['source_type'] == 'period' && periodKey(e) == key);
        earned += entries.fold<int>(0, (sum, e) => sum + (e['amount_fen'] as int)) / 100;
      } else {
        earned += (row['amount_fen'] as int) / 100;
      }
    }
    final rewards = <({RulesRedemptionSalary salary, TutoringSession session, String className})>[];
    final byReward = <String, List<Map<String, Object?>>>{};
    final rewardEvents = {
      for (final row in repo.db.select("SELECT * FROM salary_obligation_events WHERE trigger_event_id IS NOT NULL"))
        '${row['obligation_id']}@${row['trigger_event_id']}': row,
    };
    for (final row in active.values) {
      if (row['source_type'] == 'obligation') {
        byReward.putIfAbsent(row['source_id'] as String, () => []).add(row);
      } else if (row['source_type'] == 'period') {
        final key = '${row['calculation_scope']}\u0000${row['scope_id']}\u0000${row['period_key']}\u0000${row['line_id']}';
        if (!periods.containsKey(key)) notices.add('已存期间账本 ${row['source_id']} 缺少期间边界，未计入精确小计');
      }
    }
    for (final item in byReward.entries) {
      final at = item.key.indexOf('@lesson:');
      final sessionId = rewardEvents[item.key]?['session_id'] as String? ??
        (at < 0 ? null : item.key.substring(at + '@lesson:'.length));
      if (sessionId == null) {
        notices.add('已存奖励 ${item.key} 缺少可确认的触发课次，未计入精确小计');
        continue;
      }
      if (!ids.contains(sessionId)) continue;
      final s = sessions[sessionId]!;
      final fen = item.value.fold<int>(0, (sum, row) => sum + (row['amount_fen'] as int));
      final settled = item.value.every((r) => r['status'] == 'settled');
      earned += fen / 100;
      rewards.add((salary: RulesRedemptionSalary(sourceId: item.key, sessionId: sessionId,
        settlement: '', status: settled ? 'settled' : 'confirmed',
        confirmedFen: fen, settled: settled, locked: item.value.any((entry) => periods.values.any((period) =>
          period['calculation_scope'] == entry['calculation_scope'] && period['scope_id'] == entry['scope_id'] &&
          period['period_key'] == entry['period_key'] && (period['status'] == 'locked' || period['status'] == 'settled')))),
        session: s, className: classes[s.classId]?.name ?? '学生已删除'));
    }
    for (final row in ledger) {
      final type = row['source_type'];
      final source = row['source_id'];
      final rewardSession = rewardEvents[source]?['session_id'];
      final relevant = type == 'session' && ids.contains(source) ||
        type == 'period' && relevantPeriods.any((p) => periodKey(p) == periodKey(row)) ||
        type == 'obligation' && (ids.contains(rewardSession) || rewards.any((r) => r.salary.sourceId == source));
      if (relevant) storedDetails.add(Map<String, Object?>.unmodifiable({'table': 'salary_ledger_entries', ...row}));
      if (type == 'adjustment' || type == 'migration') {
        notices.add('已存 $type 账目 ${row['id']} 归属尚未确定，未计入精确小计');
        storedDetails.add(Map<String, Object?>.unmodifiable({'table': 'salary_ledger_entries', ...row}));
      }
    }
    // These rows audit changes already reflected in salary_records. Preserve
    // their original values, without applying their deltas a second time.
    for (final table in ['salary_amount_adjustments', 'salary_reversals']) {
      for (final row in repo.db.select('SELECT * FROM $table ORDER BY created_at,id')) {
        if (ids.contains(row['session_id'])) {
          storedDetails.add(Map<String, Object?>.unmodifiable({'table': table, ...row}));
        }
      }
    }
    final tasks = <({String id, String title, double amount, bool earned})>[];
    var pendingTasks = 0.0;
    for (final task in repo.listCustomTasks()) {
      if (!inMonth(task.scheduledAt) || task.salaryAmount == null || task.salaryAmount! <= 0 || task.status == CustomTaskStatus.skipped) continue;
      final done = task.status == CustomTaskStatus.done;
      if (done) { earned += task.salaryAmount!; } else { pendingTasks += task.salaryAmount!; }
      tasks.add((id: task.id, title: task.title, amount: task.salaryAmount!, earned: done));
    }
    return MonthSalarySummary(yearMonth: yearMonth,
      completedHours: completed.fold<double>(0, (sum, s) => sum + (s.isNoShow ? 0 : (s.durationMinutes ?? (s.lessonType == LessonType.trial ? 40 : 0)) / 60 * (s.lessonType == LessonType.trial ? 0.5 : 1))),
      sessionCount: completed.length, earnedSalary: earned,
      projectedSalary: earned + pendingTasks, overtimeBonus: 0, records: details,
      rulesStatus: status, rewards: rewards, taskSalaries: tasks, coverageNotices: notices, storedDetails: List.unmodifiable(storedDetails));
  }
}
