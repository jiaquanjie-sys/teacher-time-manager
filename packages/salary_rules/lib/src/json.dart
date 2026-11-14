import 'errors.dart';
import 'rational.dart';

/// 引擎专用 JSON 解析器。
///
/// `dart:convert` 会把数字解析成 double，这里按原始十进制文本解析成
/// [Rational]；同时拒绝指数形式、`NaN`、无穷大、重复键、危险键名和非法 Unicode。
/// 结果只包含 `Map<String, Object?>`、`List<Object?>`、`String`、`bool`、
/// `Rational` 和 `null`。
/// [maxDepth] 只防止解析器递归过深；表达式的嵌套上限（32 层）由编译器按积木层数检查，
/// 每层积木在 JSON 中占对象和参数数组两层。
Object? parseJson(String text, {String source = '输入', int maxDepth = 100}) =>
    _JsonParser(text, source, maxDepth).parseDocument();

const Set<String> dangerousJsonKeys = {'__proto__', 'constructor', 'prototype'};

/// 数字字面量允许的最大绝对值（不含）。
final Rational maxJsonMagnitude = Rational(BigInt.from(10).pow(15));
const int maxJsonFractionDigits = 18;

class _JsonParser {
  _JsonParser(this.text, this.source, this.maxDepth);

  final String text;
  final String source;
  final int maxDepth;
  int pos = 0;

  Object? parseDocument() {
    if (text.startsWith('\uFEFF')) pos = 1;
    _skipWhitespace();
    final value = _parseValue(0, '');
    _skipWhitespace();
    if (pos < text.length) _fail('JSON 末尾有多余内容');
    return value;
  }

  Never _fail(String message, [String code = 'E_JSON']) {
    var line = 1;
    var column = 1;
    for (var i = 0; i < pos && i < text.length; i++) {
      if (text.codeUnitAt(i) == 0x0A) {
        line++;
        column = 1;
      } else {
        column++;
      }
    }
    throw RuleError(code, '$source第 $line 行第 $column 列：$message');
  }

  void _skipWhitespace() {
    while (pos < text.length) {
      final c = text.codeUnitAt(pos);
      if (c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D) {
        pos++;
      } else {
        break;
      }
    }
  }

  Object? _parseValue(int depth, String path) {
    if (depth > maxDepth) _fail('JSON 嵌套超过 $maxDepth 层', 'E_LIMIT_DEPTH');
    if (pos >= text.length) _fail('JSON 意外结束');
    final c = text.codeUnitAt(pos);
    switch (c) {
      case 0x7B:
        return _parseObject(depth, path);
      case 0x5B:
        return _parseArray(depth, path);
      case 0x22:
        return _parseString();
      case 0x74:
        _expectWord('true');
        return true;
      case 0x66:
        _expectWord('false');
        return false;
      case 0x6E:
        _expectWord('null');
        return null;
    }
    if (c == 0x2D || (c >= 0x30 && c <= 0x39)) return _parseNumber();
    if (text.startsWith('NaN', pos) ||
        text.startsWith('Infinity', pos) ||
        text.startsWith('+', pos)) {
      _fail('不支持 NaN、Infinity 或带正号的数字', 'E_NUMBER_FORMAT');
    }
    _fail('无法识别的字符「${String.fromCharCode(c)}」');
  }

  void _expectWord(String word) {
    if (!text.startsWith(word, pos)) _fail('无法识别的字面量');
    pos += word.length;
  }

  Map<String, Object?> _parseObject(int depth, String path) {
    pos++;
    final result = <String, Object?>{};
    _skipWhitespace();
    if (pos < text.length && text.codeUnitAt(pos) == 0x7D) {
      pos++;
      return result;
    }
    while (true) {
      _skipWhitespace();
      if (pos >= text.length || text.codeUnitAt(pos) != 0x22) {
        _fail('对象的键必须是字符串');
      }
      final key = _parseString();
      if (dangerousJsonKeys.contains(key)) {
        _fail('不允许使用危险键名「$key」', 'E_JSON_DANGEROUS_KEY');
      }
      if (result.containsKey(key)) {
        _fail('对象 ${path.isEmpty ? '/' : path} 中键「$key」重复',
            'E_JSON_DUPLICATE_KEY');
      }
      _skipWhitespace();
      if (pos >= text.length || text.codeUnitAt(pos) != 0x3A) _fail('缺少冒号');
      pos++;
      _skipWhitespace();
      result[key] = _parseValue(depth + 1, pointer(path, key));
      _skipWhitespace();
      if (pos >= text.length) _fail('对象没有结束');
      final c = text.codeUnitAt(pos);
      if (c == 0x2C) {
        pos++;
        continue;
      }
      if (c == 0x7D) {
        pos++;
        return result;
      }
      _fail('对象成员之间缺少逗号');
    }
  }

  List<Object?> _parseArray(int depth, String path) {
    pos++;
    final result = <Object?>[];
    _skipWhitespace();
    if (pos < text.length && text.codeUnitAt(pos) == 0x5D) {
      pos++;
      return result;
    }
    while (true) {
      _skipWhitespace();
      result.add(_parseValue(depth + 1, pointer(path, result.length)));
      _skipWhitespace();
      if (pos >= text.length) _fail('数组没有结束');
      final c = text.codeUnitAt(pos);
      if (c == 0x2C) {
        pos++;
        continue;
      }
      if (c == 0x5D) {
        pos++;
        return result;
      }
      _fail('数组元素之间缺少逗号');
    }
  }

  String _parseString() {
    pos++;
    final buffer = StringBuffer();
    while (true) {
      if (pos >= text.length) _fail('字符串没有结束');
      final c = text.codeUnitAt(pos);
      if (c == 0x22) {
        pos++;
        return buffer.toString();
      }
      if (c < 0x20) _fail('字符串中不能包含未转义的控制字符');
      if (c == 0x5C) {
        pos++;
        if (pos >= text.length) _fail('转义序列不完整');
        final e = text.codeUnitAt(pos);
        pos++;
        switch (e) {
          case 0x22:
            buffer.writeCharCode(0x22);
          case 0x5C:
            buffer.writeCharCode(0x5C);
          case 0x2F:
            buffer.writeCharCode(0x2F);
          case 0x62:
            buffer.writeCharCode(0x08);
          case 0x66:
            buffer.writeCharCode(0x0C);
          case 0x6E:
            buffer.writeCharCode(0x0A);
          case 0x72:
            buffer.writeCharCode(0x0D);
          case 0x74:
            buffer.writeCharCode(0x09);
          case 0x75:
            final unit = _readHex4();
            if (unit >= 0xD800 && unit <= 0xDBFF) {
              if (!text.startsWith(r'\u', pos)) {
                _fail('非法 Unicode：缺少低位代理项', 'E_JSON_UNICODE');
              }
              pos += 2;
              final low = _readHex4();
              if (low < 0xDC00 || low > 0xDFFF) {
                _fail('非法 Unicode：代理项不成对', 'E_JSON_UNICODE');
              }
              buffer.writeCharCode(unit);
              buffer.writeCharCode(low);
            } else if (unit >= 0xDC00 && unit <= 0xDFFF) {
              _fail('非法 Unicode：单独的低位代理项', 'E_JSON_UNICODE');
            } else {
              buffer.writeCharCode(unit);
            }
          default:
            _fail('不支持的转义序列');
        }
        continue;
      }
      if (c >= 0xD800 && c <= 0xDBFF) {
        if (pos + 1 >= text.length) {
          _fail('非法 Unicode：缺少低位代理项', 'E_JSON_UNICODE');
        }
        final low = text.codeUnitAt(pos + 1);
        if (low < 0xDC00 || low > 0xDFFF) {
          _fail('非法 Unicode：代理项不成对', 'E_JSON_UNICODE');
        }
        buffer.writeCharCode(c);
        buffer.writeCharCode(low);
        pos += 2;
        continue;
      }
      if (c >= 0xDC00 && c <= 0xDFFF) {
        _fail('非法 Unicode：单独的低位代理项', 'E_JSON_UNICODE');
      }
      buffer.writeCharCode(c);
      pos++;
    }
  }

  int _readHex4() {
    if (pos + 4 > text.length) _fail('\\u 转义不完整');
    final hex = text.substring(pos, pos + 4);
    final value = int.tryParse(hex, radix: 16);
    if (value == null || !RegExp(r'^[0-9a-fA-F]{4}$').hasMatch(hex)) {
      _fail('\\u 转义必须是 4 位十六进制');
    }
    pos += 4;
    return value;
  }

  Rational _parseNumber() {
    final start = pos;
    if (text.codeUnitAt(pos) == 0x2D) pos++;
    while (pos < text.length && _isNumberChar(text.codeUnitAt(pos))) {
      pos++;
    }
    final literal = text.substring(start, pos);
    if (literal.contains('e') || literal.contains('E')) {
      pos = start;
      _fail('数字「$literal」使用了指数形式，请改写为普通小数', 'E_NUMBER_FORMAT');
    }
    final value = Rational.tryParseDecimal(literal);
    if (value == null) {
      pos = start;
      _fail('数字「$literal」格式不正确（不允许前导零、正号或缺少小数位）', 'E_NUMBER_FORMAT');
    }
    final dot = literal.indexOf('.');
    if (dot >= 0 && literal.length - dot - 1 > maxJsonFractionDigits) {
      pos = start;
      _fail('数字「$literal」小数位超过 $maxJsonFractionDigits 位', 'E_NUMBER_RANGE');
    }
    if (value.abs() >= maxJsonMagnitude) {
      pos = start;
      _fail('数字「$literal」超出允许范围（绝对值须小于 10 的 15 次方）', 'E_NUMBER_RANGE');
    }
    return value;
  }

  static bool _isNumberChar(int c) =>
      (c >= 0x30 && c <= 0x39) ||
      c == 0x2E ||
      c == 0x65 ||
      c == 0x45 ||
      c == 0x2B ||
      c == 0x2D;
}

/// 规范化 JSON：对象键按 UTF-16 码元排序、无多余空白、数字写成最短十进制。
/// 同一份数据在 Dart VM 与编译后的 JavaScript 中得到逐字节相同的文本。
String canonicalJson(Object? value) {
  final buffer = StringBuffer();
  _writeCanonical(buffer, value);
  return buffer.toString();
}

void _writeCanonical(StringBuffer out, Object? value) {
  if (value == null) {
    out.write('null');
  } else if (value is bool) {
    out.write(value ? 'true' : 'false');
  } else if (value is Rational) {
    final scale = value.decimalScale;
    if (scale == null) {
      _writeString(out, value.toCanonicalString());
    } else {
      out.write(value.toFixed(scale));
    }
  } else if (value is int) {
    out.write(value.toString());
  } else if (value is String) {
    _writeString(out, value);
  } else if (value is List) {
    out.write('[');
    for (var i = 0; i < value.length; i++) {
      if (i > 0) out.write(',');
      _writeCanonical(out, value[i]);
    }
    out.write(']');
  } else if (value is Map) {
    final keys = [for (final k in value.keys) k as String]..sort();
    out.write('{');
    for (var i = 0; i < keys.length; i++) {
      if (i > 0) out.write(',');
      _writeString(out, keys[i]);
      out.write(':');
      _writeCanonical(out, value[keys[i]]);
    }
    out.write('}');
  } else {
    throw ArgumentError('Unsupported JSON value: ${value.runtimeType}');
  }
}

void _writeString(StringBuffer out, String s) {
  out.write('"');
  for (var i = 0; i < s.length; i++) {
    final c = s.codeUnitAt(i);
    switch (c) {
      case 0x22:
        out.write(r'\"');
      case 0x5C:
        out.write(r'\\');
      case 0x08:
        out.write(r'\b');
      case 0x0C:
        out.write(r'\f');
      case 0x0A:
        out.write(r'\n');
      case 0x0D:
        out.write(r'\r');
      case 0x09:
        out.write(r'\t');
      default:
        if (c < 0x20) {
          out.write(r'\u');
          out.write(c.toRadixString(16).padLeft(4, '0'));
        } else {
          out.writeCharCode(c);
        }
    }
  }
  out.write('"');
}
