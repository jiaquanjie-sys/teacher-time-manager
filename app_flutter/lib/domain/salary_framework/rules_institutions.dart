import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:salary_rules/salary_rules.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/salary_framework/custom_fields.dart';
import 'package:teacher_time_manager/domain/salary_framework/official_rule_cache.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_params.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';

/// 机构当前绑定的规则（来源、名称、版本、参数）。
class RuleBindingInfo {
  const RuleBindingInfo({
    required this.institutionId,
    required this.institutionName,
    required this.publicCode,
    required this.officialInstitutionId,
    required this.revision,
    required this.text,
    required this.problem,
    required this.scheduled,
  });

  final String institutionId;
  final String institutionName;
  final String publicCode;
  final String? officialInstitutionId;

  /// 机构最近写入的修订；没有修订时为 null（不应出现在规则模式机构上）。
  final Map<String, Object?>? revision;

  /// 已校验的规则包文本；缓存缺失或校验失败时为 null。
  final String? text;
  final String? problem;

  /// 尚未到生效日的事件：阶段 → 生效日。
  final Map<String, String> scheduled;

  String get packageId => revision?['package_id'] as String? ?? '';
  String get version => revision?['version'] as String? ?? '';
  bool get official => revision?['package_source'] == 'official';
  bool get available => text != null;
  String get packageName {
    final t = text;
    final name = t == null ? '' : rulePackageName(t);
    return name.isEmpty ? packageId : name;
  }

  Map<String, Object?> get params =>
      ruleParamsFromSnapshot(revision?['params_snapshot'] as String?);

  /// 界面与薪资明细统一使用的来源标识（第十节）。
  String get sourceLabel =>
      '${official ? '官方' : '非官方'} · $packageName $version';
}

class RulesSessionDiff {
  const RulesSessionDiff(
      {required this.sessionId,
      required this.date,
      required this.student,
      required this.beforeFen,
      required this.afterFen,
      required this.settled});
  final String sessionId;
  final String date;
  final String student;
  final int? beforeFen;
  final int? afterFen;
  final bool settled;
}

class RulesPeriodDiff {
  const RulesPeriodDiff(
      {required this.periodKey,
      required this.label,
      required this.beforeFen,
      required this.afterFen,
      required this.locked});
  final String periodKey;
  final String label;
  final int beforeFen;
  final int afterFen;
  final bool locked;
}

/// 确认前在副本上计算的差异（第十二节第 5、7 条）。
class RulesChangePreview {
  const RulesChangePreview({
    this.replacedLaterEvents = 0,
    required this.sessionFrom,
    required this.periodFrom,
    required this.hasPeriod,
    required this.sessions,
    required this.periods,
  });
  final String sessionFrom;
  final int replacedLaterEvents;
  final String periodFrom;
  final bool hasPeriod;
  final List<RulesSessionDiff> sessions;
  final List<RulesPeriodDiff> periods;

  int get deltaFen =>
      sessions.fold<int>(0, (s, d) => s + (d.afterFen ?? 0) - (d.beforeFen ?? 0)) +
      periods.fold<int>(0, (s, d) => s + d.afterFen - d.beforeFen);
  int get settledCount =>
      sessions.where((d) => d.settled).length + periods.where((d) => d.locked).length;
}

/// 要应用的规则：规则包身份 + 参数。
class RuleTarget {
  const RuleTarget({
    required this.packageId,
    required this.version,
    required this.source,
    required this.contentHash,
    required this.text,
    required this.params,
  });
  final String packageId;
  final String version;

  /// official / user。
  final String source;
  final String contentHash;
  final String text;
  final Map<String, Object?> params;
}

/// 可选或必须更新的提示（第十二节第 5 条）。
class RuleUpdateOffer {
  const RuleUpdateOffer({
    required this.binding,
    required this.entry,
    required this.required,
    required this.effectiveMonth,
  });
  final RuleBindingInfo binding;
  final OfficialPackageEntry entry;
  final bool required;

  /// 必须更新时服务器分配的生效月；尚未取得时为 null。
  final String? effectiveMonth;
}

/// 云端不支持规则框架时的统一提示。
const rulesUnsupportedReason = '云端服务暂不支持规则机构，升级后可用';

/// 还没有可用来录入新学生的规则机构。
const newStudentNeedsRulesInstitutionMessage =
    '请先创建或加入机构并绑定计薪规则，再添加学生。';
const newStudentChooseRulesInstitutionMessage =
    '请选择已绑定计薪规则的机构后再添加学生。';

/// 服务器未声明规则框架，或规则机构无法确认可用。不得改挂旧机构。
const rulesInstitutionUnconfirmedMessage =
    '云端服务暂不支持规则机构，无法确认规则机构可用。$newStudentNeedsRulesInstitutionMessage';

/// 指定了旧算法机构，或指定的机构尚未绑定可用规则。
const newStudentLegacyInstitutionMessage =
    '新学生只能关联已创建、有效且已绑定计薪规则的机构。';

/// 规则框架同步必须由服务器声明的表与列（任务 06：bootstrap 下发、保存在 record-sync-columns.json）。
const _requiredFrameworkSync = {
  'salary_institutions': ['calc_mode', 'official_institution_id', 'user_visible'],
  'institution_rule_revisions': <String>[],
  'institution_rule_effective_events': <String>[],
  'user_rule_packages': <String>[],
};

/// 按服务器在 bootstrap 中声明的同步列判断能否使用规则机构：文件不存在（旧服务器不声明、
/// 或未连接云端）或缺少框架表与列时不支持，不按版本号或接口探测猜测。
bool rulesFrameworkDeclaredBy(File columnsFile) {
  try {
    if (!columnsFile.existsSync()) return false;
    final decoded = jsonDecode(columnsFile.readAsStringSync());
    final columns = decoded is Map ? decoded['columns'] : null;
    if (columns is! Map) return false;
    for (final entry in _requiredFrameworkSync.entries) {
      final declared = columns[entry.key];
      if (declared is! List) return false;
      if (!entry.value.every(declared.contains)) return false;
    }
    return true;
  } catch (_) {
    return false;
  }
}

/// 服务器在 bootstrap 中声明了某张同步表（例如迁移 052 的学生移动记录）。
bool syncTableDeclaredBy(File columnsFile, String table) {
  try {
    if (!columnsFile.existsSync()) return false;
    final decoded = jsonDecode(columnsFile.readAsStringSync());
    final columns = decoded is Map ? decoded['columns'] : null;
    return columns is Map && columns[table] is List;
  } catch (_) {
    return false;
  }
}

/// 当前账号的服务器是否支持规则框架；由 AppShell 按账号目录安装。未安装时视为不支持。
bool Function()? rulesFrameworkProbe;

/// 规则模式机构的设置、加入与修订写入。只操作 calc_mode = 'rules' 的机构，旧算法机构不受影响。
class RulesInstitutionService {
  RulesInstitutionService(this.db, {DateTime Function()? now})
      : _now = now ?? DateTime.now;

  final Database db;
  final DateTime Function() _now;

  RulesFramework get rules => RulesFramework(db, now: _now);

  /// 会员到期、资料只读时不应用升级、不写参数（第十二节第 5 条）。
  /// 只读也可能来自同步失败或账号停用。云端工作台会安装 [readOnlyExplanation]，
  /// 没有安装时不把原因说成会员到期。
  static String? Function()? readOnlyExplanation;

  bool get readOnly {
    try {
      return db.select('PRAGMA query_only').first.values.first == 1;
    } on SqliteException {
      return false;
    }
  }

  String? get readOnlyMessage {
    if (!readOnly) return null;
    final explained = readOnlyExplanation?.call();
    if (explained != null && explained.trim().isNotEmpty) return explained.trim();
    return '资料只读：不能修改机构规则或应用升级，已记金额照常显示';
  }

  static bool get frameworkSupported => rulesFrameworkProbe?.call() ?? false;

  /// 选择机构的界面使用的列表。服务器支持规则框架时不列隐藏的内置种子（D25）；
  /// 不支持时按原有旧算法流程列出全部机构，隐藏种子也可选（选用后由触发器自动取消隐藏），
  /// 保证旧服务器上的新账号仍有可用机构。
  static List<SalaryInstitution> pickableInstitutions(AgendaRepository repo) =>
      repo.listSalaryInstitutions(visibleOnly: frameworkSupported);

  /// 可以挂新学生的机构：已显示、规则模式，且当前修订的规则包能读到。
  /// 服务器未声明规则框架时返回空列表，调用方不得改用旧机构。
  static List<SalaryInstitution> usableForNewStudents(AgendaRepository repo) {
    if (!frameworkSupported) return const [];
    final service = RulesInstitutionService(repo.db);
    return [
      for (final item in repo.listSalaryInstitutions(visibleOnly: true))
        if (item.rulesMode && _ruleBindingReady(service, item.id)) item,
    ];
  }

  static bool _ruleBindingReady(RulesInstitutionService service, String id) {
    final info = service.binding(id);
    return info != null &&
        info.revision != null &&
        info.text != null &&
        (info.problem == null || info.problem!.trim().isEmpty);
  }

  /// 新学生必须落到一所已绑定规则的机构。未指定时不回退到 inst-default。
  /// 只有一所可用机构时采用它；有多所时必须由调用方指明。
  static String requireForNewStudent(AgendaRepository repo, String? requested) {
    if (!frameworkSupported) {
      throw const AppException(rulesInstitutionUnconfirmedMessage);
    }
    final usable = usableForNewStudents(repo);
    final id = requested?.trim() ?? '';
    if (id.isEmpty) {
      if (usable.length == 1) return usable.single.id;
      if (usable.isEmpty) {
        throw const AppException(newStudentNeedsRulesInstitutionMessage);
      }
      throw const AppException(newStudentChooseRulesInstitutionMessage);
    }
    if (usable.any((item) => item.id == id)) return id;
    if (usable.isEmpty) {
      throw const AppException(newStudentNeedsRulesInstitutionMessage);
    }
    throw const AppException(newStudentLegacyInstitutionMessage);
  }

  /// 首次录入学生或课次前必须先加入官方机构或创建绑定规则包的自定义机构（第九节第五部分）。
  /// 服务器不支持规则框架时不引导，沿用旧算法流程。
  static bool needsOnboarding(Database db) {
    if (!frameworkSupported) return false;
    try {
      return db
          .select('SELECT 1 FROM salary_institutions WHERE user_visible = 1 LIMIT 1')
          .isEmpty;
    } on SqliteException {
      return false;
    }
  }

  String get _nowIso => _now().toUtc().toIso8601String();

  static String _hex(int bytes) {
    final random = Random.secure();
    return List.generate(bytes, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'))
        .join();
  }

  // ------------------------------------------------------------ 读取

  List<RuleBindingInfo> bindings() => [
        for (final r in db.select(
            "SELECT id FROM salary_institutions WHERE calc_mode = 'rules' AND user_visible = 1 ORDER BY created_at, id"))
          binding(r['id'] as String)!
      ];

  RuleBindingInfo? binding(String institutionId) {
    final columns = {
      for (final row in db.select('PRAGMA table_info(salary_institutions)'))
        row['name'] as String
    };
    final codeSql = columns.contains('public_code') ? 'public_code' : "'' AS public_code";
    final deletionSql = columns.contains('deletion_state')
        ? "COALESCE(deletion_state, '') AS deletion_state"
        : "'' AS deletion_state";
    final rows = db.select(
        'SELECT id, name, official_institution_id, $codeSql, $deletionSql FROM salary_institutions WHERE id = ?',
        [institutionId]);
    if (rows.isEmpty) return null;
    final deleted = rows.first['deletion_state'] == 'completed';
    final rf = rules;
    final revision = rf.latestRevision(institutionId);
    String? text;
    String? problem;
    if (revision != null) {
      text = rf.packageText(revision);
      if (text == null) {
        final cache = officialRuleCache;
        if (revision['package_source'] == 'official' && cache is OfficialRulePackCache) {
          cache.load(revision['package_id'] as String, revision['version'] as String,
              problem: (p) => problem = p);
          problem ??= '规则包内容与修订记录的摘要不符';
          if (!cache.hasTrustedKeys) problem = '本软件尚未配置官方规则包签名公钥';
        } else {
          problem = '规则包未下载或校验失败';
        }
      }
    }
    final today = rf.today;
    final scheduled = <String, String>{};
    for (final e in db.select(
        "SELECT stage, effective_from FROM institution_rule_effective_events e WHERE institution_id = ? AND kind = 'apply' "
        'AND effective_from > ? AND NOT EXISTS (SELECT 1 FROM institution_rule_effective_events x WHERE x.supersedes_event_id = e.id) '
        'ORDER BY effective_from',
        [institutionId, today])) {
      scheduled.putIfAbsent(e['stage'] as String, () => e['effective_from'] as String);
    }
    return RuleBindingInfo(
      institutionId: institutionId,
      institutionName: deleted ? '已删除机构' : rows.first['name'] as String,
      publicCode: deleted ? '' : (rows.first['public_code'] as String? ?? '').trim(),
      officialInstitutionId: rows.first['official_institution_id'] as String?,
      revision: revision,
      text: text,
      problem: text == null ? (problem ?? '机构还没有绑定规则') : null,
      scheduled: scheduled,
    );
  }

  /// 机构的年级列表（框架数据，由用户增删；规则包只声明每个年级要填的列）。
  List<({String key, String label})> grades(String institutionId) => [
        for (final r in db.select(
            'SELECT grade_level, grade_label FROM salary_institution_grade_rates WHERE institution_id = ? ORDER BY sort_order, grade_level',
            [institutionId]))
          (key: r['grade_level'] as String, label: r['grade_label'] as String),
      ];

  /// 规则包按当前参数生成的中文说明（引擎 explain，D51）。
  List<String> explain(String text, Map<String, Object?> params,
      List<({String key, String label})> grades) {
    final out = localSalaryEngine({
      'op': 'explain',
      'package': text,
      'params': params,
      'input': {
        'grades': [for (final g in grades) {'key': g.key, 'label': g.label}]
      },
    });
    if (out['ok'] != true) throw AppException(_engineMessage(out));
    return ((out['result'] as Map)['lines'] as List).cast<String>();
  }

  /// 中文回译（第十节第三道），用于更新前后对比。
  List<String> translate(String text) {
    final out = localSalaryEngine({'op': 'translate', 'package': text});
    if (out['ok'] != true) throw AppException(_engineMessage(out));
    return ((out['result'] as Map)['lines'] as List).cast<String>();
  }

  /// 按规则包声明校验参数；不合法时抛出带中文原因的 [AppException]。
  void validateParams(String text, Map<String, Object?> params) =>
      explain(text, params, const []);

  void validateGradeCoverage(String text, Map<String, Object?> params,
      Iterable<({String key, String label})> grades) {
    for (final decl in ruleParamDecls(text)) {
      if (decl.type != 'grade_columns') continue;
      final table = params[decl.key] ?? decl.defaultValue;
      final missing = grades.where((g) => table is! Map || !table.containsKey(g.key)).toList();
      if (missing.isNotEmpty) {
        throw AppException('年级价格未配置：${missing.map((g) => g.label).join('、')}。请补齐后保存（E_LOOKUP_MISSING）',
            code: 'E_LOOKUP_MISSING');
      }
    }
  }

  List<({String key, String label})> _usedGrades(String institutionId) => [
    for (final r in db.select('SELECT DISTINCT c.grade_level, g.grade_label '
        'FROM tutoring_classes c LEFT JOIN salary_institution_grade_rates g '
        'ON g.institution_id=c.institution_id AND g.grade_level=c.grade_level '
        'WHERE c.institution_id=? AND c.grade_level IS NOT NULL', [institutionId]))
      (key: r['grade_level'] as String, label: (r['grade_label'] ?? r['grade_level']) as String),
  ];

  /// 新学生、修改年级或划转前，检查生效修订及已安排的后续配置。
  void validateAssignedGrade(String institutionId, String grade, {String? from}) {
    final institution = db.select('SELECT calc_mode FROM salary_institutions WHERE id=?',[institutionId]);
    if (institution.isEmpty || institution.first['calc_mode'] != 'rules') return;
    final rf = rules;
    final date = from ?? rf.today;
    final state = rf.loadState();
    final index = SalaryRevisionIndex(
      (state['revisions'] as List).cast<Map<String,Object?>>(),
      (state['events'] as List).cast<Map<String,Object?>>());
    final dates = {date, for (final r in db.select(
      "SELECT effective_from FROM institution_rule_effective_events e WHERE institution_id=? AND stage='session' "
      'AND effective_from>? AND NOT EXISTS(SELECT 1 FROM institution_rule_effective_events x WHERE x.supersedes_event_id=e.id)',
      [institutionId,date])) r['effective_from'] as String};
    for (final at in dates) {
      final revision = index.resolve(institutionId,'session',at);
      if (!revision.ok) continue; // 未启用阶段由记课入口独立限制。
      final text = rf.packageText(revision.revision!);
      if (text == null) throw const AppException('适用规则未下载，暂不能更改学生年级或机构（E_RULE_UNAVAILABLE）');
      final labels=db.select('SELECT grade_label FROM salary_institution_grade_rates WHERE institution_id=? AND grade_level=?',[institutionId,grade]);
      validateGradeCoverage(text,ruleParamsFromSnapshot(revision.revision!['params_snapshot'] as String?),
        [(key:grade,label:'${labels.isEmpty ? grade : labels.first['grade_label']}（$at 起）')]);
    }
  }

  /// 机构只能绑定机构级规则包；组级规则包（scope: group）绑定在计薪组上（D32）。
  static void requireInstitutionPackage(String text) {
    final info = localSalaryEngine({'op': 'check', 'package': text});
    if (info['ok'] == true && (info['result'] as Map)['scope'] == 'group') {
      throw const AppException('这是计薪组级规则包（读取计薪组内全部机构的课次），请在「计薪组」中绑定，不能绑定到单个机构');
    }
  }

  static String _engineMessage(Map<String, Object?> out) {
    final error = out['error'];
    if (error is Map) {
      return (error['aiText'] ?? error['message'] ?? '规则包检查未通过').toString();
    }
    return '规则包检查未通过';
  }

  // ------------------------------------------------------------ 副本试算与写入

  String? _textFor(Map<String, Object?> revision, RuleTarget target) =>
      revision['package_id'] == target.packageId && revision['version'] == target.version
          ? target.text
          : rules.packageText(revision);

  /// 在资料副本上应用新修订并与当前结果比较；不写库。
  RulesChangePreview preview({
    required String institutionId,
    required RuleTarget target,
    required RuleEffectiveChoice choice,
    String? requiredMonth,
  }) {
    validateGradeCoverage(target.text, target.params, _usedGrades(institutionId));
    final rf = rules;
    final now = _now();
    final plan = rf.planRuleRevision(
        institutionId: institutionId,
        packageId: target.packageId,
        version: target.version,
        packageSource: target.source,
        contentHash: target.contentHash,
        params: target.params,
        choice: choice,
        now: now,
        requiredMonth: requiredMonth,
        textOf: (r) => _textFor(r, target));
    final state = rf.loadState();
    final asOf = rf.today;
    final before = computeSalaryState(state, packageText: rf.packageText, asOf: asOf);
    final copy = {
      ...state,
      'revisions': [...(state['revisions'] as List), plan.revision],
      'events': [...(state['events'] as List), ...plan.events],
    };
    final after = computeSalaryState(copy,
        packageText: (r) => _textFor(r, target), asOf: asOf);

    final names = {
      for (final r in db.select('SELECT id, name FROM tutoring_classes')) r['id']: r['name']
    };
    final settledSessions = {
      for (final r in db.select(
          "SELECT source_id FROM salary_ledger_entries WHERE source_type = 'session' AND status = 'settled'"))
        r['source_id']
    };
    int? paid(Map<String, Object?>? s) => s == null
        ? null
        : (s['lines'] as List)
            .cast<Map<String, Object?>>()
            .where((l) => l['replaced'] != true)
            .fold<int>(0, (sum, l) => sum + (l['amountFen'] as int));
    Map<String, Map<String, Object?>> byId(SalaryState s) => {
          for (final x in s.sessions)
            if (x['institutionId'] == institutionId) x['sessionId'] as String: x
        };
    final b = byId(before), a = byId(after);
    final sessions = <RulesSessionDiff>[];
    for (final id in {...b.keys, ...a.keys}) {
      final x = paid(b[id]), y = paid(a[id]);
      if (x == y) continue;
      final row = a[id] ?? b[id]!;
      sessions.add(RulesSessionDiff(
          sessionId: id,
          date: row['date'] as String,
          student: (names[row['studentId']] ?? '') as String,
          beforeFen: x,
          afterFen: y,
          settled: settledSessions.contains(id)));
    }
    sessions.sort((x, y) => x.date.compareTo(y.date));

    final locked = {
      for (final r in db.select(
          "SELECT period_key, line_id FROM salary_period_records WHERE scope_id = ? AND status IN ('locked', 'settled')",
          [institutionId]))
        '${r['period_key']}\u0000${r['line_id']}'
    };
    Map<String, ({int fen, String label})> periodLines(SalaryState s) => {
          for (final p in s.periods)
            if (p['scopeId'] == institutionId)
              for (final l in (p['lines'] as List).cast<Map<String, Object?>>())
                '${p['periodKey']}\u0000${l['lineId']}':
                    (fen: l['amountFen'] as int, label: (l['label'] ?? l['lineId']) as String)
        };
    final pb = periodLines(before), pa = periodLines(after);
    final periods = <RulesPeriodDiff>[];
    for (final key in {...pb.keys, ...pa.keys}) {
      final x = pb[key]?.fen ?? 0, y = pa[key]?.fen ?? 0;
      if (x == y) continue;
      periods.add(RulesPeriodDiff(
          periodKey: key.split('\u0000').first,
          label: (pa[key] ?? pb[key])!.label,
          beforeFen: x,
          afterFen: y,
          locked: locked.contains(key)));
    }
    periods.sort((x, y) => x.periodKey.compareTo(y.periodKey));
    return RulesChangePreview(
        replacedLaterEvents: plan.events.where((e) =>
            e['effective_from'] != (e['stage'] == 'period' ? plan.periodFrom : plan.sessionFrom)).length,
        sessionFrom: plan.sessionFrom,
        periodFrom: plan.periodFrom,
        hasPeriod: plan.hasPeriod,
        sessions: sessions,
        periods: periods);
  }

  void _requireWritable() {
    final message = readOnlyMessage;
    if (message != null) throw AppException(message);
  }

  void _requireFramework() {
    if (!frameworkSupported) throw const AppException(rulesUnsupportedReason);
  }

  /// 写入新的不可变修订与生效事件；参数先按规则包声明校验。
  String apply({
    required String institutionId,
    required RuleTarget target,
    required RuleEffectiveChoice choice,
    String? requiredMonth,
    String reason = '',
    List<({String key, String label})>? grades,
  }) {
    _requireWritable();
    requireInstitutionPackage(target.text);
    validateParams(target.text, target.params);
    validateGradeCoverage(target.text, target.params, [
      ..._usedGrades(institutionId), ...?grades,
    ]);
    final rf = rules;
    late String id;
    _transaction(() {
      if (grades != null) _writeGrades(institutionId, grades);
      id = rf.applyRuleRevision(
          institutionId: institutionId,
          packageId: target.packageId,
          version: target.version,
          packageSource: target.source,
          contentHash: target.contentHash,
          params: target.params,
          choice: choice,
          now: _now(),
          requiredMonth: requiredMonth,
          reason: reason);
      db.execute('UPDATE salary_institutions SET updated_at = ? WHERE id = ?',
          [_nowIso, institutionId]);
    });
    CustomFieldService(db, now: _now).syncDefinitions();
    return id;
  }

  void _transaction(void Function() body) {
    db.execute('SAVEPOINT rules_institution');
    try {
      body();
      db.execute('RELEASE rules_institution');
    } catch (_) {
      db.execute('ROLLBACK TO rules_institution');
      db.execute('RELEASE rules_institution');
      rethrow;
    }
  }

  /// 新建规则模式机构（加入官方机构或自定义机构），从本月 1 日起按规则计薪（D26 绑定当月 1 日）。
  /// 不再复用隐藏的 inst-default / inst-ruixue。界面新建时应传入服务器分配的编号。
  String createInstitution({
    String? id,
    String? publicCode,
    required String name,
    String? officialInstitutionId,
    required RuleTarget target,
    required List<({String key, String label})> grades,
  }) {
    _requireWritable();
    _requireFramework();
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw const AppException('机构名称不能为空');
    if (grades.isEmpty) throw const AppException('请至少保留一个年级');
    requireInstitutionPackage(target.text);
    validateParams(target.text, target.params);
    validateGradeCoverage(target.text, target.params, grades);
    late String institutionId;
    _transaction(() {
      final now = _nowIso;
      final assigned = id?.trim() ?? '';
      final code = publicCode?.trim() ?? '';
      if (assigned.isEmpty && code.isNotEmpty) {
        throw const AppException('请登录并联网后再新建机构，机构编号由服务器分配');
      }
      institutionId = assigned.isNotEmpty
          ? assigned
          : 'inst-${_now().millisecondsSinceEpoch}-${_hex(3)}';
      if (db.select('SELECT 1 FROM salary_institutions WHERE id = ?', [institutionId]).isNotEmpty) {
        throw const AppException('该机构已存在，不能重复建立');
      }
      final hasCode = db
          .select('PRAGMA table_info(salary_institutions)')
          .any((row) => row['name'] == 'public_code');
      if (hasCode) {
        db.execute(
            'INSERT INTO salary_institutions (id, name, teacher_name, is_default, created_at, updated_at, '
            "calc_mode, user_visible, official_institution_id, public_code) VALUES (?, ?, '', 0, ?, ?, 'rules', 1, ?, ?)",
            [institutionId, trimmed, now, now, officialInstitutionId, publicCode]);
      } else {
        db.execute(
            'INSERT INTO salary_institutions (id, name, teacher_name, is_default, created_at, updated_at, '
            "calc_mode, user_visible, official_institution_id) VALUES (?, ?, '', 0, ?, ?, 'rules', 1, ?)",
            [institutionId, trimmed, now, now, officialInstitutionId]);
      }
      _writeGrades(institutionId, grades);
      rules.applyRuleRevision(
          institutionId: institutionId,
          packageId: target.packageId,
          version: target.version,
          packageSource: target.source,
          contentHash: target.contentHash,
          params: target.params,
          choice: RuleEffectiveChoice.monthStart,
          now: _now(),
          reason: officialInstitutionId == null ? '新建自定义机构' : '加入官方机构');
    });
    CustomFieldService(db, now: _now).syncDefinitions();
    return institutionId;
  }

  void _writeGrades(String institutionId, List<({String key, String label})> grades) {
    db.execute('DELETE FROM salary_institution_grade_rates WHERE institution_id = ?',
        [institutionId]);
    for (var i = 0; i < grades.length; i++) {
      db.execute(
          'INSERT INTO salary_institution_grade_rates (institution_id, grade_level, grade_label, hourly_rate, '
          'trial_rate, conversion_reward_hours, sort_order) VALUES (?, ?, ?, 0, 0, 0, ?)',
          [institutionId, grades[i].key, grades[i].label, i + 1]);
    }
  }

  /// 修改规则模式机构的年级列表；价格列在参数里，随下一次保存参数生成新修订。
  void saveGrades(String institutionId, List<({String key, String label})> grades) {
    _requireWritable();
    if (grades.isEmpty) throw const AppException('请至少保留一个年级');
    final keys = {for (final g in grades) g.key};
    if (keys.length != grades.length) throw const AppException('年级代号不能重复');
    _transaction(() => _writeGrades(institutionId, grades));
  }

  /// 年级列表的默认值：取参数默认值中出现的年级代号，没有时用常用年级。
  static List<({String key, String label})> defaultGrades(List<RuleParamDecl> decls) {
    final keys = <String>[];
    for (final d in decls) {
      if (d.type == 'grade_columns' && d.defaultValue is Map) {
        for (final k in (d.defaultValue as Map).keys) {
          if (!keys.contains(k)) keys.add(k as String);
        }
      }
    }
    if (keys.isEmpty) keys.addAll(gradeLevelLabels.keys);
    return [for (final k in keys) (key: k, label: gradeLevelLabels[k] ?? k)];
  }

  // ------------------------------------------------------------ 自制规则包

  List<Map<String, Object?>> _existingUserPackages() => [
        for (final r in db.select('SELECT package_id, version, content_hash FROM user_rule_packages'))
          {'id': r['package_id'], 'version': r['version'], 'contentHash': r['content_hash']}
      ];

  /// 粘贴或导入的规则包：四道把关（用户模式）→ 导入身份 → 存入 user_rule_packages。
  /// 返回可直接绑定的 [RuleTarget]（参数取规则包默认值）。
  RuleTarget importUserPackage(String text, {String channel = 'authored'}) {
    _requireWritable();
    _requireFramework();
    final gate = localSalaryEngine({
      'op': 'gate',
      'package': text,
      'input': {'mode': 'user', 'channel': channel},
    });
    if (gate['ok'] != true) throw AppException(_engineMessage(gate));
    final report = gate['result'] as Map;
    if (report['accepted'] != true) {
      throw AppException((report['aiText'] ?? '规则包未通过检查').toString());
    }
    final identity = localSalaryEngine({
      'op': 'identity',
      'package': text,
      'input': {'channel': channel, 'existing': _existingUserPackages(), 'random': _hex(16)},
    });
    if (identity['ok'] != true) throw AppException(_engineMessage(identity));
    final id = identity['result'] as Map;
    final content = (id['content'] as String?) ??
        ((localSalaryEngine({'op': 'canonical', 'package': text})['result'] as Map)['canonical']
            as String);
    final target = RuleTarget(
        packageId: id['packageId'] as String,
        version: id['version'] as String,
        source: 'user',
        contentHash: id['contentHash'] as String,
        text: content,
        params: const {});
    if (id['action'] != 'duplicate') {
      final now = _nowIso;
      db.execute(
          'INSERT INTO user_rule_packages (package_id, version, content_hash, source, share_code, content, hidden, created_at, updated_at) '
          'VALUES (?, ?, ?, ?, NULL, ?, 0, ?, ?)',
          [target.packageId, target.version, target.contentHash, channel, content, now, now]);
    }
    return target;
  }

  /// 另存独立自制副本，仅保存包，不改变任何机构的官方绑定。
  RuleTarget copyAsUserPackage(String officialText, Map<String, Object?> params) {
    final value = (parseJson(officialText) as Map).cast<String, Object?>();
    final name = value['name'] as String? ?? '规则';
    final originalDefaults=ruleParamsWithDefaults(ruleParamDecls(officialText),const {});
    final draft = canonicalJson({
      ...value,
      'id': 'user.copy',
      'source': 'user',
      'name': name.endsWith('（自制副本）') ? name : '$name（自制副本）',
      'parameters': [for(final raw in value['parameters'] as List? ?? const [])
        {...(raw as Map).cast<String,Object?>(),
          if(params.containsKey(raw['key'])) 'default':params[raw['key']]}],
      // Keep the original examples testing their original inputs even when the
      // saved copy has different default parameters. Expected outputs stay intact.
      'tests':[for(final raw in value['tests'] as List? ?? const [])
        {...(raw as Map).cast<String,Object?>(),
          'params':{...originalDefaults,...((raw['params'] as Map?)?.cast<String,Object?>()??const {})}}],
    });
    final target = importUserPackage(draft);
    return RuleTarget(
        packageId: target.packageId,
        version: target.version,
        source: 'user',
        contentHash: target.contentHash,
        text: target.text,
        params: params);
  }

  // ------------------------------------------------------------ 官方更新

  /// 对规则模式机构列出目录中的新版本。只读账号、自制规则包不提示。
  List<RuleUpdateOffer> updateOffers(OfficialCatalog? catalog, List<RuleAssignment> assignments) {
    if (catalog == null) return const [];
    final offers = <RuleUpdateOffer>[];
    for (final b in bindings()) {
      if (!b.official) continue;
      final newer = catalog.newer(b.packageId, b.version);
      if (newer.isEmpty) continue;
      final latest = newer.last;
      final requiredEntries = [for (final e in newer) if (e.required) e];
      String? month;
      if (requiredEntries.isNotEmpty) {
        for (final e in requiredEntries.reversed) {
          final a = assignments.where((x) => x.packageId == e.id && x.version == e.version);
          if (a.isNotEmpty) {
            month = a.first.effectiveMonth;
            break;
          }
        }
      }
      offers.add(RuleUpdateOffer(
          binding: b,
          entry: latest,
          required: requiredEntries.isNotEmpty,
          effectiveMonth: month));
    }
    return offers;
  }
}

/// 机构规则编辑被拒绝时的说明。同步未恢复优先于会员状态，避免会员有效时仍显示到期。
String institutionRulesReadOnlyMessage({
  required bool updateDownload,
  required bool authRequired,
  required bool syncBlocked,
  required String syncDetail,
  required bool suspended,
  required bool membershipKnown,
  required bool membershipDenied,
  required bool membershipExpired,
  required bool membershipMissing,
  required bool offlineGraceExpired,
}) {
  const kept = '已记金额照常显示';
  if (updateDownload) {
    return '正在下载必须安装的更新，资料只读：不能修改机构规则，$kept';
  }
  if (authRequired) return '登录已失效，资料只读：请重新登录后再修改机构规则';
  if (syncBlocked) {
    final detail = syncDetail.trim();
    if (detail.isEmpty) return '同步尚未恢复，资料只读：不能修改机构规则，$kept';
    return '同步尚未恢复，资料只读：不能修改机构规则。$detail';
  }
  if (suspended) return '账号已停用，资料只读：不能修改机构规则，请联系管理员。$kept';
  if (!membershipKnown || membershipDenied) {
    return '会员状态尚未验证，资料只读：请联网刷新后再修改机构规则';
  }
  if (membershipMissing) return '尚未开通会员，资料只读：请兑换授权码后再修改机构规则';
  if (membershipExpired) return '会员已到期，资料只读：不能修改机构规则或应用升级，$kept';
  if (offlineGraceExpired) return '离线授权已到期，资料只读：请联网验证后再修改机构规则';
  return '资料只读：不能修改机构规则或应用升级，$kept';
}
