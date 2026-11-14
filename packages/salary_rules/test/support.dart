import 'package:salary_rules/salary_rules.dart';
import 'package:test/test.dart';

const String samplesDir = '../../rule-packs/samples';

/// 用例文件格式（与 Node 端共用）：
/// `{"package": "<文件名>", "params": {...}, "cases": [{"name", "op", "params"?, "input",
///  "options"?, "expect"? | "expectError"?}]}`。
/// `expect` 是结果 JSON 的子集：对象只比对写出的键，数组逐项比对且长度相同，
/// 标量按规范化 JSON 文本比较（金额写成 "720.00" 这样的字符串）。
///
/// 返回成功用例的结果，供调用方核对 `golden-hashes.json`。
Map<String, Object?>? runCase(
    String packageText, Map<String, Object?> suite, Map<String, Object?> c) {
  final request = {
    'op': c['op'],
    'package': packageText,
    'params': c['params'] ?? suite['params'],
    'input': c['input'],
    if (c['options'] != null) 'options': c['options'],
  };
  final response = parseJson(handleJsonRequest(canonicalJson(request)))
      as Map<String, Object?>;
  final expectError = c['expectError'];
  if (expectError != null) {
    expect(response['ok'], isFalse,
        reason: '预期报错 $expectError，实际成功：${canonicalJson(response['result'])}');
    final error = response['error'] as Map<String, Object?>;
    expect(error['code'], expectError, reason: error['aiText'] as String?);
    final pathPrefix = c['expectErrorPath'];
    if (pathPrefix != null) {
      expect(error['path'], startsWith(pathPrefix as String),
          reason: error['aiText'] as String?);
    }
    return null;
  }
  expect(response['ok'], isTrue, reason: canonicalJson(response['error']));
  final mismatches = <String>[];
  matchSubset(c['expect'], response['result'], r'$', mismatches);
  expect(mismatches, isEmpty, reason: mismatches.join('\n'));
  return response['result'] as Map<String, Object?>;
}

void matchSubset(
    Object? expected, Object? actual, String at, List<String> out) {
  if (expected is Map) {
    if (actual is! Map) {
      out.add('$at: 预期对象，实际 ${canonicalJson(actual)}');
      return;
    }
    for (final key in expected.keys) {
      if (!actual.containsKey(key)) {
        out.add('$at.$key: 缺少该字段');
        continue;
      }
      matchSubset(expected[key], actual[key], '$at.$key', out);
    }
    return;
  }
  if (expected is List) {
    if (actual is! List || actual.length != expected.length) {
      out.add('$at: 预期 ${canonicalJson(expected)}，实际 ${canonicalJson(actual)}');
      return;
    }
    for (var i = 0; i < expected.length; i++) {
      matchSubset(expected[i], actual[i], '$at[$i]', out);
    }
    return;
  }
  if (canonicalJson(expected) != canonicalJson(actual)) {
    out.add('$at: 预期 ${canonicalJson(expected)}，实际 ${canonicalJson(actual)}');
  }
}
