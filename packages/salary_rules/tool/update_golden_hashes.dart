import 'dart:io';

import 'package:salary_rules/salary_rules.dart';

const String samplesDir = '../../rule-packs/samples';

/// 重新生成 `rule-packs/samples/golden-hashes.json`。
///
/// 只有在有意修改引擎版本、哈希定义或样例后才运行：
/// `dart run tool/update_golden_hashes.dart`（在 packages/salary_rules 下）。
void main() {
  final golden = <String, Object?>{
    'engine': engineId,
    'cases': collectHashes(),
  };
  File('$samplesDir/golden-hashes.json')
      .writeAsStringSync('${prettyJson(golden)}\n');
  stdout.writeln('已写入 ${(golden['cases'] as Map).length} 条哈希');
}

Map<String, Object?> collectHashes() {
  final result = <String, Object?>{};
  final files = Directory(samplesDir)
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.cases.json'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  for (final file in files) {
    final name = file.uri.pathSegments.last;
    final suite = parseJson(file.readAsStringSync()) as Map<String, Object?>;
    final text = File('$samplesDir/${suite['package']}').readAsStringSync();
    for (final c
        in (suite['cases'] as List<Object?>).cast<Map<String, Object?>>()) {
      final response = parseJson(handleJsonRequest(canonicalJson({
        'op': c['op'],
        'package': text,
        'params': c['params'] ?? suite['params'],
        'input': c['input'],
        if (c['options'] != null) 'options': c['options'],
      }))) as Map<String, Object?>;
      final output = response['result'];
      if (output is Map<String, Object?> && output['calculationHash'] != null) {
        result['$name#${c['name']}'] = {
          'calculationHash': output['calculationHash'],
          'outputHash': output['outputHash'],
        };
      }
    }
  }
  return result;
}

String prettyJson(Map<String, Object?> value) {
  final cases = value['cases'] as Map<String, Object?>;
  final keys = cases.keys.toList()..sort();
  final lines = [
    for (final k in keys) '    ${canonicalJson(k)}: ${canonicalJson(cases[k])}',
  ];
  return '{\n  "engine": ${canonicalJson(value['engine'])},\n  "cases": {\n${lines.join(',\n')}\n  }\n}';
}
