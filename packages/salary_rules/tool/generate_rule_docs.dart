import 'dart:io';

import 'rule_docs.dart';

/// 重写官方规则文档中的生成区，并同步软件内的文档副本：
/// `dart run tool/generate_rule_docs.dart`（在 packages/salary_rules 下运行）。
void main() {
  const repoRoot = '../..';
  final files = expectedDocFiles(repoRoot);
  for (final e in files.entries) {
    final file = File('$repoRoot/${e.key}');
    final old = file.existsSync() ? file.readAsStringSync() : null;
    if (old == e.value) continue;
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(e.value);
    stdout.writeln('已更新 ${e.key}');
  }
  final assetDir = Directory('$repoRoot/$assetDocsDir');
  for (final f in assetDir.listSync().whereType<File>()) {
    final rel = '$assetDocsDir/${f.uri.pathSegments.last}';
    if (!files.containsKey(rel)) {
      f.deleteSync();
      stdout.writeln('已删除 $rel');
    }
  }
}
