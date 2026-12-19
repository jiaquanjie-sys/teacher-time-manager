import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';

/// 后台 isolate 入口。只接收可复制的状态和已经校验过的规则文本，不持有数据库。
Map<String, Object?> runSalaryCompute(Map<String, Object?> message) {
  try {
    final jobs = message['jobs'];
    if (jobs is List) {
      return _runScopedJobs(jobs, message);
    }
    return _runSingle(message);
  } catch (error) {
    return {'ok': false, 'error': error.runtimeType.toString()};
  }
}

Map<String, Object?> _runScopedJobs(List jobs, Map<String, Object?> message) {
  final baselines = <Map<String, Object?>>[];
  final projectedParts = <Map<String, Object?>>[];
  final scopeBaselines = <String, Map<String, Object?>>{};
  final scopeProjected = <String, Map<String, Object?>>{};
  var engineCalls = 0;
  var reusedBaseline = false;
  var readSessions = 0;
  final scopeIds = <String>[];
  for (final raw in jobs) {
    if (raw is! Map) continue;
    final job = _copyMap(raw);
    final output = _runSingle(job);
    if (output['ok'] != true) return output;
    engineCalls += output['engineCalls'] as int? ?? 0;
    reusedBaseline = reusedBaseline || output['reusedBaseline'] == true;
    readSessions += job['readSessions'] as int? ??
        ((job['state'] as Map?)?['sessions'] as List?)?.length ??
        0;
    final baseline = _copyMap(output['baseline'] as Map);
    baselines.add(baseline);
    if (job['scopeId'] is String) {
      final scopeId = job['scopeId'] as String;
      scopeIds.add(scopeId);
      scopeBaselines[scopeId] = baseline;
    }
    final projected = output['projected'];
    if (projected is Map) {
      final copied = _copyMap(projected);
      projectedParts.add(copied);
      if (job['scopeId'] is String) {
        scopeProjected[job['scopeId'] as String] = copied;
      }
    }
  }
  final reused = message['reuseBaselines'];
  if (reused is List) {
    for (final part in reused) {
      if (part is Map) baselines.add(_copyMap(part));
    }
  }
  final reusedProjected = message['reuseProjected'];
  if (reusedProjected is List) {
    for (final part in reusedProjected) {
      if (part is Map) projectedParts.add(_copyMap(part));
    }
  }
  final reusedScopeBaselines = message['reuseScopeBaselines'];
  if (reusedScopeBaselines is Map) {
    for (final entry in reusedScopeBaselines.entries) {
      if (entry.value is Map) {
        scopeBaselines[entry.key.toString()] = _copyMap(entry.value as Map);
      }
    }
  }
  final reusedScopeProjected = message['reuseScopeProjected'];
  if (reusedScopeProjected is Map) {
    for (final entry in reusedScopeProjected.entries) {
      if (entry.value is Map) {
        scopeProjected[entry.key.toString()] = _copyMap(entry.value as Map);
      }
    }
  }
  if (baselines.isEmpty) {
    return {
      'ok': false,
      'error': 'empty-scope-result',
    };
  }
  final pending = message['pending'];
  if (pending is List && pending.isNotEmpty) {
    final projectedHashes = {
      for (final part in projectedParts) part['resultHash'],
    };
    for (final entry in scopeBaselines.entries) {
      if (!scopeProjected.containsKey(entry.key)) {
        projectedParts.add(_copyMap(entry.value));
        scopeProjected[entry.key] = _copyMap(entry.value);
      }
    }
    for (final part in baselines) {
      if (!projectedHashes.contains(part['resultHash']) &&
          !projectedParts.any(
              (projected) => projected['resultHash'] == part['resultHash'])) {
        projectedParts.add(_copyMap(part));
      }
    }
  }
  final baseline = _mergeRaw(baselines);
  final projected = projectedParts.isEmpty ? null : _mergeRaw(projectedParts);
  return {
    'ok': true,
    'baseline': baseline,
    'projected': projected,
    'hash': baseline['resultHash'],
    'engineCalls': engineCalls,
    'reusedBaseline': reusedBaseline,
    'readSessions': readSessions,
    'scopeIds': scopeIds,
    'scopeBaselines': scopeBaselines,
    'scopeProjected': scopeProjected,
  };
}

Map<String, Object?> _runSingle(Map<String, Object?> message) {
  final state = _copyMap(message['state'] as Map);
  final packages = <String, String?>{};
  final rawPackages = message['packages'];
  if (rawPackages is Map) {
    for (final entry in rawPackages.entries) {
      final value = entry.value;
      packages[entry.key.toString()] = value is String ? value : null;
    }
  }
  final asOf = message['asOf'] as String?;
  final pending = message['pending'];
  final reused =
      message['baseline'] is Map && pending is List && pending.isNotEmpty;
  var engineCalls = 0;
  late SalaryState baseline;
  if (message['baseline'] is Map &&
      (reused || message['skipBaseline'] == true)) {
    baseline = SalaryState(_copyMap(message['baseline'] as Map));
  } else {
    engineCalls++;
    baseline = computeSalaryState(
      _copyMap(state),
      packageText: (revision) => packages[revision['id'] as String?],
      asOf: asOf,
    );
  }
  if (message['mergeBaseline'] is Map && message['impact'] is Map) {
    baseline = _mergeIncremental(
      SalaryState(_copyMap(message['mergeBaseline'] as Map)),
      baseline,
      Map<String, Object?>.from(message['impact'] as Map),
    );
  }
  Map<String, Object?>? projected;
  if (pending is List && pending.isNotEmpty) {
    final overlaid = _copyMap(state);
    final sessions = <Object?, Map<String, Object?>>{
      for (final row in (overlaid['sessions'] as List? ?? const []))
        if (row is Map) row['id']: _copyMap(row),
    };
    for (final row in pending) {
      if (row is! Map) continue;
      final overlay = _copyMap(row);
      final id = overlay['id'];
      sessions[id] = {...?sessions[id], ...overlay};
    }
    overlaid['sessions'] = sessions.values.toList();
    engineCalls++;
    projected = computeSalaryState(
      overlaid,
      packageText: (revision) => packages[revision['id'] as String?],
      asOf: asOf,
    ).raw;
  }
  return {
    'ok': true,
    'baseline': baseline.raw,
    'projected': projected,
    'hash': baseline.resultHash,
    'engineCalls': engineCalls,
    'reusedBaseline': reused || message['skipBaseline'] == true,
    'readSessions': (state['sessions'] as List?)?.length ?? 0,
    'scopeId': message['scopeId'],
  };
}

SalaryState _mergeIncremental(
  SalaryState baseline,
  SalaryState computed,
  Map<String, Object?> impact,
) {
  Set<String> ids(String key) => {
        for (final item in (impact[key] as List? ?? const []))
          if (item is String) item,
      };
  final sessionIds = ids('sessionIds');
  final studentIds = ids('studentIds');
  final institutionIds = ids('institutionIds');
  final months = ids('periodMonths');
  final needsPeriod = impact['needsPeriod'] == true;
  final needsHistory = impact['needsHistory'] == true;
  final independent = impact['independentSessions'] == true;
  bool replaceSession(Map<String, Object?> row) {
    final id = row['sessionId'];
    if (id is String && sessionIds.contains(id)) return true;
    if (independent) {
      return computed.sessions
          .any((item) => item['sessionId'] == row['sessionId']);
    }
    final studentId = row['studentId'];
    if (needsHistory && studentId is String && studentIds.contains(studentId)) {
      if (!needsPeriod) return true;
      final date = '${row['date'] ?? ''}';
      return months.any(date.startsWith);
    }
    if (needsPeriod) {
      final date = '${row['date'] ?? ''}';
      return institutionIds.contains(row['institutionId']) &&
          months.any(date.startsWith);
    }
    return computed.sessions
        .any((item) => item['sessionId'] == row['sessionId']);
  }

  final sessions = [
    for (final row in baseline.sessions)
      if (!replaceSession(row)) row,
    for (final row in computed.sessions) row,
  ];
  final seen = <Object?>{};
  final uniqueSessions = [
    for (final row in sessions.reversed)
      if (seen.add(row['sessionId'])) row,
  ].reversed.toList()
    ..sort((a, b) => '${a['sessionId']}'.compareTo('${b['sessionId']}'));
  final periods = [
    for (final row in baseline.periods)
      if (!computed.periods.any((item) =>
          item['scopeId'] == row['scopeId'] &&
          item['periodKey'] == row['periodKey']))
        row,
    ...computed.periods,
  ];
  bool redemptionTouched(Map<String, Object?> row) {
    final sourceId = row['sourceId'] ?? row['id'];
    if (sourceId != null &&
        computed.redemptions.any(
          (item) => (item['sourceId'] ?? item['id']) == sourceId,
        )) {
      return true;
    }
    final institutionId = row['institutionId'] ?? row['institution_id'];
    if (institutionId is String && institutionIds.contains(institutionId)) {
      if (impact['needsConversion'] == true || studentIds.isEmpty) return true;
      final studentId = row['studentId'] ?? row['student_id'];
      return studentId is String && studentIds.contains(studentId);
    }
    final sessionId = row['sessionId'];
    return sessionId is String && sessionIds.contains(sessionId);
  }

  return SalaryState({
    'sessions': uniqueSessions,
    'periods': periods,
    'redemptions': [
      for (final row in baseline.redemptions)
        if (!redemptionTouched(row)) row,
      ...computed.redemptions,
    ],
    'obligations': [
      for (final row in baseline.obligations)
        if (!computed.obligations.any((item) => item['id'] == row['id'])) row,
      ...computed.obligations,
    ],
    'obligationEvents': [
      ...baseline.obligationEvents,
      for (final row in computed.obligationEvents)
        if (!baseline.obligationEvents.any((old) => old['id'] == row['id']))
          row,
    ],
    'blocked': [
      for (final row in baseline.blocked)
        if (!computed.blocked
                .any((item) => item['sessionId'] == row['sessionId']) &&
            !sessionIds.contains(row['sessionId']))
          row,
      ...computed.blocked,
    ],
    'problems': computed.problems,
    'frozen': computed.frozen,
    'resultHash': computed.resultHash,
  });
}

Map<String, Object?> _mergeRaw(List<Map<String, Object?>> parts) {
  if (parts.length == 1) return parts.first;
  final sessions = <Map<String, Object?>>[];
  final periods = <Map<String, Object?>>[];
  final redemptions = <Map<String, Object?>>[];
  final obligations = <Map<String, Object?>>[];
  final obligationEvents = <Map<String, Object?>>[];
  final blocked = <Map<String, Object?>>[];
  final problems = <Map<String, Object?>>[];
  final frozen = <Object?>[];
  for (final part in parts) {
    sessions.addAll(_maps(part['sessions']));
    periods.addAll(_maps(part['periods']));
    redemptions.addAll(_maps(part['redemptions']));
    obligations.addAll(_maps(part['obligations']));
    obligationEvents.addAll(_maps(part['obligationEvents']));
    blocked.addAll(_maps(part['blocked']));
    problems.addAll(_maps(part['problems']));
    final frozenPart = part['frozen'];
    if (frozenPart is List) frozen.addAll(frozenPart);
  }
  return {
    'sessions': _uniqueBy(sessions, (row) => row['sessionId']),
    'periods': _uniqueBy(
      periods,
      (row) => '${row['scopeId']}|${row['periodKey']}',
    ),
    'redemptions': _uniqueBy(
      redemptions,
      (row) => row['sourceId'] ?? row['id'],
    ),
    'obligations': _uniqueBy(obligations, (row) => row['id']),
    'obligationEvents': _uniqueBy(obligationEvents, (row) => row['id']),
    'blocked': _uniqueBy(blocked, (row) => row['sessionId']),
    'problems': problems,
    'frozen': frozen,
    'resultHash': [
      for (final part in parts) part['resultHash'],
    ].join('|'),
  };
}

List<Map<String, Object?>> _uniqueBy(
  List<Map<String, Object?>> rows,
  Object? Function(Map<String, Object?> row) keyOf,
) {
  final seen = <Object?>{};
  return [
    for (final row in rows.reversed)
      if (seen.add(keyOf(row))) row,
  ].reversed.toList();
}

List<Map<String, Object?>> _maps(Object? raw) => [
      if (raw is List)
        for (final row in raw)
          if (row is Map) _copyMap(row),
    ];

Map<String, Object?> _copyMap(Map raw) => {
      for (final entry in raw.entries)
        entry.key.toString(): _copyValue(entry.value),
    };

Object? _copyValue(Object? value) {
  if (value is Map) return _copyMap(value);
  if (value is List) return [for (final item in value) _copyValue(item)];
  return value;
}
