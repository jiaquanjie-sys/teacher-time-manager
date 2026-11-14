import 'dates.dart';
import 'errors.dart';
import 'json_access.dart';
import 'limits.dart';
import 'rational.dart';
import 'values.dart';

const Map<String, String> scalarTypeLabels = {
  'money': '金额',
  'hours': '课时',
  'number': '数值',
  'percent': '百分比',
  'bool': '布尔值',
  'enum': '选项',
  'text': '文本',
  'date': '日期',
};

const Set<String> numericTypes = {'money', 'hours', 'number', 'percent'};

/// 参数声明可用的类型（与 `rule-packs/schema/ttmrule.schema.json` 一致）。
const Set<String> scalarParameterTypes = {
  'money', 'hours', 'number', 'percent', 'bool', 'enum', //
};
const Set<String> parameterTypes = {
  ...scalarParameterTypes, 'grade_columns', 'tiers', //
};

/// 年级表的列与档位字段可用的类型。
const Set<String> columnTypes = {
  'money', 'hours', 'number', 'percent', 'bool', 'enum', 'text', //
};

/// 未声明 `scale` 时各数值类型允许的最多小数位。
const Map<String, int> defaultScales = {
  'money': 2,
  'hours': 4,
  'percent': 4,
  'number': 6,
};

/// 标量取值规格：类型、精度、上下限、选项。
class ScalarSpec {
  const ScalarSpec(this.type, {this.scale, this.min, this.max, this.options});

  final String type;
  final int? scale;
  final Rational? min;
  final Rational? max;
  final List<String>? options;

  static ScalarSpec parse(Map<String, Object?> raw, String path, String what,
      {required Set<String> allowedTypes}) {
    final type = requireString(raw, 'type', path, what);
    if (!allowedTypes.contains(type)) {
      throw RuleError(
          'E_SCHEMA', '$what的类型「$type」不支持；可选：${allowedTypes.join('、')}',
          path: pointer(path, 'type'));
    }
    final isNumeric = numericTypes.contains(type);
    final scale = optionalInt(raw, 'scale', path, what, max: 10);
    var min = optionalNumber(raw, 'min', path, what);
    var max = optionalNumber(raw, 'max', path, what);
    if (!isNumeric && (scale != null || min != null || max != null)) {
      throw RuleError('E_SCHEMA', '$what只有数值类型才能设置 scale、min、max', path: path);
    }
    if (type == 'percent') {
      min ??= Rational.zero;
      max ??= Rational.hundred;
    }
    if (min != null && max != null && min > max) {
      throw RuleError('E_SCHEMA', '$what的 min 不能大于 max', path: path);
    }
    List<String>? options;
    if (type == 'enum') {
      final list =
          asArray(raw['options'], pointer(path, 'options'), '$what的 options');
      options = [];
      for (var i = 0; i < list.length; i++) {
        final o = list[i];
        if (o is! String || o.isEmpty || options.contains(o)) {
          throw RuleError('E_SCHEMA', '$what的选项必须是互不相同的非空文本',
              path: pointer(pointer(path, 'options'), i));
        }
        options.add(o);
      }
      if (options.isEmpty) {
        throw RuleError('E_SCHEMA', '$what至少需要一个选项',
            path: pointer(path, 'options'));
      }
    } else if (raw.containsKey('options')) {
      throw RuleError('E_SCHEMA', '$what只有 enum 类型才能设置 options', path: path);
    }
    return ScalarSpec(type, scale: scale, min: min, max: max, options: options);
  }

  /// 把输入值转换为运行时值；`null` 原样保留（表示未填写）。
  Object? convert(Object? raw, String path, String what) {
    if (raw == null) return null;
    if (numericTypes.contains(type)) {
      if (raw is! Rational) {
        throw RuleError('E_PARAM_TYPE',
            '$what应为${scalarTypeLabels[type]}（数字），实际是${typeNameOf(raw)}',
            path: path);
      }
      final allowedScale = scale ?? defaultScales[type]!;
      final actual = raw.decimalScale;
      if (actual == null || actual > allowedScale) {
        throw RuleError('E_PARAM_PRECISION',
            '$what的值 ${raw.toCanonicalString()} 超过声明精度（最多 $allowedScale 位小数）',
            path: path);
      }
      if (min != null && raw < min!) {
        throw RuleError('E_PARAM_RANGE',
            '$what的值 ${raw.toCanonicalString()} 小于下限 ${min!.toCanonicalString()}',
            path: path);
      }
      if (max != null && raw > max!) {
        throw RuleError('E_PARAM_RANGE',
            '$what的值 ${raw.toCanonicalString()} 大于上限 ${max!.toCanonicalString()}',
            path: path);
      }
      return raw;
    }
    switch (type) {
      case 'bool':
        if (raw is bool) return raw;
      case 'text':
        if (raw is String) return raw;
      case 'enum':
        if (raw is String && options!.contains(raw)) return raw;
        if (raw is String) {
          throw RuleError(
              'E_PARAM_TYPE', '$what的值「$raw」不在选项 ${options!.join('、')} 中',
              path: path);
        }
      case 'date':
        if (raw is String) {
          LocalDate.parse(raw, path, what);
          return raw;
        }
    }
    throw RuleError('E_PARAM_TYPE',
        '$what应为${scalarTypeLabels[type]}，实际是${typeNameOf(raw)}',
        path: path);
  }
}

class ColumnDecl {
  const ColumnDecl(this.key, this.label, this.spec);
  final String key;
  final String label;
  final ScalarSpec spec;
}

class ParamDecl {
  ParamDecl({
    required this.key,
    required this.label,
    required this.type,
    this.spec,
    this.columns = const {},
    this.tierFields,
    this.hasDefault = false,
    this.defaultValue,
  });

  final String key;
  final String label;
  final String type;
  final ScalarSpec? spec;
  final Map<String, ColumnDecl> columns;
  final Map<String, ScalarSpec>? tierFields;
  final bool hasDefault;
  final Object? defaultValue;

  Object? convert(Object? raw, String path, EngineLimits limits) {
    final what = '参数「$key」';
    switch (type) {
      case 'grade_columns':
        return convertGradeTable(raw, path, limits);
      case 'tiers':
        return parseTiers(raw, path, limits, what: what, fields: tierFields);
      default:
        return spec!.convert(raw, path, what);
    }
  }

  GradeTable convertGradeTable(Object? raw, String path, EngineLimits limits) {
    final map = asObject(raw, path, '参数「$key」');
    if (map.length > limits.maxGradeRows) {
      throw RuleError('E_LIMIT_GRADE_ROWS',
          '年级表「$key」有 ${map.length} 行，超过上限 ${limits.maxGradeRows} 行',
          path: path);
    }
    final rows = <String, Map<String, Object?>>{};
    for (final entry in map.entries) {
      final rowPath = pointer(path, entry.key);
      final row = asObject(entry.value, rowPath, '年级「${entry.key}」');
      final converted = <String, Object?>{};
      for (final cell in row.entries) {
        final column = columns[cell.key];
        if (column == null) {
          throw RuleError('E_PARAM_TYPE',
              '年级表「$key」没有声明列「${cell.key}」；已声明：${columns.keys.join('、')}',
              path: pointer(rowPath, cell.key));
        }
        converted[cell.key] = column.spec.convert(cell.value,
            pointer(rowPath, cell.key), '年级「${entry.key}」的「${column.label}」');
      }
      rows[entry.key] = converted;
    }
    return GradeTable(key, rows);
  }

  static ParamDecl parse(Object? raw, String path, EngineLimits limits) {
    const what = '参数声明';
    final map = asObject(raw, path, what);
    checkKeys(
        map,
        const {
          'key', 'label', 'type', 'columns', 'fields', 'default', 'scale',
          'min', //
          'max', 'options', 'description',
        },
        path,
        what);
    final key = requireIdentifier(map, 'key', path, what);
    final label = optionalString(map, 'label', path, what) ?? key;
    final type = requireString(map, 'type', path, what);
    ScalarSpec? spec;
    var columns = const <String, ColumnDecl>{};
    Map<String, ScalarSpec>? tierFields;
    if (type == 'grade_columns') {
      final list =
          asArray(map['columns'], pointer(path, 'columns'), '年级表的 columns');
      columns = _parseColumns(list, pointer(path, 'columns'), columnTypes);
    } else if (type == 'tiers') {
      if (map['fields'] != null) {
        final list =
            asArray(map['fields'], pointer(path, 'fields'), '档位的 fields');
        tierFields = {
          for (final c
              in _parseColumns(list, pointer(path, 'fields'), columnTypes)
                  .values)
            c.key: c.spec,
        };
      }
    } else {
      spec = ScalarSpec.parse(map, path, '参数「$key」',
          allowedTypes: scalarParameterTypes);
    }
    final decl = ParamDecl(
        key: key,
        label: label,
        type: type,
        spec: spec,
        columns: columns,
        tierFields: tierFields);
    if (!map.containsKey('default')) return decl;
    final defaultValue =
        decl.convert(map['default'], pointer(path, 'default'), limits);
    return ParamDecl(
        key: key,
        label: label,
        type: type,
        spec: spec,
        columns: columns,
        tierFields: tierFields,
        hasDefault: true,
        defaultValue: defaultValue);
  }

  static Map<String, ColumnDecl> _parseColumns(
      List<Object?> list, String path, Set<String> allowedTypes) {
    final result = <String, ColumnDecl>{};
    for (var i = 0; i < list.length; i++) {
      final colPath = pointer(path, i);
      final col = asObject(list[i], colPath, '列声明');
      checkKeys(
          col,
          const {'key', 'label', 'type', 'scale', 'min', 'max', 'options'},
          colPath,
          '列声明');
      final key = requireIdentifier(col, 'key', colPath, '列声明');
      if (result.containsKey(key)) {
        throw RuleError('E_SCHEMA', '列「$key」重复声明', path: colPath);
      }
      final label = optionalString(col, 'label', colPath, '列声明') ?? key;
      result[key] = ColumnDecl(
          key,
          label,
          ScalarSpec.parse(col, colPath, '列「$key」',
              allowedTypes: allowedTypes));
    }
    return result;
  }
}

/// 解析档位列表：`from` 按严格递增，给出的 `to` 必须大于本档 `from` 且不超过下一档 `from`。
Tiers parseTiers(Object? raw, String path, EngineLimits limits,
    {String what = '档位', Map<String, ScalarSpec>? fields}) {
  final list = asArray(raw, path, what);
  if (list.length > limits.maxTiers) {
    throw RuleError(
        'E_LIMIT_TIERS', '$what有 ${list.length} 档，超过上限 ${limits.maxTiers} 档',
        path: path);
  }
  final tiers = <Tier>[];
  for (var i = 0; i < list.length; i++) {
    final tierPath = pointer(path, i);
    final map = asObject(list[i], tierPath, '$what的第 ${i + 1} 档');
    final from = map['from'];
    if (from is! Rational) {
      throw RuleError('E_TIER', '$what的第 ${i + 1} 档缺少数字 from', path: tierPath);
    }
    final to = map['to'];
    if (to != null && to is! Rational) {
      throw RuleError('E_TIER', '$what的第 ${i + 1} 档的 to 必须是数字',
          path: pointer(tierPath, 'to'));
    }
    final payload = <String, Object?>{};
    for (final entry in map.entries) {
      if (entry.key == 'from' || entry.key == 'to') continue;
      final fieldPath = pointer(tierPath, entry.key);
      if (fields != null) {
        final spec = fields[entry.key];
        if (spec == null) {
          throw RuleError('E_TIER', '$what没有声明字段「${entry.key}」',
              path: fieldPath);
        }
        payload[entry.key] = spec.convert(
            entry.value, fieldPath, '$what第 ${i + 1} 档的「${entry.key}」');
      } else {
        final v = entry.value;
        if (v is! Rational && v is! String && v is! bool) {
          throw RuleError(
              'E_TIER', '$what第 ${i + 1} 档的「${entry.key}」必须是数字、文本或布尔值',
              path: fieldPath);
        }
        payload[entry.key] = v;
      }
    }
    tiers.add(Tier(i, from, to as Rational?, payload));
  }
  for (var i = 0; i < tiers.length; i++) {
    final t = tiers[i];
    if (t.to != null && t.to! <= t.from) {
      throw RuleError('E_TIER',
          '$what第 ${i + 1} 档的 to ${t.to!.toCanonicalString()} 必须大于 from ${t.from.toCanonicalString()}',
          path: pointer(path, i));
    }
    if (i == 0) continue;
    final prev = tiers[i - 1];
    if (t.from <= prev.from) {
      throw RuleError('E_TIER',
          '$what第 ${i + 1} 档门槛 ${t.from.toCanonicalString()} 必须大于第 $i 档门槛 ${prev.from.toCanonicalString()}（档位按 from 严格递增）',
          path: pointer(path, i));
    }
    if (prev.to != null && prev.to! > t.from) {
      throw RuleError('E_TIER',
          '$what第 $i 档的 to ${prev.to!.toCanonicalString()} 与第 ${i + 1} 档（from ${t.from.toCanonicalString()}）重叠',
          path: pointer(path, i - 1));
    }
  }
  return Tiers(tiers);
}

/// 已按声明校验的参数快照。
class ResolvedParams {
  ResolvedParams(this.values, this.snapshot);

  /// 参数键 → 运行时值；未填写且无默认值的参数不在其中。
  final Map<String, Object?> values;

  /// 可规范化哈希的 JSON 快照。
  final Map<String, Object?> snapshot;

  static ResolvedParams resolve(
      Map<String, ParamDecl> decls, Object? raw, EngineLimits limits) {
    final provided = raw == null
        ? const <String, Object?>{}
        : asObject(raw, '/params', '参数');
    for (final key in provided.keys) {
      if (!decls.containsKey(key)) {
        throw RuleError('E_PARAM_UNKNOWN', '规则包没有声明参数「$key」',
            path: pointer('/params', key));
      }
    }
    final values = <String, Object?>{};
    final snapshot = <String, Object?>{};
    for (final decl in decls.values) {
      if (provided.containsKey(decl.key)) {
        final value = decl.convert(
            provided[decl.key], pointer('/params', decl.key), limits);
        if (value == null) continue;
        values[decl.key] = value;
      } else if (decl.hasDefault && decl.defaultValue != null) {
        values[decl.key] = decl.defaultValue;
      } else {
        continue;
      }
      snapshot[decl.key] = valueToJson(values[decl.key]);
    }
    return ResolvedParams(values, snapshot);
  }
}

class FieldDecl {
  const FieldDecl(this.id, this.key, this.owner, this.label, this.spec);

  /// 稳定字段 ID：`<规则包ID>:<字段key>:<schemaVersion>`（D34）。
  final String id;
  final String key;
  final String owner;
  final String label;
  final ScalarSpec spec;

  static const Set<String> owners = {
    'student',
    'lesson',
    'institution',
    'period'
  };

  static FieldDecl parse(Object? raw, String path, String packageId) {
    const what = '自定义字段声明';
    final map = asObject(raw, path, what);
    checkKeys(
        map,
        const {
          'key', 'owner', 'type', 'label', 'schemaVersion', 'options',
          'scale', //
          'min', 'max', 'aliases', 'description',
        },
        path,
        what);
    final key = requireIdentifier(map, 'key', path, what);
    final owner = requireString(map, 'owner', path, what);
    if (!owners.contains(owner)) {
      throw RuleError('E_SCHEMA', '字段「$key」的 owner 必须是 ${owners.join('、')} 之一',
          path: pointer(path, 'owner'));
    }
    final version = optionalInt(map, 'schemaVersion', path, what, min: 1) ?? 1;
    final label = optionalString(map, 'label', path, what) ?? key;
    final spec = ScalarSpec.parse(map, path, '字段「$key」',
        allowedTypes: scalarTypeLabels.keys.toSet());
    return FieldDecl('$packageId:$key:$version', key, owner, label, spec);
  }
}
