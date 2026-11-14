import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:teacher_time_manager/domain/services/rule_package_signature.dart';
import 'package:teacher_time_manager/domain/services/rule_package_trust.dart';

/// 仅调试版生效的测试公钥：`--dart-define=TTM_RULE_TEST_KEYS=<base64 公钥>[,<base64 公钥>]`。
/// 发布版（release / profile）中 [kDebugMode] 为常量 false，这个定义整体被裁掉，
/// 生产信任列表只有 [trustedRuleSigningKeys]。
const _testKeysDefine = String.fromEnvironment('TTM_RULE_TEST_KEYS');

List<RuleSigningKey> activeRuleSigningKeys(
    {bool debug = kDebugMode, String testKeys = _testKeysDefine}) {
  if (!debug || testKeys.trim().isEmpty) return trustedRuleSigningKeys;
  return [
    ...trustedRuleSigningKeys,
    for (final key in testKeys.split(','))
      if (key.trim().isNotEmpty)
        RuleSigningKey(
            keyId: ruleKeyId(base64Decode(key.trim())), publicKey: key.trim()),
  ];
}
