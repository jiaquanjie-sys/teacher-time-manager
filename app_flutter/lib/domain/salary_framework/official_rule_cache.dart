import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:salary_rules/salary_rules.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_trust.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';
import 'package:teacher_time_manager/domain/services/rule_package_signature.dart';
import 'package:teacher_time_manager/domain/services/rule_package_trust.dart';

/// 「主.次.修」逐段按整数比较。
int compareRuleVersions(String a, String b) {
  final x = a.split('.').map(int.parse).toList();
  final y = b.split('.').map(int.parse).toList();
  for (var i = 0; i < 3; i++) {
    if (x[i] != y[i]) return x[i].compareTo(y[i]);
  }
  return 0;
}

class OfficialInstitutionEntry {
  const OfficialInstitutionEntry(
      {required this.id, required this.name, this.status = 'active'});
  final String id;
  final String name;
  final String status;

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'status': status};
  static OfficialInstitutionEntry fromJson(Map json) => OfficialInstitutionEntry(
      id: json['id'] as String,
      name: json['name'] as String,
      status: json['status'] as String? ?? 'active');
}

class OfficialPackageEntry {
  const OfficialPackageEntry({
    required this.id,
    required this.version,
    required this.officialInstitutionId,
    required this.name,
    required this.contentHash,
    required this.updatePolicy,
    this.publishedAt,
    this.signatures = const [],
  });
  final String id;
  final String version;
  final String? officialInstitutionId;
  final String name;
  final String contentHash;

  /// optional / required（D7）。
  final String updatePolicy;

  /// 服务器下发的发布时间（毫秒时间戳），只用于显示。
  final String? publishedAt;
  final List<RuleSignature> signatures;

  bool get required => updatePolicy == 'required';

  Map<String, Object?> toJson() => {
        'id': id,
        'version': version,
        'officialInstitutionId': officialInstitutionId,
        'name': name,
        'contentHash': contentHash,
        'updatePolicy': updatePolicy,
        'publishedAt': publishedAt,
        'signatures': [
          for (final s in signatures) {'keyId': s.keyId, 'signature': s.signature}
        ],
      };
  static OfficialPackageEntry fromJson(Map json) => OfficialPackageEntry(
        id: json['id'] as String,
        version: json['version'] as String,
        officialInstitutionId: json['officialInstitutionId'] as String?,
        name: json['name'] as String? ?? json['id'] as String,
        contentHash: json['contentHash'] as String,
        updatePolicy: json['updatePolicy'] as String? ?? 'optional',
        publishedAt: json['publishedAt']?.toString(),
        signatures: [
          for (final s in (json['signatures'] as List? ?? const []))
            RuleSignature((s as Map)['keyId'] as String, s['signature'] as String),
        ],
      );
}

class OfficialCatalog {
  const OfficialCatalog(
      {required this.institutions,
      required this.packages,
      this.revokedKeyIds = const [],
      this.fetchedAt});
  final List<OfficialInstitutionEntry> institutions;
  final List<OfficialPackageEntry> packages;
  final List<String> revokedKeyIds;
  final String? fetchedAt;

  /// 某规则包在目录中的最新版本。
  OfficialPackageEntry? latest(String packageId) {
    OfficialPackageEntry? best;
    for (final p in packages) {
      if (p.id != packageId) continue;
      if (best == null || compareRuleVersions(p.version, best.version) > 0) best = p;
    }
    return best;
  }

  /// 比 [version] 新的版本，按版本升序。
  List<OfficialPackageEntry> newer(String packageId, String version) => [
        for (final p in packages)
          if (p.id == packageId && compareRuleVersions(p.version, version) > 0) p
      ]..sort((a, b) => compareRuleVersions(a.version, b.version));

  /// 目录中最新的、比 [version] 新的必须更新版本（任一更新版本是必须更新即视为必须更新）。
  OfficialPackageEntry? requiredNewer(String packageId, String version) {
    final list = newer(packageId, version);
    return list.any((p) => p.required) ? list.last : null;
  }

  List<OfficialPackageEntry> packagesOf(String officialInstitutionId) => [
        for (final id in {
          for (final p in packages)
            if (p.officialInstitutionId == officialInstitutionId) p.id
        })
          latest(id)!
      ];

  Map<String, Object?> toJson() => {
        'format': 'ttm-rule-catalog-v1',
        'institutions': [for (final i in institutions) i.toJson()],
        'packages': [for (final p in packages) p.toJson()],
        'revokedKeyIds': revokedKeyIds,
        'fetchedAt': fetchedAt,
      };
  static OfficialCatalog fromJson(Map json) => OfficialCatalog(
        institutions: [
          for (final i in (json['institutions'] as List? ?? const []))
            OfficialInstitutionEntry.fromJson(i as Map)
        ],
        packages: [
          for (final p in (json['packages'] as List? ?? const []))
            OfficialPackageEntry.fromJson(p as Map)
        ],
        revokedKeyIds: [
          for (final k in (json['revokedKeyIds'] as List? ?? const [])) k as String
        ],
        fetchedAt: json['fetchedAt'] as String?,
      );
}

/// 必须更新的服务器分配：生效月以服务器首次分配的结果为准（D53）。
class RuleAssignment {
  const RuleAssignment(
      {required this.packageId, required this.version, required this.effectiveMonth});
  final String packageId;
  final String version;
  final String effectiveMonth;

  Map<String, Object?> toJson() =>
      {'packageId': packageId, 'version': version, 'effectiveMonth': effectiveMonth};
  static RuleAssignment fromJson(Map json) => RuleAssignment(
      packageId: json['packageId'] as String,
      version: json['version'] as String,
      effectiveMonth: json['effectiveMonth'] as String);
}

class CachedOfficialPackage {
  const CachedOfficialPackage(this.entry, this.content);
  final OfficialPackageEntry entry;

  /// 服务器下发的规范化文本原样。
  final String content;
}

/// 账号数据目录下 `rule-packs/official/` 的设备级缓存（方案第九节）。
///
/// 每个版本一个文件，内容为服务器下发的规范化文本、摘要与签名；每次读取都按收到的字节
/// 重新核对摘要与签名，篡改、缺签名、密钥被撤销时视为缺失。
class OfficialRulePackCache extends OfficialRuleCache {
  OfficialRulePackCache(this.directory, {List<RuleSigningKey>? trustedKeys})
      : trustedKeys = trustedKeys ?? activeRuleSigningKeys();

  final Directory directory;
  final List<RuleSigningKey> trustedKeys;

  /// 文件字节摘要 + 撤销集合 → 签名已验证；只省掉重复的签名运算，摘要每次重算。
  static final Map<String, bool> _verified = {};

  static Directory under(String dataDir) =>
      Directory(p.join(dataDir, 'rule-packs', 'official'));

  File _file(String name) => File(p.join(directory.path, name));
  File packageFile(String id, String version) => _file('$id@$version.json');

  void _write(File file, String text) {
    directory.createSync(recursive: true);
    final temp = File('${file.path}.tmp');
    temp.writeAsStringSync(text, flush: true);
    temp.renameSync(file.path);
  }

  Map<String, Object?>? _readJson(File file) {
    try {
      if (!file.existsSync()) return null;
      final decoded = jsonDecode(file.readAsStringSync());
      return decoded is Map ? decoded.cast<String, Object?>() : null;
    } catch (_) {
      return null;
    }
  }

  /// 撤销只增不减：内置列表 ∪ 历次目录下发的列表（D46）。
  Set<String> get revokedKeyIds => {
        ...revokedRuleSigningKeyIds,
        for (final k in (_readJson(_file('revocations.json'))?['keyIds'] as List? ??
            const []))
          k as String,
      };

  void addRevocations(Iterable<String> keyIds) {
    final merged = {...revokedKeyIds, ...keyIds}.toList()..sort();
    _write(_file('revocations.json'), jsonEncode({'keyIds': merged}));
  }

  RulePackageSignatureVerifier get verifier => RulePackageSignatureVerifier(
      trustedKeys: trustedKeys, revokedKeyIds: revokedKeyIds);

  bool get hasTrustedKeys => trustedKeys.isNotEmpty;

  /// 校验并原子写入服务器下发的版本；校验失败抛 [FormatException]，不写入。
  void store(Map<String, Object?> downloaded) {
    final entry = OfficialPackageEntry.fromJson(downloaded);
    final content = downloaded['content'];
    if (content is! String) throw const FormatException('规则包内容缺失');
    _verify(entry, content);
    final checked = localSalaryEngine({'op': 'canonical', 'package': content});
    final result = checked['result'];
    if (checked['ok'] != true ||
        result is! Map ||
        result['canonical'] != content ||
        result['contentHash'] != entry.contentHash ||
        result['id'] != entry.id ||
        result['version'] != entry.version) {
      throw const FormatException('官方规则包内容与目录声明不一致');
    }
    _write(packageFile(entry.id, entry.version),
        jsonEncode({...entry.toJson(), 'content': content}));
  }

  void _verify(OfficialPackageEntry entry, String content) {
    final revoked = revokedKeyIds;
    final key = '${sha256.convert(utf8.encode(content))}|${entry.id}|${entry.version}|'
        '${entry.contentHash}|${[for (final s in entry.signatures) '${s.keyId}:${s.signature}'].join(',')}|'
        '${(revoked.toList()..sort()).join(',')}|${[for (final k in trustedKeys) k.keyId].join(',')}';
    if (_verified[key] == true) return;
    verifier.verify(
        content: content,
        packageId: entry.id,
        version: entry.version,
        contentHash: entry.contentHash,
        signatures: entry.signatures);
    _verified[key] = true;
  }

  /// 读取并验证某版本；缺失或校验失败返回 null，[problem] 给出原因。
  CachedOfficialPackage? load(String id, String version,
      {void Function(String problem)? problem}) {
    final json = _readJson(packageFile(id, version));
    if (json == null) {
      problem?.call('本机没有缓存规则包 $id $version');
      return null;
    }
    try {
      final entry = OfficialPackageEntry.fromJson(json);
      final content = json['content'] as String;
      if (entry.id != id || entry.version != version) {
        throw const FormatException('缓存文件与版本号不符');
      }
      _verify(entry, content);
      return CachedOfficialPackage(entry, content);
    } on FormatException catch (e) {
      problem?.call(e.message);
      return null;
    } catch (e) {
      problem?.call('缓存文件无法读取：$e');
      return null;
    }
  }

  @override
  String? read(String packageId, String version, String contentHash) {
    final cached = load(packageId, version);
    if (cached == null || cached.entry.contentHash != contentHash) return null;
    return cached.content;
  }

  @override
  String? requiredUpdate(String packageId, String version) =>
      readCatalog()?.requiredNewer(packageId, version)?.version;

  void saveCatalog(OfficialCatalog catalog) {
    addRevocations(catalog.revokedKeyIds);
    _write(_file('catalog.json'), jsonEncode(catalog.toJson()));
  }

  OfficialCatalog? readCatalog() {
    final json = _readJson(_file('catalog.json'));
    try {
      return json == null ? null : OfficialCatalog.fromJson(json);
    } catch (_) {
      return null;
    }
  }

  void saveAssignments(List<RuleAssignment> rows) => _write(
      _file('assignments.json'), jsonEncode([for (final r in rows) r.toJson()]));

  List<RuleAssignment> readAssignments() {
    try {
      final file = _file('assignments.json');
      if (!file.existsSync()) return const [];
      return [
        for (final r in jsonDecode(file.readAsStringSync()) as List)
          RuleAssignment.fromJson(r as Map)
      ];
    } catch (_) {
      return const [];
    }
  }

  RuleAssignment? assignmentFor(String packageId, String version) {
    for (final a in readAssignments()) {
      if (a.packageId == packageId && a.version == version) return a;
    }
    return null;
  }

  /// 删除不在 [keep]（`id@version`）中的版本文件。
  void prune(Set<String> keep) {
    if (!directory.existsSync()) return;
    for (final f in directory.listSync().whereType<File>()) {
      final name = p.basename(f.path);
      if (!name.endsWith('.json') || !name.contains('@')) continue;
      if (!keep.contains(name.substring(0, name.length - 5))) f.deleteSync();
    }
  }
}

/// 目录接口不可用的原因；界面直接显示 [message]。
class OfficialCatalogUnavailable implements Exception {
  const OfficialCatalogUnavailable(this.message, {this.status = 0});
  final String message;
  final int status;
  @override
  String toString() => message;
}

/// 官方目录接口（D53：必须带登录令牌）。旧版服务器没有这些接口（404），
/// 只报告「官方规则目录暂不可用」，不影响旧算法机构。
class OfficialCatalogClient {
  OfficialCatalogClient(this.client);
  final CloudClient client;

  Future<Map<String, dynamic>> _get(String path) async {
    if (client.token == null) {
      throw const OfficialCatalogUnavailable('请登录云端账号后读取官方规则目录');
    }
    try {
      return await client.request('GET', path);
    } on CloudFailure catch (e) {
      throw OfficialCatalogUnavailable(
          switch (e.status) {
            404 => '官方规则目录暂不可用（云端服务器尚未支持）',
            401 => '登录已失效，请重新登录后读取官方规则目录',
            429 => '读取官方规则目录过于频繁，请稍后再试',
            _ => '官方规则目录暂不可用：${e.message}',
          },
          status: e.status);
    }
  }

  Future<OfficialCatalog> catalog() async {
    final json = await _get('/v1/rule-catalog');
    if (json['format'] != 'ttm-rule-catalog-v1') {
      throw const OfficialCatalogUnavailable('官方规则目录格式不受支持，请更新软件');
    }
    return OfficialCatalog.fromJson(
        {...json, 'fetchedAt': DateTime.now().toUtc().toIso8601String()});
  }

  Future<Map<String, Object?>> package(String id, String version) async =>
      (await _get('/v1/rule-packages/${Uri.encodeComponent(id)}/${Uri.encodeComponent(version)}'))
          .cast<String, Object?>();

  Future<List<RuleAssignment>> assignments() async => [
        for (final r in ((await _get('/v1/rule-assignments'))['rows'] as List? ?? const []))
          RuleAssignment.fromJson(r as Map)
      ];
}

class OfficialRuleSyncReport {
  OfficialRuleSyncReport();
  OfficialCatalog? catalog;
  String? catalogProblem;
  final List<String> downloaded = [];
  final Map<String, String> failed = {};
}

/// 拉取目录、下载并缓存机构当前版本与仍被修订引用的历史版本、清理不再需要的版本。
class OfficialRuleSync {
  OfficialRuleSync(this.db, this.cache, this.client);
  final Database db;
  final OfficialRulePackCache cache;
  final OfficialCatalogClient? client;

  /// 账号修订引用过的官方版本（含历史修订）。
  Set<String> referencedVersions() {
    try {
      return {
        for (final r in db.select(
            "SELECT DISTINCT package_id, version FROM institution_rule_revisions WHERE package_source = 'official'"))
          '${r['package_id']}@${r['version']}'
      };
    } on SqliteException {
      return {};
    }
  }

  Future<OfficialCatalog> refreshCatalog() async {
    final c = client;
    if (c == null) throw const OfficialCatalogUnavailable('未登录云端账号，官方规则目录不可用');
    final catalog = await c.catalog();
    cache.saveCatalog(catalog);
    try {
      cache.saveAssignments(await c.assignments());
    } on OfficialCatalogUnavailable {
      // 分配接口失败时保留上次结果；必须更新在拿到生效月前保持暂停。
    }
    return catalog;
  }

  /// 本机已有有效缓存时直接返回；否则下载、校验后写入。
  Future<CachedOfficialPackage> ensure(String id, String version) async {
    final existing = cache.load(id, version);
    if (existing != null) return existing;
    final c = client;
    if (c == null) throw const OfficialCatalogUnavailable('未登录云端账号，无法下载官方规则包');
    final downloaded = await c.package(id, version);
    final revoked = downloaded['revokedKeyIds'];
    if (revoked is List) cache.addRevocations(revoked.cast<String>());
    cache.store(downloaded);
    return cache.load(id, version)!;
  }

  /// 联网补齐：目录 → 引用版本与在用规则包的最新版本 → 清理。
  Future<OfficialRuleSyncReport> syncReferenced() async {
    final report = OfficialRuleSyncReport();
    try {
      report.catalog = await refreshCatalog();
    } on OfficialCatalogUnavailable catch (e) {
      report.catalogProblem = e.message;
      report.catalog = cache.readCatalog();
    }
    final referenced = referencedVersions();
    final keep = {...referenced};
    final catalog = report.catalog;
    if (catalog != null) {
      for (final id in {for (final r in referenced) r.split('@').first}) {
        final latest = catalog.latest(id);
        if (latest != null) keep.add('${latest.id}@${latest.version}');
      }
    }
    for (final key in keep) {
      final at = key.lastIndexOf('@');
      final id = key.substring(0, at), version = key.substring(at + 1);
      if (cache.load(id, version) != null) continue;
      try {
        await ensure(id, version);
        report.downloaded.add(key);
      } on OfficialCatalogUnavailable catch (e) {
        report.failed[key] = e.message;
      } on FormatException catch (e) {
        report.failed[key] = e.message;
      }
    }
    cache.prune(keep);
    return report;
  }
}

/// 只读规则包文本中的名称。
String rulePackageName(String text) {
  try {
    final decoded = parseJson(text);
    if (decoded is Map && decoded['name'] is String) return decoded['name'] as String;
  } catch (_) {}
  return '';
}
