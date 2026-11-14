/// 规则引擎的唯一异常类型。
///
/// [path] 是出错位置在规则包（或输入）中的 JSON Pointer，例如
/// `/session/regular/amount/*/0`；[via] 记录经由哪些 `ref` 引用到达出错位置。
class RuleError implements Exception {
  RuleError(this.code, this.message, {this.path = '', List<String>? via})
      : via = List.unmodifiable(via ?? const []);

  final String code;
  final String message;
  final String path;
  final List<String> via;

  RuleError withPath(String newPath, {List<String>? newVia}) =>
      RuleError(code, message, path: newPath, via: newVia ?? via);

  /// 可直接复制给 AI 的完整中文说明。
  String get aiText {
    final buffer = StringBuffer('规则包错误（$code）');
    if (path.isNotEmpty) buffer.write('，位置 $path');
    if (via.isNotEmpty) buffer.write('（经由 ${via.join(' → ')} 引用）');
    buffer.write('：$message');
    return buffer.toString();
  }

  Map<String, Object?> toJson() => {
        'code': code,
        'message': message,
        'path': path,
        'via': via,
        'aiText': aiText,
      };

  @override
  String toString() => aiText;
}

/// 拼接 JSON Pointer 片段（`~` 与 `/` 按 RFC 6901 转义）。
String pointer(String base, Object segment) {
  final text = '$segment'.replaceAll('~', '~0').replaceAll('/', '~1');
  return '$base/$text';
}
