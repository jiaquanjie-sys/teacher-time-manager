import 'dart:io';

import 'package:test/test.dart';

import '../tool/rule_docs.dart';

/// 官方规则文档（docs/salary-rules/）的生成区与软件内副本必须与引擎当前状态一致。
/// 失败时在 packages/salary_rules 下运行 `dart run tool/generate_rule_docs.dart`。
void main() {
  const repoRoot = '../..';
  const hint = '文档已过期：请在 packages/salary_rules 下运行 dart run tool/generate_rule_docs.dart';

  final expected = expectedDocFiles(repoRoot);

  test('the versioned docs and the in-app copy are listed', () {
    for (final name in ['guide.md', 'schema.md', 'prompt-template.md']) {
      expect(expected.keys, contains('$docsVersionDir/$name'));
      expect(expected.keys, contains('$assetDocsDir/$name'));
    }
  });

  for (final entry in expected.entries) {
    test('${entry.key} is up to date', () {
      final file = File('$repoRoot/${entry.key}');
      expect(file.existsSync(), isTrue, reason: hint);
      expect(file.readAsStringSync().replaceAll('\r\n', '\n'), entry.value,
          reason: hint);
    });
  }

  test('the in-app copy has no extra files', () {
    final names = Directory('$repoRoot/$assetDocsDir')
        .listSync()
        .whereType<File>()
        .map((f) => '$assetDocsDir/${f.uri.pathSegments.last}')
        .toSet();
    expect(names, expected.keys.where((k) => k.startsWith(assetDocsDir)).toSet(),
        reason: hint);
  });

  test('every engine error code is documented', () {
    final guide = expected['$docsVersionDir/guide.md']!;
    for (final code in engineErrorCodes(repoRoot)) {
      expect(guide, contains('`$code`'), reason: code);
    }
  });

  test('the prompt template carries both prompts and their placeholders', () {
    final template = expected['$docsVersionDir/prompt-template.md']!;
    final main = RegExp(r'```text prompt-main\n([\s\S]*?)\n```').firstMatch(template);
    final fix = RegExp(r'```text prompt-fix\n([\s\S]*?)\n```').firstMatch(template);
    expect(main, isNotNull);
    expect(fix, isNotNull);
    for (final p in ['{{DOCS}}', '{{MACHINE}}', '{{RULES}}']) {
      expect(main!.group(1), contains(p));
    }
    expect(fix!.group(1), contains('{{PROBLEMS}}'));
  });
}
