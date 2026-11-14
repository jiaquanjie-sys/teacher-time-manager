import 'dart:convert';

import 'compiler.dart';
import 'errors.dart';
import 'explain.dart';
import 'expr.dart';
import 'json.dart';
import 'json_access.dart';
import 'limits.dart';
import 'lines.dart';
import 'obligation_template.dart';
import 'params.dart';
import 'period_definition.dart';
import 'rational.dart';
import 'sha256.dart';

/// 规则包 id：点分隔的若干段，不含冒号（自定义字段 ID 以冒号拼接包 ID）。
final RegExp packageIdPattern = RegExp(
    r'^(?=.{1,128}$)[A-Za-z0-9][A-Za-z0-9_\-]*(\.[A-Za-z0-9][A-Za-z0-9_\-]*)*$');

/// 版本号「主.次.修」：每段 0～999999999，不带前导零。
final RegExp packageVersionPattern =
    RegExp(r'^(0|[1-9]\d{0,8})\.(0|[1-9]\d{0,8})\.(0|[1-9]\d{0,8})$');

const Map<String, String> sessionBranchLabels = {
  'regular': '正式课分支',
  'trial': '试听课分支',
  'conversionReward': '转化奖励课分支',
  'noShow': '鸽子课分支',
};

class SessionBranch {
  const SessionBranch(this.name, this.lines);
  final String name;
  final List<LineDecl> lines;
}

/// 期间阶段的「替代按课计薪」声明：满足条件的课，其列出的单节明细由期间金额替代。
class ReplaceRule {
  const ReplaceRule(this.when, this.sessionLineIds, this.path);
  final CompiledExpr when;
  final List<String> sessionLineIds;
  final String path;
}

class PeriodStage {
  const PeriodStage(this.definition, this.lines, this.replaces);
  final PeriodDefinition definition;
  final List<LineDecl> lines;
  final List<ReplaceRule> replaces;
}

/// 已通过静态检查、可直接计算的规则包。
class RulePackage {
  RulePackage._({
    required this.value,
    required this.digest,
    required this.id,
    required this.name,
    required this.version,
    required this.source,
    required this.scope,
    required this.parameters,
    required this.fields,
    required this.sessionBranches,
    required this.obligations,
    required this.period,
    required this.periodDefinition,
    required this.tests,
    required this.fixtures,
    required this.nodeCount,
    required this.definitions,
    required this.semanticParams,
    required this.explain,
  });

  /// 规则说明模板（只用于展示，不参与计薪）。
  final List<ExplainItem> explain;

  /// 已编译的公共定义（定义名 → 表达式）。
  final Map<String, Expr> definitions;

  /// 平台语义测试集使用的代表性参数（官方包与投稿包必填，不参与计薪）。
  final Map<String, Object?>? semanticParams;

  /// 解析后的原始结构（数字为精确有理数）。
  final Map<String, Object?> value;

  /// 规范化 JSON 的 SHA-256。
  final String digest;
  final String id;
  final String name;
  final String version;
  final String? source;

  /// `institution`（机构级，读 period.lessons）或 `group`（计薪组级，读 period.groupLessons）。
  final String scope;
  final Map<String, ParamDecl> parameters;

  /// 键为 `owner.key`。
  final Map<String, FieldDecl> fields;
  final Map<String, SessionBranch> sessionBranches;
  final List<ObligationTemplate> obligations;
  final PeriodStage? period;
  final PeriodDefinition? periodDefinition;
  final List<Object?> tests;
  final Map<String, Object?> fixtures;
  final int nodeCount;

  List<String> get sessionLineIds => [
        for (final b in sessionBranches.values)
          for (final l in b.lines) l.lineId,
      ];

  static const Set<String> topLevelKeys = {
    'format', 'language', 'id', 'name', 'version', 'source', 'description', //
    'scope', 'parameters', 'customFields', 'definitions', 'periodDefinition',
    'session', 'obligations', 'conversionReward', 'period', 'monthly',
    'fixtures', 'tests', 'semanticParams', 'explain',
  };

  /// 从 `.ttmrule` 文本加载（先检查大小，再用精确数字解析）。
  static RulePackage load(String text,
      {EngineLimits limits = const EngineLimits()}) {
    final bytes = utf8.encode(text).length;
    if (bytes > limits.maxPackageBytes) {
      throw RuleError('E_LIMIT_SIZE',
          '规则包大小 ${(bytes / 1024).toStringAsFixed(1)} KB，超过上限 ${limits.maxPackageBytes ~/ 1024} KB');
    }
    return fromValue(parseJson(text, source: '规则包'), limits: limits);
  }

  static RulePackage fromValue(Object? raw,
      {EngineLimits limits = const EngineLimits()}) {
    final root = asObject(raw, '', '规则包');
    final canonical = canonicalJson(root);
    if (utf8.encode(canonical).length > limits.maxPackageBytes) {
      throw RuleError(
          'E_LIMIT_SIZE', '规则包大小超过上限 ${limits.maxPackageBytes ~/ 1024} KB');
    }
    // 先认格式与语言版本：更高版本的规则语言可能带有本引擎不认识的字段，
    // 必须报「请更新软件」而不是「不认识的字段」。
    if (root['format'] != 'ttm-salary-rule') {
      throw RuleError('E_SCHEMA', 'format 必须是 "ttm-salary-rule"',
          path: '/format');
    }
    final language = root['language'];
    if (language is! Rational ||
        !language.isInteger ||
        language.isNegative ||
        language.isZero) {
      throw RuleError(
          'E_SCHEMA', 'language 必须是正整数（规则语言版本，当前为 $supportedLanguage）',
          path: '/language');
    }
    if (language != Rational.fromInt(supportedLanguage)) {
      throw RuleError(
          'E_LANGUAGE', '规则语言版本 $language 不受支持（本引擎支持 $supportedLanguage），请更新软件',
          path: '/language');
    }
    checkKeys(root, topLevelKeys, '', '规则包');
    final id = requireString(root, 'id', '', '规则包');
    if (!packageIdPattern.hasMatch(id)) {
      throw RuleError('E_SCHEMA',
          '规则包 id「$id」格式不正确：由点分隔的若干段组成，每段以字母或数字开头，只含字母、数字、下划线和连字符，总长不超过 128 个字符（例如 user.3f9a…）',
          path: '/id');
    }
    final name = requireString(root, 'name', '', '规则包');
    final version = requireString(root, 'version', '', '规则包');
    if (!packageVersionPattern.hasMatch(version)) {
      throw RuleError(
          'E_SCHEMA', '版本号「$version」必须是「主.次.修」三段式，每段为不带前导零的整数（例如 1.0.0）',
          path: '/version');
    }
    final scope = optionalString(root, 'scope', '', '规则包') ?? 'institution';
    if (scope != 'institution' && scope != 'group') {
      throw RuleError('E_SCHEMA', 'scope 必须是 institution 或 group',
          path: '/scope');
    }

    final parameters = <String, ParamDecl>{};
    if (root['parameters'] != null) {
      final list = asArray(root['parameters'], '/parameters', 'parameters');
      for (var i = 0; i < list.length; i++) {
        final decl =
            ParamDecl.parse(list[i], pointer('/parameters', i), limits);
        if (parameters.containsKey(decl.key)) {
          throw RuleError('E_SCHEMA', '参数「${decl.key}」重复声明',
              path: pointer('/parameters', i));
        }
        parameters[decl.key] = decl;
      }
    }

    final fields = <String, FieldDecl>{};
    if (root['customFields'] != null) {
      final list =
          asArray(root['customFields'], '/customFields', 'customFields');
      if (list.length > limits.maxCustomFields) {
        throw RuleError('E_LIMIT_FIELDS',
            '自定义字段有 ${list.length} 个，超过上限 ${limits.maxCustomFields} 个',
            path: '/customFields');
      }
      for (var i = 0; i < list.length; i++) {
        final decl = FieldDecl.parse(list[i], pointer('/customFields', i), id);
        final key = '${decl.owner}.${decl.key}';
        if (fields.containsKey(key)) {
          throw RuleError('E_SCHEMA', '${decl.owner} 字段「${decl.key}」重复声明',
              path: pointer('/customFields', i));
        }
        // 字段 ID 不含归属（D34），同一 key 用于两种归属会得到同一个 ID，框架无法分别保存。
        final other = fields.values.where((f) => f.key == decl.key).firstOrNull;
        if (other != null) {
          throw RuleError(
              'E_FIELD_OWNER_CONFLICT',
              '自定义字段 key「${decl.key}」同时声明给了 ${other.owner} 和 ${decl.owner}：'
                  '字段 ID 为「规则包ID:key:schemaVersion」，不含归属，同一规则包内一个 key 只能属于一种归属'
                  '（student、lesson、institution、period 之一）。请给其中一个改用不同的 key，'
                  '例如「${decl.owner}${decl.key[0].toUpperCase()}${decl.key.substring(1)}」',
              path: pointer(pointer('/customFields', i), 'key'));
        }
        fields[key] = decl;
      }
    }

    final definitions = root['definitions'] == null
        ? const <String, Object?>{}
        : asObject(root['definitions'], '/definitions', 'definitions');
    for (final key in definitions.keys) {
      if (!identifierPattern.hasMatch(key)) {
        throw RuleError('E_SCHEMA', '定义名「$key」只能由字母开头，包含字母、数字和下划线',
            path: pointer('/definitions', key));
      }
    }
    final compiler = Compiler(
        params: parameters,
        fields: fields,
        definitions: definitions,
        limits: limits);
    compiler.compileAllDefinitions();

    final sessionBranches = _parseSession(root['session'], compiler);
    final branchNames = sessionBranches.keys.toSet();

    final obligations = <ObligationTemplate>[];
    if (root['obligations'] != null) {
      final list = asArray(root['obligations'], '/obligations', 'obligations');
      for (var i = 0; i < list.length; i++) {
        final path = pointer('/obligations', i);
        obligations.add(ObligationTemplate.parse(
            asObject(list[i], path, '延迟权益声明'), path, compiler, branchNames));
      }
    }
    if (root['conversionReward'] != null) {
      const path = '/conversionReward';
      final raw = asObject(root['conversionReward'], path, 'conversionReward');
      final general = ObligationTemplate.fromConversionReward(raw, path);
      obligations.add(ObligationTemplate.parse(
          general, path, compiler, branchNames,
          keyPaths: {
            for (final k in general.keys)
              k: pointer(path, k == 'value' ? 'hours' : k),
          }));
    }
    final templateIds = <String>{};
    for (final t in obligations) {
      if (!templateIds.add(t.id)) {
        throw RuleError('E_SCHEMA',
            '延迟权益 id「${t.id}」重复（conversionReward 编译后的 id 为 conversion_reward）',
            path: t.path);
      }
    }

    PeriodDefinition? periodDefinition;
    if (root['periodDefinition'] != null) {
      periodDefinition =
          PeriodDefinition.parse(root['periodDefinition'], '/periodDefinition');
    }
    if (root['period'] != null && root['monthly'] != null) {
      throw RuleError('E_SCHEMA', 'period 与 monthly（兼容简写）只能二选一',
          path: '/monthly');
    }
    PeriodStage? period;
    if (root['monthly'] != null) {
      periodDefinition ??= PeriodDefinition.defaultMonthly;
      if (periodDefinition.type != 'calendar_month') {
        throw RuleError('E_SCHEMA',
            'monthly 是 calendar_month 的兼容简写，不能配合 ${periodDefinition.type}',
            path: '/periodDefinition/type');
      }
      period = _parseMonthly(root['monthly'], compiler, periodDefinition);
    } else if (root['period'] != null) {
      if (periodDefinition == null) {
        throw RuleError('E_SCHEMA', '声明了 period 阶段，必须同时声明 periodDefinition',
            path: '/period');
      }
      period = _parsePeriod(root['period'], compiler, periodDefinition);
    }
    if (period != null) _validatePeriod(period, scope);

    final lineIds = <String, String>{};
    for (final line in [
      for (final b in sessionBranches.values) ...b.lines,
      ...?period?.lines,
    ]) {
      final existing = lineIds[line.lineId];
      if (existing != null) {
        throw RuleError('E_DUPLICATE_LINE',
            'lineId「${line.lineId}」重复（已在 $existing 使用）；每条明细的 lineId 在规则包内必须唯一',
            path: pointer(line.path, 'lineId'));
      }
      lineIds[line.lineId] = line.path;
    }
    final sessionIds = {
      for (final b in sessionBranches.values) ...b.lines.map((l) => l.lineId)
    };
    for (final ref in compiler.lineRefs) {
      if (!sessionIds.contains(ref.name)) {
        throw RuleError(
            'E_UNKNOWN_LINE', 'item.lines.${ref.name} 引用了不存在的单节课 lineId',
            path: ref.path, via: ref.via);
      }
    }
    for (final rule in period?.replaces ?? const <ReplaceRule>[]) {
      for (final lineId in rule.sessionLineIds) {
        if (!sessionIds.contains(lineId)) {
          throw RuleError('E_UNKNOWN_LINE', '替代声明引用了不存在的单节课 lineId「$lineId」',
              path: rule.path);
        }
      }
    }

    final tests = root['tests'] == null
        ? const <Object?>[]
        : asArray(root['tests'], '/tests', 'tests');
    if (tests.length > limits.maxTests) {
      throw RuleError(
          'E_LIMIT_TESTS', '测试样例有 ${tests.length} 条，超过上限 ${limits.maxTests} 条',
          path: '/tests');
    }
    final fixtures = root['fixtures'] == null
        ? const <String, Object?>{}
        : asObject(root['fixtures'], '/fixtures', 'fixtures');
    final semanticParams = root['semanticParams'];
    if (semanticParams != null) {
      try {
        ResolvedParams.resolve(
            parameters,
            asObject(semanticParams, '/semanticParams', 'semanticParams'),
            limits);
      } on RuleError catch (e) {
        throw RuleError(e.code, 'semanticParams：${e.message}',
            path: e.path.replaceFirst('/params', '/semanticParams'));
      }
    }

    final explain = ExplainItem.parseAll(root['explain'], compiler, parameters);

    return RulePackage._(
      value: root,
      digest: sha256Hex(canonical),
      id: id,
      name: name,
      version: version,
      source: optionalString(root, 'source', '', '规则包'),
      scope: scope,
      parameters: parameters,
      fields: fields,
      sessionBranches: sessionBranches,
      obligations: obligations,
      period: period,
      periodDefinition: periodDefinition,
      tests: tests,
      fixtures: fixtures,
      nodeCount: compiler.nodeCount,
      definitions: compiler.compiledDefinitions,
      semanticParams: semanticParams as Map<String, Object?>?,
      explain: explain,
    );
  }

  static Map<String, SessionBranch> _parseSession(
      Object? raw, Compiler compiler) {
    if (raw == null) return const {};
    final map = asObject(raw, '/session', 'session');
    checkKeys(map, sessionBranchLabels.keys.toSet(), '/session', 'session');
    final branches = <String, SessionBranch>{};
    for (final entry in map.entries) {
      final path = pointer('/session', entry.key);
      final body = asObject(entry.value, path, sessionBranchLabels[entry.key]!);
      final lines = <LineDecl>[];
      if (body.containsKey('lines')) {
        checkKeys(body, const {'lines'}, path, sessionBranchLabels[entry.key]!);
        final list = asArray(body['lines'], pointer(path, 'lines'), 'lines');
        for (var i = 0; i < list.length; i++) {
          final linePath = pointer(pointer(path, 'lines'), i);
          lines.add(LineDecl.parse(
              asObject(list[i], linePath, '明细声明'), linePath, compiler,
              period: false));
        }
      } else {
        lines.add(LineDecl.parse(body, path, compiler, period: false));
      }
      final scope = VarScope(
          '单节课${sessionBranchLabels[entry.key]}', sessionVars,
          fieldOwners: const {'student', 'lesson', 'institution'},
          allowReferenceAmounts: entry.key == 'noShow');
      for (final line in lines) {
        line.validate(scope);
      }
      branches[entry.key] = SessionBranch(entry.key, lines);
    }
    return branches;
  }

  static PeriodStage _parsePeriod(
      Object? raw, Compiler compiler, PeriodDefinition def) {
    final map = asObject(raw, '/period', 'period');
    checkKeys(map, const {'lines', 'replaces'}, '/period', 'period');
    final list = asArray(map['lines'], '/period/lines', 'period.lines');
    final lines = <LineDecl>[
      for (var i = 0; i < list.length; i++)
        LineDecl.parse(asObject(list[i], pointer('/period/lines', i), '明细声明'),
            pointer('/period/lines', i), compiler,
            period: true),
    ];
    final replaces = <ReplaceRule>[];
    if (map['replaces'] != null) {
      final rules =
          asArray(map['replaces'], '/period/replaces', 'period.replaces');
      for (var i = 0; i < rules.length; i++) {
        replaces.add(
            _parseReplace(rules[i], pointer('/period/replaces', i), compiler));
      }
    }
    // 声明了替代按课计薪时，每条期间明细必须写明自己是替代金额还是另加金额，
    // 否则无法判断（也无法检查）同一笔钱是否既按课又按期间发放。
    if (replaces.isNotEmpty) {
      for (final line in lines) {
        if (line.mode == null) {
          throw RuleError(
              'E_SCHEMA',
              '期间阶段声明了替代按课计薪（period.replaces），每条期间明细都必须写 mode：'
                  'replace（这条金额替代被替代的单节明细）或 add（在按课计薪之外另加）',
              path: pointer(line.path, 'mode'));
        }
      }
      if (!lines.any((l) => l.mode == 'replace')) {
        throw RuleError('E_SCHEMA',
            '期间阶段声明了替代按课计薪（period.replaces），至少要有一条 mode 为 replace 的期间明细',
            path: '/period/lines');
      }
    } else {
      for (final line in lines) {
        if (line.mode == 'replace') {
          throw RuleError('E_SCHEMA',
              'mode 为 replace 的期间明细需要在 period.replaces 中声明替代哪些课的哪些单节明细',
              path: pointer(line.path, 'mode'));
        }
      }
    }
    return PeriodStage(def, lines, replaces);
  }

  static PeriodStage _parseMonthly(
      Object? raw, Compiler compiler, PeriodDefinition def) {
    final list = asArray(raw, '/monthly', 'monthly');
    final lines = <LineDecl>[];
    final replaces = <ReplaceRule>[];
    for (var i = 0; i < list.length; i++) {
      final path = pointer('/monthly', i);
      final map = asObject(list[i], path, '明细声明');
      final mode = optionalString(map, 'mode', path, '明细声明') ?? 'add';
      if (mode != 'add' && mode != 'replace') {
        throw RuleError('E_SCHEMA', 'mode 只能是 add 或 replace',
            path: pointer(path, 'mode'));
      }
      if (mode == 'replace') {
        if (map['replaces'] == null) {
          throw RuleError(
              'E_SCHEMA', 'mode 为 replace 的明细必须写 replaces（替代哪些课的哪些单节明细）',
              path: path);
        }
        replaces.add(_parseReplace(
            map['replaces'], pointer(path, 'replaces'), compiler));
      } else if (map['replaces'] != null) {
        throw RuleError('E_SCHEMA', '只有 mode 为 replace 的明细才能写 replaces',
            path: pointer(path, 'replaces'));
      }
      lines.add(LineDecl.parse(map, path, compiler,
          period: true,
          extraKeys: const {'mode', 'replaces'},
          monthAlias: true));
    }
    return PeriodStage(def, lines, replaces);
  }

  static ReplaceRule _parseReplace(
      Object? raw, String path, Compiler compiler) {
    final map = asObject(raw, path, '替代声明');
    checkKeys(map, const {'when', 'sessionLineIds'}, path, '替代声明');
    final ids = asArray(map['sessionLineIds'], pointer(path, 'sessionLineIds'),
        'sessionLineIds');
    if (ids.isEmpty || ids.any((e) => e is! String)) {
      throw RuleError('E_SCHEMA', 'sessionLineIds 必须是非空的 lineId 文本列表',
          path: pointer(path, 'sessionLineIds'));
    }
    if (!map.containsKey('when')) {
      throw RuleError('E_SCHEMA', '替代声明必须写 when（对每节课 item 判断是否被替代）',
          path: path);
    }
    final when = compiler.compile(map['when'], pointer(path, 'when'),
        itemKind: 'lessons');
    return ReplaceRule(when, [for (final e in ids) e as String], path);
  }

  static VarScope periodScope(PeriodDefinition def, String scope) {
    final monthly = def.type == 'calendar_month';
    return VarScope('期间阶段', {
      'period.key', 'period.start', 'period.end', 'period.type',
      'period.timezone', //
      'period.events', 'institution.id',
      if (scope == 'institution') 'period.lessons',
      if (scope == 'group') ...{'period.groupLessons', 'group.id'},
      if (monthly) 'month.key',
      if (monthly && scope == 'institution') 'month.lessons',
    }, fieldOwners: const {
      'institution',
      'period'
    });
  }

  static void _validatePeriod(PeriodStage stage, String scope) {
    final varScope = periodScope(stage.definition, scope);
    for (final line in stage.lines) {
      line.validate(varScope);
      if (line.settlement == 'lock_on_period_end' &&
          stage.definition.closeDelayDays == null) {
        throw RuleError('E_SCHEMA',
            '结算方式 lock_on_period_end 必须在 periodDefinition 中声明 closeDelayDays（0～31 天）',
            path: pointer(line.path, 'settlement'));
      }
    }
    for (final rule in stage.replaces) {
      varScope.validate(rule.when.reqs);
    }
  }
}
