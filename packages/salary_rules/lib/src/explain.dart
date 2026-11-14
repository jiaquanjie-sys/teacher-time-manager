import 'calculator.dart';
import 'compiler.dart';
import 'errors.dart';
import 'json_access.dart';
import 'limits.dart';
import 'package.dart';
import 'params.dart';
import 'rational.dart';
import 'values.dart';

/// 规则说明模板：规则包顶层可选的 `explain`，只用于向老师展示规则，不参与计薪，
/// 也不计入金额算法摘要。每项为：
/// `{"text": "…{参数键}…", "when"?: 只读参数的条件, "forEach"?: 档位或年级表参数, "empty"?: 没有任何行时的文字}`。
/// `forEach` 时 `text` 对每一行重复：年级表可用 `{key}`、`{label}` 与各列，档位可用 `{from}`、`{to}` 与各字段。
const int maxExplainItems = 100;
const int maxExplainTextLength = 500;
const VarScope explainScope = VarScope('规则说明（explain）的条件', {});

final RegExp _placeholder = RegExp(r'\{([A-Za-z][A-Za-z0-9_]*)\}');

class ExplainItem {
  ExplainItem(this.path, this.text, this.when, this.forEach, this.empty);

  final String path;
  final String text;
  final CompiledExpr? when;
  final String? forEach;
  final String? empty;

  static List<ExplainItem> parseAll(Object? raw, Compiler compiler,
      Map<String, ParamDecl> parameters) {
    if (raw == null) return const [];
    final list = asArray(raw, '/explain', 'explain');
    if (list.length > maxExplainItems) {
      throw RuleError('E_SCHEMA', 'explain 最多 $maxExplainItems 条', path: '/explain');
    }
    return [
      for (var i = 0; i < list.length; i++)
        _parse(asObject(list[i], pointer('/explain', i), '规则说明'),
            pointer('/explain', i), compiler, parameters),
    ];
  }

  static ExplainItem _parse(Map<String, Object?> map, String path,
      Compiler compiler, Map<String, ParamDecl> parameters) {
    checkKeys(map, const {'text', 'when', 'forEach', 'empty'}, path, '规则说明');
    final text = requireString(map, 'text', path, '规则说明');
    final forEach = optionalString(map, 'forEach', path, '规则说明');
    final empty = optionalString(map, 'empty', path, '规则说明');
    var rowNames = const <String>{};
    if (forEach != null) {
      final decl = parameters[forEach];
      if (decl == null || (decl.type != 'tiers' && decl.type != 'grade_columns')) {
        throw RuleError('E_SCHEMA', 'forEach 必须是档位（tiers）或年级表（grade_columns）参数的键：「$forEach」',
            path: pointer(path, 'forEach'));
      }
      rowNames = decl.type == 'grade_columns'
          ? {'key', 'label', ...decl.columns.keys}
          : {'from', 'to', ...?decl.tierFields?.keys};
    } else if (empty != null) {
      throw RuleError('E_SCHEMA', 'empty 只能和 forEach 一起使用', path: pointer(path, 'empty'));
    }
    _checkText(text, pointer(path, 'text'), parameters, rowNames);
    if (empty != null) _checkText(empty, pointer(path, 'empty'), parameters, const {});
    CompiledExpr? when;
    if (map['when'] != null) {
      when = compiler.compile(map['when'], pointer(path, 'when'));
      explainScope.validate(when.reqs);
    }
    return ExplainItem(path, text, when, forEach, empty);
  }

  static void _checkText(String text, String path, Map<String, ParamDecl> parameters,
      Set<String> rowNames) {
    if (text.length > maxExplainTextLength) {
      throw RuleError('E_SCHEMA', '规则说明每条最多 $maxExplainTextLength 个字符', path: path);
    }
    if (text.replaceAll(_placeholder, '').contains(RegExp(r'[{}]'))) {
      throw RuleError('E_SCHEMA', '规则说明中的花括号只能用来写占位符，例如 {monthlyQuota}', path: path);
    }
    for (final m in _placeholder.allMatches(text)) {
      final name = m.group(1)!;
      if (rowNames.contains(name)) continue;
      final decl = parameters[name];
      if (decl == null) {
        throw RuleError('E_UNKNOWN_PARAM', '规则说明中的占位符 {$name} 不是参数键${rowNames.isEmpty ? '' : '，也不是本行可用的 ${rowNames.join('、')}'}',
            path: path);
      }
      if (decl.type == 'tiers' || decl.type == 'grade_columns') {
        throw RuleError('E_SCHEMA', '档位或年级表参数 {$name} 不能直接写进文字，请用 forEach 逐行列出', path: path);
      }
    }
  }
}

/// 按老师当前的参数生成中文规则说明（JSON 操作 `explain`）。结果只由规则包、参数和
/// 可选的年级顺序与名称决定。规则包没有 `explain` 时，逐项列出参数取值（`source: generated`）。
///
/// [input] 可选：`{"grades": [{"key", "label"}]}`，按机构的年级顺序与名称展示年级表；
/// 未列出的年级按代号排序排在后面，名称为代号。
Map<String, Object?> explainPackage(RulePackage package,
    {Object? params, Object? input, EngineLimits limits = const EngineLimits()}) {
  final engine = SalaryRuleEngine(package, params: params, limits: limits);
  final order = <String>[];
  final labels = <String, String>{};
  if (input != null) {
    final map = asObject(input, '/input', '规则说明请求');
    checkKeys(map, const {'grades'}, '/input', '规则说明请求');
    if (map['grades'] != null) {
      final list = asArray(map['grades'], '/input/grades', 'grades');
      for (var i = 0; i < list.length; i++) {
        final g = asObject(list[i], pointer('/input/grades', i), '年级');
        checkKeys(g, const {'key', 'label'}, pointer('/input/grades', i), '年级');
        final key = requireString(g, 'key', pointer('/input/grades', i), '年级');
        if (labels.containsKey(key)) continue;
        order.add(key);
        labels[key] = optionalString(g, 'label', pointer('/input/grades', i), '年级') ?? key;
      }
    }
  }
  final values = engine.params.values;
  String scalar(String key) => _format(values[key]);

  List<MapEntry<String, Map<String, Object?>>> gradeRows(GradeTable table) {
    final keys = table.rows.keys.toList();
    final known = [for (final k in order) if (table.rows.containsKey(k)) k];
    final rest = keys.where((k) => !labels.containsKey(k)).toList()..sort();
    return [for (final k in [...known, ...rest]) MapEntry(k, table.rows[k]!)];
  }

  String fill(String text, Map<String, String> row) => text.replaceAllMapped(
      _placeholder, (m) => row[m.group(1)!] ?? scalar(m.group(1)!));

  final lines = <String>[];
  for (final item in package.explain) {
    final when = item.when;
    if (when != null &&
        !when.expr.boolean(engine.newContext(const {}), '规则说明的条件')) {
      continue;
    }
    final each = item.forEach;
    if (each == null) {
      lines.add(fill(item.text, const {}));
      continue;
    }
    final decl = package.parameters[each]!;
    final value = values[each];
    final rows = <Map<String, String>>[];
    if (value is GradeTable) {
      for (final e in gradeRows(value)) {
        rows.add({
          'key': e.key,
          'label': labels[e.key] ?? e.key,
          for (final c in decl.columns.values) c.key: _format(e.value[c.key]),
        });
      }
    } else if (value is Tiers) {
      for (final t in value.tiers) {
        rows.add({
          'from': t.from.toCanonicalString(),
          'to': t.to == null ? '不封顶' : t.to!.toCanonicalString(),
          for (final f in decl.tierFields?.keys ?? const <String>[])
            f: _format(t.fields[f]),
        });
      }
    }
    if (rows.isEmpty) {
      if (item.empty != null) lines.add(fill(item.empty!, const {}));
      continue;
    }
    for (final row in rows) {
      lines.add(fill(item.text, row));
    }
  }
  final generated = package.explain.isEmpty;
  if (generated) lines.addAll(_generated(package, values, gradeRows));
  return {
    'package': {'id': package.id, 'version': package.version, 'name': package.name},
    'source': generated ? 'generated' : 'package',
    'lines': lines,
    'text': lines.join('\n'),
    'parameters': [
      for (final p in package.parameters.values)
        {'key': p.key, 'label': p.label, 'type': p.type, 'value': valueToJson(values[p.key])},
    ],
  };
}

List<String> _generated(
    RulePackage package,
    Map<String, Object?> values,
    List<MapEntry<String, Map<String, Object?>>> Function(GradeTable) gradeRows) {
  final lines = <String>['规则包「${package.name}」（${package.version}）当前参数：'];
  for (final p in package.parameters.values) {
    final v = values[p.key];
    if (v is GradeTable) {
      final rows = gradeRows(v);
      lines.add('${p.label}：${rows.isEmpty ? '没有填写任何年级' : ''}');
      for (final e in rows) {
        lines.add('  ${e.key}：${[
          for (final c in p.columns.values)
            '${c.label} ${_format(e.value[c.key])}',
        ].join('，')}');
      }
    } else if (v is Tiers) {
      lines.add('${p.label}：${v.tiers.isEmpty ? '没有任何档' : ''}');
      for (final t in v.tiers) {
        lines.add('  从 ${t.from.toCanonicalString()}${t.to == null ? '' : ' 到 ${t.to!.toCanonicalString()}'}：${[
          for (final f in t.fields.entries)
            '${f.key} ${_format(f.value)}',
        ].join('，')}');
      }
    } else {
      lines.add('${p.label}：${_format(v)}');
    }
  }
  return lines;
}

String _format(Object? value) {
  if (value == null) return '未填写';
  if (value is bool) return value ? '是' : '否';
  if (value is Rational) return value.toCanonicalString();
  if (value is String) return value;
  return typeNameOf(value);
}
