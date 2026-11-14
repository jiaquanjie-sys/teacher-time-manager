import 'dart:convert';
import 'dart:io';

import 'package:salary_rules/salary_rules.dart';

/// 用 Dart VM 执行一批 JSON 请求，供服务端对照 JS 产物（任务 04）。
///
/// `dart run tool/dump_responses.dart <请求文件> <响应文件>`：请求文件为
/// `{"键": "请求 JSON 文本"}`，响应文件为 `{"键": "handleJsonRequest 的响应文本"}`。
/// 由 `server/tool/build-salary-engine.mjs` 调用，一般不需要手动运行。
void main(List<String> args) {
  if (args.length != 2) {
    stderr.writeln('用法：dart run tool/dump_responses.dart <请求文件> <响应文件>');
    exit(64);
  }
  final requests =
      (jsonDecode(File(args[0]).readAsStringSync()) as Map<String, Object?>)
          .cast<String, String>();
  File(args[1]).writeAsStringSync(jsonEncode({
    for (final entry in requests.entries)
      entry.key: handleJsonRequest(entry.value),
  }));
}
