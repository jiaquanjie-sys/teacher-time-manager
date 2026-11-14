import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';

/// 仅在内存中完成可见待上课，展示单课金额，不生成收入或同步记录。
void applyPendingRulesSalary(
    RulesFramework rules, Iterable<List<AgendaBlock>> days) {
  final lists = days.toList();
  final scope = RulesScope.of(rules.db);
  if (scope.isEmpty) return;
  final state = rules.loadState();
  final sessions = {
    for (final r in (state['sessions'] as List).cast<Map<String, Object?>>())
      r['id']: r,
  };
  final ids = <String, String>{};
  for (final blocks in lists) {
    for (final block in blocks) {
      final meta = block.meta;
      if (meta?.completionStatus != 'pending' ||
          !scope.institutionIds.contains(meta?.institutionId) ||
          meta?.classId == null) {
        continue;
      }
      final id = meta!.sessionId ?? 'agenda-projection:${block.id}';
      ids[block.id] = id;
      sessions[id] = {
        ...?sessions[id],
        'id': id,
        'class_id': meta.classId,
        'institution_id': meta.institutionId,
        'scheduled_at': block.start,
        'actual_start': block.start,
        'status': 'completed',
        'duration_minutes': meta.durationMinutes ??
            DateTime.parse(block.end)
                .difference(DateTime.parse(block.start))
                .inMinutes,
        'lesson_type': meta.lessonType ?? 'regular',
        'trial_kind': meta.trialKind,
      };
    }
  }
  if (ids.isEmpty) return;
  state['sessions'] = sessions.values.toList();
  final projected = computeSalaryState(state,
      packageText: rules.packageText, asOf: rules.today);
  final amounts = <String, int>{};
  for (final session in projected.sessions) {
    amounts[session['sessionId'] as String] = (session['lines'] as List)
        .cast<Map<String, Object?>>()
        .where((l) => l['replaced'] != true)
        .fold<int>(0, (sum, l) => sum + (l['amountFen'] as int));
  }
  for (final reward in projected.redemptions) {
    final id = reward['sessionId'];
    if (id is String && amounts.containsKey(id)) {
      amounts[id] = amounts[id]! + (reward['totalFen'] as int);
    }
  }
  for (final blocks in lists) {
    for (var i = 0; i < blocks.length; i++) {
      final block = blocks[i];
      final id = ids[block.id];
      if (id == null) continue;
      // 规则不可用时沿用现有显示，不写入推测金额。
      final amount = amounts[id];
      if (amount == null) continue;
      blocks[i] = AgendaBlock(
          id: block.id,
          title: block.title,
          start: block.start,
          end: block.end,
          category: block.category,
          meta: block.meta!.merge(AgendaBlockMeta(salaryAmount: amount / 100)));
    }
  }
}

