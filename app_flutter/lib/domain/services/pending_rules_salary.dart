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
    this.result,
  });

  final SalaryEstimateStatus status;
  final Map<String, int> amounts;
  final Object? error;
  final int? inputStamp;
  final SalaryEstimateResult? result;
}

enum SalaryEstimateItemState { latest, blocked, frozen, failed, timedOut, cancelled }

enum SalaryEstimateOutcome {
  complete,
  partial,
  blocked,
  failed,
  timedOut,
  cancelled,
}

class SalaryEstimateViewToken {
  const SalaryEstimateViewToken({
    required this.workspaceKey,
    required this.viewKey,
    required this.viewSerial,
  });

  final String workspaceKey;
  final String viewKey;
  final int viewSerial;
}

class SalaryEstimateIssue {
  const SalaryEstimateIssue({
    required this.sessionId,
    required this.reasonCode,
    this.dependencyScopeId,
  });

  final String sessionId;
  final String reasonCode;
  final String? dependencyScopeId;
}

class SalaryEstimateItem {
  const SalaryEstimateItem({
    required this.sessionId,
    required this.state,
    this.amountFen,
    this.previousAmountFen,
    this.reasonCode,
    this.dependencyScopeId,
  });

  final String sessionId;
  final SalaryEstimateItemState state;
  final int? amountFen;
  final int? previousAmountFen;
  final String? reasonCode;
  final String? dependencyScopeId;
}

class SalaryEstimateInput {
  const SalaryEstimateInput({
    required this.visiblePendingIds,
    required this.expectedIds,
    required this.computableOverlays,
    required this.preflightIssues,
    required this.excludedItems,
    this.blockIdsBySessionId = const {},
  });

  final List<String> visiblePendingIds;
  final List<String> expectedIds;
  final List<Map<String, Object?>> computableOverlays;
  final Map<String, SalaryEstimateIssue> preflightIssues;
  final Map<String, SalaryEstimateIssue> excludedItems;
  final Map<String, List<String>> blockIdsBySessionId;
}

class SalaryEstimateRequestIdentity {
  const SalaryEstimateRequestIdentity({
    required this.inputIdentity,
    required this.requestId,
    required this.attemptGeneration,
    required this.workspaceKey,
    required this.viewKey,
    required this.viewSerial,
    required this.expectedIds,
    required this.asOfDate,
    required this.timezone,
    this.scopeIdentity = '',
    this.sourceGeneration = 0,
    this.ruleAvailabilityGeneration = 0,
  });

  final String inputIdentity;
  final String requestId;
  final int attemptGeneration;
  final String workspaceKey;
  final String viewKey;
  final int viewSerial;
  final List<String> expectedIds;
  final String asOfDate;
  final String timezone;
  final String scopeIdentity;
  final int sourceGeneration;
  final int ruleAvailabilityGeneration;
}

class SalaryEstimateResult {
  const SalaryEstimateResult({
    required this.identity,
    required this.expectedIds,
    required this.items,
    required this.outcome,
    this.scopeIssues = const [],
    this.unexplainedIds = const [],
    this.input,
  });

  final SalaryEstimateRequestIdentity identity;
  final List<String> expectedIds;
  final Map<String, SalaryEstimateItem> items;
  final SalaryEstimateOutcome outcome;
  final List<Map<String, Object?>> scopeIssues;
  final List<String> unexplainedIds;
  final SalaryEstimateInput? input;

  int get explainedCount => items.values
      .where((item) =>
          item.state == SalaryEstimateItemState.latest ||
          (item.reasonCode != null && item.reasonCode!.isNotEmpty))
      .length;

  int get latestCount => items.values
      .where((item) => item.state == SalaryEstimateItemState.latest)
      .length;

  Map<String, int> get latestAmounts => {
        for (final item in items.values)
          if (item.state == SalaryEstimateItemState.latest &&
              item.amountFen != null)
            item.sessionId: item.amountFen!,
      };
}

/// 在周/月课表生成后、按机构过滤前分类全部可见待上课。
SalaryEstimateInput classifySalaryEstimateInput(
  Database db,
  Iterable<List<AgendaBlock>> days,
) {
  final scope = RulesScope.of(db);
  final sessionRows = <String, Map<String, Object?>>{};
  try {
    for (final row in db.select(
      'SELECT id, class_id, institution_id, scheduled_at, duration_minutes, lesson_type, trial_kind, status FROM tutoring_sessions',
    )) {
      sessionRows['${row['id']}'] = Map<String, Object?>.from(row);
    }
  } on SqliteException {
    // 分类阶段读失败时仍按课卡可见信息给出预检原因。
  }
  final classInstitution = <String, String>{};
  try {
    for (final row in db.select(
      'SELECT id, institution_id FROM tutoring_classes',
    )) {
      final id = row['id'];
      final institution = row['institution_id'];
      if (id is String && institution is String) {
        classInstitution[id] = institution;
      }
    }
  } on SqliteException {
    // 同上。
  }
  final frozenIds = <String>{};
  try {
    final hasFrozen = db
        .select('PRAGMA table_info(salary_records)')
        .any((column) => column['name'] == 'legacy_frozen');
    if (hasFrozen) {
      for (final row in db.select(
        'SELECT session_id FROM salary_records WHERE IFNULL(legacy_frozen, 0) = 1',
      )) {
        final id = row['session_id'];
        if (id is String) frozenIds.add(id);
      }
    }
  } on SqliteException {
    // 旧库可能没有冻结列。
  }

  final visible = <String>[];
  final expected = <String>[];
  final overlays = <Map<String, Object?>>[];
  final preflight = <String, SalaryEstimateIssue>{};
  final excluded = <String, SalaryEstimateIssue>{};
  final blockIds = <String, List<String>>{};
  final overlayById = <String, Map<String, Object?>>{};

  for (final blocks in days) {
    for (final block in blocks) {
      if (block.category != AgendaCategory.tutoring) continue;
      final meta = block.meta;
      if (meta?.completionStatus != 'pending') continue;
      final sessionId = (meta?.sessionId != null && meta!.sessionId!.isNotEmpty)
          ? meta.sessionId!
          : 'agenda-projection:${block.id}';
      blockIds.putIfAbsent(sessionId, () => []).add(block.id);
      if (visible.contains(sessionId)) {
        final previous = overlayById[sessionId];
        if (previous != null) {
          final same = previous['class_id'] == meta?.classId &&
              previous['scheduled_at'] == block.start &&
              previous['duration_minutes'] ==
                  (meta?.durationMinutes ??
                      DateTime.parse(block.end)
                          .difference(DateTime.parse(block.start))
                          .inMinutes);
          if (!same) {
            preflight[sessionId] = SalaryEstimateIssue(
              sessionId: sessionId,
              reasonCode: 'E_DUPLICATE_CONFLICT',
            );
          }
        }
        continue;
      }
      visible.add(sessionId);

      final stored = sessionRows[sessionId];
      final classId = (meta?.classId != null && meta!.classId!.isNotEmpty)
          ? meta.classId
          : stored?['class_id'] as String?;
      final recordedInstitution = stored?['institution_id'] as String?;
      final institutionId = (recordedInstitution != null &&
              recordedInstitution.isNotEmpty)
          ? recordedInstitution
          : (meta?.institutionId != null && meta!.institutionId!.isNotEmpty)
              ? meta.institutionId
              : (classId == null ? null : classInstitution[classId]);
      final start = DateTime.tryParse(block.start);
      final minutes = meta?.durationMinutes ??
          (start == null
              ? null
              : DateTime.parse(block.end).difference(start).inMinutes);

      if (frozenIds.contains(sessionId)) {
        expected.add(sessionId);
        preflight[sessionId] = SalaryEstimateIssue(
          sessionId: sessionId,
          reasonCode: 'E_LEGACY_FROZEN',
          dependencyScopeId: institutionId,
        );
        continue;
      }
      if (start == null || minutes == null || minutes < 0) {
        expected.add(sessionId);
        preflight[sessionId] = SalaryEstimateIssue(
          sessionId: sessionId,
          reasonCode: 'E_SESSION_TIME',
          dependencyScopeId: institutionId,
        );
        continue;
      }
      if (classId == null || classId.isEmpty) {
        if (meta?.lessonType == 'trial') {
          excluded[sessionId] = SalaryEstimateIssue(
            sessionId: sessionId,
            reasonCode: 'trial-missing-class',
            dependencyScopeId: institutionId,
          );
          continue;
        }
        expected.add(sessionId);
        preflight[sessionId] = SalaryEstimateIssue(
          sessionId: sessionId,
          reasonCode: 'E_STUDENT_MISSING',
          dependencyScopeId: institutionId,
        );
        continue;
      }
      if (institutionId == null || institutionId.isEmpty) {
        expected.add(sessionId);
        preflight[sessionId] = SalaryEstimateIssue(
          sessionId: sessionId,
          reasonCode: 'E_INSTITUTION_UNRESOLVED',
        );
        continue;
      }
      if (scope.isEmpty || !scope.institutionIds.contains(institutionId)) {
        excluded[sessionId] = SalaryEstimateIssue(
          sessionId: sessionId,
          reasonCode: 'legacy-or-custom-pricing',
          dependencyScopeId: institutionId,
        );
        continue;
      }

      expected.add(sessionId);
      final overlay = <String, Object?>{
        'id': sessionId,
        'class_id': classId,
        'institution_id': institutionId,
        'scheduled_at': block.start,
        'actual_start': block.start,
        'status': 'completed',
        'duration_minutes': minutes,
        'lesson_type': meta?.lessonType ?? 'regular',
        'trial_kind': meta?.trialKind,
      };
      overlayById[sessionId] = overlay;
      overlays.add(overlay);
    }
  }

  return SalaryEstimateInput(
    visiblePendingIds: visible,
    expectedIds: expected,
    computableOverlays: overlays,
    preflightIssues: preflight,
    excludedItems: excluded,
    blockIdsBySessionId: blockIds,
  );
}

SalaryEstimateOutcome salaryEstimateOutcomeOf({
  required bool cancelled,
  required List<String> expectedIds,
  required Map<String, SalaryEstimateItem> items,
  required List<String> unexplainedIds,
  required bool captureFailed,
}) {
  if (cancelled) return SalaryEstimateOutcome.cancelled;
  if (captureFailed) return SalaryEstimateOutcome.failed;
  if (expectedIds.isEmpty) return SalaryEstimateOutcome.complete;
  final states = [
    for (final id in expectedIds) items[id]?.state,
  ];
  final latest = states.where((s) => s == SalaryEstimateItemState.latest).length;
  final timedOut =
      states.where((s) => s == SalaryEstimateItemState.timedOut).length;
  final failed = states.where((s) => s == SalaryEstimateItemState.failed).length;
  if (latest == expectedIds.length && unexplainedIds.isEmpty) {
    return SalaryEstimateOutcome.complete;
  }
  if (latest > 0) return SalaryEstimateOutcome.partial;
  if (timedOut == expectedIds.length) return SalaryEstimateOutcome.timedOut;
  if (failed > 0 || unexplainedIds.isNotEmpty) {
    return SalaryEstimateOutcome.failed;
  }
  return SalaryEstimateOutcome.blocked;
}

SalaryEstimateItemState itemStateForReason(String? code) {
  switch (code) {
    case 'E_LEGACY_FROZEN':
    case 'E_REVISION_NONE':
    case 'E_REVISION_STOPPED':
    case 'E_RULE_INACTIVE':
      return SalaryEstimateItemState.frozen;
    case 'E_TIMEOUT':
      return SalaryEstimateItemState.timedOut;
    case 'E_CANCELLED':
      return SalaryEstimateItemState.cancelled;
    case 'E_COMPUTE_FAILED':
    case 'E_RESULT_MISSING':
    case 'E_REQUIRED_READ':
      return SalaryEstimateItemState.failed;
    default:
      return SalaryEstimateItemState.blocked;
  }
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

String displayForEstimateItem(SalaryEstimateItem item) {
  switch (item.state) {
    case SalaryEstimateItemState.latest:
      return 'latest';
    case SalaryEstimateItemState.blocked:
      return item.reasonCode == 'E_REVISION_CONFLICT' ? 'conflict' : 'blocked';
    case SalaryEstimateItemState.frozen:
      return item.reasonCode == 'E_LEGACY_FROZEN' ? 'stale' : 'frozen';
    case SalaryEstimateItemState.failed:
      return 'error';
    case SalaryEstimateItemState.timedOut:
      return 'timeout';
    case SalaryEstimateItemState.cancelled:
      return 'missing';
  }
}

void paintSalaryEstimateResult(
  Iterable<List<AgendaBlock>> days,
  SalaryEstimateResult result,
) {
  final lists = days.toList();
  for (final blocks in lists) {
    for (var i = 0; i < blocks.length; i++) {
      final block = blocks[i];
      final meta = block.meta;
      if (meta == null || meta.completionStatus != 'pending') continue;
      final id = meta.sessionId ?? 'agenda-projection:${block.id}';
      if (!result.expectedIds.contains(id)) continue;
      final item = result.items[id];
      if (item == null) continue;
      blocks[i] = AgendaBlock(
        id: block.id,
        title: block.title,
        start: block.start,
        end: block.end,
        category: block.category,
        meta: meta.merge(
          AgendaBlockMeta(
            salaryAmount: item.state == SalaryEstimateItemState.latest &&
                    item.amountFen != null
                ? item.amountFen! / 100
                : (item.previousAmountFen != null
                    ? item.previousAmountFen! / 100
                    : null),
            salaryDisplay: displayForEstimateItem(item),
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
      if (block.meta!.completionStatus != 'pending') continue;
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

