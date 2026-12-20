import 'dart:async';
import 'dart:isolate';

import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/salary_framework/estimate_file_cache.dart';
import 'package:teacher_time_manager/domain/salary_framework/local_salary_preview.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_session_snapshot.dart';
import 'package:teacher_time_manager/domain/salary_framework/payroll_incremental.dart';
import 'package:teacher_time_manager/domain/salary_framework/payroll_scope.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_compute_worker.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';
import 'package:teacher_time_manager/domain/services/pending_rules_salary.dart';
import 'package:teacher_time_manager/domain/services/workspace_diagnostics.dart';

const salaryDeferZoneKey = #ttmDeferSalary;

/// 实际核算输入身份。只比较是否相等，不用大小判断先后。
/// 使用变更序号判断任务是否过期，避免在界面线程扫描全部课次。
int salarySourceStamp(Database db) => payrollChangeSeq(db);

/// 课次、规则等实际计薪输入。不把纯派生账本输出算进去。
int salaryInputStamp(Database db) => payrollChangeSeq(db);

/// 义务表既是计算输入，也是写账输出。写账期间 applying 标记避免把派生写入当成新输入。
int salaryObligationStamp(Database db) => payrollChangeSeq(db);

enum SalaryPurpose { estimate, ledger, settlement }

enum PayrollApplyOutcome {
  written,
  verifiedUnchanged,
  skippedReadonly,
  waitingPrimary,
  unbound,
  failed,
  cancelled,
  superseded,
}

class SalaryTaskResult {
  const SalaryTaskResult({
    this.state,
    this.error,
    this.superseded = false,
    this.cancelled = false,
    this.applied = false,
  });

  final SalaryState? state;
  final Object? error;
  final bool superseded;
  final bool cancelled;
  final bool applied;

  static const cancelledResult = SalaryTaskResult(cancelled: true);
  static const supersededResult = SalaryTaskResult(superseded: true);
}

class SalaryProjectionSpec {
  const SalaryProjectionSpec({
    required this.key,
    required this.sessionIds,
    required this.startDate,
    required this.endDate,
    required this.pending,
    required this.locked,
    required this.state,
    this.amountsKey,
  });

  final String key;
  final Set<String> sessionIds;
  final String startDate;
  final String endDate;
  final List<Map<String, Object?>> pending;
  final Set<String> locked;
  final Map<String, Object?> state;
  final String? amountsKey;
}

class SalaryComputeRequest {
  SalaryComputeRequest({
    required this.purpose,
    required this.sourceVersion,
    required this.taskKey,
    this.writes = false,
    this.seal = false,
    this.settleIds = const [],
    this.payload = const {},
    this.baselinePayload,
    this.payloadBuilder,
    this.projection,
    this.db,
    this.serial = 0,
    this.generation = 0,
  });

  final SalaryPurpose purpose;
  final int sourceVersion;
  final String taskKey;
  final bool writes;
  final bool seal;
  final List<String> settleIds;
  final Map<String, Object?> payload;
  final Map<String, Object?>? baselinePayload;
  final Map<String, Object?> Function()? payloadBuilder;
  final SalaryProjectionSpec? projection;
  final Database? db;
  final int serial;
  final int generation;
}

class SalaryComputeOutput {
  const SalaryComputeOutput(
    this.baseline, [
    this.projected,
    this.engineCalls = 1,
    this.reusedBaseline = false,
    this.scopeBaselines = const {},
    this.scopeProjected = const {},
    this.readSessions = 0,
    this.scopeIds = const [],
    this.locked = const {},
  ]);

  final SalaryState baseline;
  final SalaryState? projected;
  final int engineCalls;
  final bool reusedBaseline;
  final Map<String, SalaryState> scopeBaselines;
  final Map<String, SalaryState> scopeProjected;
  final int readSessions;
  final List<String> scopeIds;
  final Set<String> locked;
}

typedef SalaryComputer = Future<SalaryComputeOutput> Function(
  SalaryComputeRequest request,
);
typedef SalaryApplier = int? Function(
  SalaryComputeRequest request,
  SalaryState state,
);

class _Waiter {
  _Waiter(this.purpose, this.done);
  final SalaryPurpose purpose;
  final Completer<SalaryTaskResult> done;
}

class _Job {
  _Job({
    required this.request,
    required this.waiters,
    required this.generation,
    required this.inputGeneration,
  });

  SalaryComputeRequest request;
  final List<_Waiter> waiters;
  final int generation;
  final int inputGeneration;
  int? inputStamp;
  int? obligationStamp;
  var retries = 0;
  var finished = false;
}

class _QueuedEstimate {
  _QueuedEstimate({
    required this.taskKey,
    required this.payload,
    required this.builder,
    required this.projection,
    required _Waiter waiter,
  }) {
    waiters.add(waiter);
  }

  final String taskKey;
  Map<String, Object?>? payload;
  Map<String, Object?> Function()? builder;
  SalaryProjectionSpec? projection;
  final List<_Waiter> waiters = [];
}

class _Pending {
  _Pending(this.sourceVersion, this.generation, this.inputGeneration);
  int sourceVersion;
  int generation;
  int inputGeneration;
  Map<String, Object?>? baseline;
  Map<String, Object?> Function()? baselineBuilder;
  var ledger = false;
  var settlement = false;
  var seal = false;
  List<String> settleIds = const [];
  Database? db;
  final List<_Waiter> ledgerWaiters = [];
  final List<_Waiter> settlementWaiters = [];
  final List<_QueuedEstimate> estimates = [];

  /// 预估经常只带 builder、不带现成 payload。只检查 payload 会把这种任务当成没工作，
  /// 调度时直接丢掉等待者，首页就永远等不到预计金额。
  bool get hasWork => ledger || settlement || estimates.isNotEmpty;
}

class _CachedProjection {
  _CachedProjection(
    this.stamp,
    this.projection, [
    this.identity = '',
    this.pending = const [],
  ]);
  final int stamp;
  final SalaryProjection projection;
  final String identity;
  final List<Map<String, Object?>> pending;
}

class _CachedAmounts {
  _CachedAmounts(this.stamp, this.amounts, [this.identity = '']);
  final int stamp;
  final Map<String, int> amounts;
  final String identity;
}

class _EstimateMemo {
  _EstimateMemo({
    required this.overlays,
    required this.key,
  });
  final List<Map<String, Object?>> overlays;
  final String key;
}

/// 每个工作区一个运行中的计算和一份最新待算版本。预估不会写账，也不会挤掉写账或结算。
class SalaryComputeCoordinator {
  SalaryComputeCoordinator({SalaryComputer? compute, this.applyLedger})
      : _compute = compute ?? _computeOffUi;

  static final _instances = Expando<SalaryComputeCoordinator>();
  static var _hooksReady = false;

  final SalaryComputer _compute;
  SalaryApplier? applyLedger;
  int generation = 0;
  SalaryState? published;
  int? publishedSource;
  int? writtenStamp;
  var closed = false;
  var engineCalls = 0;
  var lastReadSessions = 0;
  var estimateHits = 0;
  var estimateMisses = 0;
  List<String> lastComputedScopes = const [];
  Object? lastLedgerError;
  PayrollApplyOutcome? lastApplyOutcome;
  var applyingLedger = false;
  int inputGeneration = 0;
  int? _seenBusiness;
  int? _seenObligation;
  int? _seenToken;
  String? _seenGraphKey;
  SalaryState? _cachedBaseline;
  int? _cachedBaselineGeneration;
  final Map<String, SalaryState> _scopeBaselines = {};
  final Map<String, String> _scopeActualIds = {};
  final Map<String, SalaryState> _scopeProjected = {};
  final Map<String, String> _scopeEstimateIds = {};
  Map<String, Object?>? _frozenPayload;
  int? _frozenGeneration;
  final Map<String, SalaryEstimateSnapshot> _estimateViews = {};
  final Map<String, _EstimateMemo> _estimateMemos = {};
  final Map<Future<SalaryTaskResult>, _Waiter> _futures = {};

  _Job? _running;
  _Job? _retry;
  _Pending? _pending;
  Completer<void>? _idle;
  final Map<String, _CachedProjection> _projections = {};
  final Map<String, _CachedAmounts> _amounts = {};
  final Map<String, String> _identityMemo = {};
  int ruleAvailabilityGeneration = 0;
  String? _seenRuleAvailability;
  String? _seenAsOfDate;
  String? _seenTimezone;

  static SalaryComputeCoordinator? peek(Database db) => _instances[db];

  static SalaryComputeCoordinator of(Database db) {
    _installHooks();
    recoverPayrollApplying(db);
    return _instances[db] ??= SalaryComputeCoordinator();
  }

  static void _installHooks() {
    if (_hooksReady) return;
    _hooksReady = true;
    salaryComputeDeferred =
        (db) => Zone.current[salaryDeferZoneKey] == true && peek(db) != null;
    salaryPublishedPreview = (db) {
      final coord = peek(db);
      if (coord?.published != null) return coord!.published;
      return null;
    };
    salaryProjectionHit = (db, key) {
      final coord = peek(db);
      if (coord == null) return null;
      coord._observe(SalaryComputeRequest(
        purpose: SalaryPurpose.estimate,
        sourceVersion: salarySourceStamp(db),
        taskKey: key,
        db: db,
      ));
      final cached = coord._projections[key];
      if (cached == null || cached.identity.isEmpty) return null;
      final current = estimateCacheIdentity(db, cached.pending, key);
      if (cached.identity != current) return null;
      if (cached.stamp != salarySourceStamp(db) &&
          payrollHasPendingChanges(db)) {
        return null;
      }
      return cached.projection;
    };
    salaryProjectionMiss = (db, pending, sessionIds, start, end, key) {
      peek(db)?.enqueueProjection(
        db: db,
        pending: pending,
        sessionIds: sessionIds,
        startDate: start,
        endDate: end,
        key: key,
      );
    };
    salaryRecordsWithoutCompute = _recordsWithoutEngine;
  }

  bool get busy =>
      _running != null || _retry != null || (_pending?.hasWork ?? false);

  void abandon() {
    generation++;
    final running = _running;
    _running = null;
    if (running != null) _complete(running, SalaryTaskResult.cancelledResult);
    _dropPending(SalaryTaskResult.cancelledResult);
    _retry = null;
    _signalIdle();
  }

  Future<SalaryTaskResult> submit(SalaryComputeRequest request) {
    final waiter = _Waiter(request.purpose, Completer<SalaryTaskResult>());
    if (closed) {
      waiter.done.complete(SalaryTaskResult.cancelledResult);
      return waiter.done.future;
    }
    final observed = _observe(request);
    request = _withGeneration(request, observed);
    if (_running != null &&
        _running!.generation == generation &&
        _running!.inputGeneration == observed &&
        _running!.request.purpose == request.purpose &&
        _running!.request.taskKey == request.taskKey &&
        _sameEstimateInput(_running!.request, request)) {
      _running!.waiters.add(waiter);
      _futures[waiter.done.future] = waiter;
      return waiter.done.future;
    }
    _enqueue(request, waiter);
    _futures[waiter.done.future] = waiter;
    _pump();
    return waiter.done.future;
  }

  void detachWaiter(Future<SalaryTaskResult> pending) {
    final waiter = _futures.remove(pending);
    if (waiter == null || waiter.done.isCompleted) return;
    waiter.done.complete(SalaryTaskResult.cancelledResult);
  }

  int _observe(SalaryComputeRequest request) {
    if (request.db != null) {
      final business = payrollChangeSeq(request.db!);
      final obligation = payrollChangeSeq(request.db!);
      final businessChanged =
          _seenBusiness != null && _seenBusiness != business;
      final obligationChanged = !applyingLedger &&
          _seenObligation != null &&
          _seenObligation != obligation;
      final graphKey = payrollGraphKey(request.db!);
      final graphChanged = _seenGraphKey != null && _seenGraphKey != graphKey;
      final ruleKey = officialRuleAvailabilityKey(request.db!);
      final ruleChanged =
          _seenRuleAvailability != null && _seenRuleAvailability != ruleKey;
      if (ruleChanged) {
        ruleAvailabilityGeneration++;
        _identityMemo.clear();
        _amounts.clear();
        _scopeProjected.clear();
        _scopeEstimateIds.clear();
        _projections.clear();
      }
      _seenRuleAvailability = ruleKey;
      final asOf = RulesFramework(request.db!).today;
      final timezone = RulesFramework(request.db!).accountTimezone;
      final dateChanged = _seenAsOfDate != null && _seenAsOfDate != asOf;
      final timezoneChanged =
          _seenTimezone != null && _seenTimezone != timezone;
      if (dateChanged || timezoneChanged) {
        _identityMemo.clear();
        _amounts.clear();
        _projections.clear();
        _scopeProjected.clear();
        _scopeEstimateIds.clear();
      }
      _seenAsOfDate = asOf;
      _seenTimezone = timezone;
      if (_seenBusiness == null ||
          businessChanged ||
          obligationChanged ||
          graphChanged ||
          ruleChanged ||
          dateChanged ||
          timezoneChanged) {
        inputGeneration++;
        _frozenPayload = null;
        _frozenGeneration = null;
        if (businessChanged || obligationChanged) {
          _cachedBaseline = null;
          _cachedBaselineGeneration = null;
        }
        if (graphChanged) {
          _dropStaleScopeCaches(request.db!);
          _cachedBaseline = null;
          _cachedBaselineGeneration = null;
        }
      }
      _seenBusiness = business;
      _seenGraphKey = graphKey;
      if (!applyingLedger) _seenObligation = obligation;
      return inputGeneration;
    }
    if (_seenToken != request.sourceVersion) {
      inputGeneration++;
      _seenToken = request.sourceVersion;
      _cachedBaseline = null;
      _cachedBaselineGeneration = null;
    }
    return inputGeneration;
  }

  SalaryComputeRequest _withGeneration(
      SalaryComputeRequest request, int observed) {
    return SalaryComputeRequest(
      purpose: request.purpose,
      sourceVersion: request.sourceVersion,
      taskKey: request.taskKey,
      writes: request.writes,
      seal: request.seal,
      settleIds: request.settleIds,
      payload: request.payload,
      baselinePayload: request.baselinePayload,
      payloadBuilder: request.payloadBuilder,
      projection: request.projection,
      db: request.db,
      serial: request.serial,
      generation: observed,
    );
  }

  Future<void> ensureBaseline(Database db, {bool write = true}) async {
    recoverPayrollApplying(db);
    if (payrollDatabaseReadonly(db)) write = false;
    for (var attempt = 0; attempt < 4; attempt++) {
      final stamp = salarySourceStamp(db);
      if (published != null &&
          publishedSource == stamp &&
          (!write || writtenStamp == stamp)) {
        _restoreVerifiedLedger(db, stamp, write: write);
        return;
      }
      if (write && _publishedSkipHolds(db, stamp)) {
        return;
      }
      if (write &&
          published != null &&
          publishedSource == stamp &&
          writtenStamp == stamp &&
          !payrollHasPendingChanges(db) &&
          readPayrollState(db).lastError == null) {
        _restoreVerifiedLedger(db, stamp, write: true);
        return;
      }
      if (!ledgerReady(db) && write) markPayrollDirty(db);
      final result = await submit(SalaryComputeRequest(
        purpose: write ? SalaryPurpose.ledger : SalaryPurpose.estimate,
        sourceVersion: stamp,
        taskKey: 'baseline',
        writes: write,
        db: db,
        payloadBuilder: () => captureForCompute(db),
      ));
      if (result.cancelled || result.error != null) return;
      if (!write) {
        lastApplyOutcome = payrollDatabaseReadonly(db)
            ? PayrollApplyOutcome.skippedReadonly
            : PayrollApplyOutcome.waitingPrimary;
        return;
      }
      if (!result.superseded &&
          published != null &&
          publishedSource == salarySourceStamp(db) &&
          writtenStamp == publishedSource) {
        return;
      }
      if (lastApplyOutcome == PayrollApplyOutcome.waitingPrimary ||
          lastApplyOutcome == PayrollApplyOutcome.skippedReadonly ||
          lastApplyOutcome == PayrollApplyOutcome.unbound) {
        return;
      }
    }
  }

  bool _publishedSkipHolds(Database db, int stamp) {
    if (published == null || publishedSource != stamp) return false;
    return lastApplyOutcome == PayrollApplyOutcome.waitingPrimary ||
        lastApplyOutcome == PayrollApplyOutcome.skippedReadonly ||
        lastApplyOutcome == PayrollApplyOutcome.unbound;
  }

  void _restoreVerifiedLedger(Database db, int stamp, {required bool write}) {
    if (!write) return;
    if (payrollHasPendingChanges(db)) return;
    if (readPayrollState(db).lastError != null) return;
    if (writtenStamp != stamp) return;
    markPayrollChangesApplied(db, stamp);
    markPayrollClean(db);
    lastApplyOutcome = PayrollApplyOutcome.verifiedUnchanged;
  }

  Future<T> withDeferredReads<T>(Database db, T Function() read) async {
    late T latest;
    var haveLatest = false;
    for (var pass = 0; pass < 3; pass++) {
      await ensureBaseline(db);
      if (busy) {
        try {
          await waitIdle();
        } on TimeoutException {
          break;
        }
      }
      final stamp = salarySourceStamp(db);
      if (publishedSource != stamp || busy) continue;
      latest = runZoned(read, zoneValues: {salaryDeferZoneKey: true});
      haveLatest = true;
      if (!busy &&
          publishedSource == salarySourceStamp(db) &&
          salarySourceStamp(db) == stamp) {
        return latest;
      }
    }
    if (!haveLatest) {
      latest = runZoned(read, zoneValues: {salaryDeferZoneKey: true});
    }
    return latest;
  }

  Future<void> waitIdle({Duration timeout = const Duration(seconds: 30)}) {
    if (!busy) return Future<void>.value();
    return (_idle ??= Completer<void>()).future.timeout(timeout);
  }

  Future<SalaryEstimateResult> estimatePending(
    Database db,
    SalaryEstimateInput input,
    SalaryEstimateViewToken viewToken, {
    bool forceRefresh = false,
  }) async {
    final requestId =
        '${viewToken.viewKey}#${DateTime.now().microsecondsSinceEpoch}';
    final rules = RulesFramework(db);
    SalaryEstimateRequestIdentity identityOf(String inputIdentity) =>
        SalaryEstimateRequestIdentity(
          inputIdentity: inputIdentity,
          requestId: requestId,
          attemptGeneration: forceRefresh ? inputGeneration + 1 : inputGeneration,
          workspaceKey: viewToken.workspaceKey,
          viewKey: viewToken.viewKey,
          viewSerial: viewToken.viewSerial,
          expectedIds: input.expectedIds,
          asOfDate: rules.today,
          timezone: rules.accountTimezone,
          sourceGeneration: salarySourceStamp(db),
          ruleAvailabilityGeneration: ruleAvailabilityGeneration,
        );

    Map<String, SalaryEstimateItem> itemsFromPreflight() => {
          for (final issue in input.preflightIssues.values)
            issue.sessionId: SalaryEstimateItem(
              sessionId: issue.sessionId,
              state: itemStateForReason(issue.reasonCode),
              reasonCode: issue.reasonCode,
              dependencyScopeId: issue.dependencyScopeId,
            ),
        };

    if (closed) {
      return SalaryEstimateResult(
        identity: identityOf(''),
        expectedIds: input.expectedIds,
        items: {
          for (final id in input.expectedIds)
            id: SalaryEstimateItem(
              sessionId: id,
              state: SalaryEstimateItemState.cancelled,
              reasonCode: 'E_CANCELLED',
            ),
        },
        outcome: SalaryEstimateOutcome.cancelled,
        input: input,
      );
    }

    if (forceRefresh) {
      _amounts.remove(viewToken.viewKey);
      _projections.remove(viewToken.viewKey);
      _identityMemo.clear();
      _scopeProjected.clear();
      _scopeEstimateIds.clear();
    }

    final items = itemsFromPreflight();
    if (input.expectedIds.isEmpty) {
      return SalaryEstimateResult(
        identity: identityOf('empty'),
        expectedIds: const [],
        items: const {},
        outcome: SalaryEstimateOutcome.complete,
        input: input,
      );
    }

    if (input.computableOverlays.isEmpty) {
      for (final id in input.expectedIds) {
        items.putIfAbsent(
          id,
          () => SalaryEstimateItem(
            sessionId: id,
            state: SalaryEstimateItemState.failed,
            reasonCode: 'E_RESULT_MISSING',
          ),
        );
      }
      return SalaryEstimateResult(
        identity: identityOf(estimateCacheIdentity(
          db,
          input.computableOverlays,
          viewToken.viewKey,
        )),
        expectedIds: input.expectedIds,
        items: items,
        outcome: salaryEstimateOutcomeOf(
          cancelled: false,
          expectedIds: input.expectedIds,
          items: items,
          unexplainedIds: const [],
          captureFailed: false,
        ),
        input: input,
      );
    }

    try {
      for (final slice in cachedPayrollScopeGraph(db).slices) {
        loadScopedSalaryState(
          db,
          slice.institutionIds,
          strict: true,
        );
      }
      if (cachedPayrollScopeGraph(db).slices.isEmpty) {
        RulesFramework(db).loadState();
      }
      captureForCompute(db, pending: input.computableOverlays);
    } on SalaryReadException catch (error) {
      WorkspaceDiagnostics.of(db)?.event(
        'salary.estimate',
        operation: 'capture',
        operationId: requestId,
        reason: error.reason,
        outcome: 'failed',
        count: input.expectedIds.length,
      );
      return SalaryEstimateResult(
        identity: identityOf('capture-failed'),
        expectedIds: input.expectedIds,
        items: {
          for (final id in input.expectedIds)
            id: items[id] ??
                SalaryEstimateItem(
                  sessionId: id,
                  state: SalaryEstimateItemState.failed,
                  reasonCode: 'E_REQUIRED_READ',
                ),
        },
        outcome: SalaryEstimateOutcome.failed,
        input: input,
      );
    }

    final capturedIdentity = estimateCacheIdentity(
      db,
      input.computableOverlays,
      viewToken.viewKey,
    );
    if (!forceRefresh) {
      final fileHit = EstimateFileCache.current?.read(capturedIdentity);
      if (fileHit != null &&
          _coversOverlays(fileHit, input.computableOverlays)) {
        estimateHits++;
        _amounts[viewToken.viewKey] =
            _CachedAmounts(salarySourceStamp(db), fileHit, capturedIdentity);
        for (final overlay in input.computableOverlays) {
          final id = overlay['id'] as String;
          final amount = fileHit[id];
          if (amount == null) continue;
          items[id] = SalaryEstimateItem(
            sessionId: id,
            state: SalaryEstimateItemState.latest,
            amountFen: amount,
            dependencyScopeId: overlay['institution_id'] as String?,
          );
        }
        for (final id in input.expectedIds) {
          items.putIfAbsent(
            id,
            () => SalaryEstimateItem(
              sessionId: id,
              state: SalaryEstimateItemState.failed,
              reasonCode: 'E_RESULT_MISSING',
            ),
          );
        }
        return SalaryEstimateResult(
          identity: identityOf(capturedIdentity),
          expectedIds: input.expectedIds,
          items: items,
          outcome: salaryEstimateOutcomeOf(
            cancelled: false,
            expectedIds: input.expectedIds,
            items: items,
            unexplainedIds: const [],
            captureFailed: false,
          ),
          input: input,
        );
      }
    }
    try {
      final stamp = salarySourceStamp(db);
      final submitted = await submit(SalaryComputeRequest(
        purpose: SalaryPurpose.estimate,
        sourceVersion: stamp,
        taskKey: viewToken.viewKey,
        db: db,
        payloadBuilder: () =>
            captureForCompute(db, pending: input.computableOverlays),
        projection: SalaryProjectionSpec(
          key: viewToken.viewKey,
          sessionIds: {
            for (final row in input.computableOverlays) row['id'] as String
          },
          startDate: '',
          endDate: '',
          pending: input.computableOverlays,
          locked: lockedSalaryPeriods(db),
          state: const {},
          amountsKey: viewToken.viewKey,
        ),
      ));
      if (submitted.cancelled) {
        return SalaryEstimateResult(
          identity: identityOf('cancelled'),
          expectedIds: input.expectedIds,
          items: {
            for (final id in input.expectedIds)
              id: SalaryEstimateItem(
                sessionId: id,
                state: SalaryEstimateItemState.cancelled,
                reasonCode: 'E_CANCELLED',
              ),
          },
          outcome: SalaryEstimateOutcome.cancelled,
          input: input,
        );
      }
      if (submitted.error != null) {
        throw submitted.error!;
      }
      final projected = submitted.state;
      final amounts = projected == null
          ? const <String, int>{}
          : pendingSessionAmounts(projected);
      // 仅完整成功的结果可写入文件缓存；失败或缺项不得伪装成可复用结果。
      final blockedProjected = <String, Map<String, Object?>>{
        for (final row in projected?.blocked ?? const <Map<String, Object?>>[])
          if (row['sessionId'] is String) row['sessionId'] as String: row,
      };
      final frozenProjected = {...?projected?.frozen};
      for (final state in _scopeProjected.values) {
        for (final row in state.blocked) {
          final id = row['sessionId'];
          if (id is String) blockedProjected.putIfAbsent(id, () => row);
        }
        frozenProjected.addAll(state.frozen);
      }
      final unexplained = <String>[];
      for (final overlay in input.computableOverlays) {
        final id = overlay['id'] as String;
        if (items.containsKey(id)) continue;
        final block = blockedProjected[id];
        if (block != null) {
          items[id] = SalaryEstimateItem(
            sessionId: id,
            state: SalaryEstimateItemState.blocked,
            reasonCode: '${block['code'] ?? 'E_BLOCKED'}',
            dependencyScopeId: overlay['institution_id'] as String?,
          );
          continue;
        }
        if (frozenProjected.contains(id)) {
          items[id] = SalaryEstimateItem(
            sessionId: id,
            state: SalaryEstimateItemState.frozen,
            reasonCode: _frozenReason(db, overlay),
            dependencyScopeId: overlay['institution_id'] as String?,
          );
          continue;
        }
        final amount = amounts[id];
        if (amount != null) {
          items[id] = SalaryEstimateItem(
            sessionId: id,
            state: SalaryEstimateItemState.latest,
            amountFen: amount,
            dependencyScopeId: overlay['institution_id'] as String?,
          );
          continue;
        }
        unexplained.add(id);
        items[id] = SalaryEstimateItem(
          sessionId: id,
          state: SalaryEstimateItemState.failed,
          reasonCode: 'E_RESULT_MISSING',
          dependencyScopeId: overlay['institution_id'] as String?,
        );
      }
      for (final id in input.expectedIds) {
        items.putIfAbsent(
          id,
          () => SalaryEstimateItem(
            sessionId: id,
            state: SalaryEstimateItemState.failed,
            reasonCode: 'E_RESULT_MISSING',
          ),
        );
      }
      final outcome = salaryEstimateOutcomeOf(
        cancelled: false,
        expectedIds: input.expectedIds,
        items: items,
        unexplainedIds: unexplained,
        captureFailed: false,
      );
      final currentIdentity = estimateCacheIdentity(
        db,
        input.computableOverlays,
        viewToken.viewKey,
      );
      if (currentIdentity != capturedIdentity) {
        return SalaryEstimateResult(
          identity: identityOf(capturedIdentity),
          expectedIds: input.expectedIds,
          items: {
            for (final id in input.expectedIds)
              id: SalaryEstimateItem(
                sessionId: id,
                state: SalaryEstimateItemState.cancelled,
                reasonCode: 'E_CANCELLED',
              ),
          },
          outcome: SalaryEstimateOutcome.cancelled,
          input: input,
        );
      }
      if (outcome == SalaryEstimateOutcome.complete && amounts.isNotEmpty) {
        EstimateFileCache.current?.write(capturedIdentity, amounts);
      }
      final result = SalaryEstimateResult(
        identity: identityOf(capturedIdentity),
        expectedIds: input.expectedIds,
        items: items,
        outcome: outcome,
        unexplainedIds: unexplained,
        input: input,
      );
      _estimateViews[viewToken.viewKey] = SalaryEstimateSnapshot(
        status: outcome == SalaryEstimateOutcome.complete
            ? SalaryEstimateStatus.latest
            : SalaryEstimateStatus.failedWithoutHistory,
        amounts: result.latestAmounts,
        result: result,
      );
      WorkspaceDiagnostics.of(db)?.event(
        'salary.estimate',
        operation: 'publish',
        operationId: requestId,
        outcome: outcome.name,
        count: items.length,
      );
      return result;
    } catch (error) {
      WorkspaceDiagnostics.of(db)?.event(
        'salary.estimate',
        operation: 'compute',
        operationId: requestId,
        reason: error.runtimeType.toString(),
        outcome: 'failed',
        count: input.expectedIds.length,
      );
      return SalaryEstimateResult(
        identity: identityOf('compute-failed'),
        expectedIds: input.expectedIds,
        items: {
          for (final id in input.expectedIds)
            id: items[id] ??
                SalaryEstimateItem(
                  sessionId: id,
                  state: SalaryEstimateItemState.failed,
                  reasonCode: 'E_COMPUTE_FAILED',
                ),
        },
        outcome: SalaryEstimateOutcome.failed,
        input: input,
      );
    }
  }

  Future<Map<String, int>> pendingAmounts(
    Database db,
    List<Map<String, Object?>> overlays,
    String key,
  ) async {
    if (overlays.isEmpty) return const {};
    Object? lastError;
    for (var attempt = 0; attempt < 2; attempt++) {
      final stamp = salarySourceStamp(db);
      final cached = _amounts[key];
      final identity = estimateCacheIdentity(db, overlays, key);
      if (cached != null &&
          cached.stamp == stamp &&
          cached.identity == identity &&
          _coversOverlays(cached.amounts, overlays)) {
        estimateHits++;
        return cached.amounts;
      }
      final reused = _reuseEstimateAmounts(identity, overlays) ??
          EstimateFileCache.current?.read(identity);
      if (reused != null && _coversOverlays(reused, overlays)) {
        estimateHits++;
        _amounts[key] = _CachedAmounts(stamp, reused, identity);
        _estimateViews[key] = SalaryEstimateSnapshot(
          status: reused.values.every((fen) => fen == 0)
              ? SalaryEstimateStatus.zero
              : SalaryEstimateStatus.latest,
          amounts: reused,
          inputStamp: stamp,
        );
        return reused;
      }
      estimateMisses++;
      _estimateMemos[key] = _EstimateMemo(overlays: overlays, key: key);
      _estimateViews[key] = SalaryEstimateSnapshot(
        status: _estimateViews[key]?.amounts.isNotEmpty == true
            ? SalaryEstimateStatus.updatingWithHistory
            : SalaryEstimateStatus.neverComputed,
        amounts: _estimateViews[key]?.amounts ?? const {},
        inputStamp: stamp,
      );
      final result = await submit(SalaryComputeRequest(
        purpose: SalaryPurpose.estimate,
        sourceVersion: stamp,
        taskKey: key,
        db: db,
        payloadBuilder: () => captureForCompute(db, pending: overlays),
        projection: SalaryProjectionSpec(
          key: key,
          sessionIds: {for (final row in overlays) row['id'] as String},
          startDate: '',
          endDate: '',
          pending: overlays,
          locked: lockedSalaryPeriods(db),
          state: const {},
          amountsKey: key,
        ),
      ));
      if (result.cancelled) throw StateError('预估已取消');
      if (result.error != null) {
        lastError = result.error;
        continue;
      }
      if (result.superseded) continue;
      final stored = _amounts[key];
      if (stored != null &&
          stored.stamp == stamp &&
          _coversOverlays(stored.amounts, overlays)) {
        _estimateViews[key] = SalaryEstimateSnapshot(
          status: stored.amounts.values.every((fen) => fen == 0)
              ? SalaryEstimateStatus.zero
              : SalaryEstimateStatus.latest,
          amounts: stored.amounts,
          inputStamp: stamp,
        );
        return stored.amounts;
      }
      lastError = StateError('预估结果缺失');
    }
    final previous = _estimateViews[key]?.amounts ?? const <String, int>{};
    _estimateViews[key] = SalaryEstimateSnapshot(
      status: previous.isEmpty
          ? SalaryEstimateStatus.failedWithoutHistory
          : SalaryEstimateStatus.failedWithHistory,
      amounts: previous,
      error: lastError,
    );
    final error = lastError;
    if (error is Error) throw error;
    if (error is Exception) throw error;
    if (error != null) throw StateError(error.toString());
    throw StateError('预估结果已过期');
  }

  Map<String, int>? _reuseEstimateAmounts(
    String identity,
    List<Map<String, Object?>> overlays,
  ) {
    for (final cached in _amounts.values) {
      if (cached.identity != identity) continue;
      final ids = {for (final row in overlays) row['id']};
      return {
        for (final entry in cached.amounts.entries)
          if (ids.contains(entry.key)) entry.key: entry.value,
      };
    }
    for (final projected in _scopeProjected.entries) {
      if (_scopeEstimateIds[projected.key] != identity &&
          !_scopeEstimateIds.values.contains(identity)) {
        continue;
      }
    }
    final matched = _scopeEstimateIds.entries
        .where((entry) => entry.value == identity)
        .map((entry) => entry.key)
        .toList();
    if (matched.isEmpty) return null;
    final amounts = <String, int>{};
    for (final scopeId in matched) {
      final projected = _scopeProjected[scopeId];
      if (projected == null) return null;
      amounts.addAll(pendingSessionAmounts(projected));
    }
    final ids = {for (final row in overlays) row['id']};
    return {
      for (final entry in amounts.entries)
        if (ids.contains(entry.key)) entry.key: entry.value,
    };
  }

  Map<String, int> rememberedEstimateAmounts(
    Database db,
    List<Map<String, Object?>> overlays,
    String key,
  ) {
    final current = _estimateViews[key]?.amounts ?? const <String, int>{};
    if (current.isNotEmpty) return current;
    final cached = _amounts[key];
    if (cached != null &&
        cached.stamp == salarySourceStamp(db) &&
        _coversOverlays(cached.amounts, overlays)) {
      return cached.amounts;
    }
    final identity = estimateCacheIdentity(db, overlays, key);
    return _reuseEstimateAmounts(identity, overlays) ?? const {};
  }

  bool estimateReusable(
    Database db,
    List<Map<String, Object?>> overlays,
    String key,
  ) {
    if (overlays.isEmpty) return true;
    final cached = _amounts[key];
    final identity = estimateCacheIdentity(db, overlays, key);
    if (cached != null &&
        cached.stamp == salarySourceStamp(db) &&
        cached.identity == identity &&
        _coversOverlays(cached.amounts, overlays)) {
      return true;
    }
    final reused = _reuseEstimateAmounts(identity, overlays) ??
        EstimateFileCache.current?.read(identity);
    return reused != null && _coversOverlays(reused, overlays);
  }

  void forgetEstimateMemory() {
    _amounts.clear();
    _projections.clear();
    _estimateViews.clear();
    _identityMemo.clear();
  }

  SalaryEstimateSnapshot estimateSnapshot(String key) =>
      _estimateViews[key] ??
      const SalaryEstimateSnapshot(status: SalaryEstimateStatus.neverComputed);

  Future<Map<String, int>> retryEstimate(
    Database db,
    String key, {
    List<Map<String, Object?>>? overlays,
  }) {
    final current = overlays ?? _estimateMemos[key]?.overlays;
    if (current == null) {
      throw StateError('没有可重试的预估');
    }
    _amounts.remove(key);
    _projections.remove(key);
    _identityMemo.clear();
    _scopeProjected.clear();
    _scopeEstimateIds.clear();
    _estimateMemos[key] = _EstimateMemo(overlays: current, key: key);
    _estimateViews[key] = SalaryEstimateSnapshot(
      status: _estimateViews[key]?.amounts.isNotEmpty == true
          ? SalaryEstimateStatus.updatingWithHistory
          : SalaryEstimateStatus.neverComputed,
      amounts: _estimateViews[key]?.amounts ?? const {},
    );
    return pendingAmounts(db, current, key);
  }

  Future<SalaryEstimateResult> retryPendingEstimate(
    Database db,
    SalaryEstimateInput input,
    SalaryEstimateViewToken viewToken,
  ) {
    _amounts.remove(viewToken.viewKey);
    _projections.remove(viewToken.viewKey);
    _identityMemo.clear();
    _scopeProjected.clear();
    _scopeEstimateIds.clear();
    return estimatePending(db, input, viewToken, forceRefresh: true);
  }

  bool _sameEstimateInput(
    SalaryComputeRequest left,
    SalaryComputeRequest right,
  ) {
    if (left.purpose != SalaryPurpose.estimate) return true;
    return _samePending(left.projection?.pending, right.projection?.pending);
  }

  bool _samePending(
    List<Map<String, Object?>>? left,
    List<Map<String, Object?>>? right,
  ) {
    if (identical(left, right)) return true;
    if (left == null || right == null) return left == right;
    if (left.length != right.length) return false;
    String keyOf(Map<String, Object?> row) =>
        '${row['id']}|${row['class_id']}|${row['institution_id']}|${row['scheduled_at']}|${row['duration_minutes']}|${row['lesson_type']}|${row['trial_kind']}';
    final a = [for (final row in left) keyOf(row)]..sort();
    final b = [for (final row in right) keyOf(row)]..sort();
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  bool _coversOverlays(
    Map<String, int> amounts,
    List<Map<String, Object?>> overlays,
  ) {
    for (final row in overlays) {
      final id = row['id'];
      if (id is! String || !amounts.containsKey(id)) return false;
    }
    return true;
  }

  String _frozenReason(Database db, Map<String, Object?> overlay) {
    try {
      final institutionId = overlay['institution_id'] as String?;
      final start = overlay['scheduled_at'] as String?;
      if (institutionId == null || start == null) return 'E_RULE_INACTIVE';
      final date = start.length >= 10 ? start.substring(0, 10) : start;
      final events = db.select(
        "SELECT e.revision_id FROM institution_rule_effective_events e "
        "WHERE e.institution_id = ? AND e.stage = 'session' AND e.effective_from <= ? "
        "ORDER BY e.effective_from DESC LIMIT 1",
        [institutionId, date],
      );
      if (events.isEmpty) return 'E_REVISION_NONE';
      final revisionId = events.first['revision_id'];
      if (revisionId == null || '$revisionId'.isEmpty) {
        return 'E_REVISION_STOPPED';
      }
      return 'E_RULE_INACTIVE';
    } on SqliteException {
      return 'E_RULE_INACTIVE';
    }
  }

  bool ledgerReady(Database db) {
    ensurePayrollIncrementalSchema(db);
    if (busy && (_running?.request.writes ?? _pending?.ledger ?? false)) {
      return false;
    }
    final persisted = readPayrollState(db);
    if (persisted.dirty) return false;
    if (payrollHasPendingChanges(db)) return false;
    if (persisted.lastError != null) return false;
    return published != null || persisted.inputStamp != null;
  }

  bool needsRecovery(Database db) => !ledgerReady(db);

  Set<String>? unreadyInstitutionIds(Database db) {
    if (ledgerReady(db)) return {};
    final impact =
        resolvePayrollImpact(db, hasBaseline: _scopeBaselines.isNotEmpty);
    if (impact.fullRebuild) return null;
    if (impact.institutionIds.isEmpty) return {};
    return impact.institutionIds;
  }

  Map<String, Object?> captureForCompute(
    Database db, {
    List<Map<String, Object?>> pending = const [],
  }) {
    _observe(SalaryComputeRequest(
      purpose: SalaryPurpose.estimate,
      sourceVersion: salarySourceStamp(db),
      taskKey: 'observe',
      db: db,
    ));
    if (pending.isEmpty &&
        _frozenPayload != null &&
        _frozenGeneration == inputGeneration) {
      return {
        ..._frozenPayload!,
        'pending': pending,
        if (_cachedBaseline != null &&
            _cachedBaselineGeneration == inputGeneration)
          'baseline': _cachedBaseline!.raw,
      };
    }
    final captured = captureIncrementalComputeMessage(
      db,
      pending: pending,
      baselines: _scopeBaselines,
      actualIds: _scopeActualIds,
      projected: _scopeProjected,
      estimateIds: _scopeEstimateIds,
      published: _cachedBaseline,
    );
    lastReadSessions = captured['readSessions'] as int? ?? 0;
    lastComputedScopes = [
      for (final id in (captured['scopeIds'] as List? ?? const []))
        if (id is String) id,
    ];
    _frozenPayload = captured;
    _frozenGeneration = inputGeneration;
    return captured;
  }

  void enqueueProjection({
    required Database db,
    required List<Map<String, Object?>> pending,
    required Set<String> sessionIds,
    required String startDate,
    required String endDate,
    required String key,
  }) {
    final stamp = salarySourceStamp(db);
    final cached = _projections[key];
    final identity = estimateCacheIdentity(db, pending, key);
    if (cached != null &&
        cached.stamp == stamp &&
        cached.identity == identity) {
      return;
    }
    if (_running != null &&
        _running!.request.purpose == SalaryPurpose.estimate &&
        _running!.request.taskKey == key &&
        _running!.request.sourceVersion == stamp &&
        _samePending(_running!.request.projection?.pending, pending)) {
      return;
    }
    submit(SalaryComputeRequest(
      purpose: SalaryPurpose.estimate,
      sourceVersion: stamp,
      taskKey: key,
      db: db,
      payloadBuilder: () => captureForCompute(db, pending: pending),
      projection: SalaryProjectionSpec(
        key: key,
        sessionIds: sessionIds,
        startDate: startDate,
        endDate: endDate,
        pending: pending,
        locked: lockedSalaryPeriods(db),
        state: const {},
      ),
    ));
  }

  void requestLedger(Database db) {
    recoverPayrollApplying(db);
    if (ledgerReady(db)) return;
    if (_publishedSkipHolds(db, salarySourceStamp(db))) return;
    if (payrollDatabaseReadonly(db)) {
      Future<void>(() => ensureBaseline(db, write: false));
      return;
    }
    Future<void>(() => ensureBaseline(db));
  }

  Future<int> settle(Database db, List<String> sessionIds,
      {bool seal = false}) {
    final stamp = salarySourceStamp(db);
    return submit(SalaryComputeRequest(
      purpose: SalaryPurpose.settlement,
      sourceVersion: stamp,
      taskKey: 'settle:${sessionIds.join(',')}:$seal',
      writes: true,
      seal: seal,
      settleIds: sessionIds,
      db: db,
      payloadBuilder: () => captureForCompute(db),
    )).then((result) {
      if (result.cancelled || result.superseded) {
        throw StateError('结算结果已过期');
      }
      if (result.error != null) throw result.error!;
      return 1;
    });
  }

  void _enqueue(SalaryComputeRequest request, _Waiter waiter) {
    final pending = _pending;
    if (pending != null && request.generation < pending.inputGeneration) {
      waiter.done.complete(SalaryTaskResult.supersededResult);
      return;
    }
    if (pending == null || request.generation > pending.inputGeneration) {
      if (pending != null && request.generation > pending.inputGeneration) {
        for (final queued in pending.estimates) {
          for (final old in queued.waiters) {
            if (!old.done.isCompleted) {
              old.done.complete(SalaryTaskResult.supersededResult);
            }
          }
        }
        pending.estimates.clear();
        pending.sourceVersion = request.sourceVersion;
        pending.generation = generation;
        pending.inputGeneration = request.generation;
      }
      final version = pending ??
          _Pending(request.sourceVersion, generation, request.generation);
      version.sourceVersion = request.sourceVersion;
      version.generation = generation;
      version.inputGeneration = request.generation;
      _accept(version, request, waiter);
      _pending = version;
      return;
    }
    _accept(pending, request, waiter);
  }

  void _accept(_Pending version, SalaryComputeRequest request, _Waiter waiter) {
    version.db = request.db ?? version.db;
    if (request.baselinePayload != null)
      version.baseline = request.baselinePayload;
    switch (request.purpose) {
      case SalaryPurpose.ledger:
        version.ledger = true;
        version.baselineBuilder =
            request.payloadBuilder ?? version.baselineBuilder;
        if (request.payloadBuilder == null) version.baseline = request.payload;
        version.ledgerWaiters.add(waiter);
      case SalaryPurpose.settlement:
        version.settlement = true;
        version.seal = request.seal || version.seal;
        version.settleIds =
            request.settleIds.isEmpty ? version.settleIds : request.settleIds;
        version.baselineBuilder =
            request.payloadBuilder ?? version.baselineBuilder;
        if (request.payloadBuilder == null && request.baselinePayload == null) {
          version.baseline = request.payload;
        }
        version.settlementWaiters.add(waiter);
      case SalaryPurpose.estimate:
        for (final queued in version.estimates) {
          if (queued.taskKey != request.taskKey) continue;
          if (!_samePending(queued.projection?.pending, request.projection?.pending)) {
            continue;
          }
          queued.waiters.add(waiter);
          return;
        }
        version.estimates.add(_QueuedEstimate(
          taskKey: request.taskKey,
          payload: request.payloadBuilder == null ? request.payload : null,
          builder: request.payloadBuilder,
          projection: request.projection,
          waiter: waiter,
        ));
    }
  }

  void _pump() {
    if (_running != null) return;
    final retry = _retry;
    if (retry != null) {
      _retry = null;
      _running = retry;
      unawaited(_execute(retry));
      return;
    }
    final pending = _pending;
    if (pending == null || !pending.hasWork) {
      _pending = null;
      _signalIdle();
      return;
    }
    late final SalaryPurpose purpose;
    late final List<_Waiter> waiters;
    late final Map<String, Object?> payload;
    Map<String, Object?> Function()? builder;
    var writes = false;
    var seal = false;
    var settleIds = const <String>[];
    String taskKey;
    SalaryProjectionSpec? projection;
    if (pending.settlement) {
      purpose = SalaryPurpose.settlement;
      pending.settlement = false;
      waiters = List.of(pending.settlementWaiters);
      pending.settlementWaiters.clear();
      payload = pending.baseline ?? const {};
      builder = pending.baselineBuilder;
      writes = true;
      seal = pending.seal;
      settleIds = pending.settleIds;
      taskKey = 'settle:${settleIds.join(',')}:$seal';
    } else if (pending.ledger) {
      purpose = SalaryPurpose.ledger;
      pending.ledger = false;
      waiters = List.of(pending.ledgerWaiters);
      pending.ledgerWaiters.clear();
      payload = pending.baseline ?? const {};
      builder = pending.baselineBuilder;
      writes = true;
      taskKey = 'baseline';
    } else {
      purpose = SalaryPurpose.estimate;
      final queued = pending.estimates.removeAt(0);
      waiters = List.of(queued.waiters);
      payload = queued.payload ?? const {};
      builder = queued.builder;
      taskKey = queued.taskKey;
      projection = queued.projection;
    }
    if (!pending.hasWork) _pending = null;
    final job = _Job(
      request: SalaryComputeRequest(
        purpose: purpose,
        sourceVersion: pending.sourceVersion,
        taskKey: taskKey,
        writes: writes,
        seal: seal,
        settleIds: settleIds,
        payload: payload,
        payloadBuilder: builder,
        projection: projection,
        db: pending.db,
        generation: pending.inputGeneration,
      ),
      waiters: waiters,
      generation: generation,
      inputGeneration: pending.inputGeneration,
    );
    _running = job;
    unawaited(_execute(job));
  }

  bool _inputMoved(_Job job) {
    final db = job.request.db;
    final stamp = job.inputStamp;
    if (db == null || stamp == null) return false;
    if (salaryInputStamp(db) != stamp) return true;
    if (applyingLedger) return false;
    final obligation = job.obligationStamp;
    return obligation != null && salaryObligationStamp(db) != obligation;
  }

  Future<void> _execute(_Job job) async {
    final watch = Stopwatch()..start();
    try {
      var request = job.request;
      final builder = request.payloadBuilder;
      final isolatePath =
          request.db == null ? null : payrollDatabasePath(request.db!);
      if (builder != null && isolatePath == null) {
        await Future<void>.value();
        final built = builder();
        final previous = request.projection;
        request = SalaryComputeRequest(
          purpose: request.purpose,
          sourceVersion: request.sourceVersion,
          taskKey: request.taskKey,
          writes: request.writes,
          seal: request.seal,
          settleIds: request.settleIds,
          payload: built,
          projection: previous == null
              ? null
              : SalaryProjectionSpec(
                  key: previous.key,
                  sessionIds: previous.sessionIds,
                  startDate: previous.startDate,
                  endDate: previous.endDate,
                  pending: (built['pending'] as List?)
                          ?.whereType<Map>()
                          .map((row) => Map<String, Object?>.from(row))
                          .toList() ??
                      previous.pending,
                  locked: request.db == null
                      ? previous.locked
                      : lockedSalaryPeriods(request.db!),
                  state: built['state'] is Map
                      ? Map<String, Object?>.from(built['state'] as Map)
                      : previous.state,
                  amountsKey: previous.amountsKey,
                ),
          db: request.db,
          serial: request.serial,
          generation: request.generation,
        );
        job.request = request;
      } else if (builder != null && isolatePath != null) {
        request = SalaryComputeRequest(
          purpose: request.purpose,
          sourceVersion: request.sourceVersion,
          taskKey: request.taskKey,
          writes: request.writes,
          seal: request.seal,
          settleIds: request.settleIds,
          payload: {
            'isolateCapture': true,
            'dbPath': isolatePath,
            'pending': request.projection?.pending ?? const [],
            'baselines': {
              for (final entry in _scopeBaselines.entries)
                entry.key: entry.value.raw,
            },
            'actualIds': Map<String, String>.from(_scopeActualIds),
            'projected': {
              for (final entry in _scopeProjected.entries)
                entry.key: entry.value.raw,
            },
            'estimateIds': Map<String, String>.from(_scopeEstimateIds),
            if (_cachedBaseline != null) 'published': _cachedBaseline!.raw,
            'officialPackages': snapshotOfficialRulePackages(request.db!),
          },
          projection: request.projection,
          db: request.db,
          serial: request.serial,
          generation: request.generation,
        );
        job.request = request;
      }
      if (request.purpose == SalaryPurpose.estimate &&
          _cachedBaseline != null &&
          _cachedBaselineGeneration == job.inputGeneration &&
          request.payload['baseline'] == null) {
        request = SalaryComputeRequest(
          purpose: request.purpose,
          sourceVersion: request.sourceVersion,
          taskKey: request.taskKey,
          writes: request.writes,
          seal: request.seal,
          settleIds: request.settleIds,
          payload: {
            ...request.payload,
            'baseline': _cachedBaseline!.raw,
          },
          payloadBuilder: request.payloadBuilder,
          projection: request.projection,
          db: request.db,
          serial: request.serial,
          generation: request.generation,
        );
        job.request = request;
      }
      final database = job.request.db;
      if (database != null) {
        job.inputStamp = salaryInputStamp(database);
        job.obligationStamp = salaryObligationStamp(database);
      }
      final output = await _compute(job.request);
      if (request.projection != null &&
          request.projection!.locked.isEmpty &&
          output.locked.isNotEmpty) {
        request = SalaryComputeRequest(
          purpose: request.purpose,
          sourceVersion: request.sourceVersion,
          taskKey: request.taskKey,
          writes: request.writes,
          seal: request.seal,
          settleIds: request.settleIds,
          payload: request.payload,
          payloadBuilder: request.payloadBuilder,
          projection: SalaryProjectionSpec(
            key: request.projection!.key,
            sessionIds: request.projection!.sessionIds,
            startDate: request.projection!.startDate,
            endDate: request.projection!.endDate,
            pending: request.projection!.pending,
            locked: output.locked,
            state: request.projection!.state,
            amountsKey: request.projection!.amountsKey,
          ),
          db: request.db,
          serial: request.serial,
          generation: request.generation,
        );
        job.request = request;
      }
      engineCalls += output.engineCalls;
      lastReadSessions = output.readSessions;
      if (output.scopeIds.isNotEmpty) {
        lastComputedScopes = output.scopeIds;
      }
      if (job.finished) return;
      if (job.generation != generation || closed) {
        _complete(job, SalaryTaskResult.cancelledResult);
        return;
      }
      if (database != null) {
        _observe(job.request);
      }
      if (job.inputGeneration < inputGeneration || _inputMoved(job)) {
        _complete(job, SalaryTaskResult.supersededResult);
        return;
      }
      _cachedBaseline = output.baseline;
      _cachedBaselineGeneration = job.inputGeneration;
      if (request.purpose == SalaryPurpose.estimate) {
        _storeEstimate(request, output);
        _complete(
            job, SalaryTaskResult(state: output.projected ?? output.baseline));
        return;
      }
      var applied = false;
      final captured = job.inputStamp ?? request.sourceVersion;
      var stamp = captured;
      if (request.writes && applyLedger == null) {
        lastApplyOutcome = PayrollApplyOutcome.unbound;
        published = output.baseline;
        publishedSource = captured;
        if (database != null) {
          _rememberScopeResults(database, output, const []);
          if (!payrollDatabaseReadonly(database)) {
            writeLocalSalaryPreview(database, output.baseline,
                sourceStamp: captured);
            writeSalarySessionSnapshots(database, output.baseline,
                source: 'local');
          }
        }
        _complete(job, SalaryTaskResult(state: output.baseline, applied: false));
        return;
      }
      if (request.writes && applyLedger != null) {
        applyingLedger = true;
        try {
          final written = applyLedger!(request, output.baseline);
          if (_inputMoved(job)) {
            lastApplyOutcome = PayrollApplyOutcome.superseded;
            _complete(job, SalaryTaskResult.supersededResult);
            return;
          }
          if (written == null) {
            lastApplyOutcome = database != null && payrollDatabaseReadonly(database)
                ? PayrollApplyOutcome.skippedReadonly
                : PayrollApplyOutcome.waitingPrimary;
            published = output.baseline;
            publishedSource = captured;
            if (database != null) {
              _rememberScopeResults(database, output, const []);
              if (lastApplyOutcome == PayrollApplyOutcome.waitingPrimary) {
                writeLocalSalaryPreview(database, output.baseline,
                    sourceStamp: captured);
                writeSalarySessionSnapshots(database, output.baseline,
                    source: 'local');
              }
            }
            _complete(
                job, SalaryTaskResult(state: output.baseline, applied: false));
            return;
          }
          applied = true;
          stamp = captured;
          writtenStamp = captured;
          lastApplyOutcome = PayrollApplyOutcome.written;
        } finally {
          applyingLedger = false;
        }
      }
      published = output.baseline;
      publishedSource = stamp;
      if (database != null) {
        _rememberScopeResults(database, output, const []);
      }
      lastLedgerError = null;
      if (database != null && applied) {
        _seenBusiness = salaryInputStamp(database);
        _seenObligation = salaryObligationStamp(database);
        markPayrollChangesApplied(database, captured);
        if (!payrollHasPendingChanges(database) &&
            salaryInputStamp(database) == captured) {
          markPayrollClean(database);
        }
      }
      _complete(
          job, SalaryTaskResult(state: output.baseline, applied: applied));
    } catch (error) {
      if (!job.finished &&
          job.retries < 1 &&
          job.request.purpose != SalaryPurpose.estimate) {
        job.retries++;
        _retry = job;
      } else {
        if (job.request.purpose != SalaryPurpose.estimate) {
          lastLedgerError = error;
          final db = job.request.db;
          if (db != null) markPayrollFailed(db, error);
        }
        _complete(job, SalaryTaskResult(error: error));
      }
    } finally {
      if (identical(_running, job) && job.finished) _running = null;
      if (identical(_running, job) &&
          job.retries > 0 &&
          identical(_retry, job)) {
        _running = null;
      }
      _trace(
          job.request.db, job.request.purpose.name, watch.elapsedMilliseconds);
      if (!identical(_running, job)) _pump();
    }
  }

  void _dropStaleScopeCaches(Database db) {
    final ids = {
      for (final slice in cachedPayrollScopeGraph(db).slices) slice.id,
    };
    _scopeBaselines.removeWhere((id, _) => !ids.contains(id));
    _scopeActualIds.removeWhere((id, _) => !ids.contains(id));
    _scopeProjected.removeWhere((id, _) => !ids.contains(id));
    _scopeEstimateIds.removeWhere((id, _) => !ids.contains(id));
  }

  bool _scopeStateMatchesSlice(SalaryState state, PayrollScopeSlice slice) {
    for (final row in state.sessions) {
      final institutionId =
          (row['institutionId'] ?? row['institution_id']) as String?;
      if (institutionId != null &&
          institutionId.isNotEmpty &&
          !slice.containsInstitution(institutionId)) {
        return false;
      }
    }
    return true;
  }

  void _rememberScopeResults(
    Database db,
    SalaryComputeOutput output,
    List<Map<String, Object?>> pending,
  ) {
    final graph = cachedPayrollScopeGraph(db);
    _dropStaleScopeCaches(db);
    for (final slice in graph.slices) {
      _scopeActualIds[slice.id] = payrollSliceStamp(db, slice.institutionIds);
      final scoped = output.scopeBaselines[slice.id];
      if (scoped != null && _scopeStateMatchesSlice(scoped, slice)) {
        _scopeBaselines[slice.id] = scoped;
      } else if ((graph.slices.length == 1 || graph.fallbackGlobal) &&
          _scopeStateMatchesSlice(output.baseline, slice)) {
        _scopeBaselines[slice.id] = output.baseline;
      }
      if (pending.isEmpty) continue;
      final slicePending = [
        for (final row in pending)
          if (slice.containsInstitution(row['institution_id'] as String?)) row,
      ];
      if (slicePending.isEmpty) continue;
      final projected = output.scopeProjected[slice.id] ??
          ((graph.slices.length == 1 || graph.fallbackGlobal)
              ? output.projected
              : null);
      if (projected == null) continue;
      _scopeEstimateIds[slice.id] = payrollEstimateIdentity(
        db,
        slice: slice,
        pending: slicePending,
      );
      _scopeProjected[slice.id] = projected;
    }
  }

  void _storeEstimate(
      SalaryComputeRequest request, SalaryComputeOutput output) {
    final spec = request.projection;
    if (spec == null || output.projected == null) return;
    if (spec.startDate.isNotEmpty || spec.endDate.isNotEmpty) {
      final folded = _overlayState(spec.state, spec.pending);
      _projections[spec.key] = _CachedProjection(
        request.sourceVersion,
        buildSalaryProjection(
          sessionsState: folded,
          baseline: output.baseline,
          projected: output.projected!,
          locked: spec.locked,
          sessionIds: spec.sessionIds,
          startDate: spec.startDate,
          endDate: spec.endDate,
          pending: spec.pending,
        ),
        request.db == null
            ? ''
            : estimateCacheIdentity(request.db!, spec.pending, spec.key),
        spec.pending,
      );
    }
    final amountsKey = spec.amountsKey;
    if (amountsKey != null) {
      final amounts = pendingSessionAmounts(output.projected!);
      final identity = request.db == null
          ? ''
          : estimateCacheIdentity(request.db!, spec.pending, spec.key);
      _amounts[amountsKey] = _CachedAmounts(
        request.sourceVersion,
        amounts,
        identity,
      );
      if (identity.isNotEmpty &&
          spec.pending.every((row) => amounts.containsKey(row['id']))) {
        EstimateFileCache.current?.write(identity, amounts);
      }
      if (request.db != null) {
        _rememberScopeResults(request.db!, output, spec.pending);
      }
    }
  }

  void _complete(_Job job, SalaryTaskResult result) {
    if (job.finished) return;
    job.finished = true;
    if (identical(_running, job)) _running = null;
    for (final waiter in job.waiters) {
      if (!waiter.done.isCompleted) waiter.done.complete(result);
      _futures.remove(waiter.done.future);
    }
  }

  void _dropPending(SalaryTaskResult result) {
    final pending = _pending;
    _pending = null;
    if (pending == null) return;
    for (final waiter in [
      ...pending.ledgerWaiters,
      ...pending.settlementWaiters,
      for (final queued in pending.estimates) ...queued.waiters,
    ]) {
      if (!waiter.done.isCompleted) waiter.done.complete(result);
    }
  }

  void _signalIdle() {
    if (busy) return;
    final idle = _idle;
    _idle = null;
    if (idle != null && !idle.isCompleted) idle.complete();
  }

  void _trace(Database? db, String phase, int milliseconds) {
    if (db == null) return;
    WorkspaceDiagnostics.of(db)?.event(
      'salary.compute',
      operation: phase,
      operationId: '$generation',
      milliseconds: milliseconds,
    );
  }
}

bool _sessionsBelongToSlice(
  List<Map<String, Object?>> sessions,
  PayrollScopeSlice slice,
) {
  for (final row in sessions) {
    final institutionId =
        (row['institutionId'] ?? row['institution_id']) as String?;
    if (institutionId != null &&
        institutionId.isNotEmpty &&
        !slice.containsInstitution(institutionId)) {
      return false;
    }
  }
  return true;
}

String estimateCacheIdentity(
  Database db,
  List<Map<String, Object?>> overlays,
  String key,
) {
  final graph = cachedPayrollScopeGraph(db);
  final scope = key.split('#').first;
  final overlayKey = [
    for (final row in overlays)
      '${row['id']}|${row['class_id']}|${row['institution_id']}|${row['scheduled_at']}|${row['duration_minutes']}|${row['lesson_type']}|${row['trial_kind']}',
  ].join(',');
  if (graph.slices.isEmpty) {
    final memoKey =
        '$scope|${_datasetGeneration(db)}|${payrollChangeSeq(db)}|${RulesFramework(db).today}|${RulesFramework(db).accountTimezone}|${SalaryComputeCoordinator.peek(db)?.ruleAvailabilityGeneration ?? 0}|$overlayKey';
    final coord = SalaryComputeCoordinator.peek(db);
    final cached = coord?._identityMemo[memoKey];
    if (cached != null) return cached;
    final identity = '$scope|${payrollEstimateIdentity(db, pending: overlays)}';
    coord?._identityMemo[memoKey] = identity;
    return identity;
  }
  return [
    scope,
    _datasetGeneration(db),
    for (final slice in graph.slices)
      _cachedSliceEstimateIdentity(db, slice, overlays, overlayKey),
  ].join('|');
}

String _datasetGeneration(Database db) {
  try {
    final rows = db.select('SELECT generation FROM sync_meta WHERE id=1');
    final value = rows.isEmpty ? null : rows.first['generation'];
    return value is String && value.isNotEmpty ? value : 'local';
  } catch (_) {
    return 'local';
  }
}

String _cachedSliceEstimateIdentity(
  Database db,
  PayrollScopeSlice slice,
  List<Map<String, Object?>> overlays,
  String overlayKey,
) {
  final stamp = payrollSliceStamp(db, slice.institutionIds);
  final memoKey =
      '${slice.id}|$stamp|${RulesFramework(db).today}|${RulesFramework(db).accountTimezone}|${SalaryComputeCoordinator.peek(db)?.ruleAvailabilityGeneration ?? 0}|$overlayKey';
  final coord = SalaryComputeCoordinator.peek(db);
  final cached = coord?._identityMemo[memoKey];
  if (cached != null) return cached;
  final identity = payrollEstimateIdentity(db, slice: slice, pending: overlays);
  coord?._identityMemo[memoKey] = identity;
  return identity;
}

Map<String, Object?> captureIncrementalComputeMessage(
  Database db, {
  List<Map<String, Object?>> pending = const [],
  Map<String, SalaryState> baselines = const {},
  Map<String, String> actualIds = const {},
  Map<String, SalaryState> projected = const {},
  Map<String, String> estimateIds = const {},
  SalaryState? published,
}) {
  final impact = resolvePayrollImpact(
    db,
    hasBaseline: published != null || baselines.isNotEmpty,
  );
  if (!impact.fullRebuild &&
      impact.isEmpty &&
      (published != null || baselines.isNotEmpty) &&
      pending.isEmpty) {
    return {
      'jobs': const <Map<String, Object?>>[],
      'reuseBaselines': [
        if (published != null)
          published.raw
        else
          for (final state in baselines.values) state.raw,
      ],
      'reuseProjected': const <Map<String, Object?>>[],
      'reuseScopeBaselines': {
        for (final entry in baselines.entries) entry.key: entry.value.raw,
      },
      'reuseScopeProjected': {
        for (final entry in projected.entries) entry.key: entry.value.raw,
      },
      'readSessions': 0,
      'scopeIds': [for (final id in baselines.keys) id],
      'state': const <String, Object?>{},
      'packages': const <String, String?>{},
      'pending': pending,
    };
  }
  if (impact.fullRebuild || published == null && baselines.isEmpty) {
    return captureScopedComputeMessage(
      db,
      pending: pending,
      baselines: baselines,
      actualIds: actualIds,
      projected: projected,
      estimateIds: estimateIds,
    );
  }

  if (pending.isNotEmpty) {
    return captureScopedComputeMessage(
      db,
      pending: pending,
      baselines: baselines,
      actualIds: actualIds,
      projected: projected,
      estimateIds: estimateIds,
    );
  }

  final graph = cachedPayrollScopeGraph(db);
  final currentScopeIds = {for (final slice in graph.slices) slice.id};
  final scopedBaselines = {
    for (final entry in baselines.entries)
      if (currentScopeIds.contains(entry.key)) entry.key: entry.value,
  };
  final jobs = <Map<String, Object?>>[];
  final reuseBaselines = <Map<String, Object?>>[];
  final reuseProjected = <Map<String, Object?>>[];
  final reuseScopeBaselines = <String, Map<String, Object?>>{};
  final reuseScopeProjected = <String, Map<String, Object?>>{};
  var readSessions = 0;
  for (final slice in graph.slices) {
    final affected = impact.institutionIds.any(slice.institutionIds.contains) ||
        impact.fullRebuild ||
        impact.institutionIds.isEmpty && !impact.isEmpty;
    final slicePending = [
      for (final row in pending)
        if (slice.containsInstitution(row['institution_id'] as String?)) row,
    ];
    final cachedBaseline = scopedBaselines[slice.id] ??
        (graph.slices.length == 1 ? published : null);
    final cacheUsable = cachedBaseline != null &&
        _sessionsBelongToSlice(cachedBaseline.sessions, slice);
    if (!affected && cacheUsable && slicePending.isEmpty) {
      reuseBaselines.add(cachedBaseline.raw);
      reuseScopeBaselines[slice.id] = cachedBaseline.raw;
      continue;
    }
    if (!affected &&
        cacheUsable &&
        slicePending.isNotEmpty &&
        projected[slice.id] != null) {
      reuseBaselines.add(cachedBaseline.raw);
      reuseScopeBaselines[slice.id] = cachedBaseline.raw;
      reuseProjected.add(projected[slice.id]!.raw);
      reuseScopeProjected[slice.id] = projected[slice.id]!.raw;
      continue;
    }
    if (!cacheUsable) {
      final payload = captureScopedSalaryPayload(
        db,
        slice: slice,
        pending: slicePending,
      );
      readSessions += payload['readSessions'] as int? ?? 0;
      jobs.add(payload);
      continue;
    }
    final sliceImpact = PayrollImpact(
      fullRebuild: impact.fullRebuild,
      reason: impact.reason,
      institutionIds: slice.institutionIds,
      studentIds: impact.studentIds,
      sessionIds: impact.sessionIds,
      periodMonths: impact.periodMonths,
      independentSessions: impact.independentSessions,
      needsHistory: impact.needsHistory,
      needsPeriod: impact.needsPeriod,
      needsGroup: impact.needsGroup,
      needsConversion: impact.needsConversion,
    );
    final loaded = loadIncrementalSalaryState(db, sliceImpact);
    readSessions += (loaded['sessions'] as List?)?.length ?? 0;
    final framework = RulesFramework(db);
    final packages = <String, String?>{};
    for (final keyName in ['revisions', 'groupRevisions']) {
      final rows = loaded[keyName];
      if (rows is! List) continue;
      for (final row in rows) {
        if (row is! Map) continue;
        final map = Map<String, Object?>.from(row);
        final id = map['id'];
        if (id is String) packages[id] = framework.packageText(map);
      }
    }
    jobs.add({
      'state': loaded,
      'packages': packages,
      'asOf': framework.today,
      'pending': slicePending,
      'scopeId': slice.id,
      'readSessions': (loaded['sessions'] as List?)?.length ?? 0,
      'mergeBaseline': cachedBaseline.raw,
      'impact': {
        'sessionIds': impact.sessionIds.toList(),
        'studentIds': impact.studentIds.toList(),
        'institutionIds': slice.institutionIds.toList(),
        'periodMonths': impact.periodMonths.toList(),
        'needsPeriod': impact.needsPeriod,
        'needsHistory': impact.needsHistory,
        'needsGroup': impact.needsGroup,
        'needsConversion': impact.needsConversion,
        'independentSessions': impact.independentSessions,
        'fullRebuild': impact.fullRebuild,
      },
    });
  }
  if (jobs.isEmpty) {
    return {
      'jobs': const <Map<String, Object?>>[],
      'reuseBaselines': reuseBaselines,
      'reuseProjected': reuseProjected,
      'reuseScopeBaselines': reuseScopeBaselines,
      'reuseScopeProjected': reuseScopeProjected,
      'readSessions': 0,
      'scopeIds': [for (final slice in graph.slices) slice.id],
      'pending': pending,
    };
  }
  return {
    'jobs': jobs,
    'reuseBaselines': reuseBaselines,
    'reuseProjected': reuseProjected,
    'reuseScopeBaselines': reuseScopeBaselines,
    'reuseScopeProjected': reuseScopeProjected,
    'readSessions': readSessions,
    'scopeIds': [
      for (final job in jobs)
        if (job['scopeId'] is String) job['scopeId'] as String,
    ],
    'pending': pending,
  };
}

Map<String, Object?> captureSalaryPayload(
  Database db, {
  List<Map<String, Object?>> pending = const [],
  Map<String, Object?>? state,
  RulesFramework? rules,
}) {
  final framework = rules ?? RulesFramework(db);
  final loaded = state ?? framework.loadState();
  final packages = <String, String?>{};
  for (final key in ['revisions', 'groupRevisions']) {
    final rows = loaded[key];
    if (rows is! List) continue;
    for (final row in rows) {
      if (row is! Map) continue;
      final map = Map<String, Object?>.from(row);
      final id = map['id'];
      if (id is String) packages[id] = framework.packageText(map);
    }
  }
  return {
    'state': loaded,
    'packages': packages,
    'asOf': framework.today,
    'pending': pending,
  };
}

Map<String, Object?> captureScopedComputeMessage(
  Database db, {
  List<Map<String, Object?>> pending = const [],
  Map<String, SalaryState> baselines = const {},
  Map<String, String> actualIds = const {},
  Map<String, SalaryState> projected = const {},
  Map<String, String> estimateIds = const {},
}) {
  final graph = cachedPayrollScopeGraph(db);
  if (graph.slices.isEmpty || graph.fallbackGlobal) {
    final captured = captureSalaryPayload(db, pending: pending);
    return {
      ...captured,
      'readSessions': (captured['state'] as Map)['sessions'] is List
          ? ((captured['state'] as Map)['sessions'] as List).length
          : 0,
      'scopeIds': [for (final slice in graph.slices) slice.id],
    };
  }
  final jobs = <Map<String, Object?>>[];
  final reuseBaselines = <Map<String, Object?>>[];
  final reuseProjected = <Map<String, Object?>>[];
  final reuseScopeBaselines = <String, Map<String, Object?>>{};
  final reuseScopeProjected = <String, Map<String, Object?>>{};
  final scopeIds = <String>[];
  var readSessions = 0;
  for (final slice in graph.slices) {
    scopeIds.add(slice.id);
    final actualId = payrollSliceStamp(db, slice.institutionIds);
    final slicePending = [
      for (final row in pending)
        if (slice.containsInstitution(row['institution_id'] as String?)) row,
    ];
    final estimateId = slicePending.isEmpty
        ? ''
        : payrollEstimateIdentity(db, slice: slice, pending: slicePending);
    final cachedBaseline = baselines[slice.id];
    final actualUnchanged =
        cachedBaseline != null && actualIds[slice.id] == actualId;
    if (slicePending.isNotEmpty &&
        projected[slice.id] != null &&
        estimateIds[slice.id] == estimateId) {
      if (cachedBaseline != null) {
        reuseBaselines.add(cachedBaseline.raw);
        reuseScopeBaselines[slice.id] = cachedBaseline.raw;
      }
      reuseProjected.add(projected[slice.id]!.raw);
      reuseScopeProjected[slice.id] = projected[slice.id]!.raw;
      continue;
    }
    if (slicePending.isEmpty && actualUnchanged) {
      reuseBaselines.add(cachedBaseline.raw);
      reuseScopeBaselines[slice.id] = cachedBaseline.raw;
      continue;
    }
    final payload = captureScopedSalaryPayload(
      db,
      slice: slice,
      pending: slicePending,
    );
    readSessions += payload['readSessions'] as int? ?? 0;
    jobs.add({
      ...payload,
      if (actualUnchanged) 'baseline': cachedBaseline.raw,
      if (actualUnchanged) 'skipBaseline': slicePending.isEmpty,
    });
  }
  if (jobs.isEmpty) {
    return {
      'jobs': const <Map<String, Object?>>[],
      'reuseBaselines': reuseBaselines,
      'reuseProjected': reuseProjected,
      'reuseScopeBaselines': reuseScopeBaselines,
      'reuseScopeProjected': reuseScopeProjected,
      'readSessions': 0,
      'scopeIds': scopeIds,
      'state': const <String, Object?>{},
      'packages': const <String, String?>{},
      'pending': pending,
    };
  }
  return {
    'jobs': jobs,
    'reuseBaselines': reuseBaselines,
    'reuseProjected': reuseProjected,
    'reuseScopeBaselines': reuseScopeBaselines,
    'reuseScopeProjected': reuseScopeProjected,
    'readSessions': readSessions,
    'scopeIds': [
      for (final job in jobs)
        if (job['scopeId'] is String) job['scopeId'] as String,
    ],
    'pending': pending,
  };
}

Set<String> lockedSalaryPeriods(Database db) {
  try {
    if (!salaryTableExists(db, 'salary_period_records')) {
      return {};
    }
    return db
        .select(
          "SELECT scope_id, period_key, line_id FROM salary_period_records WHERE status IN ('locked', 'settled')",
        )
        .map((row) =>
            '${row['scope_id']}\u0000${row['period_key']}\u0000${row['line_id']}')
        .toSet();
  } on SalaryReadException {
    rethrow;
  } on SqliteException catch (error) {
    throw SalaryReadException('locked-query-failed', error);
  }
}

Map<String, Object?> _overlayState(
  Map<String, Object?> state,
  List<Map<String, Object?>> pending,
) {
  final copy = {
    for (final entry in state.entries) entry.key: entry.value,
  };
  final sessions = <Object?, Map<String, Object?>>{
    for (final row in (copy['sessions'] as List? ?? const []))
      if (row is Map) row['id']: Map<String, Object?>.from(row),
  };
  for (final overlay in pending) {
    final id = overlay['id'];
    sessions[id] = {...?sessions[id], ...overlay};
  }
  copy['sessions'] = sessions.values.toList();
  return copy;
}

class PayrollPersistState {
  const PayrollPersistState({
    required this.dirty,
    this.inputStamp,
    this.obligationStamp,
    this.lastError,
  });
  final bool dirty;
  final int? inputStamp;
  final int? obligationStamp;
  final String? lastError;
}

void ensurePayrollState(Database db) {
  if (payrollDatabaseReadonly(db)) return;
  db.execute('''
    CREATE TABLE IF NOT EXISTS salary_payroll_state (
      id INTEGER PRIMARY KEY CHECK (id = 1),
      input_stamp INTEGER,
      obligation_stamp INTEGER,
      dirty INTEGER NOT NULL DEFAULT 1,
      last_error TEXT,
      updated_at TEXT
    )
  ''');
  db.execute(
    'INSERT OR IGNORE INTO salary_payroll_state (id, dirty) VALUES (1, 1)',
  );
}

PayrollPersistState readPayrollState(Database db) {
  ensurePayrollState(db);
  try {
    final rows = db.select('SELECT * FROM salary_payroll_state WHERE id = 1');
    if (rows.isEmpty) {
      return const PayrollPersistState(dirty: true);
    }
    final row = rows.first;
    return PayrollPersistState(
      dirty: (row['dirty'] as int? ?? 1) != 0,
      inputStamp: row['input_stamp'] as int?,
      obligationStamp: row['obligation_stamp'] as int?,
      lastError: row['last_error'] as String?,
    );
  } on SqliteException {
    return const PayrollPersistState(dirty: true);
  }
}

void markPayrollDirty(Database db) {
  if (payrollDatabaseReadonly(db)) return;
  ensurePayrollState(db);
  db.execute(
    "UPDATE salary_payroll_state SET dirty = 1, updated_at = ? WHERE id = 1",
    [DateTime.now().toUtc().toIso8601String()],
  );
}

void markPayrollClean(Database db) {
  if (payrollDatabaseReadonly(db)) return;
  ensurePayrollState(db);
  db.execute(
    'UPDATE salary_payroll_state SET dirty = 0, input_stamp = ?, obligation_stamp = ?, last_error = NULL, updated_at = ? WHERE id = 1',
    [
      payrollChangeSeq(db),
      payrollChangeSeq(db),
      DateTime.now().toUtc().toIso8601String(),
    ],
  );
}

void markPayrollFailed(Database db, Object error) {
  if (payrollDatabaseReadonly(db)) return;
  ensurePayrollState(db);
  db.execute(
    'UPDATE salary_payroll_state SET dirty = 1, last_error = ?, updated_at = ? WHERE id = 1',
    [error.runtimeType.toString(), DateTime.now().toUtc().toIso8601String()],
  );
}

Future<SalaryComputeOutput> _computeOffUi(SalaryComputeRequest request) async {
  var payload = Map<String, Object?>.from(
    request.payload['isolateCapture'] == true
        ? request.payload
        : (request.payloadBuilder?.call() ?? request.payload),
  );
  if (request.payload['baseline'] != null) {
    payload['baseline'] = request.payload['baseline'];
  }
  final raw = await Isolate.run(() {
    if (payload['isolateCapture'] == true) {
      final path = payload['dbPath'] as String;
      final db = sqlite3.open(path);
      try {
        installOfficialRuleSnapshot(payload['officialPackages']);
        db.execute('PRAGMA busy_timeout = 15000');
        db.execute('PRAGMA journal_mode = WAL');
        db.execute('PRAGMA query_only = ON');
        db.execute('BEGIN');
        final pending = [
          for (final row in (payload['pending'] as List? ?? const []))
            if (row is Map) Map<String, Object?>.from(row),
        ];
        final captured = captureIncrementalComputeMessage(
          db,
          pending: pending,
          baselines: {
            if (payload['baselines'] is Map)
              for (final entry in (payload['baselines'] as Map).entries)
                if (entry.value is Map)
                  entry.key.toString(): SalaryState(
                      Map<String, Object?>.from(entry.value as Map)),
          },
          actualIds: {
            if (payload['actualIds'] is Map)
              for (final entry in (payload['actualIds'] as Map).entries)
                entry.key.toString(): '${entry.value}',
          },
          projected: {
            if (payload['projected'] is Map)
              for (final entry in (payload['projected'] as Map).entries)
                if (entry.value is Map)
                  entry.key.toString(): SalaryState(
                      Map<String, Object?>.from(entry.value as Map)),
          },
          estimateIds: {
            if (payload['estimateIds'] is Map)
              for (final entry in (payload['estimateIds'] as Map).entries)
                entry.key.toString(): '${entry.value}',
          },
          published: payload['published'] is Map
              ? SalaryState(
                  Map<String, Object?>.from(payload['published'] as Map))
              : null,
        );
        final locked = lockedSalaryPeriods(db);
        db.execute('COMMIT');
        return {
          ...runSalaryCompute(captured),
          'locked': locked.toList(),
        };
      } finally {
        db.dispose();
      }
    }
    return runSalaryCompute(payload);
  });
  if (raw['ok'] != true) {
    throw StateError(raw['error'] as String? ?? 'salary compute failed');
  }
  final baseline = SalaryState(_stringMap(raw['baseline'] as Map));
  final projectedRaw = raw['projected'];
  final projected =
      projectedRaw is Map ? SalaryState(_stringMap(projectedRaw)) : null;
  Map<String, SalaryState> scopesOf(Object? raw) => {
        if (raw is Map)
          for (final entry in raw.entries)
            if (entry.value is Map)
              entry.key.toString(): SalaryState(_stringMap(entry.value as Map)),
      };
  return SalaryComputeOutput(
    baseline,
    projected,
    raw['engineCalls'] as int? ?? 1,
    raw['reusedBaseline'] == true,
    scopesOf(raw['scopeBaselines']),
    scopesOf(raw['scopeProjected']),
    raw['readSessions'] as int? ?? 0,
    [
      for (final id in (raw['scopeIds'] as List? ?? const []))
        if (id is String) id,
    ],
    {
      for (final id in (raw['locked'] as List? ?? const []))
        if (id is String) id,
    },
  );
}

Map<String, Object?> _stringMap(Map raw) => {
      for (final entry in raw.entries)
        entry.key.toString(): _stringValue(entry.value),
    };

Object? _stringValue(Object? value) {
  if (value is Map) return _stringMap(value);
  if (value is List) return [for (final item in value) _stringValue(item)];
  return value;
}

List<SalaryRecord>? _recordsWithoutEngine(
    Database db, List<SalaryRecord> legacy) {
  final kept = RulesFramework.keptSessionAmounts(db);
  final scoped = !RulesScope.of(db).isEmpty;
  if (!scoped && kept.isEmpty) return legacy;
  final coord = SalaryComputeCoordinator.peek(db);
  final rules = RulesFramework(db);
  if (coord?.published != null &&
      (coord!.publishedSource == salarySourceStamp(db) ||
          !payrollHasPendingChanges(db))) {
    final salaries = rules.sessionSalaries(coord.published);
    final priced = {
      for (final item in salaries.values)
        if (item.status != 'frozen') item.sessionId,
    };
    return [
      for (final record in legacy)
        if (!priced.contains(record.sessionId) &&
            !kept.containsKey(record.sessionId))
          record,
      if (scoped) ...rules.salaryRecords(salaries: salaries),
      for (final entry in kept.entries)
        SalaryRecord(
          id: 'kept:${entry.key}',
          sessionId: entry.key,
          calculatedAmount: entry.value / 100,
          adjustedAmount: null,
          isSettled: true,
        ),
    ];
  }
  if (!scoped) {
    return [
      for (final record in legacy)
        if (!kept.containsKey(record.sessionId)) record,
      for (final entry in kept.entries)
        SalaryRecord(
          id: 'kept:${entry.key}',
          sessionId: entry.key,
          calculatedAmount: entry.value / 100,
          adjustedAmount: null,
          isSettled: true,
        ),
    ];
  }
  final sums = <String, int>{};
  final settled = <String, bool>{};
  for (final entry in rules.activeEntries().values) {
    if (entry['source_type'] != 'session') continue;
    final id = entry['source_id'] as String;
    sums[id] = (sums[id] ?? 0) + (entry['amount_fen'] as int);
    if (entry['status'] == 'settled') settled[id] = true;
  }
  final snapshots = readActiveSalarySessionSnapshots(db);
  final occupied = {...sums.keys, ...kept.keys};
  final previewOccupied = {...occupied, ...snapshots.keys};
  return [
    for (final record in legacy)
      if (!previewOccupied.contains(record.sessionId) &&
          !readLocalSalaryPreview(db).containsKey(record.sessionId))
        record,
    for (final entry in sums.entries)
      if (!kept.containsKey(entry.key))
        SalaryRecord(
          id: 'ledger:${entry.key}',
          sessionId: entry.key,
          calculatedAmount: entry.value / 100,
          adjustedAmount: null,
          isSettled: settled[entry.key] == true,
        ),
    ...snapshotSalaryRecords(db, occupied: occupied),
    ...localPreviewSalaryRecords(db, occupied: previewOccupied),
    for (final entry in kept.entries)
      SalaryRecord(
        id: 'kept:${entry.key}',
        sessionId: entry.key,
        calculatedAmount: entry.value / 100,
        adjustedAmount: null,
        isSettled: true,
      ),
  ];
}
