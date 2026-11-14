import 'package:salary_rules/salary_rules.dart';

/// 测试用的 JSON Schema（2020-12）最小校验器，只支持 `rule-packs/schema/ttmrule.schema.json`
/// 用到的关键字。值为引擎解析器的结果（数字是 [Rational]）。
class SchemaValidator {
  SchemaValidator(this.root);

  final Map<String, Object?> root;

  static const Set<String> supported = {
    r'$schema',
    r'$id',
    r'$ref',
    r'$defs',
    'title',
    'description',
    'type',
    'const',
    'enum',
    'pattern',
    'minLength',
    'maxLength',
    'minimum',
    'maximum',
    'minItems',
    'maxItems',
    'items',
    'contains',
    'properties',
    'required',
    'additionalProperties',
    'propertyNames',
    'minProperties',
    'maxProperties',
    'anyOf',
    'oneOf',
    'allOf',
    'not',
    'if',
    'then',
    'else',
  };

  /// 返回所有不符合之处（空表示通过）。
  List<String> validate(Object? value) {
    final errors = <String>[];
    _check(root, value, '', errors);
    return errors;
  }

  bool _ok(Object? schema, Object? value) {
    final errors = <String>[];
    _check(schema, value, '', errors);
    return errors.isEmpty;
  }

  Map<String, Object?> _resolve(String ref) {
    if (!ref.startsWith(r'#/$defs/'))
      throw ArgumentError('unsupported \$ref $ref');
    final defs = root[r'$defs'] as Map<String, Object?>;
    return defs[ref.substring(8)] as Map<String, Object?>;
  }

  bool _isType(String type, Object? v) => switch (type) {
        'object' => v is Map,
        'array' => v is List,
        'string' => v is String,
        'boolean' => v is bool,
        'number' => v is Rational,
        'integer' => v is Rational && v.isInteger,
        'null' => v == null,
        _ => throw ArgumentError('unsupported type $type'),
      };

  void _check(Object? raw, Object? v, String at, List<String> out) {
    if (raw is bool) {
      if (!raw) out.add('$at: 不允许出现');
      return;
    }
    final s = raw as Map<String, Object?>;
    for (final key in s.keys) {
      if (!supported.contains(key))
        throw ArgumentError('unsupported keyword $key');
    }
    if (s.containsKey(r'$ref'))
      _check(_resolve(s[r'$ref'] as String), v, at, out);
    final type = s['type'];
    if (type != null) {
      final types = type is List ? type.cast<String>() : [type as String];
      if (!types.any((t) => _isType(t, v))) {
        out.add('$at: 类型应为 ${types.join('/')}');
        return;
      }
    }
    if (s.containsKey('const') &&
        canonicalJson(s['const']) != canonicalJson(v)) {
      out.add('$at: 应为 ${canonicalJson(s['const'])}');
    }
    final options = s['enum'];
    if (options is List &&
        !options.any((o) => canonicalJson(o) == canonicalJson(v))) {
      out.add('$at: ${canonicalJson(v)} 不在 ${canonicalJson(options)} 中');
    }
    if (v is String) {
      final pattern = s['pattern'];
      if (pattern is String && !RegExp(pattern).hasMatch(v)) {
        out.add('$at: 「$v」不符合 $pattern');
      }
      final min = s['minLength'] as Rational?;
      final max = s['maxLength'] as Rational?;
      if (min != null && v.runes.length < min.toSafeInt()!) out.add('$at: 太短');
      if (max != null && v.runes.length > max.toSafeInt()!) out.add('$at: 太长');
    }
    if (v is Rational) {
      final min = s['minimum'] as Rational?;
      final max = s['maximum'] as Rational?;
      if (min != null && v < min) out.add('$at: 小于 $min');
      if (max != null && v > max) out.add('$at: 大于 $max');
    }
    if (v is List) {
      final min = s['minItems'] as Rational?;
      final max = s['maxItems'] as Rational?;
      if (min != null && v.length < min.toSafeInt()!) out.add('$at: 项数太少');
      if (max != null && v.length > max.toSafeInt()!) out.add('$at: 项数太多');
      if (s.containsKey('items')) {
        for (var i = 0; i < v.length; i++) {
          _check(s['items'], v[i], '$at/$i', out);
        }
      }
      if (s.containsKey('contains') && !v.any((x) => _ok(s['contains'], x))) {
        out.add('$at: 没有一项符合 contains');
      }
    }
    if (v is Map<String, Object?>) {
      final min = s['minProperties'] as Rational?;
      final max = s['maxProperties'] as Rational?;
      if (min != null && v.length < min.toSafeInt()!) out.add('$at: 键太少');
      if (max != null && v.length > max.toSafeInt()!) out.add('$at: 键太多');
      for (final r in (s['required'] as List<Object?>?) ?? const []) {
        if (!v.containsKey(r)) out.add('$at: 缺少 $r');
      }
      final props = (s['properties'] as Map<String, Object?>?) ?? const {};
      for (final e in v.entries) {
        if (s.containsKey('propertyNames')) {
          _check(s['propertyNames'], e.key, '$at/${e.key}（键名）', out);
        }
        if (props.containsKey(e.key)) {
          _check(props[e.key], e.value, '$at/${e.key}', out);
        } else if (s.containsKey('additionalProperties')) {
          _check(s['additionalProperties'], e.value, '$at/${e.key}', out);
        }
      }
    }
    final anyOf = s['anyOf'] as List<Object?>?;
    if (anyOf != null && !anyOf.any((x) => _ok(x, v))) {
      out.add('$at: 不符合 anyOf 中的任何一种');
    }
    final oneOf = s['oneOf'] as List<Object?>?;
    if (oneOf != null && oneOf.where((x) => _ok(x, v)).length != 1) {
      out.add('$at: 必须恰好符合 oneOf 中的一种');
    }
    for (final x in (s['allOf'] as List<Object?>?) ?? const []) {
      _check(x, v, at, out);
    }
    if (s.containsKey('not') && _ok(s['not'], v)) out.add('$at: 不应符合 not');
    if (s.containsKey('if')) {
      final branch = _ok(s['if'], v) ? s['then'] : s['else'];
      if (branch != null) _check(branch, v, at, out);
    }
  }
}
