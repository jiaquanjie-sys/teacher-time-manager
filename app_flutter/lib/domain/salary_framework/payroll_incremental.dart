import 'package:salary_rules/salary_rules.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/domain/salary_framework/payroll_scope.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';

const payrollCacheFormat = 1;

class PayrollChange {
  const PayrollChange({
    required this.id,
    required this.kind,
    this.entityId,
    this.institutionId,
    this.studentId,
    this.beforeInstitutionId,
    this.afterInstitutionId,
    this.beforeStudentId,
    this.afterStudentId,
    this.beforeStatus,
    this.afterStatus,
    this.occurredAt,
  });

  final int id;
  final String kind;
  final String? entityId;
  final String? institutionId;
  final String? studentId;
  final String? beforeInstitutionId;
  final String? afterInstitutionId;
  final String? beforeStudentId;
  final String? afterStudentId;
  final String? beforeStatus;
  final String? afterStatus;
  final String? occurredAt;
}

class PayrollImpact {
  const PayrollImpact({
    required this.fullRebuild,
    required this.reason,
    required this.institutionIds,
    required this.studentIds,
    required this.sessionIds,
    required this.periodMonths,
    required this.independentSessions,
    required this.needsHistory,
    required this.needsPeriod,
    required this.needsGroup,
    required this.needsConversion,
  });

  final bool fullRebuild;
  final String reason;
  final Set<String> institutionIds;
  final Set<String> studentIds;
  final Set<String> sessionIds;
  final Set<String> periodMonths;
  final bool independentSessions;
  final bool needsHistory;
  final bool needsPeriod;
  final bool needsGroup;
  final bool needsConversion;

  bool get isEmpty =>
      !fullRebuild &&
      institutionIds.isEmpty &&
      studentIds.isEmpty &&
      sessionIds.isEmpty;
}

class _GraphMemo {
  _GraphMemo(this.key, this.graph);
  final String key;
  final PayrollScopeGraph graph;
}

final _graphMemo = Expando<_GraphMemo>();
final _depsMemo = <String, PayrollRuleDeps>{};

bool payrollDatabaseReadonly(Database db) {
  try {
    if (db.select('PRAGMA query_only').first.values.first == 1) return true;
  } catch (_) {}
  try {
    db.execute('SAVEPOINT payroll_readonly_probe');
    db.execute('RELEASE payroll_readonly_probe');
    return false;
  } on SqliteException {
    return true;
  }
}

void ensurePayrollIncrementalSchema(Database db) {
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
  final columns = {
    for (final row in db.select('PRAGMA table_info(salary_payroll_state)'))
      row['name'] as String,
  };
  void addColumn(String name, String sql) {
    if (!columns.contains(name)) db.execute(sql);
  }

  addColumn(
    'change_seq',
    'ALTER TABLE salary_payroll_state ADD COLUMN change_seq INTEGER NOT NULL DEFAULT 0',
  );
  addColumn(
    'applied_seq',
    'ALTER TABLE salary_payroll_state ADD COLUMN applied_seq INTEGER NOT NULL DEFAULT 0',
  );
  addColumn(
    'applying',
    'ALTER TABLE salary_payroll_state ADD COLUMN applying INTEGER NOT NULL DEFAULT 0',
  );
  addColumn(
    'graph_key',
    'ALTER TABLE salary_payroll_state ADD COLUMN graph_key TEXT',
  );
  addColumn(
    'cache_format',
    'ALTER TABLE salary_payroll_state ADD COLUMN cache_format INTEGER NOT NULL DEFAULT 1',
  );
  db.execute('''
    CREATE TABLE IF NOT EXISTS salary_payroll_changes (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      kind TEXT NOT NULL,
      entity_id TEXT,
      institution_id TEXT,
      student_id TEXT,
      before_institution_id TEXT,
      after_institution_id TEXT,
      before_student_id TEXT,
      after_student_id TEXT,
      before_status TEXT,
      after_status TEXT,
      occurred_at TEXT,
      created_at TEXT NOT NULL
    )
  ''');
}

bool payrollChangeTrackingReady(Database db) {
  try {
    return db
        .select(
          "SELECT 1 FROM sqlite_master WHERE type = 'trigger' AND name = 'payroll_session_au'",
        )
        .isNotEmpty;
  } on SqliteException {
    return false;
  }
}

int payrollChangeSeq(Database db) {
  ensurePayrollIncrementalSchema(db);
  if (!payrollChangeTrackingReady(db)) {
    return payrollIdentityStamp(
      '${payrollActualIdentity(db)}|${payrollObligationIdentity(db)}',
    );
  }
  final rows =
      db.select('SELECT change_seq FROM salary_payroll_state WHERE id = 1');
  return rows.isEmpty ? 0 : (rows.first['change_seq'] as int? ?? 0);
}

int payrollAppliedSeq(Database db) {
  ensurePayrollIncrementalSchema(db);
  final rows =
      db.select('SELECT applied_seq FROM salary_payroll_state WHERE id = 1');
  return rows.isEmpty ? 0 : (rows.first['applied_seq'] as int? ?? 0);
}

String payrollSliceStamp(Database db, Iterable<String> institutionIds) {
  ensurePayrollIncrementalSchema(db);
  final ids = {
    for (final id in institutionIds)
      if (id.trim().isNotEmpty) id,
  };
  final changes = readPayrollChanges(db);
  if (changes.isEmpty) return '${payrollAppliedSeq(db)}';
  final structural = changes.any((change) =>
      change.kind == 'rule' ||
      change.kind == 'group' ||
      change.kind == 'institution' ||
      change.kind == 'preference');
  if (structural) {
    final hits = changes.any((change) {
      if (change.kind != 'rule' &&
          change.kind != 'group' &&
          change.kind != 'institution' &&
          change.kind != 'preference') {
        return false;
      }
      final institutionId = change.institutionId;
      return institutionId == null ||
          institutionId.isEmpty ||
          ids.contains(institutionId);
    });
    if (hits || ids.isEmpty) return '${payrollChangeSeq(db)}';
  }
  for (final change in changes) {
    for (final id in [
      change.institutionId,
      change.beforeInstitutionId,
      change.afterInstitutionId,
    ]) {
      if (id != null && ids.contains(id)) return '${payrollChangeSeq(db)}';
    }
  }
  return '${payrollAppliedSeq(db)}';
}

bool payrollHasPendingChanges(Database db) {
  ensurePayrollIncrementalSchema(db);
  try {
    final rows = db.select('SELECT 1 FROM salary_payroll_changes LIMIT 1');
    if (rows.isNotEmpty) return true;
  } on SqliteException {
    final dirty =
        db.select('SELECT dirty FROM salary_payroll_state WHERE id = 1');
    return dirty.isEmpty || (dirty.first['dirty'] as int? ?? 1) != 0;
  }
  return payrollChangeSeq(db) != payrollAppliedSeq(db);
}

List<PayrollChange> readPayrollChanges(Database db) {
  ensurePayrollIncrementalSchema(db);
  try {
    return [
      for (final row
          in db.select('SELECT * FROM salary_payroll_changes ORDER BY id'))
        PayrollChange(
          id: row['id'] as int,
          kind: '${row['kind']}',
          entityId: row['entity_id'] as String?,
          institutionId: row['institution_id'] as String?,
          studentId: row['student_id'] as String?,
          beforeInstitutionId: row['before_institution_id'] as String?,
          afterInstitutionId: row['after_institution_id'] as String?,
          beforeStudentId: row['before_student_id'] as String?,
          afterStudentId: row['after_student_id'] as String?,
          beforeStatus: row['before_status'] as String?,
          afterStatus: row['after_status'] as String?,
          occurredAt: row['occurred_at'] as String?,
        ),
    ];
  } on SqliteException {
    return const [];
  }
}

void setPayrollApplying(Database db, bool applying) {
  if (payrollDatabaseReadonly(db)) return;
  ensurePayrollIncrementalSchema(db);
  db.execute(
    'UPDATE salary_payroll_state SET applying = ? WHERE id = 1',
    [applying ? 1 : 0],
  );
}

/// 崩溃后可能留下 applying=1，会抑制后续输入跟踪。启动时恢复，不直接清 dirty。
void recoverPayrollApplying(Database db) {
  if (payrollDatabaseReadonly(db)) return;
  try {
    final tables = db.select(
        "SELECT 1 FROM sqlite_master WHERE type='table' AND name='salary_payroll_state'");
    if (tables.isEmpty) return;
    final columns = {
      for (final row in db.select('PRAGMA table_info(salary_payroll_state)'))
        row['name'] as String,
    };
    if (!columns.contains('applying')) return;
    final rows =
        db.select('SELECT applying FROM salary_payroll_state WHERE id = 1');
    if (rows.isEmpty || (rows.first['applying'] as int? ?? 0) == 0) return;
    db.execute(
      "UPDATE salary_payroll_state SET applying = 0, dirty = 1, updated_at = ? WHERE id = 1",
      [DateTime.now().toUtc().toIso8601String()],
    );
  } on SqliteException {
    return;
  }
}

void markPayrollChangesApplied(Database db, int capturedSeq) {
  if (payrollDatabaseReadonly(db)) return;
  ensurePayrollIncrementalSchema(db);
  final current = payrollChangeSeq(db);
  if (current != capturedSeq) {
    db.execute(
      'UPDATE salary_payroll_state SET dirty = 1, updated_at = ? WHERE id = 1',
      [DateTime.now().toUtc().toIso8601String()],
    );
    return;
  }
  db.execute('DELETE FROM salary_payroll_changes');
  db.execute(
    'UPDATE salary_payroll_state SET dirty = 0, applied_seq = ?, last_error = NULL, updated_at = ? WHERE id = 1',
    [capturedSeq, DateTime.now().toUtc().toIso8601String()],
  );
}

String? payrollDatabasePath(Database db) {
  try {
    for (final row in db.select('PRAGMA database_list')) {
      if (row['name'] == 'main') {
        final file = '${row['file'] ?? ''}';
        if (file.isNotEmpty) return file;
      }
    }
  } catch (_) {}
  return null;
}

PayrollRuleDeps cachedPayrollRuleDeps(String? packageText) {
  if (packageText == null || packageText.isEmpty)
    return PayrollRuleDeps.unknown;
  return _depsMemo.putIfAbsent(
      packageText, () => inspectPayrollRuleDeps(packageText));
}

String payrollGraphKey(Database db) {
  ensurePayrollIncrementalSchema(db);
  final institutions = _rows(
    db,
    "SELECT id, calc_mode, calculation_group_id FROM salary_institutions ORDER BY id",
  );
  final revisions = _rows(
    db,
    'SELECT id, institution_id, package_id, version, content_hash FROM institution_rule_revisions ORDER BY id',
  );
  final memberships = _rows(
    db,
    'SELECT institution_id, group_id, action, effective_from FROM salary_group_membership_events ORDER BY id',
  );
  final cross = _rows(
    db,
    '''
    SELECT student_id, GROUP_CONCAT(institution_id) AS institutions
    FROM salary_payroll_student_institutions
    GROUP BY student_id
    HAVING COUNT(*) > 1
    ORDER BY student_id
    ''',
  );
  final conversions = _rows(
    db,
    'SELECT trial_session_id, from_institution_id, to_institution_id FROM salary_payroll_conversions ORDER BY trial_session_id',
  );
  return digestOf({
    'institutions': institutions,
    'revisions': revisions,
    'memberships': memberships,
    'cross': cross,
    'conversions': conversions,
    'format': payrollCacheFormat,
  });
}

PayrollScopeGraph cachedPayrollScopeGraph(Database db) {
  ensurePayrollIncrementalSchema(db);
  _ensureRelationCache(db);
  final key = payrollGraphKey(db);
  final memo = _graphMemo[db];
  if (memo != null && memo.key == key) return memo.graph;
  final graph = buildPayrollScopeGraph(db);
  _graphMemo[db] = _GraphMemo(key, graph);
  if (!payrollDatabaseReadonly(db)) {
    try {
      db.execute(
        'UPDATE salary_payroll_state SET graph_key = ? WHERE id = 1',
        [key],
      );
    } catch (_) {}
  }
  return graph;
}

void invalidatePayrollGraphCache(Database db) {
  _graphMemo[db] = null;
}

PayrollImpact resolvePayrollImpact(
  Database db, {
  required bool hasBaseline,
}) {
  ensurePayrollIncrementalSchema(db);
  if (!hasBaseline) {
    return const PayrollImpact(
      fullRebuild: true,
      reason: '尚无完整基线，执行完整核算',
      institutionIds: {},
      studentIds: {},
      sessionIds: {},
      periodMonths: {},
      independentSessions: false,
      needsHistory: true,
      needsPeriod: true,
      needsGroup: true,
      needsConversion: true,
    );
  }
  final changes = readPayrollChanges(db);
  if (changes.isEmpty) {
    final dirty =
        db.select('SELECT dirty FROM salary_payroll_state WHERE id = 1');
    if (dirty.isEmpty || (dirty.first['dirty'] as int? ?? 1) != 0) {
      return const PayrollImpact(
        fullRebuild: true,
        reason: '账本标记未完成且缺少变更明细，执行完整核算',
        institutionIds: {},
        studentIds: {},
        sessionIds: {},
        periodMonths: {},
        independentSessions: false,
        needsHistory: true,
        needsPeriod: true,
        needsGroup: true,
        needsConversion: true,
      );
    }
    return const PayrollImpact(
      fullRebuild: false,
      reason: '',
      institutionIds: {},
      studentIds: {},
      sessionIds: {},
      periodMonths: {},
      independentSessions: true,
      needsHistory: false,
      needsPeriod: false,
      needsGroup: false,
      needsConversion: false,
    );
  }

  final institutions = <String>{};
  final students = <String>{};
  final sessions = <String>{};
  final months = <String>{};
  var structural = false;
  var unknown = false;
  for (final change in changes) {
    switch (change.kind) {
      case 'rule':
      case 'group':
      case 'institution':
      case 'preference':
        structural = true;
        break;
      case 'student':
      case 'field':
      case 'obligation':
      case 'session':
        break;
      default:
        unknown = true;
    }
    for (final id in [
      change.institutionId,
      change.beforeInstitutionId,
      change.afterInstitutionId,
    ]) {
      if (id != null && id.isNotEmpty) institutions.add(id);
    }
    for (final id in [
      change.studentId,
      change.beforeStudentId,
      change.afterStudentId,
    ]) {
      if (id != null && id.isNotEmpty) students.add(id);
    }
    if (change.kind == 'session' && change.entityId != null) {
      sessions.add(change.entityId!);
    }
    final occurred = change.occurredAt;
    if (occurred != null && occurred.length >= 7) {
      months.add(occurred.substring(0, 7));
    }
  }

  if (unknown) {
    return PayrollImpact(
      fullRebuild: true,
      reason: '存在无法识别的变更类型，保守完整核算',
      institutionIds: institutions,
      studentIds: students,
      sessionIds: sessions,
      periodMonths: months,
      independentSessions: false,
      needsHistory: true,
      needsPeriod: true,
      needsGroup: true,
      needsConversion: true,
    );
  }

  final graph = cachedPayrollScopeGraph(db);
  final scopeIds = graph.scopeIdsForInstitutions(institutions);
  final scopedInstitutions = <String>{
    for (final slice in graph.slices)
      if (scopeIds.contains(slice.id) || graph.fallbackGlobal)
        ...slice.institutionIds,
  };
  if (scopedInstitutions.isEmpty) scopedInstitutions.addAll(institutions);

  var needsHistory = false;
  var needsPeriod = false;
  var needsGroup = false;
  var needsConversion = false;
  var parsed = true;
  for (final institutionId in scopedInstitutions) {
    final deps = _institutionDeps(db, institutionId);
    if (!deps.parsed) parsed = false;
    if (deps.crossInstitutionHours) needsHistory = true;
    if (deps.hasPeriod) needsPeriod = true;
    if (deps.groupScoped || deps.readsGroupHours) needsGroup = true;
    if (deps.hasConversionReward) needsConversion = true;
  }
  if (structural || !parsed || graph.fallbackGlobal) {
    return PayrollImpact(
      fullRebuild: false,
      reason: structural ? '规则、计薪组或机构结构变化，重算受影响范围' : '规则依赖无法完整解析，扩大到受影响范围',
      institutionIds: scopedInstitutions.isEmpty
          ? {
              for (final slice in graph.slices) ...slice.institutionIds,
            }
          : scopedInstitutions,
      studentIds: students,
      sessionIds: sessions,
      periodMonths: months,
      independentSessions: false,
      needsHistory: true,
      needsPeriod: true,
      needsGroup: needsGroup || structural,
      needsConversion: true,
    );
  }

  final conversionTouched =
      needsConversion && _conversionTouched(db, sessions, students, changes);
  if (conversionTouched) {
    _expandConversionStudents(db, sessions, students, scopedInstitutions);
  }

  final independent =
      !needsHistory && !needsPeriod && !needsGroup && !conversionTouched;
  return PayrollImpact(
    fullRebuild: false,
    reason: independent ? '固定单价课次，只重算本次变化课次' : '按累计、期间、计薪组或转化依赖扩大范围',
    institutionIds: scopedInstitutions,
    studentIds: students,
    sessionIds: sessions,
    periodMonths: months,
    independentSessions:
        independent && changes.every((change) => change.kind == 'session'),
    needsHistory: needsHistory,
    needsPeriod: needsPeriod,
    needsGroup: needsGroup,
    needsConversion: conversionTouched,
  );
}

bool _conversionTouched(
  Database db,
  Set<String> sessions,
  Set<String> students,
  List<PayrollChange> changes,
) {
  if (changes.any((change) =>
      change.kind == 'session' &&
      (change.beforeStatus == 'completed' ||
          change.afterStatus == 'completed') &&
      change.entityId != null)) {
    if (sessions.isNotEmpty) {
      final placeholders = List.filled(sessions.length, '?').join(',');
      final hits = _rows(
        db,
        'SELECT 1 FROM salary_payroll_conversions WHERE trial_session_id IN ($placeholders) OR to_class_id IN (SELECT class_id FROM tutoring_sessions WHERE id IN ($placeholders)) LIMIT 1',
        [...sessions, ...sessions],
      );
      if (hits.isNotEmpty) return true;
      final trials = _rows(
        db,
        "SELECT 1 FROM tutoring_sessions WHERE id IN ($placeholders) AND lesson_type = 'trial' LIMIT 1",
        sessions.toList(),
      );
      if (trials.isNotEmpty) return true;
    }
  }
  if (students.isNotEmpty) {
    final placeholders = List.filled(students.length, '?').join(',');
    final hits = _rows(
      db,
      'SELECT 1 FROM salary_payroll_conversions WHERE to_class_id IN ($placeholders) LIMIT 1',
      students.toList(),
    );
    if (hits.isNotEmpty) return true;
  }
  return false;
}

Map<String, Object?> loadIncrementalSalaryState(
  Database db,
  PayrollImpact impact, {
  RulesFramework? rules,
}) {
  if (impact.fullRebuild || impact.institutionIds.isEmpty) {
    return loadScopedSalaryState(db, impact.institutionIds, rules: rules);
  }
  if (impact.independentSessions && impact.sessionIds.isNotEmpty) {
    return _loadSessionsByIds(db, impact, rules: rules);
  }
  if (impact.needsHistory && !impact.needsPeriod && !impact.needsGroup) {
    return _loadStudentHistory(db, impact, rules: rules);
  }
  if (impact.needsPeriod &&
      impact.periodMonths.isNotEmpty &&
      !impact.needsGroup) {
    return _loadPeriodWindow(db, impact, rules: rules);
  }
  return loadScopedSalaryState(db, impact.institutionIds, rules: rules);
}

SalaryState mergeIncrementalSalaryState({
  required SalaryState baseline,
  required SalaryState computed,
  required PayrollImpact impact,
}) {
  if (impact.fullRebuild) return computed;
  final replaceSessions = <String>{
    ...impact.sessionIds,
    for (final row in computed.sessions)
      if (row['sessionId'] is String) row['sessionId'] as String,
  };
  final replaceStudents = impact.studentIds;
  bool replaceSession(Map<String, Object?> row) {
    final id = row['sessionId'];
    if (id is String && replaceSessions.contains(id)) return true;
    if (impact.independentSessions) return false;
    final studentId = row['studentId'];
    if (impact.needsHistory &&
        studentId is String &&
        replaceStudents.contains(studentId)) {
      if (!impact.needsPeriod) return true;
      final date = '${row['date'] ?? ''}';
      return impact.periodMonths.any(date.startsWith);
    }
    if (impact.needsPeriod) {
      final date = '${row['date'] ?? ''}';
      final institutionId = row['institutionId'];
      return impact.institutionIds.contains(institutionId) &&
          impact.periodMonths.any(date.startsWith);
    }
    return false;
  }

  final sessions = [
    for (final row in baseline.sessions)
      if (!replaceSession(row)) row,
    for (final row in computed.sessions)
      if (replaceSession(row) ||
          !baseline.sessions.any((old) => old['sessionId'] == row['sessionId']))
        row,
  ]..sort((a, b) => '${a['sessionId']}'.compareTo('${b['sessionId']}'));

  bool replacePeriod(Map<String, Object?> row) {
    if (impact.fullRebuild) return true;
    final scopeId = '${row['scopeId'] ?? ''}';
    final periodKey = '${row['periodKey'] ?? ''}';
    if (impact.institutionIds.contains(scopeId) || impact.needsGroup) {
      if (impact.periodMonths.isEmpty)
        return impact.needsPeriod || impact.needsGroup;
      return impact.periodMonths.any(periodKey.contains);
    }
    return false;
  }

  final periods = [
    for (final row in baseline.periods)
      if (!replacePeriod(row)) row,
    for (final row in computed.periods) row,
  ];
  final obligations = [
    for (final row in baseline.obligations)
      if (!_obligationTouched(row, impact)) row,
    for (final row in computed.obligations) row,
  ];
  return SalaryState({
    'sessions': sessions,
    'periods': periods,
    'redemptions': [
      for (final row in baseline.redemptions)
        if (!_redemptionTouched(row, impact, computed)) row,
      ...computed.redemptions,
    ],
    'obligations': obligations,
    'obligationEvents': [
      ...baseline.obligationEvents,
      for (final row in computed.obligationEvents)
        if (!baseline.obligationEvents.any((old) => old['id'] == row['id']))
          row,
    ],
    'blocked': [
      for (final row in baseline.blocked)
        if (!replaceSessions.contains(row['sessionId'])) row,
      ...computed.blocked,
    ],
    'problems':
        computed.problems.isEmpty ? baseline.problems : computed.problems,
    'frozen': {
      ...baseline.frozen.where((id) => !replaceSessions.contains(id)),
      ...computed.frozen,
    }.toList(),
    'resultHash': digestOf({
      'sessions': [
        for (final row in sessions)
          [row['sessionId'], row['outputHash'], row['totalFen']],
      ],
      'periods': [
        for (final row in periods)
          [row['scopeId'], row['periodKey'], row['outputHash']],
      ],
    }),
  });
}

bool _redemptionTouched(
  Map<String, Object?> row,
  PayrollImpact impact,
  SalaryState computed,
) {
  final sourceId = row['sourceId'] ?? row['id'];
  if (sourceId != null &&
      computed.redemptions.any(
        (item) => (item['sourceId'] ?? item['id']) == sourceId,
      )) {
    return true;
  }
  if (_obligationTouched(row, impact)) return true;
  final sessionId = row['sessionId'];
  return sessionId is String && impact.sessionIds.contains(sessionId);
}

bool _obligationTouched(Map<String, Object?> row, PayrollImpact impact) {
  final institutionId = row['institutionId'] ?? row['institution_id'];
  final studentId = row['studentId'] ?? row['student_id'];
  if (institutionId is String &&
      impact.institutionIds.contains(institutionId)) {
    if (impact.needsConversion || impact.studentIds.isEmpty) return true;
    return studentId is String && impact.studentIds.contains(studentId);
  }
  return false;
}

PayrollRuleDeps _institutionDeps(Database db, String institutionId) {
  final revisions = _rows(
    db,
    'SELECT * FROM institution_rule_revisions WHERE institution_id = ?',
    [institutionId],
  );
  if (revisions.isEmpty) return PayrollRuleDeps.unknown;
  var combined = PayrollRuleDeps(
    parsed: true,
    crossInstitutionHours: false,
    groupScoped: false,
    readsGroupHours: false,
    hasConversionReward: false,
    hasPeriod: false,
  );
  for (final revision in revisions) {
    final deps = cachedPayrollRuleDeps(_packageText(db, revision));
    if (!deps.parsed) return PayrollRuleDeps.unknown;
    combined = PayrollRuleDeps(
      parsed: true,
      crossInstitutionHours:
          combined.crossInstitutionHours || deps.crossInstitutionHours,
      groupScoped: combined.groupScoped || deps.groupScoped,
      readsGroupHours: combined.readsGroupHours || deps.readsGroupHours,
      hasConversionReward:
          combined.hasConversionReward || deps.hasConversionReward,
      hasPeriod: combined.hasPeriod || deps.hasPeriod,
    );
  }
  return combined;
}

void _expandConversionStudents(
  Database db,
  Set<String> sessions,
  Set<String> students,
  Set<String> institutions,
) {
  if (sessions.isEmpty && students.isEmpty) return;
  final placeholders =
      sessions.isEmpty ? '' : List.filled(sessions.length, '?').join(',');
  if (sessions.isNotEmpty) {
    for (final row in _rows(
      db,
      'SELECT trial_session_id, to_class_id, from_institution_id, to_institution_id FROM salary_payroll_conversions WHERE trial_session_id IN ($placeholders)',
      sessions.toList(),
    )) {
      final toClass = row['to_class_id'] as String?;
      if (toClass != null && toClass.isNotEmpty) students.add(toClass);
      for (final id in [row['from_institution_id'], row['to_institution_id']]) {
        if (id is String && id.isNotEmpty) institutions.add(id);
      }
    }
  }
  if (students.isEmpty) return;
  final studentPlaceholders = List.filled(students.length, '?').join(',');
  for (final row in _rows(
    db,
    'SELECT trial_session_id, to_class_id FROM salary_payroll_conversions WHERE to_class_id IN ($studentPlaceholders)',
    students.toList(),
  )) {
    final trialId = row['trial_session_id'] as String?;
    if (trialId != null) sessions.add(trialId);
  }
}

Map<String, Object?> _loadSessionsByIds(
  Database db,
  PayrollImpact impact, {
  RulesFramework? rules,
}) {
  final ids = impact.sessionIds.toList();
  final placeholders = List.filled(ids.length, '?').join(',');
  final sessions = _sessionRows(
    db,
    'SELECT id, class_id, scheduled_at, actual_start, status, duration_minutes, lesson_type, notes, '
    'completion_snapshot, trial_kind, institution_id, pricing_order_key, occurrence_timezone, '
    'occurrence_local_date, occurrence_local_time FROM tutoring_sessions WHERE id IN ($placeholders)',
    ids,
  );
  return _assembleState(db, impact, sessions, rules: rules);
}

Map<String, Object?> _loadStudentHistory(
  Database db,
  PayrollImpact impact, {
  RulesFramework? rules,
}) {
  final students = impact.studentIds.toList();
  if (students.isEmpty) {
    return loadScopedSalaryState(db, impact.institutionIds, rules: rules);
  }
  final placeholders = List.filled(students.length, '?').join(',');
  final sessions = _sessionRows(
    db,
    'SELECT id, class_id, scheduled_at, actual_start, status, duration_minutes, lesson_type, notes, '
    'completion_snapshot, trial_kind, institution_id, pricing_order_key, occurrence_timezone, '
    'occurrence_local_date, occurrence_local_time FROM tutoring_sessions WHERE class_id IN ($placeholders)',
    students,
  );
  return _assembleState(db, impact, sessions, rules: rules);
}

Map<String, Object?> _loadPeriodWindow(
  Database db,
  PayrollImpact impact, {
  RulesFramework? rules,
}) {
  final institutions = impact.institutionIds.toList();
  if (institutions.isEmpty) {
    return loadScopedSalaryState(db, impact.institutionIds, rules: rules);
  }
  final instPlaceholders = List.filled(institutions.length, '?').join(',');
  final months = impact.periodMonths.toList();
  final monthClause = months.isEmpty
      ? ''
      : ' AND (${[
          for (final _ in months)
            "occurrence_local_date LIKE ? OR scheduled_at LIKE ? OR actual_start LIKE ?"
        ].join(' OR ')})';
  final args = <Object?>[
    ...institutions,
    ...institutions,
    for (final month in months) ...['$month%', '$month%', '$month%'],
  ];
  var sessions = _sessionRows(
    db,
    'SELECT id, class_id, scheduled_at, actual_start, status, duration_minutes, lesson_type, notes, '
    'completion_snapshot, trial_kind, institution_id, pricing_order_key, occurrence_timezone, '
    'occurrence_local_date, occurrence_local_time FROM tutoring_sessions '
    'WHERE (institution_id IN ($instPlaceholders) OR class_id IN ('
    'SELECT id FROM tutoring_classes WHERE institution_id IN ($instPlaceholders)))'
    '$monthClause',
    args,
  );
  if (impact.needsHistory && impact.studentIds.isNotEmpty) {
    final history = _loadStudentHistory(db, impact, rules: rules);
    final byId = {
      for (final row in sessions) row['id']: row,
      for (final row
          in (history['sessions'] as List).cast<Map<String, Object?>>())
        row['id']: row,
    };
    sessions = byId.values.toList();
  }
  return _assembleState(db, impact, sessions, rules: rules);
}

Map<String, Object?> _assembleState(
  Database db,
  PayrollImpact impact,
  List<Map<String, Object?>> sessions, {
  RulesFramework? rules,
}) {
  final institutionIds = {
    ...impact.institutionIds,
    for (final row in sessions)
      if ((row['institution_id'] as String?)?.isNotEmpty == true)
        row['institution_id'] as String,
  };
  final studentIds = {
    ...impact.studentIds,
    for (final row in sessions)
      if (row['class_id'] is String) row['class_id'] as String,
  };
  final base = loadScopedSalaryState(
    db,
    institutionIds.isEmpty ? impact.institutionIds : institutionIds,
    rules: rules,
    includeSessions: false,
  );
  return {
    ...base,
    'sessions': sessions,
    'students': [
      for (final row in (base['students'] as List).cast<Map<String, Object?>>())
        if (studentIds.isEmpty || studentIds.contains(row['id'])) row,
    ],
    'readSessions': sessions.length,
  };
}

List<Map<String, Object?>> _sessionRows(
  Database db,
  String sql, [
  List<Object?> args = const [],
]) =>
    _rows(db, sql, args);

void rebuildPayrollRelationCache(Database db) {
  ensurePayrollIncrementalSchema(db);
  try {
    db.execute('DELETE FROM salary_payroll_student_institutions');
    db.execute('''
      INSERT INTO salary_payroll_student_institutions(student_id, institution_id)
      SELECT id, institution_id FROM tutoring_classes
      WHERE institution_id IS NOT NULL AND institution_id != ''
    ''');
    db.execute('''
      INSERT INTO salary_payroll_student_institutions(student_id, institution_id)
      SELECT s.class_id, COALESCE(NULLIF(s.institution_id, ''), c.institution_id)
      FROM tutoring_sessions s
      LEFT JOIN tutoring_classes c ON c.id = s.class_id
      WHERE s.class_id IS NOT NULL
        AND COALESCE(NULLIF(s.institution_id, ''), c.institution_id) IS NOT NULL
        AND COALESCE(NULLIF(s.institution_id, ''), c.institution_id) != ''
        AND NOT EXISTS (
          SELECT 1 FROM salary_payroll_student_institutions p
          WHERE p.student_id = s.class_id
            AND p.institution_id = COALESCE(NULLIF(s.institution_id, ''), c.institution_id)
        )
    ''');
    db.execute('DELETE FROM salary_payroll_conversions');
    db.execute(r'''
      INSERT INTO salary_payroll_conversions(
        trial_session_id, from_institution_id, to_class_id, to_institution_id
      )
      SELECT
        s.id,
        COALESCE(NULLIF(s.institution_id, ''), c.institution_id),
        json_extract(s.completion_snapshot, '$.conversion.toClassId'),
        (
          SELECT institution_id FROM tutoring_classes
          WHERE id = json_extract(s.completion_snapshot, '$.conversion.toClassId')
        )
      FROM tutoring_sessions s
      LEFT JOIN tutoring_classes c ON c.id = s.class_id
      WHERE s.completion_snapshot IS NOT NULL
        AND json_valid(s.completion_snapshot)
        AND json_extract(s.completion_snapshot, '$.conversion.toClassId') IS NOT NULL
    ''');
    db.execute(
      "UPDATE salary_payroll_state SET dirty = 1, graph_key = NULL, updated_at = ? WHERE id = 1",
      [DateTime.now().toUtc().toIso8601String()],
    );
    invalidatePayrollGraphCache(db);
  } on SqliteException {
    return;
  }
}

void _ensureRelationCache(Database db) {
  try {
    db.select('SELECT 1 FROM salary_payroll_student_institutions LIMIT 1');
  } on SqliteException {
    return;
  }
}

String? _packageText(Database db, Map<String, Object?> revision) {
  try {
    return RulesFramework(db).packageText(revision);
  } catch (_) {
    return null;
  }
}

List<Map<String, Object?>> _rows(
  Database db,
  String sql, [
  List<Object?> args = const [],
]) {
  try {
    return [
      for (final row in db.select(sql, args)) Map<String, Object?>.from(row),
    ];
  } on SqliteException {
    return const [];
  }
}
