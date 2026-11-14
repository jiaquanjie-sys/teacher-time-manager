import 'dart:io';

import 'package:salary_rules/salary_rules.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 跑 `rule-packs/samples/` 中的全部共享样例：规则包自带的 `tests`，以及
/// `*.cases.json` 中经由 JSON 入口执行的用例（任务 04 的 Node 测试读取同一批文件）。
void main() {
  final dir = Directory(samplesDir);
  final packages = dir
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.ttmrule'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  final caseFiles = dir
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.cases.json'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));

  test('samples directory is populated', () {
    expect(packages, isNotEmpty);
    expect(caseFiles, isNotEmpty);
  });

  for (final file in packages) {
    final name = file.uri.pathSegments.last;
    group(name, () {
      final package = RulePackage.load(file.readAsStringSync());
      for (final result in runPackageTests(package)) {
        test('内置测试：${result.name}', () {
          expect(result.passed, isTrue, reason: result.message);
        });
      }
    });
  }

  final golden =
      parseJson(File('$samplesDir/golden-hashes.json').readAsStringSync())
          as Map<String, Object?>;
  final goldenCases = golden['cases'] as Map<String, Object?>;
  final seen = <String>{};

  for (final file in caseFiles) {
    final name = file.uri.pathSegments.last;
    final suite = parseJson(file.readAsStringSync()) as Map<String, Object?>;
    final packageText =
        File('$samplesDir/${suite['package']}').readAsStringSync();
    group(name, () {
      for (final raw in suite['cases'] as List<Object?>) {
        final c = raw as Map<String, Object?>;
        test(c['name'] as String, () {
          final result = runCase(packageText, suite, c);
          if (result == null || result['calculationHash'] == null) return;
          final key = '$name#${c['name']}';
          seen.add(key);
          final expected = goldenCases[key] as Map<String, Object?>?;
          expect(expected, isNotNull, reason: '$key 没有登记在 golden-hashes.json');
          expect(result['calculationHash'], expected!['calculationHash'],
              reason: key);
          expect(result['outputHash'], expected['outputHash'], reason: key);
        });
      }
    });
  }

  test('golden hashes belong to this engine version and have no stale entries',
      () {
    expect(golden['engine'], engineId);
    expect(goldenCases.keys.toSet().difference(seen), isEmpty);
  });
}
