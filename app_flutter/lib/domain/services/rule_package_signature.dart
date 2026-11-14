import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:ed25519_edwards/ed25519_edwards.dart' as ed;
import 'rule_package_trust.dart';

/// 官方规则包签名的受信任公钥。[retired] 的密钥只用于验证已发布版本。
class RuleSigningKey {
  const RuleSigningKey(
      {required this.keyId, required this.publicKey, this.retired = false});
  final String keyId;

  /// 32 字节 Ed25519 公钥的 base64。
  final String publicKey;
  final bool retired;
}

class RuleSignature {
  const RuleSignature(this.keyId, this.signature);
  final String keyId;

  /// 64 字节 Ed25519 签名的 base64。
  final String signature;
}

final _officialId = RegExp(r'^official(\.[A-Za-z0-9][A-Za-z0-9_-]*)+$');
final _version =
    RegExp(r'^(0|[1-9]\d{0,8})\.(0|[1-9]\d{0,8})\.(0|[1-9]\d{0,8})$');
final _hash = RegExp(r'^[0-9a-f]{64}$');
final _keyId = RegExp(r'^ed25519:[0-9a-f]{16}$');

/// 密钥 ID：ed25519: + SHA-256(32 字节公钥) 的前 16 位十六进制（与服务端 rule-signing.mjs 相同）。
String ruleKeyId(List<int> publicKey) {
  if (publicKey.length != 32) {
    throw const FormatException('规则签名公钥必须是 32 字节 Ed25519 公钥');
  }
  return 'ed25519:${sha256.convert(publicKey).toString().substring(0, 16)}';
}

/// 签名声明：只含 ASCII 字段，键按字母序，与服务端逐字节相同。
String ruleSignatureStatement(
    {required String packageId,
    required String version,
    required String contentHash,
    required String keyId}) {
  if (packageId.length > 128 || !_officialId.hasMatch(packageId)) {
    throw const FormatException('只有 official. 开头的规则包才有官方签名');
  }
  if (!_version.hasMatch(version)) {
    throw const FormatException('规则包版本号格式无效');
  }
  if (!_hash.hasMatch(contentHash)) {
    throw const FormatException('规则包内容摘要格式无效');
  }
  if (!_keyId.hasMatch(keyId)) throw const FormatException('签名密钥 ID 格式无效');
  return jsonEncode({
    'alg': 'ed25519',
    'contentHash': contentHash,
    'format': 'ttm-rule-signature-v1',
    'keyId': keyId,
    'packageId': packageId,
    'version': version,
  });
}

/// 校验从官方目录获取或从本机缓存读取的官方规则包：内容摘要与服务端签名。
///
/// [content] 必须是服务器下发的规范化文本原样（缓存时逐字节保存）；摘要按收到的
/// UTF-8 字节计算，不在这里重新规范化。加载规则时引擎算出的摘要应与 contentHash 相同。
class RulePackageSignatureVerifier {
  RulePackageSignatureVerifier(
      {List<RuleSigningKey> trustedKeys = trustedRuleSigningKeys,
      Iterable<String> revokedKeyIds = revokedRuleSigningKeyIds})
      : _trustedKeys = trustedKeys,
        _revoked = {...revokedKeyIds},
        _keys = {
          for (final key in trustedKeys) _checkedId(key): key,
        };

  final List<RuleSigningKey> _trustedKeys;
  final Set<String> _revoked;
  final Map<String, RuleSigningKey> _keys;

  static String _checkedId(RuleSigningKey key) {
    final id = ruleKeyId(base64Decode(key.publicKey));
    if (id != key.keyId) {
      throw FormatException('受信任公钥的 ID 应为 $id，配置写的是 ${key.keyId}');
    }
    return id;
  }

  /// 撤销只能增加：服务器下发的撤销列表与内置列表取并集。
  RulePackageSignatureVerifier withRevocations(Iterable<String> keyIds) =>
      RulePackageSignatureVerifier(
          trustedKeys: _trustedKeys, revokedKeyIds: {..._revoked, ...keyIds});

  /// 通过时返回所用密钥 ID；失败抛出带中文原因的 [FormatException]。
  String verify(
      {required String content,
      required String packageId,
      required String version,
      required String contentHash,
      required List<RuleSignature> signatures}) {
    if (sha256.convert(utf8.encode(content)).toString() != contentHash) {
      throw const FormatException('规则包内容与摘要不符，内容可能被改动');
    }
    if (_keys.isEmpty) {
      throw const FormatException('本软件尚未配置官方规则包签名公钥，无法验证官方规则包');
    }
    if (signatures.isEmpty || signatures.length > 8) {
      throw const FormatException('官方规则包缺少签名');
    }
    final reasons = <String>[];
    for (final s in signatures) {
      if (_revoked.contains(s.keyId)) {
        reasons.add('密钥 ${s.keyId} 已撤销');
        continue;
      }
      final key = _keys[s.keyId];
      if (key == null) {
        reasons.add('密钥 ${s.keyId} 不在受信任列表中');
        continue;
      }
      final statement = ruleSignatureStatement(
          packageId: packageId,
          version: version,
          contentHash: contentHash,
          keyId: s.keyId);
      final Uint8List bytes;
      try {
        bytes = base64Decode(s.signature);
      } on FormatException {
        reasons.add('密钥 ${s.keyId} 的签名无效');
        continue;
      }
      if (bytes.length == 64 &&
          ed.verify(ed.PublicKey(base64Decode(key.publicKey)),
              Uint8List.fromList(utf8.encode(statement)), bytes)) {
        return s.keyId;
      }
      reasons.add('密钥 ${s.keyId} 的签名无效');
    }
    throw FormatException(
        '官方规则包 $packageId $version 的签名验证失败：${reasons.join('；')}');
  }
}
