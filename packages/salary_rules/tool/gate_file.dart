import 'dart:io';

import 'package:salary_rules/salary_rules.dart';

/// 按官方模式（后台渠道）对规则包文件跑四道把关并打印问题：
/// `dart run tool/gate_file.dart <规则包文件>...`
void main(List<String> args) {
  var failed = false;
  for (final path in args) {
    final report = runGates(File(path).readAsStringSync(),
        {'mode': 'official', 'channel': 'admin'});
    final accepted = report['accepted'] == true;
    failed |= !accepted;
    stdout.writeln('${accepted ? '通过' : '未通过'}  $path');
    for (final g in report['gates'] as List<Object?>) {
      final gate = g as Map<String, Object?>;
      stdout.writeln('  ${gate['title']}：${gate['status']}');
    }
    if (!accepted) stdout.writeln(report['aiText']);
  }
  if (failed) exitCode = 1;
}
