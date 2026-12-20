import '../models/salary_summary.dart';
export '../models/salary_summary.dart';
import 'dart:convert';
import 'dart:math';

import 'package:salary_rules/salary_rules.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';

/// 官方规则包的本机缓存（下载、验签由官方目录接入）。未配置时官方规则一律视为不可用，
/// 该机构的课次只能查看已确认金额、不能编辑（方案第九节「离线规则缓存」）。
abstract class OfficialRuleCache {
  /// 返回已验证签名与摘要的规范化文本；没有或校验失败时返回 null。
  String? read(String packageId, String version, String contentHash);

  /// 目录中比 [version] 新、尚未应用的必须更新版本；确认前该机构暂停记课（第十二节第 5 条）。
  String? requiredUpdate(String packageId, String version) => null;
}

OfficialRuleCache? officialRuleCache;

/// 把主 isolate 已校验的官方规则文本带到后台 isolate。后台不能共享主 isolate 的缓存对象。
class MemoryOfficialRuleCache extends OfficialRuleCache {
  MemoryOfficialRuleCache(this.packages);

  final Map<String, String> packages;

  static String key(String packageId, String version, String contentHash) =>
      '$packageId\u0000$version\u0000$contentHash';

  @override
  String? read(String packageId, String version, String contentHash) =>
      packages[key(packageId, version, contentHash)];
}

Map<String, String> snapshotOfficialRulePackages(Database db) {
  final cache = officialRuleCache;
  if (cache == null) return {};
  final out = <String, String>{};
  void take(Map<String, Object?> row) {
    if ('${row['package_source'] ?? ''}' != 'official') return;
    final id = '${row['package_id'] ?? ''}';
    final version = '${row['version'] ?? ''}';
    final hash = '${row['content_hash'] ?? ''}';
    if (id.isEmpty || version.isEmpty || hash.isEmpty) return;
    final text = cache.read(id, version, hash);
    if (text != null && text.isNotEmpty) {
      out[MemoryOfficialRuleCache.key(id, version, hash)] = text;
    }
  }

  try {
    for (final row in db.select('SELECT * FROM institution_rule_revisions')) {
      take(Map<String, Object?>.from(row));
    }
  } on SqliteException {
    return out;
  }
  try {
    for (final row in db.select('SELECT * FROM salary_group_rule_revisions')) {
      take(Map<String, Object?>.from(row));
    }
  } on SqliteException {
    // 旧库可能还没有计薪组规则表。
  }
  return out;
}

String officialRuleAvailabilityKey(Database db) {
  final snapshot = snapshotOfficialRulePackages(db);
  final keys = snapshot.keys.toList()..sort();
  return '${officialRuleCache.runtimeType}|${keys.join(',')}';
}

void installOfficialRuleSnapshot(Object? raw) {
  if (raw is! Map) return;
  officialRuleCache = MemoryOfficialRuleCache({
    for (final entry in raw.entries)
      if (entry.value is String) entry.key.toString(): entry.value as String,
  });
}

/// 旧算法兼容期已结束（方案 15.6、D24），由工作台按服务器的迁移状态设置。之后仍为旧算法的机构
/// 只能查看、不能记课，直到绑定规则包；没有设置时（旧服务器或尚未读取到状态）不限制。
bool Function()? legacyCompatibilityEnded;

/// 旧算法机构停止日常记课。无机构的有效自定义时薪仍可记课，不挂到 inst-default。
void assertLegacyRecordingOpen(Database db, {required String classId, String? sessionId}) {
  final sessionRows = db.select(
    'SELECT institution_id FROM tutoring_sessions WHERE id = ?',
    [sessionId ?? ''],
  );
  final sessionInstitution = sessionRows.isEmpty
      ? ''
      : ((sessionRows.first['institution_id'] as String?) ?? '').trim();
  final classRows = db.select(
    'SELECT institution_id, custom_hourly_rate FROM tutoring_classes WHERE id = ?',
    [classId],
  );
  final classInstitution = classRows.isEmpty
      ? ''
      : ((classRows.first['institution_id'] as String?) ?? '').trim();
  if (sessionInstitution.isEmpty && classInstitution.isEmpty && classRows.isNotEmpty) {
    final raw = classRows.first['custom_hourly_rate'];
    final rate = raw is num ? raw.toDouble() : double.tryParse('$raw');
    if (rate != null && rate.isFinite && rate >= 0) return;
  }
  final institutionId = sessionInstitution.isNotEmpty
      ? sessionInstitution
      : classInstitution;
  if (institutionId.isEmpty) return;
  final rows = db.select(
      'SELECT calc_mode FROM salary_institutions WHERE id = ?',
      [institutionId]);
  if (rows.isNotEmpty && rows.first['calc_mode'] == 'rules') return;
  throw const AppException('旧机构已停止日常记课和排课，请先把未记课程转到规则机构');
}

/// 规则模式（calc_mode = 'rules'）机构的受管范围。旧算法代码跳过这些学生与课次，
/// 没有规则模式机构时为空，旧算法行为不变。
class RulesScope {
  RulesScope(this.institutionIds, this.classIds, Set<String> sessionIds)
      : _sessionIds = sessionIds,
        _sessionLoader = null;
  RulesScope._lazy(this.institutionIds, this.classIds, this._sessionLoader)
      : _sessionIds = null;
  static final empty = RulesScope({}, {}, {});

  final Set<String> institutionIds;
  final Set<String> classIds;
  Set<String>? _sessionIds;
  final Set<String> Function()? _sessionLoader;
  Set<String> get sessionIds =>
      _sessionIds ??= _sessionLoader?.call() ?? <String>{};
  bool get isEmpty => institutionIds.isEmpty;

  static RulesScope of(Database db) {
    final Set<String> institutions;
    try {
      institutions = {
        for (final r in db.select(
            "SELECT id FROM salary_institutions WHERE calc_mode = 'rules'"))
          r['id'] as String
      };
    } on SqliteException {
      return empty;
    }
    if (institutions.isEmpty) return empty;
    return RulesScope._lazy(
      institutions,
      {
        for (final r in db.select(
            "SELECT c.id FROM tutoring_classes c JOIN salary_institutions i ON i.id = c.institution_id WHERE i.calc_mode = 'rules'"))
          r['id'] as String
      },
      () => {
        for (final r in db.select(
            "SELECT s.id FROM tutoring_sessions s LEFT JOIN tutoring_classes c ON c.id = s.class_id "
            "JOIN salary_institutions i ON i.id = COALESCE(NULLIF(s.institution_id, ''), c.institution_id) "
            "WHERE i.calc_mode = 'rules'"))
          r['id'] as String
      },
    );
  }

  static bool classUsesRules(Database db, String classId) {
    try {
      return db.select(
        "SELECT 1 FROM tutoring_classes c JOIN salary_institutions i ON i.id = c.institution_id "
        "WHERE c.id = ? AND i.calc_mode = 'rules' LIMIT 1",
        [classId],
      ).isNotEmpty;
    } on SqliteException {
      return false;
    }
  }

  static bool sessionUsesRules(Database db, String sessionId) {
    try {
      return db.select(
        "SELECT 1 FROM tutoring_sessions s "
        "LEFT JOIN tutoring_classes c ON c.id = s.class_id "
        "JOIN salary_institutions i ON i.id = COALESCE(NULLIF(s.institution_id, ''), c.institution_id) "
        "WHERE s.id = ? AND i.calc_mode = 'rules' LIMIT 1",
        [sessionId],
      ).isNotEmpty;
    } on SqliteException {
      return false;
    }
  }

  static bool hasLegacyPayroll(Database db) {
    try {
      final liveLegacy = db
          .select(
            "SELECT 1 FROM salary_institutions "
            "WHERE IFNULL(calc_mode, '') != 'rules' "
            "AND IFNULL(deletion_state, '') != 'completed' LIMIT 1",
          )
          .isNotEmpty;
      if (liveLegacy &&
          db
              .select(
                "SELECT 1 FROM tutoring_classes c "
                "LEFT JOIN salary_institutions i ON i.id = c.institution_id "
                "WHERE (c.institution_id IS NULL OR c.institution_id = '') "
                "AND (c.custom_hourly_rate IS NULL) "
                "AND IFNULL(c.is_active, 1) = 1 LIMIT 1",
              )
              .isNotEmpty) {
        return true;
      }
      if (db
          .select(
            "SELECT 1 FROM tutoring_classes c "
            "JOIN salary_institutions i ON i.id = c.institution_id "
            "WHERE IFNULL(i.calc_mode, '') != 'rules' "
            "AND IFNULL(i.deletion_state, '') != 'completed' LIMIT 1",
          )
          .isNotEmpty) {
        return true;
      }
      return db.select(
        "SELECT 1 FROM tutoring_sessions s "
        "LEFT JOIN tutoring_classes c ON c.id = s.class_id "
        "LEFT JOIN salary_institutions i ON i.id = COALESCE(NULLIF(s.institution_id, ''), c.institution_id) "
        "WHERE i.id IS NOT NULL AND IFNULL(i.calc_mode, '') != 'rules' "
        "AND IFNULL(i.deletion_state, '') != 'completed' LIMIT 1",
      ).isNotEmpty;
    } on SqliteException {
      return true;
    }
  }
}

/// 参数修改与可选更新的生效方式（D20）；必须更新用服务器分配的生效月份（D16）。
enum RuleEffectiveChoice { monthStart, today, requiredMonth }

class SalaryProjection {
  const SalaryProjection(
    this.deltas,
    this.issues, {
    this.complete = true,
    this.outcome = 'complete',
  });
  final Map<String, int> deltas;
  final List<Map<String, Object?>> issues;
  final bool complete;
  final String outcome;
}

bool Function(Database db)? salaryComputeDeferred;
SalaryState? Function(Database db)? salaryPublishedPreview;
SalaryProjection? Function(Database db, String key)? salaryProjectionHit;
void Function(
  Database db,
  List<Map<String, Object?>> pending,
  Set<String> sessionIds,
  String startDate,
  String endDate,
  String key,
)? salaryProjectionMiss;
List<SalaryRecord>? Function(Database db, List<SalaryRecord> legacy)?
    salaryRecordsWithoutCompute;

String salaryProjectionKey({
  required List<Map<String, Object?>> pending,
  required Set<String> sessionIds,
  required String startDate,
  required String endDate,
}) {
  final ids = sessionIds.toList()..sort();
  final rows = [
    for (final row in pending)
      '${row['id']}|${row['scheduled_at']}|${row['duration_minutes']}|${row['lesson_type']}|${row['class_id']}|${row['institution_id']}',
  ]..sort();
  return '$startDate..$endDate#${ids.join(',')}#${rows.join(',')}';
}

SalaryProjection buildSalaryProjection({
  required Map<String, Object?> sessionsState,
  required SalaryState baseline,
  required SalaryState projected,
  required Set<String> locked,
  required Set<String> sessionIds,
  required String startDate,
  required String endDate,
  required List<Map<String, Object?>> pending,
}) {
  Map<String, int> totals(SalaryState result) {
    final sums = <String, int>{};
    void add(String key, int fen) => sums.update(key, (v) => v + fen, ifAbsent: () => fen);
    for (final session in result.sessions) {
      if (!sessionIds.contains(session['sessionId'])) continue;
      for (final line in (session['lines'] as List).cast<Map<String, Object?>>()) {
        if (line['replaced'] != true) {
          add(session['institutionId'] as String, line['amountFen'] as int);
        }
      }
    }
    for (final period in result.periods) {
      final date = period['start'] as String;
      if (date.compareTo(startDate) < 0 || date.compareTo(endDate) >= 0) continue;
      for (final line in (period['lines'] as List).cast<Map<String, Object?>>()) {
        if (locked.contains('${period['scopeId']}\u0000${period['periodKey']}\u0000${line['lineId']}')) {
          continue;
        }
        add(
          period['scope'] == 'group' ? 'group:${period['scopeId']}' : period['scopeId'] as String,
          line['amountFen'] as int,
        );
      }
    }
    for (final reward in result.redemptions) {
      if (sessionIds.contains(reward['sessionId'])) {
        add(reward['institutionId'] as String, reward['totalFen'] as int);
      }
    }
    return sums;
  }

  final issues = <Map<String, Object?>>[
    ...baseline.blocked.where((row) => sessionIds.contains(row['sessionId'])),
    ...projected.blocked.where((row) => sessionIds.contains(row['sessionId'])),
    ...baseline.problems,
    ...projected.problems,
    for (final id in projected.frozen)
      if (pending.any((row) => row['id'] == id))
        {
          'sessionId': id,
          'code': 'E_REVISION_MISSING',
          'message': '待上课程没有适用的生效规则',
        },
  ];
  final failed = <String>{};
  var unknownFailure = false;
  for (final issue in issues) {
    final institution = issue['institutionId'];
    if (institution is String) {
      failed.add(institution);
    } else {
      final lesson = (sessionsState['sessions'] as List).cast<Map<String, Object?>>().where(
        (row) => row['id'] == issue['sessionId'],
      );
      final institutionId = lesson.isEmpty ? null : lesson.first['institution_id'];
      if (institutionId is String) {
        failed.add(institutionId);
      } else {
        unknownFailure = true;
      }
    }
  }
  final before = totals(baseline);
  final after = totals(projected);
  return SalaryProjection(
    {
      for (final key in {...before.keys, ...after.keys})
        if (!unknownFailure &&
            !failed.contains(key) &&
            !(issues.isNotEmpty && key.startsWith('group:')) &&
            after.containsKey(key) &&
            before.containsKey(key) &&
            after[key] != before[key])
          key: after[key]! - before[key]!,
    },
    issues,
  );
}

DateTime Function() rulesFrameworkNow = DateTime.now;

class RulesFramework {
  RulesFramework(this.db, {DateTime Function()? now})
      : _now = now ?? rulesFrameworkNow;

  final Database db;
  final DateTime Function() _now;

  /// 账号时区的当天日期：预览据此推进权益到期，与服务器复算口径相同。
  String get today => salaryLocalParts(
          DateTime.fromMillisecondsSinceEpoch(_now().millisecondsSinceEpoch, isUtc: true)
              .toIso8601String(),
          accountTimezone)
      .date;

  static final Expando<({int version, String asOf, SalaryState state})> _cache =
      Expando();

  String get accountTimezone {
    try {
      final rows = db.select('SELECT timezone FROM user_preferences LIMIT 1');
      return salaryAccountTimezone(rows.isEmpty ? null : Map.of(rows.first));
    } on SqliteException {
      return defaultSalaryTimezone;
    }
  }

  /// 规则内容：自制与导入的包取账号同步的 user_rule_packages，官方包取本机缓存；
  /// 内容摘要、包 ID 与版本都必须与规则修订一致，否则视为不可用。
  String? packageText(Map<String, Object?> revision) {
    String? text;
    if (revision['package_source'] == 'official') {
      text = officialRuleCache?.read(revision['package_id'] as String,
          revision['version'] as String, revision['content_hash'] as String);
    } else {
      final rows = db.select(
          'SELECT content FROM user_rule_packages WHERE package_id = ? AND version = ?',
          [revision['package_id'], revision['version']]);
      text = rows.isEmpty ? null : rows.first['content'] as String;
    }
    if (text == null) return null;
    final checked = localSalaryEngine({'op': 'canonical', 'package': text});
    final result = checked['result'];
    if (checked['ok'] != true ||
        result is! Map ||
        result['contentHash'] != revision['content_hash'] ||
        result['id'] != revision['package_id'] ||
        result['version'] != revision['version']) {
      return null;
    }
    return text;
  }

  List<Map<String, Object?>> _rows(String sql) =>
      [for (final r in db.select(sql)) Map<String, Object?>.of(r)];

  List<Map<String, Object?>> _sessionRowsForRules() {
    const columns =
        'id, class_id, scheduled_at, actual_start, status, duration_minutes, lesson_type, notes, '
        'completion_snapshot, trial_kind, institution_id, pricing_order_key, occurrence_timezone, '
        'occurrence_local_date, occurrence_local_time';
    final hasFrozen = db
        .select('PRAGMA table_info(salary_records)')
        .any((column) => column['name'] == 'legacy_frozen');
    const rulesOnly =
        "IFNULL((SELECT i.calc_mode FROM salary_institutions i "
        "WHERE i.id = COALESCE(NULLIF(s.institution_id, ''), "
        "(SELECT c.institution_id FROM tutoring_classes c WHERE c.id = s.class_id))), '') = 'rules'";
    if (!hasFrozen) {
      return _rows(
        'SELECT $columns FROM tutoring_sessions s WHERE $rulesOnly',
      );
    }
    return _rows(
      'SELECT $columns FROM tutoring_sessions s '
      'WHERE $rulesOnly '
      'AND NOT EXISTS (SELECT 1 FROM salary_records r WHERE r.session_id = s.id AND IFNULL(r.legacy_frozen, 0) = 1)',
    );
  }

  Map<String, Object?> loadState() {
    final preferences = _rows('SELECT timezone FROM user_preferences LIMIT 1');
    return {
      'preferences': preferences.isEmpty ? null : preferences.first,
      'institutions': _rows(
          'SELECT id, calc_mode, calculation_group_id FROM salary_institutions'),
      'students': _rows(
          'SELECT id, institution_id, grade_level, custom_hourly_rate FROM tutoring_classes'),
      'gradeRates': _rows(
          'SELECT institution_id, grade_level, grade_label FROM salary_institution_grade_rates'),
      'sessions': _sessionRowsForRules(),
      'revisions': _rows('SELECT * FROM institution_rule_revisions'),
      'events': _rows('SELECT * FROM institution_rule_effective_events'),
      'fieldValues': _rows('SELECT * FROM custom_field_values'),
      'obligations': withMigrationSeeds(
          _rows('SELECT * FROM salary_obligations'), _rows('SELECT * FROM rule_migration_state')),
      'groupRevisions': _rows('SELECT * FROM salary_group_rule_revisions'),
      'groupEvents': _rows('SELECT * FROM salary_group_rule_effective_events'),
      'memberships': _rows('SELECT * FROM salary_group_membership_events'),
      'obligationEvents': _rows('SELECT * FROM salary_obligation_events'),
      'migrationStates': _rows('SELECT * FROM rule_migration_state'),
    };
  }

  /// 本机预览（与服务器使用同一核心与引擎，结果哈希可直接比对）。资料没变时复用上次结果。
  SalaryState preview() {
    final hooked = salaryPublishedPreview?.call(db);
    if (hooked != null) return hooked;
    final version = db.select('SELECT total_changes() AS n').first['n'] as int;
    final asOf = today;
    final cached = _cache[db];
    if (cached != null && cached.version == version && cached.asOf == asOf) {
      return cached.state;
    }
    final state =
        computeSalaryState(loadState(), packageText: packageText, asOf: asOf);
    _cache[db] = (version: version, asOf: asOf, state: state);
    return state;
  }

  /// 在内存中把待上课当作按计划完成，使用同一规则引擎计算月总预估增量。
  /// 不写课次、账本或权益事件；已确认金额仍由首页原有汇总保留。
  Map<String, int> projectedSalaryDeltas(List<Map<String, Object?>> pending,
      Set<String> sessionIds, String startDate, String endDate) =>
      projectSalary(pending, sessionIds, startDate, endDate).deltas;

  SalaryProjection projectSalary(List<Map<String, Object?>> pending,
      Set<String> sessionIds, String startDate, String endDate) {
    if (pending.isEmpty) return const SalaryProjection({}, []);
    if (salaryComputeDeferred?.call(db) == true) {
      final key = salaryProjectionKey(
        pending: pending,
        sessionIds: sessionIds,
        startDate: startDate,
        endDate: endDate,
      );
      final hit = salaryProjectionHit?.call(db, key);
      if (hit != null) return hit;
      salaryProjectionMiss?.call(db, pending, sessionIds, startDate, endDate, key);
      return const SalaryProjection({}, [], complete: false, outcome: 'pending');
    }
    final state = loadState();
    final replacements = {for (final r in pending) r['id']: r};
    state['sessions'] = [
      for (final r in (state['sessions'] as List).cast<Map<String, Object?>>())
        replacements.remove(r['id']) ?? r,
      ...replacements.values,
    ];
    final projected = computeSalaryState(state, packageText: packageText, asOf: today);
    final locked = _rows("SELECT scope_id,period_key,line_id FROM salary_period_records WHERE status IN ('locked','settled')")
        .map((r) => '${r['scope_id']}\u0000${r['period_key']}\u0000${r['line_id']}').toSet();
    final baseline = preview();
    // 组奖励依赖成员机构，存在阻塞时不能把缺失课次当作零金额参与差额。
    return buildSalaryProjection(
      sessionsState: state,
      baseline: baseline,
      projected: projected,
      locked: locked,
      sessionIds: sessionIds,
      startDate: startDate,
      endDate: endDate,
      pending: pending,
    );
  }

  /// 服务器下发、尚待用户确认的调整建议（迁移 051 的同步表）。
  List<Map<String, Object?>> openSuggestions() => _rows(
      "SELECT * FROM salary_adjustment_suggestions WHERE status = 'open' ORDER BY id");

  List<Map<String, Object?>> ledger() =>
      _rows('SELECT * FROM salary_ledger_entries ORDER BY id');

  /// 每个来源明细当前有效的账本记录：不是冲销，也没有被冲销。
  Map<String, Map<String, Object?>> activeEntries(
      [List<Map<String, Object?>>? rows]) {
    final entries = rows ?? ledger();
    final reversed = {
      for (final e in entries)
        if (e['reverses_entry_id'] != null) e['reverses_entry_id']
    };
    return {
      for (final e in entries)
        if (e['entry_kind'] != 'reversal' && !reversed.contains(e['id']))
          '${e['source_type']}\u0000${e['source_id']}\u0000${e['line_id']}': e
    };
  }

  Map<String, RulesSessionSalary> sessionSalaries([SalaryState? computed]) {
    final state = computed ?? preview();
    final active = activeEntries();
    // Group once: scanning the entire ledger per session is quadratic.
    final bySession = <String, List<Map<String, Object?>>>{};
    for (final entry in active.values) {
      if (entry['source_type'] == 'session') {
        bySession.putIfAbsent(entry['source_id'] as String, () => []).add(entry);
      }
    }
    final suggested = {
      for (final s in openSuggestions())
        if (s['source_type'] == 'session') s['source_id']
    };
    final out = <String, RulesSessionSalary>{};
    for (final s in state.sessions) {
      final id = s['sessionId'] as String;
      final lines = (s['lines'] as List).cast<Map<String, Object?>>();
      final paid = [for (final l in lines) if (l['replaced'] != true) l];
      // 课表保留原始单节金额；期间替代只影响统计净差额。
      final previewFen =
          lines.fold<int>(0, (sum, l) => sum + (l['amountFen'] as int));
      final entries = [
        for (final l in paid)
          if (active['session\u0000$id\u0000${l['lineId']}'] != null)
            active['session\u0000$id\u0000${l['lineId']}']!
      ];
      final own = bySession[id] ?? const <Map<String, Object?>>[];
      final paidIds = {for (final l in paid) l['lineId']};
      final stale = own.any((e) => !paidIds.contains(e['line_id']));
      final confirmedFen = entries.isEmpty && !stale
          ? null
          : own.fold<int>(0, (sum, e) => sum + (e['amount_fen'] as int));
      final settled = entries.any((e) => e['status'] == 'settled');
      final matches = !stale &&
          entries.length == paid.length &&
          entries.every((e) => e['output_hash'] == s['outputHash']);
      // 服务器下发的调整建议优先：其他设备的迟到修改在本机预览之外也能看到。
      final status = suggested.contains(id)
          ? 'adjustment'
          : lines.isNotEmpty && paid.isEmpty
              ? 'replaced'
              : matches
                  ? (settled ? 'settled' : 'confirmed')
                  : (settled ? 'adjustment' : 'provisional');
      out[id] = RulesSessionSalary(
          sessionId: id,
          status: status,
          previewFen: previewFen,
          confirmedFen: confirmedFen,
          settled: settled);
    }
    for (final b in state.blocked) {
      final id = b['sessionId'] as String;
      final confirmed = (bySession[id] ?? const <Map<String, Object?>>[])
          .map((e) => e['amount_fen'] as int);
      out[id] = RulesSessionSalary(
          sessionId: id,
          status: 'blocked',
          confirmedFen: confirmed.isEmpty ? null : confirmed.reduce((a, b) => a + b));
    }
    for (final id in state.frozen) {
      out[id] = RulesSessionSalary(sessionId: id, status: 'frozen');
    }
    return out;
  }

  /// 按规则计薪的课次在服务器账本或本机预览中的金额，包装成旧界面使用的薪资记录。
  List<SalaryRecord> salaryRecords({Map<String, RulesSessionSalary>? salaries}) => [
        for (final s in (salaries ?? sessionSalaries()).values)
          if (s.status != 'frozen' && s.displayFen != null)
            SalaryRecord(
              id: 'rules:${s.sessionId}',
              sessionId: s.sessionId,
              calculatedAmount: s.displayFen! / 100,
              adjustedAmount: null,
              isSettled: s.settled,
            ),
      ];

  /// 每笔延迟权益兑现的金额与结算状态（与单节课相同的确认口径：账本有效记录齐全且输出哈希一致才算已确认）。
  List<RulesRedemptionSalary> redemptionSalaries() {
    final state = preview();
    final active = activeEntries();
    final suggested = {
      for (final s in openSuggestions())
        if (s['source_type'] == 'obligation') s['source_id']
    };
    final locked = {
      for (final r in _rows("SELECT scope_id, period_key FROM salary_period_records WHERE status IN ('locked', 'settled')"))
        '${r['scope_id']}|${r['period_key']}'
    };
    return [
      for (final r in state.redemptions)
        () {
          final sourceId = r['sourceId'] as String;
          final lines = (r['lines'] as List).cast<Map<String, Object?>>();
          final entries = [
            for (final l in lines)
              if (active['obligation\u0000$sourceId\u0000${l['lineId']}'] case final e?) e
          ];
          final own = active.entries.where((e) => e.key.startsWith('obligation\u0000$sourceId\u0000'));
          final settled = entries.any((e) => e['status'] == 'settled');
          final matches = entries.length == lines.length &&
              own.length == lines.length &&
              entries.every((e) => e['output_hash'] == r['outputHash']);
          final labels = {for (final l in lines) if (l['label'] is String) l['label'] as String};
          return RulesRedemptionSalary(
            sourceId: sourceId,
            title: labels.isEmpty ? '奖励兑现' : labels.join('、'),
            sessionId: r['sessionId'] as String?,
            settlement: r['settlement'] as String? ?? 'with_period',
            status: suggested.contains(sourceId)
                ? 'adjustment'
                : matches
                    ? (settled ? 'settled' : 'confirmed')
                    : (settled ? 'adjustment' : 'provisional'),
            previewFen: r['totalFen'] as int,
            confirmedFen: own.isEmpty ? null : own.fold<int>(0, (n, e) => n + (e.value['amount_fen'] as int)),
            settled: settled,
            locked: locked.contains('${r['institutionId']}|${r['periodKey']}'),
          );
        }(),
    ];
  }

  /// 旧界面读取的薪资记录：没有规则模式机构时原样返回；否则规则计价的课次改用规则金额。
  static List<SalaryRecord> withRulesRecords(
      Database db, List<SalaryRecord> legacy, {bool compute = true}) {
    if (!compute) {
      final replaced = salaryRecordsWithoutCompute?.call(db, legacy);
      if (replaced != null) return replaced;
    }
    final kept = keptSessionAmounts(db);
    final scoped = !RulesScope.of(db).isEmpty;
    if (!scoped && kept.isEmpty) return legacy;
    final rules = RulesFramework(db);
    final priced = scoped
        ? {
            for (final s in rules.sessionSalaries().values)
              if (s.status != 'frozen') s.sessionId
          }
        : const <String>{};
    return [
      for (final r in legacy)
        if (!priced.contains(r.sessionId) && !kept.containsKey(r.sessionId)) r,
      if (scoped) ...rules.salaryRecords(),
      for (final e in kept.entries)
        SalaryRecord(
          id: 'kept:${e.key}',
          sessionId: e.key,
          calculatedAmount: e.value / 100,
          adjustedAmount: null,
          isSettled: true,
        ),
    ];
  }

  /// 部分回退（D18 选择保留）：机构已回到旧算法，但课次仍有有效的新框架已结算或已锁定金额，
  /// 这些课按保留的原账金额显示（分），不再用旧代码的结果。
  static Map<String, int> keptSessionAmounts(Database db) {
    final List<Map<String, Object?>> entries;
    final Set<Object?> lockedPeriods;
    final Set<Object?> rulesInstitutions;
    try {
      entries = [
        for (final r in db.select("SELECT * FROM salary_ledger_entries WHERE source_type = 'session'"))
          Map<String, Object?>.of(r)
      ];
      if (entries.isEmpty) return const {};
      lockedPeriods = {
        for (final r in db.select(
            "SELECT scope_id, period_key FROM salary_period_records WHERE status IN ('locked', 'settled')"))
          '${r['scope_id']}|${r['period_key']}'
      };
      rulesInstitutions = {
        for (final r in db.select("SELECT id FROM salary_institutions WHERE calc_mode = 'rules'")) r['id']
      };
    } on SqliteException {
      return const {};
    }
    final reversed = {for (final e in entries) if (e['reverses_entry_id'] != null) e['reverses_entry_id']};
    final out = <String, int>{};
    for (final e in entries) {
      if (e['entry_kind'] == 'reversal' || reversed.contains(e['id'])) continue;
      if (e['calculation_scope'] != 'institution' || rulesInstitutions.contains(e['scope_id'])) continue;
      final frozen = e['status'] == 'settled' ||
          (e['period_key'] != null && lockedPeriods.contains('${e['scope_id']}|${e['period_key']}'));
      if (!frozen) continue;
      final id = e['source_id'] as String;
      out[id] = (out[id] ?? 0) + (e['amount_fen'] as int);
    }
    return out;
  }

  /// 部分回退（D18 选择保留）的权益兑现：机构已回到旧算法，兑现仍有有效的已结算或已锁定原账。
  /// 旧算法不再为它另记奖励课，金额按保留的原账计入（来源 ID → 触发课次与金额，分）。
  static Map<String, ({String? sessionId, int fen})> keptRedemptions(Database db) {
    final List<Map<String, Object?>> entries;
    final Set<Object?> lockedPeriods;
    final Set<Object?> rulesInstitutions;
    try {
      entries = [
        for (final r in db.select("SELECT * FROM salary_ledger_entries WHERE source_type = 'obligation'"))
          Map<String, Object?>.of(r)
      ];
      if (entries.isEmpty) return const {};
      lockedPeriods = {
        for (final r in db.select(
            "SELECT scope_id, period_key FROM salary_period_records WHERE status IN ('locked', 'settled')"))
          '${r['scope_id']}|${r['period_key']}'
      };
      rulesInstitutions = {
        for (final r in db.select("SELECT id FROM salary_institutions WHERE calc_mode = 'rules'")) r['id']
      };
    } on SqliteException {
      return const {};
    }
    final reversed = {for (final e in entries) if (e['reverses_entry_id'] != null) e['reverses_entry_id']};
    final out = <String, ({String? sessionId, int fen})>{};
    for (final e in entries) {
      if (e['entry_kind'] == 'reversal' || reversed.contains(e['id'])) continue;
      if (e['calculation_scope'] != 'institution' || rulesInstitutions.contains(e['scope_id'])) continue;
      final frozen = e['status'] == 'settled' ||
          (e['period_key'] != null && lockedPeriods.contains('${e['scope_id']}|${e['period_key']}'));
      if (!frozen) continue;
      final id = e['source_id'] as String;
      final at = id.indexOf('@lesson:');
      out[id] = (
        sessionId: at < 0 ? null : id.substring(at + '@lesson:'.length),
        fen: (out[id]?.fen ?? 0) + (e['amount_fen'] as int),
      );
    }
    return out;
  }

  /// [keptRedemptions] 中触发课次落在 [sessionIdsInRange] 的合计（元）。
  static double keptRedemptionTotal(Database db, Set<String> sessionIdsInRange) =>
      keptRedemptions(db).values.where((k) => sessionIdsInRange.contains(k.sessionId)).fold<int>(0, (n, k) => n + k.fen) /
      100;

  /// 最近一次期间查询里不能计入精确小计的说明。
  List<String> coverageNotices = const [];

  /// 期间明细与权益兑现金额合计（元）。完整落在查询范围内的期间才计入。
  double periodAndRewardTotal(String startDate, String endDate,
      {Set<String>? sessionIdsInRange, String? institutionId}) =>
      periodAndRewardBreakdown(startDate, endDate,
              sessionIdsInRange: sessionIdsInRange, institutionId: institutionId)
          .fold<int>(0, (sum, line) => sum + (line['amountFen'] as int)) / 100;

  List<Map<String, Object?>> periodAndRewardBreakdown(String startDate, String endDate,
      {Set<String>? sessionIdsInRange, String? institutionId}) {
    final state = preview();
    final records = _rows('SELECT * FROM salary_period_records');
    final active = activeEntries();
    final lines = <Map<String, Object?>>[];
    final notices = <String>[];
    for (final p in state.periods) {
      final start = p['start'] as String;
      final end = p['end'] as String? ?? '';
      final overlaps = start.compareTo(endDate) < 0 &&
          (end.isEmpty || end.compareTo(startDate) > 0);
      final fullyInside = end.isNotEmpty &&
          start.compareTo(startDate) >= 0 &&
          end.compareTo(endDate) <= 0;
      if (!fullyInside) {
        if (overlaps) {
          notices.add('期间 ${p['periodKey']} 的总额不能按所选日期拆开，未计入精确小计');
        }
        continue;
      }
      final owner = p['scope'] == 'group' ? 'group:${p['scopeId']}' : p['scopeId'];
      if (institutionId != null && owner != institutionId) {
        if (p['scope'] == 'group') {
          notices.add('共同计薪总额不能分到单个机构，未计入本机构小计');
        }
        continue;
      }
      for (final l in (p['lines'] as List).cast<Map<String, Object?>>()) {
        final locked = records.where((r) =>
            r['scope_id'] == p['scopeId'] &&
            r['period_key'] == p['periodKey'] &&
            r['line_id'] == l['lineId'] &&
            (r['status'] == 'locked' || r['status'] == 'settled'));
        final posted = _periodLedgerFen(
            p['scopeId'] as String, p['periodKey'] as String, l['lineId'] as String);
        final pending = _periodPendingReview(
            p['scopeId'] as String, p['periodKey'] as String, l['lineId'] as String);
        final amountFen = locked.isNotEmpty
            ? locked.first['amount_fen']
            : (pending && posted != null)
                ? posted
                : (posted != null && l['settlement'] != 'realtime')
                    ? posted
                    : l['amountFen'];
        lines.add({
          'institutionId': p['scope'] == 'group' ? 'group:${p['scopeId']}' : p['scopeId'],
          'lineId': '${p['periodKey']}:${l['lineId']}',
          'label': l['label'] ?? l['lineId'],
          'amountFen': amountFen,
          if (pending) 'pendingReview': true,
        });
      }
    }
    for (final r in state.redemptions) {
      final session = r['sessionId'] as String?;
      if (sessionIdsInRange != null && !sessionIdsInRange.contains(session)) continue;
      final confirmed = active.entries
          .where((e) => e.key.startsWith('obligation\u0000${r['sourceId']}\u0000'))
          .map((e) => e.value['amount_fen'] as int);
      final priced = (r['lines'] as List?)?.cast<Map<String, Object?>>() ??
          const <Map<String, Object?>>[];
      final conversionReward =
          priced.any((l) => l['lineId'] == 'conversion_reward');
      double? rewardHours;
      if (conversionReward) {
        final eventId =
            '${r['obligationId']}:redeemed:${r['eventId']}';
        final matched = state.obligationEvents.where((e) => e['id'] == eventId);
        rewardHours = matched.isEmpty
            ? null
            : double.tryParse('${matched.first['units']}');
      }
      lines.add({
        'institutionId': r['institutionId'],
        'lineId': 'reward:${r['sourceId']}',
        'label': '奖励兑现',
        'amountFen': confirmed.isEmpty ? r['totalFen'] : confirmed.reduce((a, b) => a + b),
        if (session != null) 'sessionId': session,
        if (conversionReward) 'conversionReward': true,
        if (rewardHours != null) 'rewardHours': rewardHours,
      });
    }
    coverageNotices = List.unmodifiable(notices);
    return lines;
  }

  int? _periodLedgerFen(String scopeId, String periodKey, String lineId) {
    try {
      final rows = db.select(
        "SELECT IFNULL(SUM(amount_fen), 0) AS n, COUNT(*) AS c FROM salary_ledger_entries e "
        "WHERE source_type='period' AND source_id=? AND line_id=? AND entry_kind != 'reversal' "
        "AND NOT EXISTS (SELECT 1 FROM salary_ledger_entries r WHERE r.reverses_entry_id = e.id)",
        ['$scopeId|$periodKey', lineId],
      );
      if (rows.isEmpty || (rows.first['c'] as int) == 0) return null;
      return rows.first['n'] as int;
    } on SqliteException {
      return null;
    }
  }

  bool _periodPendingReview(String scopeId, String periodKey, String lineId) {
    try {
      final rows = db.select(
        "SELECT 1 FROM salary_period_review WHERE scope_id=? AND period_key=? AND line_id=? AND status='pending' LIMIT 1",
        [scopeId, periodKey, lineId],
      );
      return rows.isNotEmpty;
    } on SqliteException {
      return false;
    }
  }

  // ---------------------------------------------------------------- 写入路径

  ({String? institutionId, bool rules}) _sessionScope(
      String classId, String? sessionId) {
    final own = sessionId == null
        ? const <Row>[]
        : db.select('SELECT institution_id FROM tutoring_sessions WHERE id = ?',
            [sessionId]);
    final ownId = own.isEmpty ? null : own.first['institution_id'] as String?;
    final cls = db.select(
        'SELECT institution_id FROM tutoring_classes WHERE id = ?', [classId]);
    final institutionId = ownId != null && ownId.isNotEmpty
        ? ownId
        : (cls.isEmpty ? null : cls.first['institution_id'] as String?);
    if (institutionId == null) return (institutionId: null, rules: false);
    final mode = db.select(
        'SELECT calc_mode FROM salary_institutions WHERE id = ?', [institutionId]);
    return (
      institutionId: institutionId,
      rules: mode.isNotEmpty && mode.first['calc_mode'] == 'rules'
    );
  }

  /// 规则版本未下载、校验失败或生效事件冲突时，禁止新增、修改或删除该机构已完成的课次。
  void assertEditable({
    required String classId,
    String? sessionId,
    required Iterable<String?> utcTimes,
  }) {
    final scope = _sessionScope(classId, sessionId);
    if (!scope.rules) return;
    final pending = pendingRequiredUpdate(scope.institutionId!);
    if (pending != null) {
      throw AppException('该机构的官方规则有必须更新（$pending），确认更新前暂停记课；请在机构设置中查看并确认更新');
    }
    final index = SalaryRevisionIndex(_rows('SELECT * FROM institution_rule_revisions'),
        _rows('SELECT * FROM institution_rule_effective_events'));
    final zone = accountTimezone;
    for (final time in utcTimes) {
      final utc = normalizeSalaryUtc(time);
      if (utc == null) continue;
      final date = salaryLocalParts(utc, zone).date;
      final r = index.resolve(scope.institutionId, 'session', date);
      if (r.status == 'none' || r.status == 'stopped') continue;
      if (!r.ok || packageText(r.revision!) == null) {
        throw const AppException('该机构的规则版本未下载或校验失败，暂不能修改其课次，只能查看已确认金额；联网补齐规则后恢复编辑');
      }
    }
  }

  /// 已完成的规则模式课次：冻结所属机构与时区，写入本地日期与全序计价键。
  /// 时间没变时沿用原计价键；时间变了产生新键，逻辑时钟取同一时刻已有键的最大值加一。
  void stampSession(String sessionId) {
    final rows = db.select(
        'SELECT s.id, s.class_id, s.status, s.scheduled_at, s.actual_start, s.institution_id, '
        's.pricing_order_key, s.occurrence_timezone, s.occurrence_local_date, s.occurrence_local_time, '
        'c.institution_id AS class_institution_id FROM tutoring_sessions s '
        'LEFT JOIN tutoring_classes c ON c.id = s.class_id WHERE s.id = ?',
        [sessionId]);
    if (rows.isEmpty) return;
    final row = Map<String, Object?>.of(rows.first);
    if (row['status'] != 'completed') return;
    final own = row['institution_id'] as String?;
    final institutionId =
        own != null && own.isNotEmpty ? own : row['class_institution_id'] as String?;
    final classId = row['class_id'] as String? ?? '';
    if (!_sessionScope(classId, sessionId).rules) return;
    final key = effectiveSalaryOrderKey(row);
    if (key == null) return;
    final savedZone = row['occurrence_timezone'];
    final zone = validSalaryTimezone(savedZone) ? savedZone as String : accountTimezone;
    var keyText = key.fresh ? row['pricing_order_key'] as String : null;
    if (keyText == null) {
      var clock = -1;
      for (final other in db.select(
          'SELECT pricing_order_key FROM tutoring_sessions WHERE pricing_order_key LIKE ? AND id <> ?',
          ['${key.utc}|%', sessionId])) {
        final parsed = parseSalaryOrderKey(other['pricing_order_key']);
        if (parsed != null && parsed.utc == key.utc) clock = max(clock, parsed.clock);
      }
      keyText = formatSalaryOrderKey(key.utc, clock + 1, sessionId);
    }
    final local = salaryLocalParts(key.utc, zone);
    // 时间没变时沿用已冻结的本地日期与开始时间，之后时区数据变化也不改写历史课次。
    final date = key.fresh && row['occurrence_local_date'] is String
        ? row['occurrence_local_date'] as String
        : local.date;
    final time = key.fresh && row['occurrence_local_time'] is String
        ? row['occurrence_local_time'] as String
        : local.time;
    if (row['institution_id'] == institutionId &&
        row['pricing_order_key'] == keyText &&
        row['occurrence_timezone'] == zone &&
        row['occurrence_local_date'] == date &&
        row['occurrence_local_time'] == time) {
      return;
    }
    db.execute(
        'UPDATE tutoring_sessions SET institution_id = ?, pricing_order_key = ?, '
        'occurrence_timezone = ?, occurrence_local_date = ?, occurrence_local_time = ? WHERE id = ?',
        [institutionId, keyText, zone, date, time, sessionId]);
  }

  /// 机构最近一次写入的规则修订（当前绑定或已安排的新修订）。
  Map<String, Object?>? latestRevision(String institutionId) {
    final rows = db.select(
        'SELECT * FROM institution_rule_revisions WHERE institution_id = ? ORDER BY created_at DESC, rowid DESC LIMIT 1',
        [institutionId]);
    return rows.isEmpty ? null : Map<String, Object?>.of(rows.first);
  }

  /// 机构最近修订是官方规则包、且目录中有尚未应用的必须更新版本时，返回该版本号。
  String? pendingRequiredUpdate(String institutionId) {
    final latest = latestRevision(institutionId);
    if (latest == null || latest['package_source'] != 'official') return null;
    return officialRuleCache?.requiredUpdate(
        latest['package_id'] as String, latest['version'] as String);
  }

  /// 按生效方式计算单节课 / 权益阶段与期间阶段的生效日（D16、D20）：
  /// - 本月 1 日起：单节课与权益阶段从本月 1 日，期间阶段从该日起第一个完整期间边界；
  /// - 今天起：单节课与权益阶段从今天，期间阶段从下一期间边界（不在期间中途换修订）；
  /// - 必须更新：从服务器分配的 [requiredMonth] 1 日起，期间阶段对齐其后第一个完整边界。
  ({String sessionFrom, String periodFrom, bool hasPeriod}) effectiveDates(
      String text, RuleEffectiveChoice choice, DateTime now,
      {String? requiredMonth}) {
    final zone = accountTimezone;
    final today = salaryLocalParts(
            DateTime.fromMillisecondsSinceEpoch(now.millisecondsSinceEpoch, isUtc: true)
                .toIso8601String(),
            zone)
        .date;
    final String from;
    switch (choice) {
      case RuleEffectiveChoice.monthStart:
        from = '${today.substring(0, 7)}-01';
      case RuleEffectiveChoice.today:
        from = today;
      case RuleEffectiveChoice.requiredMonth:
        if (requiredMonth == null || !RegExp(r'^\d{4}-\d{2}$').hasMatch(requiredMonth)) {
          throw const AppException('必须更新缺少服务器分配的生效月份');
        }
        from = '$requiredMonth-01';
    }
    final info = localSalaryEngine({'op': 'check', 'package': text})['result'] as Map;
    var periodFrom = from;
    final hasPeriod = info['periodDefinition'] != null;
    if (hasPeriod) {
      final window = localSalaryEngine({
        'op': 'periodFor',
        'package': text,
        'input': {'date': from, 'timezone': zone},
      })['result'] as Map;
      if (window['start'] != from) periodFrom = window['end'] as String;
    }
    return (sessionFrom: from, periodFrom: periodFrom, hasPeriod: hasPeriod);
  }

  /// 生成（不写入）一次规则修订与各阶段生效事件的行，供写入和副本试算共用。
  /// [textOf] 用于尚未入库的规则包（例如「复制为自制规则包」确认前的试算）。
  ({Map<String, Object?> revision, List<Map<String, Object?>> events, String sessionFrom, String periodFrom, bool hasPeriod})
      planRuleRevision({
    required String institutionId,
    required String packageId,
    required String version,
    required String packageSource,
    required String contentHash,
    required Map<String, Object?> params,
    required RuleEffectiveChoice choice,
    required DateTime now,
    String? requiredMonth,
    String reason = '',
    String Function()? newId,
    String? Function(Map<String, Object?> revision)? textOf,
  }) {
    final id = newId ?? _randomId;
    final stamp = now.toUtc().toIso8601String();
    final revision = <String, Object?>{
      'id': id(),
      'institution_id': institutionId,
      'package_id': packageId,
      'version': version,
      'package_source': packageSource,
      'content_hash': contentHash,
      'params_snapshot': canonicalJson(params),
      'reason': reason,
      'created_at': stamp,
    };
    final text = (textOf ?? packageText)(revision);
    if (text == null) throw const AppException('规则版本未下载或校验失败，不能应用');
    final dates = effectiveDates(text, choice, now, requiredMonth: requiredMonth);
    final zone = accountTimezone;
    final superseded = {
      for (final r in db.select(
          'SELECT supersedes_event_id FROM institution_rule_effective_events WHERE supersedes_event_id IS NOT NULL'))
        r['supersedes_event_id']
    };
    final events = <Map<String, Object?>>[];
    for (final stage in const ['session', 'obligation', 'period']) {
      final effective = stage == 'period' ? dates.periodFrom : dates.sessionFrom;
      final same = db.select(
          'SELECT id FROM institution_rule_effective_events WHERE institution_id = ? AND stage = ? AND effective_from = ?',
          [institutionId, stage, effective]).where((r) => !superseded.contains(r['id']));
      events.add({
        'id': id(),
        'institution_id': institutionId,
        'stage': stage,
        'kind': 'apply',
        'revision_id': revision['id'],
        'effective_from': effective,
        'effective_timezone': zone,
        'supersedes_event_id': same.isEmpty ? null : same.first['id'],
        'reason': reason,
        'created_at': stamp,
      });
      // “从本月起”覆盖此后已有的 apply 配置，否则旧的“今天起”事件
      // 会在稍后重新盖住新修订。保留 stop 边界，不隐式恢复已停止的规则。
      if (choice == RuleEffectiveChoice.monthStart) {
        final later = db.select(
            'SELECT * FROM institution_rule_effective_events WHERE institution_id = ? '
            'AND stage = ? AND effective_from > ? ORDER BY effective_from, id',
            [institutionId, stage, effective]).where((r) => !superseded.contains(r['id']));
        for (final old in later) {
          if (old['kind'] != 'apply') break;
          events.add({
            'id': id(), 'institution_id': institutionId, 'stage': stage,
            'kind': 'apply', 'revision_id': revision['id'],
            'effective_from': old['effective_from'], 'effective_timezone': zone,
            'supersedes_event_id': old['id'], 'reason': reason, 'created_at': stamp,
          });
        }
      }
    }
    return (
      revision: revision,
      events: events,
      sessionFrom: dates.sessionFrom,
      periodFrom: dates.periodFrom,
      hasPeriod: dates.hasPeriod,
    );
  }

  /// 新增不可变规则修订与各阶段生效事件（D27），生效日见 [effectiveDates]。
  /// 同一阶段已有同一生效日的事件时，新事件以 supersedes_event_id 取代它。
  String applyRuleRevision({
    required String institutionId,
    required String packageId,
    required String version,
    required String packageSource,
    required String contentHash,
    required Map<String, Object?> params,
    required RuleEffectiveChoice choice,
    required DateTime now,
    String? requiredMonth,
    String reason = '',
    String Function()? newId,
  }) {
    final plan = planRuleRevision(
        institutionId: institutionId,
        packageId: packageId,
        version: version,
        packageSource: packageSource,
        contentHash: contentHash,
        params: params,
        choice: choice,
        now: now,
        requiredMonth: requiredMonth,
        reason: reason,
        newId: newId);
    final r = plan.revision;
    db.execute(
        'INSERT INTO institution_rule_revisions (id, institution_id, package_id, version, package_source, '
        'content_hash, params_snapshot, reason, created_at) VALUES (?,?,?,?,?,?,?,?,?)',
        [
          r['id'], r['institution_id'], r['package_id'], r['version'], r['package_source'],
          r['content_hash'], r['params_snapshot'], r['reason'], r['created_at'],
        ]);
    for (final e in plan.events) {
      db.execute(
          'INSERT INTO institution_rule_effective_events (id, institution_id, stage, kind, revision_id, '
          'effective_from, effective_timezone, supersedes_event_id, reason, created_at) '
          "VALUES (?,?,?,'apply',?,?,?,?,?,?)",
          [
            e['id'], e['institution_id'], e['stage'], e['revision_id'], e['effective_from'],
            e['effective_timezone'], e['supersedes_event_id'], e['reason'], e['created_at'],
          ]);
    }
    return r['id'] as String;
  }

  static String _randomId() {
    final random = Random.secure();
    return List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'))
        .join();
  }
}

/// 迁移助手登记的「权益种子」（账号迁移状态 details.obligationSeeds，D38、D42）：权益尚未由服务器写入时，
/// 计算核心按种子的修订与 2026-11-01 学生资料快照创建它；写入后以已存权益为准。与服务端
/// salary-ledger.mjs 的 withMigrationSeeds 相同。
List<Map<String, Object?>> withMigrationSeeds(
    List<Map<String, Object?>> obligations, List<Map<String, Object?>> states) {
  final account = states.where((s) => s['scope_type'] == 'account' && s['scope_id'] == '').firstOrNull;
  Object? seeds;
  try {
    final details = jsonDecode(account?['details'] as String? ?? '{}');
    seeds = details is Map ? details['obligationSeeds'] : null;
  } catch (_) {
    seeds = null;
  }
  if (seeds is! List || seeds.isEmpty) return obligations;
  final stored = {for (final o in obligations) o['source_event_id']};
  final out = [...obligations];
  for (final s in seeds) {
    if (s is! Map) continue;
    final id = s['id'], source = s['source_event_id'], revision = s['revision_id'];
    if (id is! String || source is! String || revision is! String || !id.endsWith(':$source') || stored.contains(source)) {
      continue;
    }
    final context = s['pricing_context'];
    out.add({
      'id': id,
      'source_event_id': source,
      'revision_id': revision,
      'snapshot': '{}',
      'pricing_context': context is String ? context : canonicalJson(context ?? const {}),
    });
    stored.add(source);
  }
  return out;
}

/// 规则模式试听转化的结构化记录写在试听课的 completion_snapshot.conversion 中，
/// 计薪只读它，不读课次备注中的中文标记。
String withTrialConversion(String? snapshot,
    {required String toClassId,
    required String at,
    required String localDate,
    required String timezone,
    required bool rewardEnabled}) {
  final map = <String, Object?>{};
  try {
    final decoded = jsonDecode(snapshot ?? '{}');
    if (decoded is Map) map.addAll(decoded.cast<String, Object?>());
  } catch (_) {}
  map['conversion'] = {
    'toClassId': toClassId,
    'at': at,
    'localDate': localDate,
    'timezone': timezone,
    if (!rewardEnabled) 'rewardEnabled': false,
  };
  return jsonEncode(map);
}

String? withoutTrialConversion(String? snapshot) {
  try {
    final decoded = jsonDecode(snapshot ?? '');
    if (decoded is! Map || !decoded.containsKey('conversion')) return snapshot;
    return jsonEncode(Map.of(decoded)..remove('conversion'));
  } catch (_) {
    return snapshot;
  }
}
