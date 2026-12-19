import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:salary_rules/salary_rules.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/salary_framework/custom_fields.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_migration_api.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_params.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';
import 'package:teacher_time_manager/domain/services/data_pack_service.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';
import 'package:teacher_time_manager/domain/services/institution_salary.dart';
import 'package:teacher_time_manager/domain/services/record_sync_store.dart';
import 'package:teacher_time_manager/domain/services/trial_helpers.dart';
import 'package:teacher_time_manager/domain/services/update_version.dart';

/// 首次框架切换的生效日（D16、D26 首次迁移路径）。
const initialMigrationEffectiveDate = '2026-11-01';

/// 迁移会改写的同步表（服务器 rule-migration.mjs 的 MIGRATION_TABLES 与之相同）。
const migrationTables = [
  'salary_institutions',
  'salary_institution_grade_rates',
  'tutoring_classes',
  'tutoring_sessions',
  'user_rule_packages',
  'custom_field_definitions',
  'institution_rule_revisions',
  'institution_rule_effective_events',
  'student_institution_events',
  'salary_group_rule_effective_events',
  'rule_migration_state',
  'rule_migration_backup',
];

const _builtinOfficial = {'inst-default': 'wenxiaoxing', 'inst-ruixue': 'ruixue'};

/// D36 的三类差异。
enum MigrationDiffCategory {
  must('应一致'),
  intended('方案有意改变'),
  defect('旧代码缺陷');

  const MigrationDiffCategory(this.label);
  final String label;
}

enum MigrationAction { switchRules, keepLegacy }

/// 一个机构的去向：转换器结果、生效路径与用户的选择。
class MigrationInstitutionPlan {
  MigrationInstitutionPlan({
    required this.id,
    required this.name,
    required this.row,
    required this.conversion,
    required this.effectivePath,
    required this.effectiveFrom,
    required this.studentCount,
    required this.sessionCount,
    required this.inRangeCount,
  })  : action = conversion['status'] == 'converted'
            ? MigrationAction.switchRules
            : MigrationAction.keepLegacy,
        officialMatch = (conversion['possibleOfficialMatch'] as Map?)?.cast<String, Object?>();

  /// 转换器给出的「可能是官方机构」提示（关联后重新转换的结果里不再有这一项，所以单独保留）。
  final Map<String, Object?>? officialMatch;

  final String id;
  final String name;
  final Map<String, Object?> row;

  /// legacyConvert 的结果（选择关联官方机构时为按官方机构重新转换的结果）。
  Map<String, Object?> conversion;

  /// initial（2026-11-01）、deferred_binding（暂时保留旧算法后再绑定：绑定当月 1 日）或
  /// forced（兼容期结束后强制切换：强制切换当月 1 日，D24）。回退后再次切换沿用原路径与原生效日（15.4）。
  final String effectivePath;
  final String effectiveFrom;
  final int studentCount;
  final int sessionCount;
  final int inRangeCount;
  MigrationAction action;

  /// 回退前的状态（rolled_back / partial_rollback）：这是一次再次切换。
  String? previousStatus;

  /// 账号中已有的自制或导入规则包（机构级），可用于没有官方包的机构（D17 以后绑定）。
  List<({String id, String version, String name})> userPackages = const [];

  /// official：官方规则包；user：绑定自制或导入的规则包（参数按规则包默认值，切换后可在机构设置中修改）。
  String packageSource = 'official';

  /// 用户确认与官方同名机构关联（D52）。
  bool linkOfficial = false;
  String? revisionId;

  bool get reswitch => previousStatus == 'rolled_back' || previousStatus == 'partial_rollback';
  String get operationKind => switch (effectivePath) {
        'deferred_binding' => 'rebind',
        'forced' => 'forced_switch',
        _ => 'switch',
      };

  bool get convertible => conversion['status'] == 'converted';
  bool get switching => action == MigrationAction.switchRules && convertible;
  Map<String, Object?>? get package => (conversion['package'] as Map?)?.cast<String, Object?>();
  String? get packageId => package?['id'] as String?;
  String? get packageVersion => package?['version'] as String?;
  String? get packageName => package?['name'] as String?;
  Map<String, Object?>? get params => (conversion['params'] as Map?)?.cast<String, Object?>();
  List<Map<String, Object?>> get needsReclassification => [
        for (final r in (conversion['needsReclassification'] as List? ?? const []))
          (r as Map).cast<String, Object?>()
      ];
  Map<String, Object?>? get possibleOfficialMatch => officialMatch;
  List<Map<String, Object?>> get warnings => [
        for (final w in [...(conversion['warnings'] as List? ?? const []), ...(conversion['reasons'] as List? ?? const [])])
          (w as Map).cast<String, Object?>()
      ];
  String? get officialInstitutionId {
    if (_builtinOfficial.containsKey(id)) return _builtinOfficial[id];
    if (!linkOfficial) return null;
    return _builtinOfficial[possibleOfficialMatch?['institutionId']];
  }
}

/// 一名学生的历史课次归属（D39）：默认按学生当前机构推断，以学生为单位确认。
class MigrationStudent {
  MigrationStudent({
    required this.id,
    required this.name,
    required this.currentInstitutionId,
    required this.sessionIds,
    required this.inRange,
  }) : targetInstitutionId = currentInstitutionId;
  final String id;

  /// 只在本机界面显示，不写入报告。
  final String name;
  final String currentInstitutionId;
  final List<String> sessionIds;
  final int inRange;
  String targetInstitutionId;
  bool confirmed = false;
  bool get overridden => targetInstitutionId != currentInstitutionId;
}

/// 旧备注中的试听转化标记（`转化→`、`奖励待:`、`奖励已发`、`奖励禁用`）。
class LegacyConversionMarker {
  LegacyConversionMarker({
    required this.trialSessionId,
    required this.toClassId,
    required this.status,
    required this.trialKind,
    required this.at,
    this.pendingHours,
    required this.granted,
    required this.disabled,
  });
  final String trialSessionId;
  final String toClassId;
  final String status;
  final String trialKind;
  final String? at;
  final double? pendingHours;
  final bool granted;
  final bool disabled;

  /// 未兑现：新签、未禁用、有待发课时（旧代码 grantOnePendingConversionReward 的条件）。
  bool get pending =>
      !granted && !disabled && trialKind == 'new_sign' && (pendingHours ?? 0) > 0;
  String get kind => pending
      ? 'pending'
      : granted
          ? 'granted'
          : disabled
              ? 'disabled'
              : 'none';
}

/// 认不出的试听备注或快照不能猜。迁移在改写任何转化记录前停下。
void assertLegacyTrialNotesReadable(Database db) {
  final rows = db.select(
      "SELECT id, notes, completion_snapshot FROM tutoring_sessions WHERE lesson_type = 'trial'");
  for (final row in rows) {
    final id = row['id'] as String;
    final notes = row['notes'] as String? ?? '';
    if (notes.contains(trialConversionPrefix) && extractConvertedClassId(notes) == null) {
      throw AppException('试听备注无法识别，已停止迁移：$id');
    }
    if (notes.contains(trialRewardPendingPrefix) &&
        extractTrialConversionRewardPendingHours(notes) == null) {
      throw AppException('试听奖励备注无法识别，已停止迁移：$id');
    }
    final snapshot = row['completion_snapshot'] as String?;
    if (snapshot != null && snapshot.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(snapshot);
        if (decoded is! Map) throw const FormatException();
      } catch (error) {
        if (error is AppException) rethrow;
        throw AppException('试听快照无法识别，已停止迁移：$id');
      }
    }
  }
}

List<LegacyConversionMarker> legacyConversionMarkers(Database db) => [
      for (final r in db.select(
          "SELECT id, notes, status, trial_kind, actual_start, scheduled_at FROM tutoring_sessions "
          "WHERE lesson_type = 'trial' AND notes LIKE ? ORDER BY scheduled_at, id",
          ['%$trialConversionPrefix%']))
        if (extractConvertedClassId(r['notes'] as String? ?? '') case final to?)
          LegacyConversionMarker(
            trialSessionId: r['id'] as String,
            toClassId: to,
            status: r['status'] as String? ?? '',
            trialKind: (r['trial_kind'] as String?)?.isNotEmpty == true
                ? r['trial_kind'] as String
                : 'new_sign',
            at: normalizeSalaryUtc(r['actual_start'] ?? r['scheduled_at']),
            pendingHours: extractTrialConversionRewardPendingHours(r['notes'] as String? ?? ''),
            granted: isTrialConversionRewardGranted(r['notes'] as String? ?? ''),
            disabled: (r['notes'] as String? ?? '').contains('｜奖励禁用'),
          )
    ];

/// 对比中的一条差异。
class MigrationDiffItem {
  MigrationDiffItem({
    required this.category,
    required this.code,
    required this.kind,
    required this.institutionId,
    required this.reason,
    this.sessionId,
    this.date,
    this.periodKey,
    this.lineId,
    this.oldFen,
    this.newFen,
    this.settled = false,
  });
  final MigrationDiffCategory category;
  final String code;

  /// session / period / obligation。
  final String kind;
  final String institutionId;
  final String reason;
  final String? sessionId;
  final String? date;
  final String? periodKey;
  final String? lineId;
  final int? oldFen;
  final int? newFen;
  final bool settled;

  Map<String, Object?> toJson() => {
        'category': category.name,
        'code': code,
        'kind': kind,
        'institutionId': institutionId,
        if (sessionId != null) 'sessionId': sessionId,
        if (date != null) 'date': date,
        if (periodKey != null) 'periodKey': periodKey,
        if (lineId != null) 'lineId': lineId,
        'old': oldFen == null ? null : _yuan(oldFen!),
        'new': newFen == null ? null : _yuan(newFen!),
        'diff': _yuan((newFen ?? 0) - (oldFen ?? 0)),
        if (settled) 'settled': true,
        'reason': reason,
      };
}

class MigrationInstitutionTotals {
  MigrationInstitutionTotals(this.institutionId, this.effectiveFrom);
  final String institutionId;
  final String effectiveFrom;
  int lessons = 0;
  int oldFen = 0;
  int newFen = 0;
  int periodOldFen = 0;
  int periodNewFen = 0;
  int pendingRewards = 0;
}

class MigrationComparison {
  MigrationComparison(this.items, this.totals, this.notes, {this.settledCarry = const []});
  final List<MigrationDiffItem> items;
  final Map<String, MigrationInstitutionTotals> totals;
  final List<String> notes;

  /// 生效日起、旧代码已结算且新旧金额相同的课：切换后在服务器账本上同样标记为已结算，避免重复结算。
  final List<String> settledCarry;
  int count(MigrationDiffCategory c) => items.where((i) => i.category == c).length;
  bool get consistent => items.isEmpty;
  int get lessonCount => totals.values.fold(0, (s, t) => s + t.lessons);
  int get newTotalFen => totals.values.fold(0, (s, t) => s + t.newFen + t.periodNewFen);
  int get oldTotalFen => totals.values.fold(0, (s, t) => s + t.oldFen + t.periodOldFen);
  List<MigrationDiffItem> get settledItems => [for (final i in items) if (i.settled) i];
}

/// 副本上应用转换后的结果（写入了什么，供界面与报告显示）。
class MigrationApplyResult {
  final conversions = <Map<String, Object?>>[];
  final seeds = <Map<String, Object?>>[];
  final skippedMarkers = <Map<String, Object?>>[];
  int legacyMarked = 0;
  int stamped = 0;
  int attributed = 0;
  int backups = 0;
}

String _yuan(int fen) {
  final sign = fen < 0 ? '-' : '';
  final abs = fen.abs();
  return '$sign${abs ~/ 100}.${(abs % 100).toString().padLeft(2, '0')}';
}

String migrationYuan(int fen) => _yuan(fen);

/// 迁移助手的核心：在独立副本库上转换与计算，真实资料只在服务器确认切换后由回执一次性写入。
class RuleMigrationService {
  RuleMigrationService({
    required this.real,
    required this.copy,
    required this.ensureOfficial,
    this.pristine,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  /// 真实账号库：只读（直到应用服务器回执）。
  final Database real;

  /// 副本库：全部转换都写在这里。
  final Database copy;

  /// 复制时的原样副本：提交只包含迁移改过的行，迁移期间真实库被其他设备改过的行不会被旧值覆盖。
  final Database? pristine;

  /// 下载并校验官方规则包，返回规范化文本（写入本机官方缓存）。
  final Future<String> Function(String packageId, String version) ensureOfficial;
  final DateTime Function() _now;

  String get _nowIso => _now().toUtc().toIso8601String();
  RulesFramework get _copyRules => RulesFramework(copy, now: _now);
  String get timezone => _copyRules.accountTimezone;
  String get today => _copyRules.today;

  /// 用 SQLite 备份把真实库复制成独立副本（真实资料不动），另留一份原样副本作为提交时的比较基准。
  static ({String path, Database db, Database pristine}) createCopy(Database real, String dataDir) {
    final dir = Directory(p.join(dataDir, 'rule-migration'))..createSync(recursive: true);
    discardCopies(dataDir);
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final base = p.join(dir.path, 'copy-$stamp-base.db');
    final path = p.join(dir.path, 'copy-$stamp.db');
    final readOnly = real.select('PRAGMA query_only').first.values.first;
    real.execute('PRAGMA query_only=OFF');
    try {
      real.execute('VACUUM INTO ?', [base]);
    } finally {
      real.execute('PRAGMA query_only=$readOnly');
    }
    File(base).copySync(path);
    final db = sqlite3.open(path);
    db.execute('PRAGMA foreign_keys=ON');
    return (path: path, db: db, pristine: sqlite3.open(base, mode: OpenMode.readOnly));
  }

  /// 删除账号目录下的迁移副本（副本含个人资料，用完即删）。
  static void discardCopies(String dataDir) {
    final dir = Directory(p.join(dataDir, 'rule-migration'));
    if (!dir.existsSync()) return;
    for (final old in dir.listSync().whereType<File>()) {
      if (p.basename(old.path).startsWith('copy-')) {
        try {
          old.deleteSync();
        } catch (_) {}
      }
    }
  }

  static Map<String, Object?> _row(Row r) => Map<String, Object?>.of(r);

  /// 引擎请求只接受精确十进制：SQLite REAL 按最短十进制写法转换。
  static Object? _exact(Object? v) => v is double ? salaryDecimal(v) : v;
  static Map<String, Object?> _exactRow(Map<String, Object?> row) =>
      {for (final e in row.entries) e.key: _exact(e.value)};

  String? _localDate(Object? actualStart, Object? scheduledAt) {
    final utc = normalizeSalaryUtc(actualStart ?? scheduledAt);
    return utc == null ? null : salaryLocalParts(utc, timezone).date;
  }

  Map<String, String> _states(Database db) {
    try {
      return {
        for (final r in db.select('SELECT scope_type, scope_id, status FROM rule_migration_state'))
          '${r['scope_type']}:${r['scope_id']}': r['status'] as String
      };
    } on SqliteException {
      return const {};
    }
  }

  Map<String, Object?> _convert(Map<String, Object?> institution, String asId) {
    final id = institution['id'] as String;
    final rates = [
      for (final r in copy.select(
          'SELECT * FROM salary_institution_grade_rates WHERE institution_id = ? ORDER BY sort_order, grade_level', [id]))
        _exactRow(_row(r))
    ];
    final students = [
      for (final r in copy.select(
          "SELECT id, grade_level, custom_hourly_rate FROM tutoring_classes WHERE COALESCE(NULLIF(institution_id, ''), 'inst-default') = ?",
          [id]))
        {
          'id': r['id'],
          'gradeKey': r['grade_level'],
          if (r['custom_hourly_rate'] != null) 'customHourlyRate': _exact(r['custom_hourly_rate']),
        }
    ];
    final keys = <String>{};
    for (final r in copy.select(
        "SELECT s.completion_snapshot FROM tutoring_sessions s JOIN tutoring_classes c ON c.id = s.class_id "
        "WHERE s.status = 'completed' AND COALESCE(NULLIF(c.institution_id, ''), 'inst-default') = ?",
        [id])) {
      try {
        final snap = jsonDecode(r['completion_snapshot'] as String? ?? '{}');
        if (snap is Map && snap['gradeLevel'] is String && (snap['gradeLevel'] as String).isNotEmpty) {
          keys.add(snap['gradeLevel'] as String);
        }
      } catch (_) {}
    }
    final response = localSalaryEngine({
      'op': 'legacyConvert',
      'input': {
        'institution': _exactRow({...institution, 'id': asId}),
        'gradeRates': rates,
        'students': students,
        'studentGradeKeys': keys.toList()..sort(),
      },
    });
    if (response['ok'] != true) {
      final error = (response['error'] as Map?) ?? const {};
      return {
        'institutionId': id,
        'status': 'error',
        'reasons': [
          {'code': error['code'] ?? 'E_CONVERT', 'message': '旧配置转换失败：${error['message'] ?? error}'}
        ],
        'options': ['keep_legacy'],
      };
    }
    final result = (response['result'] as Map).cast<String, Object?>();
    if (asId != id) result['institutionId'] = id;
    return result;
  }

  /// 逐个机构给出去向（仍为旧算法、且有资料或可见的机构）。读取副本，所以副本上的学生归类会立刻反映出来。
  /// [legacyImport]：导入了框架之前的旧数据包（D45），导入的机构即使原迁移状态为已切换也要重新转换。
  /// [forcedFrom]：旧算法兼容期已结束（D24），仍为旧算法的机构一律从强制切换当月 1 日起。
  List<MigrationInstitutionPlan> analyze({bool legacyImport = false, String? forcedFrom}) {
    final states = _states(copy);
    final rows = _stateRows(copy);
    final monthStart = '${today.substring(0, 7)}-01';
    final packages = _userPackages();
    final plans = <MigrationInstitutionPlan>[];
    for (final r in copy.select("SELECT * FROM salary_institutions WHERE calc_mode = 'legacy' ORDER BY created_at, id")) {
      final row = _row(r);
      final id = row['id'] as String;
      final state = legacyImport ? null : states['institution:$id'];
      if (state == 'active') continue;
      final students = copy.select(
          "SELECT id FROM tutoring_classes WHERE COALESCE(NULLIF(institution_id, ''), 'inst-default') = ?", [id]);
      final sessions = copy.select(
          "SELECT s.actual_start, s.scheduled_at FROM tutoring_sessions s JOIN tutoring_classes c ON c.id = s.class_id "
          "WHERE s.status = 'completed' AND COALESCE(NULLIF(s.institution_id, ''), NULLIF(c.institution_id, ''), 'inst-default') = ?",
          [id]);
      if (students.isEmpty && sessions.isEmpty && row['user_visible'] == 0) continue;
      final prior = rows['institution:$id'];
      final rolledBack = state == 'rolled_back' || state == 'partial_rollback';
      final (String path, String from) = forcedFrom != null
          ? ('forced', forcedFrom)
          : rolledBack && prior?['effective_from'] is String
              ? (prior?['effective_path'] as String? ?? 'initial', prior!['effective_from'] as String)
              : state == 'legacy_retained'
                  ? ('deferred_binding', monthStart)
                  : ('initial', initialMigrationEffectiveDate);
      final plan = MigrationInstitutionPlan(
        id: id,
        name: row['name'] as String? ?? id,
        row: row,
        conversion: _convert(row, id),
        effectivePath: path,
        effectiveFrom: from,
        studentCount: students.length,
        sessionCount: sessions.length,
        inRangeCount: sessions
            .where((s) => (_localDate(s['actual_start'], s['scheduled_at']) ?? '').compareTo(from) >= 0)
            .length,
      )
        ..previousStatus = rolledBack ? state : null
        ..userPackages = packages;
      plans.add(plan);
    }
    return plans;
  }

  Map<String, Map<String, Object?>> _stateRows(Database db) {
    try {
      return {
        for (final r in db.select('SELECT * FROM rule_migration_state')) '${r['scope_type']}:${r['scope_id']}': _row(r)
      };
    } on SqliteException {
      return const {};
    }
  }

  List<({String id, String version, String name})> _userPackages() {
    final out = <({String id, String version, String name})>[];
    for (final r in copy.select('SELECT package_id, version, content FROM user_rule_packages WHERE hidden = 0 ORDER BY package_id, version')) {
      try {
        final pkg = jsonDecode(r['content'] as String);
        if (pkg is! Map || pkg['scope'] == 'group' || pkg['session'] == null) continue;
        out.add((id: r['package_id'] as String, version: r['version'] as String, name: pkg['name'] as String? ?? r['package_id'] as String));
      } catch (_) {}
    }
    return out;
  }

  /// 暂时保留旧算法的机构以后绑定自制或导入的规则包（D17、D26 主动延后路径）：参数取规则包声明的默认值，
  /// 同样在副本上试算对比后才切换；切换后可以在机构设置中修改参数。传 null 取消绑定。
  void bindUserPackage(MigrationInstitutionPlan plan, ({String id, String version, String name})? package) {
    if (package == null) {
      plan.packageSource = 'official';
      plan.conversion = _convert(plan.row, plan.linkOfficial ? plan.officialMatch!['institutionId'] as String : plan.id);
      plan.action = plan.convertible ? MigrationAction.switchRules : MigrationAction.keepLegacy;
      return;
    }
    final text = copy.select('SELECT content FROM user_rule_packages WHERE package_id = ? AND version = ?', [package.id, package.version])
        .first['content'] as String;
    final params = ruleParamsWithDefaults(ruleParamDecls(text), const {});
    plan.packageSource = 'user';
    plan.conversion = {
      'institutionId': plan.id,
      'status': 'converted',
      'package': {'id': package.id, 'version': package.version, 'name': package.name},
      'params': params,
      'grades': const [],
      'warnings': [
        {'code': 'W_USER_PACKAGE_DEFAULTS', 'message': '参数按规则包「${package.name}」声明的默认值填写，切换后可在机构设置中修改（从下一期间生效）'}
      ],
    };
    plan.action = MigrationAction.switchRules;
  }

  /// 选择或取消「关联到官方机构」后重新转换（关联后按官方机构的规则包与身份，D52）。
  void setLinkOfficial(MigrationInstitutionPlan plan, bool link) {
    final officialId = plan.officialMatch?['institutionId'] as String?;
    plan.linkOfficial = link && officialId != null;
    plan.conversion = _convert(plan.row, plan.linkOfficial ? officialId! : plan.id);
    plan.action = plan.convertible ? MigrationAction.switchRules : MigrationAction.keepLegacy;
  }

  /// 需要确认课次归属的学生：当前（按旧代码归属）在切换机构、且有已完成但未记录机构的课次。
  List<MigrationStudent> attributionCandidates(List<MigrationInstitutionPlan> plans) {
    final switching = {for (final p in plans) if (p.switching) p.id: p};
    final out = <MigrationStudent>[];
    for (final c in copy.select(
        "SELECT id, name, COALESCE(NULLIF(institution_id, ''), 'inst-default') AS inst FROM tutoring_classes ORDER BY name, id")) {
      final plan = switching[c['inst']];
      if (plan == null) continue;
      final sessions = copy.select(
          "SELECT id, actual_start, scheduled_at FROM tutoring_sessions WHERE class_id = ? AND status = 'completed' "
          "AND (institution_id IS NULL OR institution_id = '') ORDER BY scheduled_at",
          [c['id']]);
      if (sessions.isEmpty) continue;
      out.add(MigrationStudent(
        id: c['id'] as String,
        name: c['name'] as String? ?? '',
        currentInstitutionId: plan.id,
        sessionIds: [for (final s in sessions) s['id'] as String],
        inRange: sessions
            .where((s) =>
                (_localDate(s['actual_start'], s['scheduled_at']) ?? '').compareTo(plan.effectiveFrom) >= 0)
            .length,
      ));
    }
    return out;
  }

  /// 转化奖励模板：官方包写 conversionReward 简写（模板 ID conversion_reward），通用写法读 obligations 中 on = trial_converted 的模板。
  static List<String> _conversionTemplates(String text) {
    final pkg = jsonDecode(text);
    if (pkg is! Map) return const [];
    return [
      if (pkg['conversionReward'] != null) 'conversion_reward',
      for (final o in (pkg['obligations'] as List? ?? const []))
        if (o is Map && o['on'] == 'trial_converted' && o['id'] is String) o['id'] as String,
    ];
  }

  /// 在副本上完成转换：机构绑定规则包并写不可变修订与生效事件（D26）、补齐课次机构（D39）、
  /// 冻结规则模式课次、转换备注标记（D38、D42）、生效日以前的课补记 legacy-v0、迁移状态与备份。
  Future<MigrationApplyResult> applyToCopy({
    required List<MigrationInstitutionPlan> plans,
    required List<MigrationStudent> students,
    required String operationId,
    Map<String, Object?> extraDetails = const {},
  }) async {
    final unconfirmed = students.where((s) => !s.confirmed).length;
    if (unconfirmed > 0) throw AppException('还有 $unconfirmed 名学生的课次归属没有确认');
    final texts = <String, String>{};
    for (final plan in plans.where((p) => p.switching)) {
      final key = '${plan.packageId}@${plan.packageVersion}';
      if (plan.packageSource == 'user') {
        final text = copy.select('SELECT content FROM user_rule_packages WHERE package_id = ? AND version = ?',
            [plan.packageId, plan.packageVersion]).first['content'] as String;
        RulesInstitutionService.requireInstitutionPackage(text);
        RulesInstitutionService(copy, now: _now).validateParams(text, plan.params ?? const {});
        texts[key] = text;
      } else {
        texts[key] ??= await ensureOfficial(plan.packageId!, plan.packageVersion!);
      }
    }
    final result = MigrationApplyResult();
    final stamp = _nowIso;
    final switching = {for (final p in plans) if (p.switching) p.id: p};
    copy.execute('BEGIN');
    try {
      for (final plan in switching.values) {
        final text = texts['${plan.packageId}@${plan.packageVersion}']!;
        final hash = ((localSalaryEngine({'op': 'canonical', 'package': text})['result'] as Map)['contentHash']) as String;
        final grades = (plan.params?['grades'] as Map?) ?? const {};
        for (final g in (plan.conversion['grades'] as List? ?? const []).cast<Map>()) {
          if (g['synthesized'] != true) continue;
          final values = (grades[g['key']] as Map?) ?? const {};
          double num(Object? v) => v is Rational ? double.parse(v.toCanonicalString()) : 0;
          copy.execute(
              'INSERT OR IGNORE INTO salary_institution_grade_rates (institution_id, grade_level, grade_label, hourly_rate, '
              'trial_rate, conversion_reward_hours, sort_order) VALUES (?, ?, ?, ?, ?, ?, ?)',
              [plan.id, g['key'], g['label'], num(values['hourly']), num(values['trial']), num(values['rewardHours']),
                (g['sortOrder'] is Rational) ? (g['sortOrder'] as Rational).toSafeInt() : 0]);
        }
        copy.execute(
            "UPDATE salary_institutions SET calc_mode = 'rules', user_visible = 1, official_institution_id = COALESCE(?, official_institution_id), "
            'updated_at = ? WHERE id = ?',
            [plan.officialInstitutionId, stamp, plan.id]);
        plan.revisionId = _copyRules.applyRuleRevision(
          institutionId: plan.id,
          packageId: plan.packageId!,
          version: plan.packageVersion!,
          packageSource: plan.packageSource,
          contentHash: hash,
          params: plan.params!,
          choice: RuleEffectiveChoice.requiredMonth,
          requiredMonth: plan.effectiveFrom.substring(0, 7),
          now: _now(),
          reason: switch (plan.effectivePath) {
            'initial' => plan.reswitch ? '迁移助手：回退后再次切换（2026-11-01 起）' : '迁移助手：首次切换（2026-11-01 起）',
            'forced' => '迁移助手：旧算法兼容期结束后强制切换（${plan.effectiveFrom} 起）',
            _ => '迁移助手：保留旧算法后绑定规则包（${plan.effectiveFrom} 起）',
          },
        );
        _supersedeStops(plan.id, plan.revisionId!, plan.effectiveFrom, stamp);
      }
      _restoreGroupRules(switching.keys.toSet(), stamp, operationId);

      // D39：已完成、未记录机构的课次按确认结果补记机构。
      for (final s in students) {
        for (final id in s.sessionIds) {
          copy.execute(
              "UPDATE tutoring_sessions SET institution_id = ? WHERE id = ? AND (institution_id IS NULL OR institution_id = '')",
              [s.targetInstitutionId, id]);
          result.attributed += copy.updatedRows;
        }
      }

      final records = _legacyRecords();
      for (final r in copy.select(
          "SELECT s.id, s.actual_start, s.scheduled_at, s.completion_snapshot, "
          "COALESCE(NULLIF(s.institution_id, ''), NULLIF(c.institution_id, ''), 'inst-default') AS inst "
          "FROM tutoring_sessions s LEFT JOIN tutoring_classes c ON c.id = s.class_id WHERE s.status = 'completed'")) {
        final plan = switching[r['inst']];
        if (plan == null) continue;
        final date = _localDate(r['actual_start'], r['scheduled_at']);
        if (date != null && date.compareTo(plan.effectiveFrom) >= 0) {
          _copyRules.stampSession(r['id'] as String);
          result.stamped++;
        } else {
          // 生效日以前：旧代码计算、金额不变（方案 15.3）。
          final snap = _decode(r['completion_snapshot']);
          snap['ruleSnapshot'] = {
            'engine': 'legacy-v0',
            'migrationOperationId': operationId,
            'amountFen': records[r['id']]?.fen,
          };
          copy.execute('UPDATE tutoring_sessions SET completion_snapshot = ? WHERE id = ?',
              [jsonEncode(snap), r['id']]);
          result.legacyMarked++;
        }
      }

      _convertMarkers(switching, result, texts);

      CustomFieldService(copy, now: _now).syncDefinitions();

      final states = {
        for (final r in copy.select('SELECT * FROM rule_migration_state')) '${r['scope_type']}:${r['scope_id']}': _row(r)
      };
      void upsertState(String scopeType, String scopeId, Map<String, Object?> values) {
        final existing = states['$scopeType:$scopeId'];
        final id = existing?['id'] as String? ?? (scopeType == 'account' ? 'account' : '$scopeType:$scopeId');
        copy.execute(
            'INSERT INTO rule_migration_state (id, scope_type, scope_id, status, effective_path, effective_from, '
            'migration_operation_id, operation_kind, server_revision, details, updated_at) VALUES (?,?,?,?,?,?,?,?,NULL,?,?) '
            'ON CONFLICT(scope_type, scope_id) DO UPDATE SET status = excluded.status, effective_path = excluded.effective_path, '
            'effective_from = excluded.effective_from, migration_operation_id = excluded.migration_operation_id, '
            'operation_kind = excluded.operation_kind, server_revision = NULL, details = excluded.details, updated_at = excluded.updated_at',
            [id, scopeType, scopeId, values['status'], values['effective_path'], values['effective_from'], operationId,
              values['operation_kind'] ?? 'switch', values['details'] ?? '{}', stamp]);
      }

      for (final plan in plans) {
        final prior = states['institution:${plan.id}'];
        // 回退后暂不再次切换：保持回退状态与原生效路径，以后再次切换仍沿用（15.4）。
        if (!plan.switching && plan.reswitch && prior != null) continue;
        upsertState('institution', plan.id, {
          'status': plan.switching ? 'active' : 'legacy_retained',
          'effective_path': plan.switching ? plan.effectivePath : null,
          'effective_from': plan.switching ? plan.effectiveFrom : null,
          'operation_kind': plan.switching ? plan.operationKind : 'switch',
          'details': canonicalJson({
            if (plan.switching) 'package': {'id': plan.packageId, 'version': plan.packageVersion, 'source': plan.packageSource},
            if (plan.switching) 'revisionId': plan.revisionId,
            if (plan.switching && plan.reswitch) 'reswitchedFrom': plan.previousStatus,
            // 部分回退时保留的已结算金额：再次切换后仍是保留项（服务器据此不再形成调整建议）。
            if (plan.switching && plan.previousStatus == 'partial_rollback')
              'keptFromRollback': [
                ...?(_decode(prior?['details'])['keptFromRollback'] as List?),
                ...?(_decode(prior?['details'])['kept'] as List?),
              ],
            if (!plan.switching) 'reasons': [for (final w in plan.warnings) w['code']],
            if (plan.linkOfficial) 'linkedOfficialInstitutionId': plan.officialInstitutionId,
          }),
        });
      }
      final accountDetails = <String, Object?>{};
      try {
        final old = jsonDecode(states['account:']?['details'] as String? ?? '{}');
        if (old is Map) accountDetails.addAll(old.cast<String, Object?>());
      } catch (_) {}
      accountDetails.remove(DataPackService.legacyImportKey);
      accountDetails['obligationSeeds'] = result.seeds;
      accountDetails.addAll(extraDetails);
      // 每次切换的快照密钥都保留：回退时按机构切换时的操作取回对应的迁移前快照（换设备也可以，D61）。
      if (extraDetails['snapshot'] case final Map snapshot) {
        accountDetails['snapshotKeys'] = {
          ...?(accountDetails['snapshotKeys'] as Map?),
          operationId: snapshot,
        };
      }
      final anySwitch = switching.isNotEmpty;
      final otherActive = states.values.any((s) =>
          s['scope_type'] == 'institution' && s['status'] == 'active' && !plans.any((p) => p.id == s['scope_id']));
      final anyPartial = states.values.any((s) =>
          s['scope_type'] == 'institution' && s['status'] == 'partial_rollback' && !switching.containsKey(s['scope_id']));
      final anyRolledBack = states.values.any((s) =>
          s['scope_type'] == 'institution' && s['status'] == 'rolled_back' && !switching.containsKey(s['scope_id']));
      final firstPath = plans.where((p) => p.switching).map((p) => p.effectivePath).firstOrNull;
      upsertState('account', '', {
        'operation_kind': plans.where((p) => p.switching).map((p) => p.operationKind).firstOrNull ?? 'switch',
        'status': anySwitch || otherActive
            ? 'active'
            : anyPartial
                ? 'partial_rollback'
                : anyRolledBack
                    ? 'rolled_back'
                    : 'legacy_retained',
        'effective_path': firstPath,
        'effective_from': anySwitch
            ? plans.where((p) => p.switching).map((p) => p.effectiveFrom).reduce((a, b) => a.compareTo(b) <= 0 ? a : b)
            : null,
        'details': canonicalJson(accountDetails),
      });

      result.backups = _writeBackups(switching, records, operationId, stamp);
      copy.execute('COMMIT');
    } catch (_) {
      copy.execute('ROLLBACK');
      rethrow;
    }
    return result;
  }

  Map<String, Object?> _decode(Object? text) {
    try {
      final v = jsonDecode(text as String? ?? '{}');
      return v is Map ? v.cast<String, Object?>() : <String, Object?>{};
    } catch (_) {
      return <String, Object?>{};
    }
  }

  /// 再次切换：回退时在新生效日以后追加的停用事件仍然有效时，用新修订逐个取代（同一阶段、同一生效日），
  /// 否则那一天起机构又会停止计算。新生效日以前的停用事件保留（兼容期结束后的强制切换不追溯，D24）。
  /// 历史事件不改不删（D27）。
  void _supersedeStops(String institutionId, String revisionId, String effectiveFrom, String stamp) {
    final superseded = {
      for (final r in copy.select(
          'SELECT supersedes_event_id FROM institution_rule_effective_events WHERE supersedes_event_id IS NOT NULL'))
        r['supersedes_event_id']
    };
    for (final e in copy.select(
        "SELECT * FROM institution_rule_effective_events WHERE institution_id = ? AND kind = 'stop' ORDER BY effective_from, id",
        [institutionId])) {
      if (superseded.contains(e['id']) || (e['effective_from'] as String).compareTo(effectiveFrom) < 0) continue;
      copy.execute(
          'INSERT INTO institution_rule_effective_events (id, institution_id, stage, kind, revision_id, effective_from, '
          "effective_timezone, supersedes_event_id, reason, created_at) VALUES (?,?,?,'apply',?,?,?,?,?,?)",
          [randomMigrationToken(), institutionId, e['stage'], revisionId, e['effective_from'], e['effective_timezone'], e['id'],
            '迁移助手：回退后再次切换', stamp]);
    }
  }

  /// 再次切换时，回退中整组停用的计薪组规则恢复为停用前的修订（组级规则没有旧算法对应，原修订照常沿用）。
  void _restoreGroupRules(Set<String> switching, String stamp, String operationId) {
    if (switching.isEmpty) return;
    final groups = {
      for (final r in copy.select(
          "SELECT scope_id FROM rule_migration_state WHERE scope_type = 'group' AND status IN ('rolled_back', 'partial_rollback')"))
        r['scope_id'] as String
    };
    for (final group in groups) {
      final members = {
        for (final r in copy.select('SELECT id FROM salary_institutions WHERE calculation_group_id = ?', [group])) r['id'] as String
      };
      if (!members.any(switching.contains)) continue;
      final events = [for (final r in copy.select('SELECT * FROM salary_group_rule_effective_events WHERE group_id = ?', [group])) _row(r)];
      final superseded = {for (final e in events) if (e['supersedes_event_id'] != null) e['supersedes_event_id']};
      final byId = {for (final e in events) e['id']: e};
      for (final stop in events.where((e) => e['kind'] == 'stop' && !superseded.contains(e['id']))) {
        final revision = byId[stop['supersedes_event_id']]?['revision_id'];
        if (revision == null) continue;
        copy.execute(
            'INSERT INTO salary_group_rule_effective_events (id, group_id, stage, kind, revision_id, effective_from, effective_timezone, '
            "supersedes_event_id, reason, created_at) VALUES (?,?,?,'apply',?,?,?,?,?,?)",
            [randomMigrationToken(), group, stop['stage'], revision, stop['effective_from'], stop['effective_timezone'], stop['id'],
              '迁移助手：回退后再次切换', stamp]);
      }
      copy.execute(
          "UPDATE rule_migration_state SET status = 'active', operation_kind = 'switch', migration_operation_id = ?, server_revision = NULL, "
          "updated_at = ? WHERE scope_type = 'group' AND scope_id = ?",
          [operationId, stamp, group]);
    }
  }

  void _convertMarkers(
      Map<String, MigrationInstitutionPlan> switching, MigrationApplyResult result, Map<String, String> texts) {
    assertLegacyTrialNotesReadable(copy);
    final labels = <String, Map<String, String>>{};
    for (final g in copy.select('SELECT institution_id, grade_level, grade_label FROM salary_institution_grade_rates')) {
      labels.putIfAbsent(g['institution_id'] as String, () => {})[g['grade_level'] as String] =
          g['grade_label'] as String? ?? '';
    }
    final templates = <String, List<String>>{};
    // 部分回退时选择保留原账的兑现：试听备注标为「奖励已发」只是为了让旧算法不重复发放；
    // 再次切换后原权益照常由规则包重放，保留的已结算兑现不变成「来源已删除」的调整建议。
    final keptTrials = <String>{};
    for (final r in copy.select("SELECT details FROM rule_migration_state WHERE scope_type = 'institution' AND status = 'partial_rollback'")) {
      final details = _decode(r['details']);
      for (final k in [...?(details['kept'] as List?), ...?(details['keptFromRollback'] as List?)]) {
        if (k is! Map || k['kind'] != 'obligation' || k['sourceId'] is! String) continue;
        final match = RegExp(r':conv:([^@]+)@').firstMatch(k['sourceId'] as String);
        if (match != null) keptTrials.add(match.group(1)!);
      }
    }
    for (final m in legacyConversionMarkers(copy)) {
      final target = copy.select(
          "SELECT id, grade_level, custom_hourly_rate, COALESCE(NULLIF(institution_id, ''), 'inst-default') AS inst FROM tutoring_classes WHERE id = ?",
          [m.toClassId]);
      final plan = target.isEmpty ? null : switching[target.first['inst']];
      if (plan == null) continue;
      if (m.status != 'completed' || m.at == null) {
        result.skippedMarkers.add({
          'trialSessionId': m.trialSessionId,
          'toStudentId': m.toClassId,
          'marker': m.kind,
          'reason': m.status != 'completed' ? '试听课状态为 ${m.status}，框架只转换已完成试听课的转化' : '试听课时间无效',
        });
        continue;
      }
      final row = copy.select('SELECT completion_snapshot FROM tutoring_sessions WHERE id = ?', [m.trialSessionId]).first;
      final local = salaryLocalParts(m.at!, timezone);
      final snap = withTrialConversion(row['completion_snapshot'] as String?,
          toClassId: m.toClassId,
          at: m.at!,
          localDate: local.date,
          timezone: timezone,
          rewardEnabled: m.pending || keptTrials.contains(m.trialSessionId));
      final decoded = _decode(snap);
      (decoded['conversion'] as Map)['legacyMarker'] = m.kind;
      // 回退改回时这笔奖励已交给旧算法奖励课（任务 12）：那节课仍是已完成的奖励课时保留交接，
      // 规则只按单节课给它计价一次，已存权益不再重放、也不会被取消。
      final previous = _decode(row['completion_snapshot'])['conversion'];
      final handover = previous is Map ? previous['legacyRewardSessionId'] : null;
      if (!m.pending && !keptTrials.contains(m.trialSessionId) && handover is String &&
          copy.select("SELECT 1 FROM tutoring_sessions WHERE id = ? AND status = 'completed' AND notes LIKE ?",
              [handover, '$trialConversionRewardNote｜%']).isNotEmpty) {
        (decoded['conversion'] as Map)['legacyRewardSessionId'] = handover;
      }
      copy.execute('UPDATE tutoring_sessions SET completion_snapshot = ? WHERE id = ?', [jsonEncode(decoded), m.trialSessionId]);
      final conversion = {
        'trialSessionId': m.trialSessionId,
        'toStudentId': m.toClassId,
        'marker': m.kind,
        if (m.pending) 'pendingHours': m.pendingHours,
      };
      result.conversions.add(conversion);
      if (!m.pending) continue;
      final t = target.first;
      final ids = templates[plan.packageId!] ??=
          _conversionTemplates(texts['${plan.packageId}@${plan.packageVersion}']!);
      final grade = t['grade_level'] as String?;
      final rate = t['custom_hourly_rate'];
      final context = {
        'student': {if (rate != null) 'customHourlyRate': salaryDecimal(rate)},
        'grade': {
          if (grade != null && grade.isNotEmpty) 'key': grade,
          if (grade != null && (labels[plan.id]?[grade] ?? '').isNotEmpty) 'label': labels[plan.id]![grade],
        },
      };
      for (final template in ids) {
        result.seeds.add({
          'id': '$template:conv:${m.trialSessionId}',
          'source_event_id': 'conv:${m.trialSessionId}',
          'revision_id': plan.revisionId,
          'pricing_context': canonicalJson(context),
        });
      }
    }
  }

  /// 旧代码写入的单节薪资（调整值优先）。
  Map<String, ({int fen, bool settled, Map<String, Object?> row})> _legacyRecords() => {
        for (final r in real.select('SELECT * FROM salary_records'))
          r['session_id'] as String: (
            fen: (((r['adjusted_amount'] ?? r['calculated_amount']) as num? ?? 0) * 100).round(),
            settled: r['is_settled'] == 1,
            row: _row(r),
          )
      };

  int _writeBackups(Map<String, MigrationInstitutionPlan> switching,
      Map<String, ({int fen, bool settled, Map<String, Object?> row})> records, String operationId, String stamp) {
    var count = 0;
    void add(String type, String entityId, String? institutionId, Map<String, Object?> payload) {
      copy.execute(
          'INSERT OR IGNORE INTO rule_migration_backup (id, migration_operation_id, entity_type, entity_id, institution_id, payload, created_at) '
          'VALUES (?,?,?,?,?,?,?)',
          ['$operationId:$type:$entityId', operationId, type, entityId, institutionId, jsonEncode(payload), stamp]);
      count += copy.updatedRows;
    }

    for (final id in switching.keys) {
      final inst = real.select('SELECT * FROM salary_institutions WHERE id = ?', [id]);
      if (inst.isNotEmpty) add('institution', id, id, _row(inst.first));
      for (final g in real.select('SELECT * FROM salary_institution_grade_rates WHERE institution_id = ?', [id])) {
        add('grade_rate', '$id:${g['grade_level']}', id, _row(g));
      }
    }
    // 改动过的课次保留原值；生效范围内的旧薪资记录保留旧金额（回退时比对、恢复用）。
    final original = {for (final r in real.select('SELECT * FROM tutoring_sessions')) r['id'] as String: _row(r)};
    for (final r in copy.select(
        "SELECT s.*, COALESCE(NULLIF(s.institution_id, ''), NULLIF(c.institution_id, ''), 'inst-default') AS _inst "
        'FROM tutoring_sessions s LEFT JOIN tutoring_classes c ON c.id = s.class_id')) {
      final now = _row(r)..remove('_inst');
      final before = original[r['id']];
      final plan = switching[r['_inst']];
      if (plan == null || before == null) continue;
      if (jsonEncode(before) != jsonEncode(now)) add('session', r['id'] as String, plan.id, before);
      final record = records[r['id']];
      final date = _localDate(r['actual_start'], r['scheduled_at']);
      if (record != null && r['status'] == 'completed' && date != null && date.compareTo(plan.effectiveFrom) >= 0) {
        add('salary_record', record.row['id'] as String, plan.id, record.row);
      }
    }
    return count;
  }

  // ---------------------------------------------------------------- 试算与对比

  SalaryState computeOnCopy() {
    final rules = _copyRules;
    final state = rules.loadState();
    return computeSalaryState(state, packageText: rules.packageText, asOf: rules.today);
  }

  /// 在副本上用新框架计算，与真实库中旧代码的结果逐笔对比（单节课、期间明细、权益、合计），按 D36 分类。
  MigrationComparison compare(List<MigrationInstitutionPlan> plans, MigrationApplyResult applied, {SalaryState? state}) {
    final computed = state ?? computeOnCopy();
    final switching = {for (final p in plans) if (p.switching) p.id: p};
    final items = <MigrationDiffItem>[];
    final notes = <String>[];
    final totals = {for (final p in switching.values) p.id: MigrationInstitutionTotals(p.id, p.effectiveFrom)};
    final records = _legacyRecords();
    final newSessions = {for (final s in computed.sessions) s['sessionId'] as String: s};
    final blocked = {for (final b in computed.blocked) b['sessionId'] as String: b};
    final siblings = <String, int>{};
    final settledCarry = <String>[];
    final inScope = <({String id, String inst, String date, Map<String, Object?> row})>[];
    for (final r in copy.select(
        "SELECT s.*, COALESCE(NULLIF(s.institution_id, ''), NULLIF(c.institution_id, ''), 'inst-default') AS _inst "
        "FROM tutoring_sessions s LEFT JOIN tutoring_classes c ON c.id = s.class_id WHERE s.status = 'completed'")) {
      final plan = switching[r['_inst']];
      final date = _localDate(r['actual_start'], r['scheduled_at']);
      if (plan == null || date == null || date.compareTo(plan.effectiveFrom) < 0) continue;
      inScope.add((id: r['id'] as String, inst: plan.id, date: date, row: _row(r)));
      final key = '${r['class_id']}|${normalizeSalaryUtc(r['actual_start'] ?? r['scheduled_at'])}';
      siblings[key] = (siblings[key] ?? 0) + 1;
    }
    for (final s in inScope) {
      final total = totals[s.inst]!..lessons += 1;
      final record = records[s.id];
      final b = blocked[s.id];
      if (b != null) {
        items.add(MigrationDiffItem(
            category: MigrationDiffCategory.must,
            code: b['code'] as String? ?? 'BLOCKED',
            kind: 'session',
            institutionId: s.inst,
            sessionId: s.id,
            date: s.date,
            oldFen: record?.fen,
            settled: record?.settled ?? false,
            reason: '新框架没有算出金额：${b['message']}'));
        total.oldFen += record?.fen ?? 0;
        continue;
      }
      final out = newSessions[s.id];
      final newFen = out == null
          ? 0
          : (out['lines'] as List)
              .cast<Map<String, Object?>>()
              .where((l) => l['replaced'] != true)
              .fold<int>(0, (sum, l) => sum + (l['amountFen'] as int));
      total.oldFen += record?.fen ?? 0;
      total.newFen += newFen;
      if ((record?.fen ?? 0) == newFen) {
        if (record?.settled ?? false) settledCarry.add(s.id);
        continue;
      }
      final diff = newFen - (record?.fen ?? 0);
      final row = s.row;
      final sameInstant = (siblings['${row['class_id']}|${normalizeSalaryUtc(row['actual_start'] ?? row['scheduled_at'])}'] ?? 0) > 1;
      final ruixue = switching[s.inst]?.packageId == 'official.ruixue';
      final (category, code, reason) = record == null
          ? (MigrationDiffCategory.must, 'NO_RECORD', '已完成课次没有旧薪资记录')
          : diff.abs() == 1
              ? (MigrationDiffCategory.intended, 'L7', '精确十进制取整：旧代码在二进制浮点上取整，恰好半分的金额舍入方向不同（D35）')
              : ruixue && sameInstant && row['lesson_type'] == 'regular'
                  ? (MigrationDiffCategory.intended, 'L8', '同一时刻的多节课按稳定顺序依次计入累计课时（D30），旧代码彼此不计入')
                  : (MigrationDiffCategory.must, 'PACKAGE', '规则包结果与旧算法不同');
      items.add(MigrationDiffItem(
          category: category,
          code: code,
          kind: 'session',
          institutionId: s.inst,
          sessionId: s.id,
          date: s.date,
          oldFen: record?.fen,
          newFen: newFen,
          settled: record?.settled ?? false,
          reason: reason));
    }

    // 期间明细：旧代码只有月度超课时奖励（首页与本月汇总实时计算）。
    final repo = AgendaRepository(real, salaryWritePolicy: OfficialSalaryWritePolicy(real));
    final institutions = repo.listSalaryInstitutions();
    final classes = repo.listClasses();
    final sessions = repo.listSessions().where((s) => s.status == TutoringSessionStatus.completed).toList();
    final legacyByMonth = <String, Map<String, int>>{};
    for (final plan in switching.values) {
      final months = <String>{};
      for (final s in sessions) {
        final date = _localDate(s.actualStart, s.scheduledAt);
        if (date != null && date.compareTo(plan.effectiveFrom) >= 0) months.add(date.substring(0, 7));
      }
      for (final month in months) {
        final inMonth = [
          for (final s in sessions)
            if ((_localDate(s.actualStart, s.scheduledAt) ?? '').startsWith(month)) s
        ];
        for (final d in computeInstitutionOvertimeBonusDetails(institutions, classes, inMonth)) {
          if (d.institutionId != plan.id) continue;
          legacyByMonth.putIfAbsent(plan.id, () => {})[month] = (roundMoney(d.bonus) * 100).round();
        }
        legacyByMonth.putIfAbsent(plan.id, () => {}).putIfAbsent(month, () => 0);
      }
    }
    final seenPeriods = <String>{};
    for (final period in computed.periods) {
      if (period['scope'] != 'institution') continue;
      final plan = switching[period['scopeId']];
      if (plan == null || (period['start'] as String).compareTo(plan.effectiveFrom) < 0) continue;
      final month = (period['start'] as String).substring(0, 7);
      seenPeriods.add('${plan.id}|$month');
      final legacy = legacyByMonth[plan.id]?[month] ?? 0;
      var periodNew = 0;
      for (final line in (period['lines'] as List).cast<Map<String, Object?>>()) {
        final fen = line['amountFen'] as int;
        periodNew += fen;
        final old = line['lineId'] == 'overtime_bonus' ? legacy : 0;
        if (old == fen) continue;
        items.add(MigrationDiffItem(
            category: MigrationDiffCategory.must,
            code: line['lineId'] == 'overtime_bonus' ? 'PERIOD' : 'PERIOD_NEW',
            kind: 'period',
            institutionId: plan.id,
            periodKey: period['periodKey'] as String?,
            lineId: line['lineId'] as String?,
            oldFen: old,
            newFen: fen,
            reason: line['lineId'] == 'overtime_bonus' ? '超课时奖励与旧算法不同' : '新框架多出旧算法没有的期间明细'));
      }
      totals[plan.id]!
        ..periodNewFen += periodNew
        ..periodOldFen += legacy;
    }
    for (final entry in legacyByMonth.entries) {
      for (final m in entry.value.entries) {
        if (seenPeriods.contains('${entry.key}|${m.key}') || m.value == 0) continue;
        totals[entry.key]!.periodOldFen += m.value;
        items.add(MigrationDiffItem(
            category: MigrationDiffCategory.must,
            code: 'PERIOD',
            kind: 'period',
            institutionId: entry.key,
            periodKey: m.key,
            lineId: 'overtime_bonus',
            oldFen: m.value,
            newFen: 0,
            reason: '旧算法有超课时奖励，新框架没有算出该期间'));
      }
    }

    // 延迟权益：未兑现的转化奖励转为权益，剩余课时应与旧备注一致。引擎没有据种子创建权益（例如年级的奖励课时
    // 参数为 0）时去掉该种子，免得服务器把种子本身当作已有权益写入；差异照常列出。
    final produced = {
      for (final o in computed.obligations)
        if (o['template_id'] != null && o['remaining'] != null) o['id']
    };
    final failedSeeds = [for (final s in applied.seeds) if (!produced.contains(s['id'])) s];
    if (failedSeeds.isNotEmpty) {
      applied.seeds.removeWhere(failedSeeds.contains);
      final row = copy.select("SELECT details FROM rule_migration_state WHERE scope_type = 'account'");
      if (row.isNotEmpty) {
        final details = _decode(row.first['details'])..['obligationSeeds'] = applied.seeds;
        copy.execute("UPDATE rule_migration_state SET details = ? WHERE scope_type = 'account'", [canonicalJson(details)]);
      }
    }
    final obligations = {
      for (final o in computed.obligations)
        if (produced.contains(o['id'])) o['source_event_id'] as String: o
    };
    for (final c in applied.conversions.where((c) => c['marker'] == 'pending')) {
      final plan = switching[copy
          .select("SELECT COALESCE(NULLIF(institution_id, ''), 'inst-default') AS inst FROM tutoring_classes WHERE id = ?",
              [c['toStudentId']])
          .firstOrNull?['inst']];
      if (plan == null) continue;
      totals[plan.id]!.pendingRewards++;
      final o = obligations['conv:${c['trialSessionId']}'];
      final hours = c['pendingHours'] as double;
      final remaining = salaryDecimal(o?['remaining']);
      final redeemed = computed.redemptions.where((r) => (r['sourceId'] as String? ?? '').contains('conv:${c['trialSessionId']}')).isNotEmpty;
      final expected = salaryDecimal(hours);
      if (o != null && remaining != null && expected != null && (remaining == expected || redeemed)) continue;
      items.add(MigrationDiffItem(
          category: MigrationDiffCategory.must,
          code: 'OBLIGATION',
          kind: 'obligation',
          institutionId: plan.id,
          sessionId: c['trialSessionId'] as String,
          reason: o == null
              ? '待兑现的转化奖励（$hours 小时）没有转换为延迟权益（规则包按 2026-11-01 的参数计算的奖励课时为 0 或该生不在切换机构）'
              : '延迟权益剩余 ${o['remaining']} 小时与旧备注待发 $hours 小时不一致（按 2026-11-01 的参数计算，D38）'));
    }
    for (final s in applied.skippedMarkers.where((s) => s['marker'] == 'pending')) {
      final inst = copy
          .select("SELECT COALESCE(NULLIF(institution_id, ''), 'inst-default') AS inst FROM tutoring_classes WHERE id = ?",
              [s['toStudentId']])
          .firstOrNull?['inst'] as String?;
      items.add(MigrationDiffItem(
          category: MigrationDiffCategory.defect,
          code: 'L_CANCELLED_TRIAL',
          kind: 'obligation',
          institutionId: inst ?? '',
          sessionId: s['trialSessionId'] as String,
          reason: '${s['reason']}；旧代码对这类试听课仍保留「奖励待」标记、可能在下一节正式课补发。新框架不为已取消的试听课发奖励'));
    }
    if (applied.attributed > 0) {
      notes.add('按确认结果为 ${applied.attributed} 节已完成课次补记所属机构（D39）');
    }
    if (settledCarry.isNotEmpty) {
      notes.add('${settledCarry.length} 节生效日起已结算的课新旧金额相同：切换后在新账本上同样标记为已结算');
    }
    return MigrationComparison(items, totals, notes, settledCarry: settledCarry);
  }

  // ---------------------------------------------------------------- 快照与提交

  /// 迁移前快照：回退必需的原始资料（会被迁移改写的同步表的全部行与旧薪资记录），压缩后由调用方加密上传。
  List<int> buildSnapshot({required String operationId}) {
    final tables = <String, Object?>{};
    for (final t in [...migrationTables, 'salary_records']) {
      try {
        tables[t] = [for (final r in real.select('SELECT * FROM "$t"')) _row(r)];
      } on SqliteException {
        continue;
      }
    }
    final schema = real.select('SELECT COALESCE(MAX(version),0) AS v FROM schema_version').first['v'];
    final json = jsonEncode({
      'format': 'ttm-migration-snapshot-v1',
      'operationId': operationId,
      'appVersion': updateVersion,
      'schemaVersion': schema,
      'createdAt': _nowIso,
      'tables': tables,
    });
    return gzip.encode(utf8.encode(json));
  }

  static Map<String, Object?>? _captured(Database db, String table, List<String> pk, List<String> columns, List<Object?> key) {
    final rows = db.select('SELECT * FROM "$table" WHERE ${pk.map((c) => '"$c" = ?').join(' AND ')}', key);
    if (rows.isEmpty) return null;
    final row = rows.first;
    return {for (final c in columns) if (row.keys.contains(c)) c: row[c]};
  }

  /// 切换要提交的记录：迁移在副本上改过的行（与原样副本比较，只含服务器声明可接收的列），
  /// 基准版本取真实库已同步的版本。这些行在真实库中若已被其他设备改动，停止切换、请用户重新运行。
  List<Map<String, Object?>> commitRecords(RecordSyncStore store) =>
      migrationCommitRecords(real: real, copy: copy, pristine: pristine, store: store, tables: migrationTables);

  static List<Map<String, Object?>> migrationCommitRecords({
    required Database real,
    required Database copy,
    required Database? pristine,
    required RecordSyncStore store,
    required List<String> tables,
  }) {
    if (store.generation == null) throw const AppException('尚未建立云端同步，不能切换');
    if (store.pendingCount > 0 || store.conflicts.isNotEmpty) {
      throw const AppException('本机还有未同步的修改或同步冲突，请先完成同步后再切换');
    }
    final base = pristine ?? real;
    final out = <Map<String, Object?>>[];
    for (final table in tables) {
      final pk = store.keys[table];
      final columns = store.columns[table];
      if (pk == null || columns == null) continue;
      String keyOf(Row r) => jsonEncode([for (final c in pk) r[c]]);
      final keys = <String>{
        for (final r in base.select('SELECT ${pk.map((c) => '"$c"').join(',')} FROM "$table"')) keyOf(r),
        for (final r in copy.select('SELECT ${pk.map((c) => '"$c"').join(',')} FROM "$table"')) keyOf(r),
      };
      for (final key in keys.toList()..sort()) {
        final values = (jsonDecode(key) as List).cast<Object?>();
        final before = _captured(base, table, pk, columns, values);
        final after = _captured(copy, table, pk, columns, values);
        if (jsonEncode(before) == jsonEncode(after)) continue;
        if (!identical(base, real) && jsonEncode(_captured(real, table, pk, columns, values)) != jsonEncode(before)) {
          throw const AppException('迁移期间这台电脑的资料有变化（例如其他设备的修改已同步下来），为避免覆盖，请重新运行迁移助手');
        }
        final synced = real.select('SELECT version FROM sync_base WHERE table_name = ? AND record_key = ?', [table, key]);
        out.add({'table': table, 'key': key, 'baseVersion': synced.isEmpty ? 0 : synced.first['version'], 'row': after});
      }
    }
    return out;
  }

  // ---------------------------------------------------------------- 报告

  /// 迁移报告（D13、15.8）：只用内部 ID，不含学生姓名、手机号与备注。
  /// - 一致且切换：成功摘要，不含明细；
  /// - 有差异、出错或选择保留旧算法：完整报告。
  static Map<String, Object?> buildReport({
    required String reportId,
    required String? operationId,
    required String result,
    required String choice,
    required List<MigrationInstitutionPlan> plans,
    MigrationComparison? comparison,
    MigrationApplyResult? applied,
    List<MigrationStudent> students = const [],
    String? error,
    String userNote = '',
    required bool full,
  }) {
    final summary = <String, Object?>{
      'choice': choice,
      'lessonCount': comparison?.lessonCount ?? 0,
      'totalYuan': comparison == null ? null : _yuan(comparison.newTotalFen),
      'legacyTotalYuan': comparison == null ? null : _yuan(comparison.oldTotalFen),
      'counts': {
        'must': comparison?.count(MigrationDiffCategory.must) ?? 0,
        'intended': comparison?.count(MigrationDiffCategory.intended) ?? 0,
        'defect': comparison?.count(MigrationDiffCategory.defect) ?? 0,
      },
      'institutions': [
        for (final p in plans)
          {
            'institutionId': p.id,
            'action': p.switching ? 'switch' : 'keep_legacy',
            if (p.switching) 'package': {'id': p.packageId, 'version': p.packageVersion, 'source': p.packageSource},
            if (p.switching) 'effectiveFrom': p.effectiveFrom,
            if (p.switching) 'effectivePath': p.effectivePath,
            if (p.reswitch) 'reswitchFrom': p.previousStatus,
            if (comparison?.totals[p.id] case final t?) 'lessonCount': t.lessons,
            if (comparison?.totals[p.id] case final t?) 'totalYuan': _yuan(t.newFen + t.periodNewFen),
          }
      ],
      'attribution': {
        'students': students.length,
        'asCurrent': students.where((s) => !s.overridden).length,
        'overridden': students.where((s) => s.overridden).length,
      },
      if (applied != null)
        'markers': {
          'conversions': applied.conversions.length,
          'pending': applied.conversions.where((c) => c['marker'] == 'pending').length,
          'skipped': applied.skippedMarkers.length,
        },
    };
    final details = !full
        ? null
        : <String, Object?>{
            'items': [for (final i in comparison?.items ?? const <MigrationDiffItem>[]) i.toJson()],
            'institutions': [
              for (final p in plans)
                {
                  'institutionId': p.id,
                  'status': p.conversion['status'],
                  'action': p.switching ? 'switch' : 'keep_legacy',
                  'linkOfficial': p.linkOfficial,
                  'warnings': [for (final w in p.warnings) w['code']],
                  'needsReclassification': [for (final r in p.needsReclassification) r['studentId']],
                  if (p.switching) 'params': canonicalJson(p.params),
                }
            ],
            'attribution': [
              for (final s in students)
                {
                  'studentId': s.id,
                  'institutionId': s.targetInstitutionId,
                  'basis': s.overridden ? 'override' : 'current_institution',
                  'sessions': s.sessionIds.length,
                }
            ],
            if (applied != null) 'conversions': applied.conversions,
            if (applied != null) 'skippedMarkers': applied.skippedMarkers,
            if (comparison != null) 'notes': comparison.notes,
            if (error != null) 'error': error,
            if (userNote.trim().isNotEmpty) 'userNote': userNote.trim(),
          };
    return {
      'id': reportId,
      if (operationId != null) 'operationId': operationId,
      'result': result,
      'appVersion': updateVersion,
      'ruleLanguage': 1,
      'summary': summary,
      if (details != null) 'details': details,
    };
  }
}

/// 迁移助手是否需要、是否可以运行（D55：服务器没有声明规则框架或没有迁移接口时不自动运行）。
class RuleMigrationNeed {
  const RuleMigrationNeed({
    required this.supported,
    required this.needed,
    required this.reason,
    this.status,
    this.legacyImport = false,
    this.forcedFrom,
    this.rollbackAvailable = false,
  });
  final bool supported;
  final bool needed;
  final String reason;
  final Map<String, dynamic>? status;
  final bool legacyImport;

  /// 旧算法兼容期已结束：仍为旧算法的机构从强制切换当月 1 日起按规则包计算（D24）。
  final String? forcedFrom;

  /// 有由迁移切换、可以回退的机构，且兼容期未结束（15.4）。
  final bool rollbackAvailable;

  Map<String, dynamic>? get compatibility => (status?['compatibility'] as Map?)?.cast<String, dynamic>();
  bool get compatibilityEnded => compatibility?['ended'] == true;
  bool get compatibilityReminding => compatibility?['reminding'] == true;
  String? get compatibilityEndsOn => compatibility?['endsOn'] as String?;

  static const unsupported = RuleMigrationNeed(
      supported: false, needed: false, reason: '云端服务器尚未支持规则框架迁移，继续按旧算法使用');

  static Future<RuleMigrationNeed> evaluate({
    required Database db,
    required File declaredColumns,
    required RuleMigrationApi? api,
  }) async {
    if (api == null || !rulesFrameworkDeclaredBy(declaredColumns)) return unsupported;
    try {
      final columns = (jsonDecode(declaredColumns.readAsStringSync()) as Map)['columns'] as Map;
      if (columns['rule_migration_state'] == null || columns['rule_migration_backup'] == null) return unsupported;
    } catch (_) {
      return unsupported;
    }
    final Map<String, dynamic>? status;
    try {
      status = await api.status();
    } catch (_) {
      return const RuleMigrationNeed(supported: false, needed: false, reason: '暂时无法读取云端迁移状态');
    }
    if (status == null) return unsupported;
    final local = db.select("SELECT status, details FROM rule_migration_state WHERE scope_type = 'account'");
    final state = local.isEmpty ? null : local.first;
    var legacyImport = false;
    try {
      legacyImport = (jsonDecode(state?['details'] as String? ?? '{}') as Map).containsKey(DataPackService.legacyImportKey);
    } catch (_) {}
    final statusText = state?['status'] as String?;
    final legacyWithData = db.select(
        "SELECT 1 FROM salary_institutions i WHERE i.calc_mode = 'legacy' AND (EXISTS (SELECT 1 FROM tutoring_classes c "
        "WHERE COALESCE(NULLIF(c.institution_id, ''), 'inst-default') = i.id) OR EXISTS (SELECT 1 FROM tutoring_sessions s WHERE s.institution_id = i.id)) LIMIT 1");
    final compat = (status['compatibility'] as Map?) ?? const {};
    final ended = compat['ended'] == true;
    final rollbackAvailable = status['rollback'] == true && !ended && rollbackableInstitutions(db).isNotEmpty;
    if (legacyWithData.isEmpty) {
      return RuleMigrationNeed(
          supported: true, needed: false, reason: '没有使用旧算法的机构资料', status: status, rollbackAvailable: rollbackAvailable);
    }
    if (ended) {
      final from = compat['forcedEffectiveFrom'] as String? ?? '${_today(db).substring(0, 7)}-01';
      return RuleMigrationNeed(
          supported: true,
          needed: true,
          reason: '旧算法兼容期已于 ${compat['endsOn']} 结束：仍使用旧算法的机构必须绑定规则包，从 $from 起按新框架计算（D24）；'
              '绑定之前这些机构只能查看、不能记课',
          status: status,
          legacyImport: legacyImport,
          forcedFrom: from);
    }
    final pendingStates = {null, 'not_migrated', 'in_progress'};
    if (legacyImport) {
      return RuleMigrationNeed(
          supported: true, needed: true, reason: '导入了框架之前的旧数据包，需要转换为新框架资料（D45）', status: status, legacyImport: true);
    }
    if (pendingStates.contains(statusText)) {
      return RuleMigrationNeed(supported: true, needed: true, reason: '账号尚未切换到规则包框架', status: status);
    }
    return RuleMigrationNeed(
        supported: true,
        needed: false,
        reason: switch (statusText) {
          'rolled_back' => '已回退到旧算法，可以随时重新运行迁移助手再次切换',
          'partial_rollback' => '部分回退：保留的已结算金额仍由新框架产生，其余已回退到旧算法',
          'legacy_retained' => '部分机构暂时保留旧算法（旧规则 · 待制作规则包）',
          _ => '账号已完成迁移',
        },
        status: status,
        rollbackAvailable: rollbackAvailable);
  }

  static String _today(Database db) => RulesFramework(db).today;
}

/// 可以回退到旧算法的机构：由迁移切换（状态 active，或部分回退后仍有保留项）、迁移备份中有切换前的机构资料。
/// 切换后新建、只绑定规则包的机构没有旧算法配置，不在其中（15.4）。
List<String> rollbackableInstitutions(Database db) {
  try {
    return [
      for (final r in db.select(
          "SELECT s.scope_id FROM rule_migration_state s WHERE s.scope_type = 'institution' AND s.status IN ('active', 'partial_rollback') "
          "AND EXISTS (SELECT 1 FROM rule_migration_backup b WHERE b.entity_type = 'institution' AND b.entity_id = s.scope_id) "
          'ORDER BY s.scope_id'))
        r['scope_id'] as String
    ];
  } on SqliteException {
    return const [];
  }
}

/// 机构列表上的迁移状态标注（D17、15.4）。部分回退不称为完全回退。
Map<String, String> institutionMigrationLabels(Database db, {bool compatibilityEnded = false}) {
  final out = <String, String>{};
  try {
    for (final r in db.select(
        "SELECT s.scope_id, s.status, i.calc_mode FROM rule_migration_state s JOIN salary_institutions i ON i.id = s.scope_id "
        "WHERE s.scope_type = 'institution'")) {
      if (r['calc_mode'] == 'rules') continue;
      out[r['scope_id'] as String] = switch (r['status']) {
        'legacy_retained' => '旧规则 · 待制作规则包',
        'rolled_back' => '已回退到旧算法',
        'partial_rollback' => '部分回退（保留项仍按新框架已结算金额）',
        _ => '',
      };
    }
  } on SqliteException {
    return const {};
  }
  if (compatibilityEnded) {
    for (final r in db.select("SELECT id FROM salary_institutions WHERE calc_mode = 'legacy'")) {
      final id = r['id'] as String;
      out[id] = [if ((out[id] ?? '').isNotEmpty) out[id], '兼容期已结束：须绑定规则包，暂停记课'].join(' · ');
    }
  }
  out.removeWhere((_, v) => v.isEmpty);
  return out;
}
