import 'json.dart';
import 'limits.dart';
import 'sha256.dart';

const String engineId = '$engineName@$engineVersion';

String digestOf(Object? value) => sha256Hex(canonicalJson(value));

/// 计算哈希：规则内容摘要 + 参数快照摘要 + 输入摘要 + 引擎版本 + 阶段。
String calculationHash({
  required String stage,
  required String packageDigest,
  required String paramsDigest,
  required Object? input,
}) =>
    digestOf({
      'engine': engineId,
      'language': supportedLanguage,
      'stage': stage,
      'package': packageDigest,
      'params': paramsDigest,
      'input': digestOf(input),
    });

/// 结果哈希：计算哈希 + 输出内容，用于跨设备逐笔复核。
String outputHash(String calculation, Object? output) =>
    digestOf({'calculation': calculation, 'output': output});
