import 'errors.dart';
import 'json.dart';
import 'json_access.dart';
import 'package.dart';
import 'sha256.dart';
import 'versioning.dart';

/// 规则包进入软件的渠道（方案第八节）。
const Map<String, String> packageChannels = {
  'official_catalog': '服务器官方目录',
  'admin': '后台上传（管理员）',
  'authored': '软件内制作或粘贴（含 AI 生成）',
  'file': '导入 .ttmrule 文件',
  'share': '分享码导入',
};

const Set<String> officialChannels = {'official_catalog', 'admin'};
const Set<String> userChannels = {'authored', 'file', 'share'};

/// 规则包内容中 `source` 的可选值；渠道另行记录在本机表 `user_rule_packages.source`。
const Set<String> packageSources = {'official', 'user'};

/// 软件生成的用户规则包 id：`user.` 加 32 位小写十六进制随机数。
final RegExp userPackageIdPattern = RegExp(r'^user\.[0-9a-f]{32}$');
final RegExp _randomPattern = RegExp(r'^[0-9a-f]{32}$');

/// id 首段为 official（不区分大小写）或 source 为 official，都视为自称官方。
bool claimsOfficial(String id, String? source) =>
    id.split('.').first.toLowerCase() == 'official' || source == 'official';

/// 来源与身份检查（第一道把关的一部分）。签名在引擎之外验证，由调用方以
/// [signatureVerified] 告知结果。
List<RuleError> identityErrors(
    {required String id,
    required String? source,
    required String channel,
    bool signatureVerified = false}) {
  if (!packageChannels.containsKey(channel)) {
    return [
      RuleError('E_REQUEST',
          '不认识的来源渠道「$channel」；可选：${packageChannels.keys.join('、')}',
          path: '/input/channel')
    ];
  }
  final errors = <RuleError>[];
  if (source != null && !packageSources.contains(source)) {
    errors.add(RuleError('E_SCHEMA', 'source 只能是 official 或 user，实际是「$source」',
        path: '/source'));
  }
  final official = claimsOfficial(id, source);
  if (officialChannels.contains(channel)) {
    if (!id.startsWith('official.') || source != 'official') {
      errors.add(RuleError(
          'E_IDENTITY',
          '官方规则包的 id 必须以 official. 开头，并且 source 必须是 official'
              '（当前 id「$id」，source「${source ?? '未填写'}」）',
          path: id.startsWith('official.') ? '/source' : '/id'));
    }
    if (channel == 'official_catalog' && !signatureVerified) {
      errors.add(RuleError(
          'E_SIGNATURE', '官方目录中的规则包没有通过服务器签名验证（签名缺失、无效、密钥未受信任或已撤销），不能加载',
          path: ''));
    }
  } else if (official) {
    errors.add(RuleError(
        'E_IMPERSONATION',
        '规则包自称官方（id 以 official. 开头或 source 为 official），但来自'
            '「${packageChannels[channel]}」；官方规则包只能从服务器官方目录获取。'
            '如果这是你自己的规则，请把 source 改为 user，并去掉 id 中的 official 前缀',
        path: source == 'official' ? '/source' : '/id'));
  }
  return errors;
}

/// 本账号已有的一份规则包版本（`user_rule_packages` 的一行）。
class ExistingPackage {
  const ExistingPackage(this.id, this.version, this.contentHash);

  final String id;
  final String version;
  final String contentHash;

  static ExistingPackage parse(Object? raw, String path) {
    final map = asObject(raw, path, '已有规则包');
    checkKeys(map, const {'id', 'version', 'contentHash'}, path, '已有规则包');
    return ExistingPackage(
      requireString(map, 'id', path, '已有规则包'),
      requireString(map, 'version', path, '已有规则包'),
      requireString(map, 'contentHash', path, '已有规则包'),
    );
  }
}

/// 导入或保存一份非官方规则包时决定它的身份（纯函数）。
///
/// - `authored`（软件内制作或粘贴）：id 已是本账号已有的 `user.<随机>` 时视为同一规则包，
///   否则一律分配新的 `user.<随机>`；
/// - `file`、`share`：保留原 id 并记录来源；
/// - 已有相同 id：内容完全相同为 `duplicate`；版本更高为 `upgrade`；
///   否则（同版本不同内容，或不是新版本）改用新的 `user.<随机>`，动作为 `renamed`。
///
/// 需要新 id 时使用调用方提供的 [random]（32 位小写十六进制，来自安全随机数），
/// 以保证 Dart 与服务端结果一致。改了 id 时返回改写后的规范化内容 `content`，
/// 自定义字段的稳定 ID 随之换到新命名空间（D34）。
Map<String, Object?> resolveImport(RulePackage candidate,
    {required String channel,
    required List<ExistingPackage> existing,
    String? random}) {
  if (!userChannels.contains(channel)) {
    throw RuleError(
        'E_REQUEST',
        '只有 ${userChannels.join('、')} 渠道需要决定导入身份；'
            '官方目录与后台上传的规则包使用服务器发布的 id',
        path: '/input/channel');
  }
  final errors = identityErrors(
      id: candidate.id, source: candidate.source, channel: channel);
  if (errors.isNotEmpty) throw errors.first;

  final sameId = existing.where((e) => e.id == candidate.id).toList();
  String? notice;
  String action;
  String? newId;
  if (channel == 'authored' &&
      !(userPackageIdPattern.hasMatch(candidate.id) && sameId.isNotEmpty)) {
    action = 'assigned';
    newId = _newId(random, existing);
    notice = '已为自制规则包分配 ID $newId';
  } else if (sameId.isEmpty) {
    action = 'new';
  } else {
    final sameVersion =
        sameId.where((e) => e.version == candidate.version).toList();
    final newest = sameId
        .map((e) => PackageVersion.parse(e.version))
        .reduce((a, b) => a.compareTo(b) >= 0 ? a : b);
    if (sameVersion.any((e) => e.contentHash == candidate.digest)) {
      action = 'duplicate';
      notice = '本账号已有完全相同的规则包「${candidate.name}」${candidate.version}，无需重复导入';
    } else if (sameVersion.isEmpty &&
        PackageVersion.parse(candidate.version).compareTo(newest) > 0) {
      action = 'upgrade';
      notice =
          '将作为规则包「${candidate.name}」的新版本 ${candidate.version} 保存（已有最高版本 $newest）';
    } else {
      action = 'renamed';
      newId = _newId(random, existing);
      notice = '本账号已有 ID 为 ${candidate.id} 的规则包，但内容不同且这不是它的新版本；'
          '已作为另一份规则包导入（新 ID $newId），原有规则包不受影响';
    }
  }

  String? content;
  var contentHash = candidate.digest;
  if (newId != null) {
    content = canonicalJson({...candidate.value, 'id': newId});
    contentHash = sha256Hex(content);
  }
  return {
    'action': action,
    'packageId': newId ?? candidate.id,
    'originalId': candidate.id,
    'version': candidate.version,
    'name': candidate.name,
    'channel': channel,
    'contentHash': contentHash,
    if (content != null) 'content': content,
    if (notice != null) 'notice': notice,
  };
}

String _newId(String? random, List<ExistingPackage> existing) {
  if (random == null || !_randomPattern.hasMatch(random)) {
    throw RuleError('E_REQUEST', '需要分配新的规则包 ID：请提供 random（32 位小写十六进制安全随机数）',
        path: '/input/random');
  }
  final id = 'user.$random';
  if (existing.any((e) => e.id == id)) {
    throw RuleError('E_REQUEST', '随机生成的规则包 ID $id 与已有规则包重复，请换一个随机数重试',
        path: '/input/random');
  }
  return id;
}
