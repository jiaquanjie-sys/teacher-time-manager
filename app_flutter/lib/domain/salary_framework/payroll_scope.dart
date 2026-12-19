import 'dart:convert';

import 'package:salary_rules/salary_rules.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/domain/salary_framework/payroll_incremental.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';

/// 一次计薪范围。无法证明机构彼此独立时，[fallbackGlobal] 为 true，范围覆盖全部规则机构。
class PayrollScopeSlice {
  const PayrollScopeSlice({
    required this.id,
    required this.institutionIds,
    required this.groupIds,
    this.fallbackGlobal = false,
    this.reason = '',
  });

  final String id;
  final Set<String> institutionIds;
  final Set<String> groupIds;
  final bool fallbackGlobal;
  final String reason;

  bool containsInstitution(String? institutionId) =>
      institutionId != null && institutionIds.contains(institutionId);
}

class PayrollScopeGraph {
  const PayrollScopeGraph({
    required this.slices,
    required this.fallbackGlobal,
    required this.reasons,
  });

  final List<PayrollScopeSlice> slices;
  final bool fallbackGlobal;
  final List<String> reasons;

  PayrollScopeSlice? sliceForInstitution(String? institutionId) {
    if (institutionId == null || institutionId.isEmpty) {
      return fallbackGlobal && slices.isNotEmpty ? slices.first : null;
    }
    for (final slice in slices) {
      if (slice.institutionIds.contains(institutionId)) return slice;
    }
    return fallbackGlobal && slices.isNotEmpty ? slices.first : null;
  }

  Set<String> scopeIdsForInstitutions(Iterable<String?> institutionIds) {
    if (fallbackGlobal) {
      return {for (final slice in slices) slice.id};
    }
    final ids = <String>{};
    for (final institutionId in institutionIds) {
      final slice = sliceForInstitution(institutionId);
      if (slice != null) ids.add(slice.id);
    }
    return ids;
  }
}

class PayrollRuleDeps {
  const PayrollRuleDeps({
    required this.parsed,
    required this.crossInstitutionHours,
    required this.groupScoped,
    required this.readsGroupHours,
    required this.hasConversionReward,
    required this.hasPeriod,
  });

  final bool parsed;
  final bool crossInstitutionHours;
  final bool groupScoped;
  final bool readsGroupHours;
  final bool hasConversionReward;
  final bool hasPeriod;

  static const unknown = PayrollRuleDeps(
    parsed: false,
    crossInstitutionHours: true,
    groupScoped: true,
    readsGroupHours: true,
    hasConversionReward: true,
    hasPeriod: true,
  );
}

/// 解析规则包的结构化依赖。解析失败时返回保守依赖，调用方必须扩大范围。
PayrollRuleDeps inspectPayrollRuleDeps(String? packageText) {
  if (packageText == null || packageText.isEmpty)
    return PayrollRuleDeps.unknown;
  try {
    final checked = localSalaryEngine({'op': 'check', 'package': packageText});
    if (checked['ok'] != true || checked['result'] is! Map) {
      return PayrollRuleDeps.unknown;
    }
    final info = Map<String, Object?>.from(checked['result'] as Map);
    final decoded = jsonDecode(packageText);
    if (decoded is! Map) return PayrollRuleDeps.unknown;
    final vars = <String>{};
    _collectVars(decoded, vars);
    final scope = info['scope'] as String? ?? 'institution';
    return PayrollRuleDeps(
      parsed: true,
      crossInstitutionHours: vars.contains('student.priorRegularHours'),
      groupScoped: scope == 'group',
      readsGroupHours: vars.contains('student.priorRegularHoursGroup') ||
          vars.contains('period.groupLessons') ||
          vars.contains('group.id'),
      hasConversionReward: decoded['conversionReward'] != null ||
          (info['obligations'] is List &&
              (info['obligations'] as List).isNotEmpty),
      hasPeriod: info['period'] != null || info['periodDefinition'] != null,
    );
  } catch (_) {
    return PayrollRuleDeps.unknown;
  }
}

void _collectVars(Object? node, Set<String> out) {
  if (node is Map) {
    final variable = node['var'];
    if (variable is String) out.add(variable);
    for (final value in node.values) {
      _collectVars(value, out);
    }
  } else if (node is List) {
    for (final value in node) {
      _collectVars(value, out);
    }
  }
}

PayrollScopeGraph buildPayrollScopeGraph(Database db) {
  final institutions = _safeRows(
    db,
    "SELECT id, calc_mode, calculation_group_id FROM salary_institutions",
  );
  final rulesIds = {
    for (final row in institutions)
      if (row['calc_mode'] == 'rules') row['id'] as String,
  };
  if (rulesIds.isEmpty) {
    return const PayrollScopeGraph(
        slices: [], fallbackGlobal: false, reasons: []);
  }

  final reasons = <String>[];
  var fallback = false;
  final parent = {for (final id in rulesIds) id: id};

  String find(String id) {
    var current = id;
    while (parent[current] != current) {
      current = parent[current]!;
    }
    var walk = id;
    while (parent[walk] != current) {
      final next = parent[walk]!;
      parent[walk] = current;
      walk = next;
    }
    return current;
  }

  void union(String a, String b, String reason) {
    if (!parent.containsKey(a) || !parent.containsKey(b)) return;
    final pa = find(a);
    final pb = find(b);
    if (pa == pb) return;
    parent[pb] = pa;
    reasons.add(reason);
  }

  void unionAll(Iterable<String> ids, String reason) {
    final list = [
      for (final id in ids)
        if (rulesIds.contains(id)) id
    ];
    for (var i = 1; i < list.length; i++) {
      union(list.first, list[i], reason);
    }
  }

  final packages = <String, String?>{};
  for (final row in _safeRows(db, 'SELECT * FROM institution_rule_revisions')) {
    final text = _packageText(db, row);
    packages[row['id'] as String? ?? ''] = text;
    final deps = cachedPayrollRuleDeps(text);
    if (!deps.parsed) {
      fallback = true;
      reasons.add('规则包无法解析，回退到全部规则机构');
    }
  }
  for (final row
      in _safeRows(db, 'SELECT * FROM salary_group_rule_revisions')) {
    final text = _packageText(db, row);
    final deps = cachedPayrollRuleDeps(text);
    if (!deps.parsed ||
        deps.groupScoped ||
        deps.readsGroupHours ||
        deps.hasPeriod) {
      // 组规则本身就把成员机构绑在一起，后面按成员关系合并。
    }
    if (!deps.parsed) {
      fallback = true;
      reasons.add('计薪组规则包无法解析，回退到全部规则机构');
    }
  }

  final groupMembers = <String, Set<String>>{};
  for (final row in institutions) {
    final id = row['id'] as String;
    final groupId = (row['calculation_group_id'] as String?)?.trim() ?? '';
    if (groupId.isEmpty || !rulesIds.contains(id)) continue;
    groupMembers.putIfAbsent(groupId, () => <String>{}).add(id);
  }
  for (final row
      in _safeRows(db, 'SELECT * FROM salary_group_membership_events')) {
    final institutionId = row['institution_id'] as String?;
    final groupId = row['group_id'] as String?;
    if (institutionId == null || groupId == null) continue;
    if (!rulesIds.contains(institutionId)) continue;
    groupMembers.putIfAbsent(groupId, () => <String>{}).add(institutionId);
  }
  for (final entry in groupMembers.entries) {
    unionAll(entry.value, '计薪组 ${entry.key} 的成员机构共享期间与组累计');
  }

  final classInstitution = <String, String>{};
  for (final row in _safeRows(
    db,
    'SELECT id, institution_id FROM tutoring_classes',
  )) {
    final id = row['id'] as String?;
    final institutionId = (row['institution_id'] as String?)?.trim() ?? '';
    if (id != null && institutionId.isNotEmpty) {
      classInstitution[id] = institutionId;
    }
  }

  var anyCrossHours = false;
  var anyConversion = false;
  for (final row in _safeRows(db, 'SELECT * FROM institution_rule_revisions')) {
    final deps = cachedPayrollRuleDeps(_packageText(db, row));
    if (deps.crossInstitutionHours) anyCrossHours = true;
    if (deps.hasConversionReward) anyConversion = true;
  }

  if (anyCrossHours) {
    final studentInstitutions = <String, Set<String>>{};
    final cachedPairs = _safeRows(
      db,
      'SELECT student_id, institution_id FROM salary_payroll_student_institutions',
    );
    if (cachedPairs.isNotEmpty) {
      for (final row in cachedPairs) {
        final studentId = (row['student_id'] as String?) ?? '';
        final institutionId = (row['institution_id'] as String?) ?? '';
        if (studentId.isEmpty || !rulesIds.contains(institutionId)) continue;
        studentInstitutions
            .putIfAbsent(studentId, () => <String>{})
            .add(institutionId);
      }
    } else {
      for (final row in _safeRows(
        db,
        'SELECT class_id, institution_id FROM tutoring_sessions',
      )) {
        final studentId = (row['class_id'] as String?) ?? '';
        if (studentId.isEmpty) continue;
        final institutionId = _sessionInstitution(row, classInstitution);
        if (institutionId == null || !rulesIds.contains(institutionId))
          continue;
        studentInstitutions
            .putIfAbsent(studentId, () => <String>{})
            .add(institutionId);
      }
    }
    for (final entry in classInstitution.entries) {
      if (!rulesIds.contains(entry.value)) continue;
      studentInstitutions
          .putIfAbsent(entry.key, () => <String>{})
          .add(entry.value);
    }
    for (final entry in studentInstitutions.entries) {
      if (entry.value.length > 1) {
        unionAll(entry.value, '学生 ${entry.key} 的跨机构累计课时把机构连在一起');
      }
    }
  }

  if (anyConversion) {
    final cachedConversions = _safeRows(
      db,
      'SELECT from_institution_id, to_institution_id FROM salary_payroll_conversions',
    );
    if (cachedConversions.isNotEmpty) {
      for (final row in cachedConversions) {
        final fromInstitution = row['from_institution_id'] as String?;
        final toInstitution = row['to_institution_id'] as String?;
        if (fromInstitution != null &&
            toInstitution != null &&
            fromInstitution != toInstitution) {
          union(fromInstitution, toInstitution, '试听转化奖励跨机构，来源与受益学生所在机构一起计算');
        }
      }
    } else {
      for (final row in _safeRows(
        db,
        "SELECT id, class_id, institution_id, completion_snapshot, lesson_type FROM tutoring_sessions WHERE completion_snapshot LIKE '%conversion%'",
      )) {
        final snapshot = _snapshotMap(row['completion_snapshot']);
        final conversion = snapshot['conversion'];
        if (conversion is! Map) continue;
        final toClassId = conversion['toClassId'];
        if (toClassId is! String || toClassId.isEmpty) continue;
        final fromInstitution = _sessionInstitution(row, classInstitution);
        final toInstitution = classInstitution[toClassId];
        if (fromInstitution != null &&
            toInstitution != null &&
            fromInstitution != toInstitution) {
          union(fromInstitution, toInstitution, '试听转化奖励跨机构，来源与受益学生所在机构一起计算');
        }
      }
    }
  }

  if (fallback) {
    return PayrollScopeGraph(
      slices: [
        PayrollScopeSlice(
          id: 'global',
          institutionIds: rulesIds,
          groupIds: groupMembers.keys.toSet(),
          fallbackGlobal: true,
          reason: reasons.join('；'),
        ),
      ],
      fallbackGlobal: true,
      reasons: reasons,
    );
  }

  final grouped = <String, Set<String>>{};
  for (final id in rulesIds) {
    grouped.putIfAbsent(find(id), () => <String>{}).add(id);
  }
  final slices = <PayrollScopeSlice>[];
  for (final members in grouped.values) {
    final groups = {
      for (final entry in groupMembers.entries)
        if (entry.value.any(members.contains)) entry.key,
    };
    final sorted = members.toList()..sort();
    slices.add(PayrollScopeSlice(
      id: 'scope:${sorted.join('+')}',
      institutionIds: members,
      groupIds: groups,
      reason: reasons.isEmpty ? '机构规则彼此独立' : reasons.join('；'),
    ));
  }
  slices.sort((a, b) => a.id.compareTo(b.id));
  return PayrollScopeGraph(
    slices: slices,
    fallbackGlobal: false,
    reasons: reasons,
  );
}

String payrollActualIdentity(Database db, {PayrollScopeSlice? slice}) {
  return digestOf(
      _identityPayload(db, slice: slice, pending: const [], estimate: false));
}

String payrollObligationIdentity(Database db) {
  try {
    final rows = [
      for (final row in db.select(
        'SELECT id, template_id, source_event_id, student_id, institution_id, revision_id, pricing_version, pricing_context, unit, total_value, remaining, status FROM salary_obligations',
      ))
        Map<String, Object?>.from(row),
    ]..sort((a, b) => '${a['id']}'.compareTo('${b['id']}'));
    return digestOf(rows);
  } on SqliteException {
    return '';
  }
}

String payrollEstimateIdentity(
  Database db, {
  PayrollScopeSlice? slice,
  List<Map<String, Object?>> pending = const [],
}) {
  return digestOf(
      _identityPayload(db, slice: slice, pending: pending, estimate: true));
}

int payrollIdentityStamp(String identity) => identity.hashCode & 0x7fffffff;

Map<String, Object?> captureScopedSalaryPayload(
  Database db, {
  PayrollScopeSlice? slice,
  List<Map<String, Object?>> pending = const [],
  RulesFramework? rules,
}) {
  final framework = rules ?? RulesFramework(db);
  final loaded = slice == null
      ? framework.loadState()
      : loadScopedSalaryState(db, slice.institutionIds, rules: framework);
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
  final scopedPending = slice == null
      ? pending
      : [
          for (final row in pending)
            if (slice.containsInstitution(row['institution_id'] as String?))
              row,
        ];
  return {
    'state': loaded,
    'packages': packages,
    'asOf': framework.today,
    'pending': scopedPending,
    'scopeId': slice?.id,
    'readSessions': (loaded['sessions'] as List?)?.length ?? 0,
  };
}

Map<String, Object?> loadScopedSalaryState(
  Database db,
  Set<String> institutionIds, {
  RulesFramework? rules,
  bool includeSessions = true,
  bool strict = false,
}) {
  if (institutionIds.isEmpty) {
    return (rules ?? RulesFramework(db)).loadState();
  }
  final placeholders = List.filled(institutionIds.length, '?').join(',');
  final ids = institutionIds.toList();
  List<Map<String, Object?>> q(String sql, [List<Object?> extra = const []]) =>
      strict
          ? requiredSalaryRows(db, sql, args: [...ids, ...extra])
          : _safeRows(db, sql, [...ids, ...extra]);
  List<Map<String, Object?>> read(
    String sql, {
    List<Object?> args = const [],
    String? table,
    bool optionalIfMissing = false,
  }) =>
      strict
          ? requiredSalaryRows(
              db,
              sql,
              args: args,
              requiredTable: table,
              optionalIfMissing: optionalIfMissing,
            )
          : _safeRows(db, sql, args);

  final students = q(
    'SELECT id, institution_id, grade_level, custom_hourly_rate FROM tutoring_classes WHERE institution_id IN ($placeholders)',
  );
  var sessions = includeSessions
      ? read(
          'SELECT id, class_id, scheduled_at, actual_start, status, duration_minutes, lesson_type, notes, '
          'completion_snapshot, trial_kind, institution_id, pricing_order_key, occurrence_timezone, '
          'occurrence_local_date, occurrence_local_time FROM tutoring_sessions '
          'WHERE institution_id IN ($placeholders) OR class_id IN ('
          'SELECT id FROM tutoring_classes WHERE institution_id IN ($placeholders))',
          args: [...ids, ...ids],
          table: 'tutoring_sessions',
        )
      : const <Map<String, Object?>>[];
  sessions = excludeLegacyFrozenSessions(db, sessions);
  final studentIds = {
    for (final row in students) row['id'],
    for (final row in sessions) row['class_id'],
  }..remove(null);
  final extraStudents = studentIds.isEmpty
      ? const <Map<String, Object?>>[]
      : read(
          'SELECT id, institution_id, grade_level, custom_hourly_rate FROM tutoring_classes WHERE id IN (${List.filled(studentIds.length, '?').join(',')})',
          args: studentIds.toList(),
          table: 'tutoring_classes',
        );
  final memberships = read(
    'SELECT * FROM salary_group_membership_events WHERE institution_id IN ($placeholders)',
    args: ids,
    table: 'salary_group_membership_events',
    optionalIfMissing: true,
  );
  final groupIds = <String>{
    for (final row in q(
      'SELECT calculation_group_id FROM salary_institutions WHERE id IN ($placeholders)',
    ))
      if ((row['calculation_group_id'] as String?)?.isNotEmpty == true)
        row['calculation_group_id'] as String,
    for (final row in memberships)
      if ((row['group_id'] as String?)?.isNotEmpty == true)
        row['group_id'] as String,
  };
  final groupPlaceholders =
      groupIds.isEmpty ? '' : List.filled(groupIds.length, '?').join(',');
  final preferences = read(
    'SELECT timezone FROM user_preferences LIMIT 1',
    table: 'user_preferences',
  );
  final obligations = withMigrationSeeds(
    read(
      'SELECT * FROM salary_obligations WHERE institution_id IN ($placeholders)',
      args: ids,
      table: 'salary_obligations',
    ),
    read(
      'SELECT * FROM rule_migration_state',
      table: 'rule_migration_state',
      optionalIfMissing: true,
    ),
  );
  final obligationIds = {for (final row in obligations) row['id']};
  return {
    'preferences': preferences.isEmpty ? null : preferences.first,
    'institutions': q(
      'SELECT id, calc_mode, calculation_group_id FROM salary_institutions WHERE id IN ($placeholders)',
    ),
    'students': extraStudents,
    'gradeRates': q(
      'SELECT institution_id, grade_level, grade_label FROM salary_institution_grade_rates WHERE institution_id IN ($placeholders)',
    ),
    'sessions': sessions,
    'revisions': q(
      'SELECT * FROM institution_rule_revisions WHERE institution_id IN ($placeholders)',
    ),
    'events': q(
      'SELECT * FROM institution_rule_effective_events WHERE institution_id IN ($placeholders)',
    ),
    'fieldValues': strict
        ? _requiredScopedFieldValues(db, institutionIds, studentIds, sessions)
        : _scopedFieldValues(db, institutionIds, studentIds, sessions),
    'obligations': obligations,
    'groupRevisions': groupIds.isEmpty
        ? const <Map<String, Object?>>[]
        : read(
            'SELECT * FROM salary_group_rule_revisions WHERE group_id IN ($groupPlaceholders)',
            args: groupIds.toList(),
            table: 'salary_group_rule_revisions',
            optionalIfMissing: true,
          ),
    'groupEvents': groupIds.isEmpty
        ? const <Map<String, Object?>>[]
        : read(
            'SELECT * FROM salary_group_rule_effective_events WHERE group_id IN ($groupPlaceholders)',
            args: groupIds.toList(),
            table: 'salary_group_rule_effective_events',
            optionalIfMissing: true,
          ),
    'memberships': memberships,
    'obligationEvents': obligationIds.isEmpty
        ? const <Map<String, Object?>>[]
        : read(
            'SELECT * FROM salary_obligation_events WHERE obligation_id IN (${List.filled(obligationIds.length, '?').join(',')})',
            args: obligationIds.toList(),
            table: 'salary_obligation_events',
          ),
    'migrationStates': read(
      'SELECT * FROM rule_migration_state',
      table: 'rule_migration_state',
      optionalIfMissing: true,
    ),
  };
}

List<Map<String, Object?>> excludeLegacyFrozenSessions(
  Database db,
  List<Map<String, Object?>> sessions,
) {
  try {
    if (!salaryTableExists(db, 'salary_records')) return sessions;
    final hasFrozen = db
        .select('PRAGMA table_info(salary_records)')
        .any((column) => column['name'] == 'legacy_frozen');
    if (!hasFrozen) return sessions;
    final frozen = {
      for (final row in db.select(
        'SELECT session_id FROM salary_records WHERE IFNULL(legacy_frozen, 0) = 1',
      ))
        if (row['session_id'] is String) row['session_id'] as String,
    };
    if (frozen.isEmpty) return sessions;
    return [
      for (final row in sessions)
        if (!frozen.contains(row['id'])) row,
    ];
  } on SqliteException catch (error) {
    throw SalaryReadException('required-query-failed', error);
  }
}

SalaryState mergeSalaryStates(Iterable<SalaryState> parts) {
  final sessions = <Map<String, Object?>>[];
  final periods = <Map<String, Object?>>[];
  final redemptions = <Map<String, Object?>>[];
  final obligations = <Map<String, Object?>>[];
  final obligationEvents = <Map<String, Object?>>[];
  final blocked = <Map<String, Object?>>[];
  final problems = <Map<String, Object?>>[];
  final frozen = <String>[];
  for (final part in parts) {
    sessions.addAll(part.sessions);
    periods.addAll(part.periods);
    redemptions.addAll(part.redemptions);
    obligations.addAll(part.obligations);
    obligationEvents.addAll(part.obligationEvents);
    blocked.addAll(part.blocked);
    problems.addAll(part.problems);
    frozen.addAll(part.frozen);
  }
  List<Map<String, Object?>> unique(
    List<Map<String, Object?>> rows,
    Object? Function(Map<String, Object?> row) keyOf,
  ) {
    final seen = <Object?>{};
    return [
      for (final row in rows.reversed)
        if (seen.add(keyOf(row))) row,
    ].reversed.toList();
  }

  final uniqueSessions = unique(sessions, (row) => row['sessionId'])
    ..sort((a, b) => '${a['sessionId']}'.compareTo('${b['sessionId']}'));
  return SalaryState({
    'sessions': uniqueSessions,
    'periods':
        unique(periods, (row) => '${row['scopeId']}|${row['periodKey']}'),
    'redemptions': unique(redemptions, (row) => row['sourceId'] ?? row['id']),
    'obligations': unique(obligations, (row) => row['id']),
    'obligationEvents': unique(obligationEvents, (row) => row['id']),
    'blocked': unique(blocked, (row) => row['sessionId']),
    'problems': problems,
    'frozen': frozen,
    'resultHash': digestOf({
      'sessions': [
        for (final row in sessions)
          [row['sessionId'], row['outputHash'], row['totalFen']],
      ],
      'periods': [
        for (final row in periods)
          [row['scopeId'], row['periodKey'], row['outputHash']],
      ],
      'obligations': [
        for (final row in obligations)
          [row['id'], row['status'], row['remaining']],
      ],
    }),
  });
}

Map<String, Object?> filterSalaryState(
  Map<String, Object?> state,
  Set<String> institutionIds,
) {
  if (institutionIds.isEmpty) return state;
  bool institutionOk(Object? id) => id is String && institutionIds.contains(id);

  final students = [
    for (final row in _asMaps(state['students']))
      if (institutionOk(row['institution_id'])) row,
  ];
  final studentIds = {for (final row in students) row['id']};
  final sessions = [
    for (final row in _asMaps(state['sessions']))
      if (institutionOk(row['institution_id']) ||
          studentIds.contains(row['class_id']))
        row,
  ];
  for (final row in sessions) {
    final classId = row['class_id'];
    if (classId is String) studentIds.add(classId);
  }
  final extraStudents = [
    for (final row in _asMaps(state['students']))
      if (studentIds.contains(row['id']) &&
          !institutionOk(row['institution_id']))
        row,
  ];
  final allStudents = [...students, ...extraStudents];
  final groupIds = <String>{};
  for (final row in _asMaps(state['institutions'])) {
    if (!institutionOk(row['id'])) continue;
    final groupId = row['calculation_group_id'];
    if (groupId is String && groupId.isNotEmpty) groupIds.add(groupId);
  }
  for (final row in _asMaps(state['memberships'])) {
    if (institutionOk(row['institution_id'])) {
      final groupId = row['group_id'];
      if (groupId is String && groupId.isNotEmpty) groupIds.add(groupId);
    }
  }
  return {
    'preferences': state['preferences'],
    'institutions': [
      for (final row in _asMaps(state['institutions']))
        if (institutionOk(row['id'])) row,
    ],
    'students': allStudents,
    'gradeRates': [
      for (final row in _asMaps(state['gradeRates']))
        if (institutionOk(row['institution_id'])) row,
    ],
    'sessions': sessions,
    'revisions': [
      for (final row in _asMaps(state['revisions']))
        if (institutionOk(row['institution_id'])) row,
    ],
    'events': [
      for (final row in _asMaps(state['events']))
        if (institutionOk(row['institution_id'])) row,
    ],
    'fieldValues': [
      for (final row in _asMaps(state['fieldValues']))
        if (_fieldInScope(row, institutionIds, studentIds, sessions)) row,
    ],
    'obligations': [
      for (final row in _asMaps(state['obligations']))
        if (institutionOk(row['institution_id'])) row,
    ],
    'groupRevisions': [
      for (final row in _asMaps(state['groupRevisions']))
        if (groupIds.contains(row['group_id'])) row,
    ],
    'groupEvents': [
      for (final row in _asMaps(state['groupEvents']))
        if (groupIds.contains(row['group_id'])) row,
    ],
    'memberships': [
      for (final row in _asMaps(state['memberships']))
        if (institutionOk(row['institution_id'])) row,
    ],
    'obligationEvents': [
      for (final row in _asMaps(state['obligationEvents']))
        if (_obligationEventInScope(row, state, institutionIds)) row,
    ],
    'migrationStates': state['migrationStates'],
  };
}

bool _fieldInScope(
  Map<String, Object?> row,
  Set<String> institutionIds,
  Set<Object?> studentIds,
  List<Map<String, Object?>> sessions,
) {
  final ownerType = row['owner_type'];
  final ownerId = row['owner_id'];
  if (ownerType == 'institution') return institutionIds.contains(ownerId);
  if (ownerType == 'student') return studentIds.contains(ownerId);
  if (ownerType == 'lesson') {
    return sessions.any((session) => session['id'] == ownerId);
  }
  return true;
}

bool _obligationEventInScope(
  Map<String, Object?> row,
  Map<String, Object?> state,
  Set<String> institutionIds,
) {
  final obligationId = row['obligation_id'];
  for (final obligation in _asMaps(state['obligations'])) {
    if (obligation['id'] == obligationId) {
      return institutionIds.contains(obligation['institution_id']);
    }
  }
  return true;
}

Map<String, Object?> _identityPayload(
  Database db, {
  required PayrollScopeSlice? slice,
  required List<Map<String, Object?>> pending,
  required bool estimate,
}) {
  final graph = slice == null ? cachedPayrollScopeGraph(db) : null;
  final institutionIds = slice?.institutionIds ??
      {
        for (final item in graph?.slices ?? const <PayrollScopeSlice>[])
          ...item.institutionIds,
      };
  final classRows = institutionIds.isEmpty
      ? _safeRows(
          db, 'SELECT id, institution_id, grade_level FROM tutoring_classes')
      : _safeRows(
          db,
          'SELECT id, institution_id, grade_level FROM tutoring_classes WHERE institution_id IN (${List.filled(institutionIds.length, '?').join(',')})',
          institutionIds.toList(),
        );
  final classInstitution = <String, String>{
    for (final row in classRows)
      if (row['id'] is String)
        row['id'] as String: (row['institution_id'] as String?) ?? '',
  };
  final classGrade = <String, String>{
    for (final row in classRows)
      if (row['id'] is String)
        row['id'] as String: (row['grade_level'] as String?) ?? '',
  };
  final sessions = institutionIds.isEmpty
      ? _safeRows(
          db,
          'SELECT id, class_id, scheduled_at, actual_start, status, duration_minutes, lesson_type, notes, '
          'completion_snapshot, trial_kind, institution_id, pricing_order_key, occurrence_timezone, '
          'occurrence_local_date, occurrence_local_time FROM tutoring_sessions',
        )
      : _safeRows(
          db,
          'SELECT id, class_id, scheduled_at, actual_start, status, duration_minutes, lesson_type, notes, '
          'completion_snapshot, trial_kind, institution_id, pricing_order_key, occurrence_timezone, '
          'occurrence_local_date, occurrence_local_time FROM tutoring_sessions '
          'WHERE institution_id IN (${List.filled(institutionIds.length, '?').join(',')}) '
          'OR class_id IN (SELECT id FROM tutoring_classes WHERE institution_id IN (${List.filled(institutionIds.length, '?').join(',')}))',
          [...institutionIds, ...institutionIds],
        );
  final zone = RulesFramework(db).accountTimezone;
  final completed = [
    for (final row in sessions)
      if (row['status'] == 'completed')
        _salaryFact(row, classInstitution, classGrade, zone),
  ]..sort((a, b) => '${a['id']}'.compareTo('${b['id']}'));
  final planned = [
    for (final row in pending)
      if (slice == null ||
          slice.containsInstitution(
            (row['institution_id'] as String?) ??
                classInstitution[row['class_id'] as String? ?? ''],
          ))
        row,
  ];

  final assumed = estimate
      ? _estimateAssumedFacts(
          sessions, planned, classInstitution, classGrade, zone)
      : completed;

  return {
    'asOf': RulesFramework(db).today,
    'timezone': RulesFramework(db).accountTimezone,
    'institutions': [
      for (final row in institutionIds.isEmpty
          ? _safeRows(
              db,
              'SELECT id, calc_mode, calculation_group_id FROM salary_institutions',
            )
          : _safeRows(
              db,
              'SELECT id, calc_mode, calculation_group_id FROM salary_institutions WHERE id IN (${List.filled(institutionIds.length, '?').join(',')})',
              institutionIds.toList(),
            ))
        _pick(row, const ['id', 'calc_mode', 'calculation_group_id']),
    ],
    'students': [
      for (final row in institutionIds.isEmpty
          ? _safeRows(
              db,
              'SELECT id, institution_id, grade_level, custom_hourly_rate FROM tutoring_classes',
            )
          : _safeRows(
              db,
              'SELECT id, institution_id, grade_level, custom_hourly_rate FROM tutoring_classes WHERE institution_id IN (${List.filled(institutionIds.length, '?').join(',')})',
              institutionIds.toList(),
            ))
        {
          ..._pick(row, const [
            'id',
            'institution_id',
            'grade_level',
          ]),
          'custom_hourly_rate': row['custom_hourly_rate'] == null
              ? null
              : '${row['custom_hourly_rate']}',
        },
    ],
    'revisions': [
      for (final row in institutionIds.isEmpty
          ? _safeRows(db, 'SELECT * FROM institution_rule_revisions')
          : _safeRows(
              db,
              'SELECT * FROM institution_rule_revisions WHERE institution_id IN (${List.filled(institutionIds.length, '?').join(',')})',
              institutionIds.toList(),
            ))
        _pick(row, const [
          'id',
          'institution_id',
          'package_id',
          'version',
          'content_hash',
          'params_snapshot',
        ]),
    ],
    'events': [
      for (final row in institutionIds.isEmpty
          ? _safeRows(db, 'SELECT * FROM institution_rule_effective_events')
          : _safeRows(
              db,
              'SELECT * FROM institution_rule_effective_events WHERE institution_id IN (${List.filled(institutionIds.length, '?').join(',')})',
              institutionIds.toList(),
            ))
        _pick(row, const [
          'id',
          'institution_id',
          'stage',
          'revision_id',
          'effective_from',
        ]),
    ],
    'groups': institutionIds.isEmpty
        ? _safeRows(
            db,
            'SELECT id, institution_id, group_id, action, effective_from FROM salary_group_membership_events',
          )
        : _safeRows(
            db,
            'SELECT id, institution_id, group_id, action, effective_from FROM salary_group_membership_events WHERE institution_id IN (${List.filled(institutionIds.length, '?').join(',')})',
            institutionIds.toList(),
          ),
    'locks': institutionIds.isEmpty
        ? _safeRows(
            db,
            "SELECT scope_id, period_key, line_id, status FROM salary_period_records WHERE status IN ('locked','settled')",
          )
        : _safeRows(
            db,
            "SELECT scope_id, period_key, line_id, status FROM salary_period_records WHERE status IN ('locked','settled') AND scope_id IN (${List.filled(institutionIds.length, '?').join(',')})",
            institutionIds.toList(),
          ),
    'obligationInputs': [
      for (final row in institutionIds.isEmpty
          ? _safeRows(db, 'SELECT * FROM salary_obligations')
          : _safeRows(
              db,
              'SELECT * FROM salary_obligations WHERE institution_id IN (${List.filled(institutionIds.length, '?').join(',')})',
              institutionIds.toList(),
            ))
        _pick(row, const [
          'id',
          'template_id',
          'source_event_id',
          'student_id',
          'institution_id',
          'revision_id',
          'pricing_version',
          'pricing_context',
          'unit',
          'total_value',
        ]),
    ],
    'fields': _scopedFieldValues(
      db,
      institutionIds,
      {for (final row in classRows) row['id']},
      sessions,
    ),
    'facts': assumed,
  };
}

List<Map<String, Object?>> _estimateAssumedFacts(
  List<Map<String, Object?>> scopedSessions,
  List<Map<String, Object?>> pending,
  Map<String, String> classInstitution,
  Map<String, String> classGrade,
  String zone,
) {
  final byId = <String, Map<String, Object?>>{
    for (final row in scopedSessions)
      if (row['status'] == 'completed' && row['id'] is String)
        row['id'] as String: row,
  };
  final plannedById = {
    for (final row in scopedSessions)
      if (row['id'] is String) row['id'] as String: row,
  };
  for (final overlay in pending) {
    final id = overlay['id'];
    if (id is! String) continue;
    byId[id] = {
      ...?plannedById[id],
      ...overlay,
      'status': 'completed',
    };
  }
  final facts = [
    for (final row in byId.values)
      _salaryFact(row, classInstitution, classGrade, zone),
  ]..sort((a, b) => '${a['id']}'.compareTo('${b['id']}'));
  return facts;
}

Map<String, Object?> _salaryFact(
  Map<String, Object?> row,
  Map<String, String> classInstitution,
  Map<String, String> classGrade,
  String zone,
) {
  final snapshot = _snapshotMap(row['completion_snapshot']);
  final classId = row['class_id'] as String? ?? '';
  final attendance =
      snapshot['attendance'] == 'no_show' ? 'no_show' : 'present';
  final grade = (snapshot['gradeLevel'] as String?)?.trim();
  final occurrence = frozenSalaryOccurrence(row, zone);
  return {
    'id': row['id'],
    'class_id': classId,
    'institution_id': _sessionInstitution(row, classInstitution),
    'duration_minutes': row['duration_minutes'],
    'lesson_type': row['lesson_type'] ?? 'regular',
    'trial_kind': row['trial_kind'],
    'notes': row['notes'] ?? '',
    'attendance': attendance,
    'grade_level': (grade != null && grade.isNotEmpty)
        ? grade
        : (classGrade[classId] ?? ''),
    'conversion': snapshot['conversion'],
    'utc': occurrence?.key.utc,
    'clock': occurrence?.key.clock,
    'date': occurrence?.date,
    'time': occurrence?.time,
    'timezone': occurrence?.timezone,
  };
}

String? sessionInstitutionId(Database db, String sessionId) {
  final rows = _safeRows(
    db,
    'SELECT s.class_id, s.institution_id, c.institution_id AS class_institution FROM tutoring_sessions s LEFT JOIN tutoring_classes c ON c.id = s.class_id WHERE s.id = ?',
    [sessionId],
  );
  if (rows.isEmpty) return null;
  return _sessionInstitution(rows.first, {
    if (rows.first['class_id'] is String)
      rows.first['class_id'] as String:
          (rows.first['class_institution'] as String?) ?? '',
  });
}

String? _sessionInstitution(
  Map<String, Object?> row,
  Map<String, String> classInstitution,
) {
  final own = (row['institution_id'] as String?)?.trim() ?? '';
  if (own.isNotEmpty) return own;
  final classId = row['class_id'] as String?;
  final fromClass = classId == null ? '' : (classInstitution[classId] ?? '');
  if (fromClass.isNotEmpty) return fromClass;
  final classInstitutionId =
      (row['class_institution'] as String?)?.trim() ?? '';
  return classInstitutionId.isEmpty ? null : classInstitutionId;
}

String? _packageText(Database db, Map<String, Object?> revision) {
  try {
    return RulesFramework(db).packageText(revision);
  } catch (_) {
    return revision['package_id'] == null ? null : _userPackage(db, revision);
  }
}

String? _userPackage(Database db, Map<String, Object?> revision) {
  final rows = _safeRows(
    db,
    'SELECT content FROM user_rule_packages WHERE package_id = ? AND version = ?',
    [revision['package_id'], revision['version']],
  );
  return rows.isEmpty ? null : rows.first['content'] as String?;
}

Map<String, Object?> _snapshotMap(Object? raw) {
  if (raw is Map<String, Object?>) return raw;
  if (raw is Map) return Map<String, Object?>.from(raw);
  if (raw is! String || raw.isEmpty) return const {};
  try {
    final decoded = jsonDecode(raw);
    return decoded is Map ? Map<String, Object?>.from(decoded) : const {};
  } catch (_) {
    return const {};
  }
}

List<Map<String, Object?>> _scopedFieldValues(
  Database db,
  Set<String> institutionIds,
  Set<Object?> studentIds,
  List<Map<String, Object?>> sessions,
) {
  final rows = _safeRows(
    db,
    'SELECT owner_type, owner_id, definition_id, value FROM custom_field_values',
  );
  if (institutionIds.isEmpty) return rows;
  return [
    for (final row in rows)
      if (_fieldInScope(row, institutionIds, studentIds, sessions)) row,
  ];
}

List<Map<String, Object?>> _requiredScopedFieldValues(
  Database db,
  Set<String> institutionIds,
  Set<Object?> studentIds,
  List<Map<String, Object?>> sessions,
) {
  final rows = requiredSalaryRows(
    db,
    'SELECT owner_type, owner_id, definition_id, value FROM custom_field_values',
    requiredTable: 'custom_field_values',
  );
  if (institutionIds.isEmpty) return rows;
  return [
    for (final row in rows)
      if (_fieldInScope(row, institutionIds, studentIds, sessions)) row,
  ];
}

class SalaryReadException implements Exception {
  SalaryReadException(this.reason, [this.cause]);
  final String reason;
  final Object? cause;
  @override
  String toString() => 'SalaryReadException($reason)';
}

bool salaryTableExists(Database db, String name) {
  try {
    return db
        .select(
          "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
          [name],
        )
        .isNotEmpty;
  } on SqliteException {
    return false;
  }
}

List<Map<String, Object?>> requiredSalaryRows(
  Database db,
  String sql, {
  List<Object?> args = const [],
  String? requiredTable,
  bool optionalIfMissing = false,
}) {
  if (requiredTable != null && !salaryTableExists(db, requiredTable)) {
    if (optionalIfMissing) return const [];
    throw SalaryReadException('missing-table:$requiredTable');
  }
  try {
    return [
      for (final row in db.select(sql, args)) Map<String, Object?>.from(row),
    ];
  } on SqliteException catch (error) {
    throw SalaryReadException('required-query-failed', error);
  }
}

List<Map<String, Object?>> _safeRows(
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

List<Map<String, Object?>> _asMaps(Object? raw) => [
      if (raw is List)
        for (final row in raw)
          if (row is Map) Map<String, Object?>.from(row),
    ];

Map<String, Object?> _pick(Map<String, Object?> row, List<String> keys) => {
      for (final key in keys)
        if (row.containsKey(key)) key: row[key],
    };
