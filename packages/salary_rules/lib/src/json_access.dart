import 'errors.dart';
import 'rational.dart';

/// 读取已解析 JSON 结构的小工具；所有错误都带 JSON Pointer 与中文原因。
Map<String, Object?> asObject(Object? raw, String path, String what) {
  if (raw is Map<String, Object?>) return raw;
  throw RuleError('E_SCHEMA', '$what必须是 JSON 对象', path: path);
}

List<Object?> asArray(Object? raw, String path, String what) {
  if (raw is List<Object?>) return raw;
  throw RuleError('E_SCHEMA', '$what必须是 JSON 数组', path: path);
}

void checkKeys(
    Map<String, Object?> map, Set<String> allowed, String path, String what) {
  for (final key in map.keys) {
    if (!allowed.contains(key)) {
      throw RuleError(
          'E_SCHEMA', '$what中有不认识的字段「$key」；允许的字段：${allowed.join('、')}',
          path: pointer(path, key));
    }
  }
}

String requireString(
    Map<String, Object?> map, String key, String path, String what) {
  final value = map[key];
  if (value is String && value.isNotEmpty) return value;
  throw RuleError('E_SCHEMA', '$what缺少文本字段「$key」', path: pointer(path, key));
}

String? optionalString(
    Map<String, Object?> map, String key, String path, String what) {
  final value = map[key];
  if (value == null) return null;
  if (value is String) return value;
  throw RuleError('E_SCHEMA', '$what的「$key」必须是文本', path: pointer(path, key));
}

bool? optionalBool(
    Map<String, Object?> map, String key, String path, String what) {
  final value = map[key];
  if (value == null) return null;
  if (value is bool) return value;
  throw RuleError('E_SCHEMA', '$what的「$key」必须是 true 或 false',
      path: pointer(path, key));
}

Rational? optionalNumber(
    Map<String, Object?> map, String key, String path, String what) {
  final value = map[key];
  if (value == null) return null;
  if (value is Rational) return value;
  if (value is int) return Rational.fromInt(value);
  throw RuleError('E_SCHEMA', '$what的「$key」必须是数字', path: pointer(path, key));
}

/// 也接受 Dart `int`：引擎输出的快照（如计价键的 clock）可以不经 JSON 直接再传回。
int? optionalInt(Map<String, Object?> map, String key, String path, String what,
    {int min = 0, int? max}) {
  final value = map[key];
  if (value == null) return null;
  final asInt =
      value is Rational ? value.toSafeInt() : (value is int ? value : null);
  if (asInt == null || asInt < min || (max != null && asInt > max)) {
    final range = max == null ? '不小于 $min' : '$min～$max';
    throw RuleError('E_SCHEMA', '$what的「$key」必须是$range的整数',
        path: pointer(path, key));
  }
  return asInt;
}

final RegExp identifierPattern = RegExp(r'^[A-Za-z][A-Za-z0-9_]{0,63}$');

String requireIdentifier(
    Map<String, Object?> map, String key, String path, String what) {
  final value = requireString(map, key, path, what);
  if (!identifierPattern.hasMatch(value)) {
    throw RuleError(
        'E_SCHEMA', '$what的「$key」只能由字母开头、包含字母数字和下划线，最长 64 个字符：「$value」',
        path: pointer(path, key));
  }
  return value;
}
