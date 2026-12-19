import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';

enum SalaryEstimateStatus {
  latest,
  updatingWithHistory,
  failedWithHistory,
  neverComputed,
  zero,
  missingRules,
  failedWithoutHistory,
}

class SalaryEstimateSnapshot {
  const SalaryEstimateSnapshot({
    required this.status,
    this.amounts = const {},
    this.error,
    this.inputStamp,
  });

  final SalaryEstimateStatus status;
  final Map<String, int> amounts;
  final Object? error;
  final int? inputStamp;
}

/// 仅在内存中完成可见待上课，展示单课金额，不生成收入或同步记录。
void applyPendingRulesSalary(
    RulesFramework rules, Iterable<List<AgendaBlock>> days,
    {bool compute = true}) {
  if (!compute) return;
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
  _paintPendingAmounts(lists, ids, amounts, SalaryEstimateStatus.latest);
}

/// 从完整规则结果取出每节课的展示金额（分）。预估结果不能写入账本。
Map<String, int> pendingSessionAmounts(SalaryState projected) {
  final amounts = <String, int>{};
  for (final session in projected.sessions) {
    amounts[session['sessionId'] as String] = (session['lines'] as List)
        .cast<Map<String, Object?>>()
        .where((line) => line['replaced'] != true)
        .fold<int>(0, (sum, line) => sum + (line['amountFen'] as int));
  }
  for (final reward in projected.redemptions) {
    final id = reward['sessionId'];
    if (id is String && amounts.containsKey(id)) {
      amounts[id] = amounts[id]! + (reward['totalFen'] as int);
    }
  }
  return amounts;
}

/// 当前可见课表里、规则范围内的待上课。只描述假设完成，不读取整份账本。
List<Map<String, Object?>> pendingSalaryOverlays(
  Database db,
  Iterable<List<AgendaBlock>> days,
) {
  final scope = RulesScope.of(db);
  if (scope.isEmpty) return const [];
  final overlays = <Map<String, Object?>>[];
  for (final blocks in days) {
    for (final block in blocks) {
      final meta = block.meta;
      if (meta?.completionStatus != 'pending' ||
          !scope.institutionIds.contains(meta?.institutionId) ||
          meta?.classId == null) {
        continue;
      }
      final id = meta!.sessionId ?? 'agenda-projection:${block.id}';
      overlays.add({
        'id': id,
        'class_id': meta.classId,
        'institution_id': meta.institutionId,
        'scheduled_at': block.start,
        'actual_start': block.start,
        'status': 'completed',
        'duration_minutes': meta.durationMinutes ??
            DateTime.parse(block.end).difference(DateTime.parse(block.start)).inMinutes,
        'lesson_type': meta.lessonType ?? 'regular',
        'trial_kind': meta.trialKind,
      });
    }
  }
  return overlays;
}

/// 规则预估还没算完时，先去掉旧算法留下的金额。缺结果时界面显示「待核算」，而不是 ¥0。
void hideUncomputedRuleEstimates(
  Iterable<List<AgendaBlock>> days,
  List<Map<String, Object?>> overlays,
) {
  retainRuleEstimates(days, overlays, previous: const {});
}

/// 保留已确认的规则预估；没有规则预估时去掉旧算法金额，避免冒充当前预计。
void retainRuleEstimates(
  Iterable<List<AgendaBlock>> days,
  List<Map<String, Object?>> overlays, {
  required Map<String, int> previous,
  SalaryEstimateStatus status = SalaryEstimateStatus.neverComputed,
  bool conditionChanged = false,
}) {
  final ids = {for (final row in overlays) row['id']};
  for (final blocks in days) {
    for (var i = 0; i < blocks.length; i++) {
      final block = blocks[i];
      final meta = block.meta;
      if (meta == null) continue;
      final id = meta.sessionId ?? 'agenda-projection:${block.id}';
      if (!ids.contains(id)) continue;
      final kept = previous[id];
      if (kept != null && !conditionChanged) {
        blocks[i] = AgendaBlock(
          id: block.id,
          title: block.title,
          start: block.start,
          end: block.end,
          category: block.category,
          meta: meta.merge(
            AgendaBlockMeta(
              salaryAmount: kept / 100,
              salaryDisplay: _displayOf(status),
            ),
            clearSalary: true,
          ),
        );
        continue;
      }
      if (kept != null && conditionChanged) {
        blocks[i] = AgendaBlock(
          id: block.id,
          title: block.title,
          start: block.start,
          end: block.end,
          category: block.category,
          meta: meta.merge(
            AgendaBlockMeta(
              salaryAmount: kept / 100,
              salaryDisplay: 'stale',
            ),
            clearSalary: true,
          ),
        );
        continue;
      }
      blocks[i] = AgendaBlock(
        id: block.id,
        title: block.title,
        start: block.start,
        end: block.end,
        category: block.category,
        meta: meta.merge(
          AgendaBlockMeta(
            salaryDisplay: status == SalaryEstimateStatus.missingRules
                ? 'missingRules'
                : 'missing',
          ),
          clearSalary: true,
        ),
      );
    }
  }
}

void paintPendingSalaryAmounts(
  Iterable<List<AgendaBlock>> days,
  Map<String, int> amounts, {
  SalaryEstimateStatus status = SalaryEstimateStatus.latest,
}) {
  final lists = days.toList();
  final ids = <String, String>{};
  for (final blocks in lists) {
    for (final block in blocks) {
      final meta = block.meta;
      if (meta == null) continue;
      ids[block.id] = meta.sessionId ?? 'agenda-projection:${block.id}';
    }
  }
  _paintPendingAmounts(lists, ids, amounts, status);
}

void markCompletedLedgerPending(
  Iterable<List<AgendaBlock>> days, {
  Set<String>? institutionIds,
}) {
  for (final blocks in days) {
    for (var i = 0; i < blocks.length; i++) {
      final block = blocks[i];
      final meta = block.meta;
      if (meta == null || meta.completionStatus != 'completed') continue;
      if (block.category != AgendaCategory.tutoring) continue;
      if (institutionIds != null &&
          (meta.institutionId == null ||
              !institutionIds.contains(meta.institutionId))) {
        continue;
      }
      if (meta.salaryAmount != null) continue;
      blocks[i] = AgendaBlock(
        id: block.id,
        title: block.title,
        start: block.start,
        end: block.end,
        category: block.category,
        meta: meta.merge(const AgendaBlockMeta(salaryDisplay: 'missing')),
      );
    }
  }
}

String _displayOf(SalaryEstimateStatus status) {
  switch (status) {
    case SalaryEstimateStatus.latest:
    case SalaryEstimateStatus.zero:
      return 'latest';
    case SalaryEstimateStatus.updatingWithHistory:
      return 'updating';
    case SalaryEstimateStatus.failedWithHistory:
      return 'stale';
    case SalaryEstimateStatus.missingRules:
      return 'missingRules';
    case SalaryEstimateStatus.neverComputed:
    case SalaryEstimateStatus.failedWithoutHistory:
      return 'missing';
  }
}

void _paintPendingAmounts(
  List<List<AgendaBlock>> lists,
  Map<String, String> ids,
  Map<String, int> amounts,
  SalaryEstimateStatus status,
) {
  for (final blocks in lists) {
    for (var i = 0; i < blocks.length; i++) {
      final block = blocks[i];
      final id = ids[block.id];
      if (id == null || block.meta == null) continue;
      final amount = amounts[id];
      if (amount == null) continue;
      blocks[i] = AgendaBlock(
        id: block.id,
        title: block.title,
        start: block.start,
        end: block.end,
        category: block.category,
        meta: block.meta!.merge(
          AgendaBlockMeta(
            salaryAmount: amount / 100,
            salaryDisplay: amount == 0 ? 'latest' : _displayOf(status),
          ),
          clearSalary: true,
        ),
      );
    }
  }
}

