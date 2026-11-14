import 'package:salary_rules/salary_rules.dart';

/// 规则包 `parameters` 中一个标量、年级表的一列或档位的一个字段（方案第六节第三部分）。
class RuleParamField {
  const RuleParamField({
    required this.key,
    required this.label,
    required this.type,
    this.min,
    this.max,
    this.scale,
    this.options = const [],
    this.description = '',
  });

  final String key;
  final String label;

  /// money / hours / number / percent / bool / enum / text。
  final String type;
  final Rational? min;
  final Rational? max;
  final int? scale;
  final List<String> options;
  final String description;

  bool get numeric => const {'money', 'hours', 'number', 'percent'}.contains(type);

  String get unit => switch (type) {
        'money' => '元',
        'hours' => '小时',
        'percent' => '%',
        _ => '',
      };

  static RuleParamField parse(Map raw) => RuleParamField(
        key: raw['key'] as String,
        label: raw['label'] as String? ?? raw['key'] as String,
        type: raw['type'] as String,
        min: raw['min'] is Rational
            ? raw['min'] as Rational
            : (raw['type'] == 'percent' ? Rational.zero : null),
        max: raw['max'] is Rational
            ? raw['max'] as Rational
            : (raw['type'] == 'percent' ? Rational.hundred : null),
        scale: raw['scale'] is Rational ? (raw['scale'] as Rational).toSafeInt() : null,
        options: [for (final o in (raw['options'] as List? ?? const [])) o as String],
        description: raw['description'] as String? ?? '',
      );

  /// 表单文本 → 参数值；空文本为 null（未填写）。格式错误抛 [FormatException]。
  Object? fromText(String text) {
    final t = text.trim();
    if (t.isEmpty) return null;
    if (numeric) {
      final r = Rational.tryParseDecimal(t);
      if (r == null) throw FormatException('「$label」应填写数字（不能用科学计数法）');
      return r;
    }
    return t;
  }

  static String textOf(Object? value) => switch (value) {
        null => '',
        Rational r => r.toCanonicalString(),
        _ => '$value',
      };
}

/// 一项参数声明。
class RuleParamDecl {
  const RuleParamDecl({
    required this.field,
    this.columns = const [],
    this.tierFields = const [],
    this.defaultValue,
    this.hasDefault = false,
  });

  /// 标量本身；年级表、档位只用其中的 key、label、type、description。
  final RuleParamField field;
  final List<RuleParamField> columns;
  final List<RuleParamField> tierFields;
  final Object? defaultValue;
  final bool hasDefault;

  String get key => field.key;
  String get label => field.label;
  String get type => field.type;
}

/// 解析规则包文本中的参数声明（只读声明本身，取值校验交给引擎）。
List<RuleParamDecl> ruleParamDecls(String packageText) {
  final pkg = parseJson(packageText) as Map;
  final decls = <RuleParamDecl>[];
  for (final raw in (pkg['parameters'] as List? ?? const [])) {
    final map = raw as Map;
    final type = map['type'] as String;
    final field = type == 'grade_columns' || type == 'tiers'
        ? RuleParamField(
            key: map['key'] as String,
            label: map['label'] as String? ?? map['key'] as String,
            type: type,
            description: map['description'] as String? ?? '')
        : RuleParamField.parse(map);
    var tierFields = [
      for (final f in (map['fields'] as List? ?? const [])) RuleParamField.parse(f as Map)
    ];
    if (type == 'tiers' && tierFields.isEmpty && map['default'] is List) {
      // 未声明字段的档位：按默认档位里出现的字段生成数字输入。
      final keys = <String>{
        for (final t in map['default'] as List)
          for (final k in (t as Map).keys)
            if (k != 'from' && k != 'to') k as String
      };
      tierFields = [
        for (final k in keys) RuleParamField(key: k, label: k, type: 'number')
      ];
    }
    decls.add(RuleParamDecl(
      field: field,
      columns: [
        for (final c in (map['columns'] as List? ?? const [])) RuleParamField.parse(c as Map)
      ],
      tierFields: tierFields,
      defaultValue: map['default'],
      hasDefault: map.containsKey('default'),
    ));
  }
  return decls;
}

/// 修订保存的参数快照（规范 JSON）→ 参数值（数字为精确十进制）。
Map<String, Object?> ruleParamsFromSnapshot(String? snapshot) {
  if (snapshot == null || snapshot.trim().isEmpty) return {};
  final decoded = parseJson(snapshot);
  return decoded is Map ? decoded.cast<String, Object?>() : {};
}

/// 表单初值：已有参数优先，缺的项用目录默认值预填（D51）。
Map<String, Object?> ruleParamsWithDefaults(
    List<RuleParamDecl> decls, Map<String, Object?> current) {
  return {
    for (final d in decls)
      if (current.containsKey(d.key))
        d.key: current[d.key]
      else if (d.hasDefault)
        d.key: d.defaultValue,
  };
}

/// 只保留规则包声明过的参数（升级到新版本时，旧版本里被删除的参数不再提交）。
Map<String, Object?> ruleParamsForDecls(
        List<RuleParamDecl> decls, Map<String, Object?> params) =>
    {
      for (final d in decls)
        if (params.containsKey(d.key)) d.key: params[d.key]
    };

/// 每个参数被哪些计算阶段读取：session（单节课）、obligation（延迟权益）、period（期间）。
/// 只分析规则包结构，不依赖账号数据；`explain` 只用于说明，不计入。
Map<String, Set<String>> ruleParamStages(String packageText) {
  final pkg = parseJson(packageText) as Map;
  final declared = {
    for (final raw in (pkg['parameters'] as List? ?? const [])) (raw as Map)['key'] as String
  };
  final definitions = (pkg['definitions'] as Map?) ?? const {};
  final usage = <String, Set<String>>{};
  final defUsage = <String, Set<String>>{};

  Set<String> walk(Object? node, Set<String> visiting) {
    final found = <String>{};
    if (node is List) {
      for (final n in node) {
        found.addAll(walk(n, visiting));
      }
    } else if (node is Map) {
      for (final entry in node.entries) {
        final k = entry.key;
        final v = entry.value;
        if (k == 'param' && v is String) found.add(v);
        if (k == 'ref' && v is String) {
          if (defUsage.containsKey(v)) {
            found.addAll(defUsage[v]!);
          } else if (!visiting.contains(v)) {
            final inner = walk(definitions[v], {...visiting, v});
            defUsage[v] = inner;
            found.addAll(inner);
          }
        }
        if (k == 'lookup' && v is List && v.isNotEmpty && v.first is String) {
          found.add(v.first as String);
        }
        found.addAll(walk(v, visiting));
      }
    } else if (node is String && declared.contains(node)) {
      // 档位等积木可直接写参数名。
      found.add(node);
    }
    return found;
  }

  void mark(Object? node, String stage) {
    for (final k in walk(node, {})) {
      if (declared.contains(k)) usage.putIfAbsent(k, () => {}).add(stage);
    }
  }

  mark(pkg['session'], 'session');
  mark(pkg['conversionReward'], 'obligation');
  mark(pkg['obligations'], 'obligation');
  mark(pkg['monthly'], 'period');
  mark(pkg['period'], 'period');
  mark(pkg['periodDefinition'], 'period');
  return usage;
}

/// 改动的参数是否只影响期间阶段（此时「从今天起」禁用，第十二节第 7 条）。
bool ruleChangeOnlyAffectsPeriod(String packageText, Map<String, Object?> before,
    Map<String, Object?> after) {
  final stages = ruleParamStages(packageText);
  final changed = {
    for (final k in {...before.keys, ...after.keys})
      if (canonicalJson(before[k]) != canonicalJson(after[k])) k
  };
  if (changed.isEmpty) return false;
  return changed.every((k) {
    final s = stages[k];
    return s != null && s.isNotEmpty && s.every((x) => x == 'period');
  });
}
