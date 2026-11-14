import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ed25519_edwards/ed25519_edwards.dart' as ed;
import 'package:path/path.dart' as p;
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';
import 'package:teacher_time_manager/domain/services/rule_package_signature.dart';

/// 测试用官方规则包签名：每次运行临时生成的 Ed25519 密钥，只在测试进程内存在，
/// 不进入生产受信任列表（rule_package_trust.dart 仍为空）。
class TestRuleSigner {
  TestRuleSigner() : _pair = ed.generateKey();
  final ed.KeyPair _pair;

  String get publicKey => base64Encode(_pair.publicKey.bytes);
  String get keyId => ruleKeyId(_pair.publicKey.bytes);
  RuleSigningKey get trusted => RuleSigningKey(keyId: keyId, publicKey: publicKey);

  String sign(String id, String version, String contentHash) => base64Encode(ed.sign(
      _pair.privateKey,
      Uint8List.fromList(utf8.encode(ruleSignatureStatement(
          packageId: id, version: version, contentHash: contentHash, keyId: keyId)))));
}

String officialPackText(String id) => File(p.join(
        findRepoRoot()!.path, 'rule-packs', 'official', '$id.ttmrule'))
    .readAsStringSync();

/// 与服务器 `/v1/rule-packages/<id>/<version>` 同形的发布记录（规范化内容 + 签名）。
Map<String, Object?> officialRelease(TestRuleSigner signer, String raw,
    {required String institution, String policy = 'optional'}) {
  final c = localSalaryEngine({'op': 'canonical', 'package': raw})['result'] as Map;
  final id = c['id'] as String, version = c['version'] as String;
  final hash = c['contentHash'] as String;
  return {
    'id': id,
    'version': version,
    'officialInstitutionId': institution,
    'name': (jsonDecode(c['canonical'] as String) as Map)['name'],
    'language': 1,
    'contentHash': hash,
    'updatePolicy': policy,
    'publishedAt': '2026-11-01T00:00:00.000Z',
    'status': 'published',
    'signatures': [
      {'keyId': signer.keyId, 'signature': signer.sign(id, version, hash)}
    ],
    'content': c['canonical'],
  };
}

/// 文小星 1.1.0：月配额默认值改为 60（金额算法变化，升次版本）。
String wenxiaoxingV110() => officialPackText('official.wenxiaoxing-parttime')
    .replaceFirst('"version": "1.0.0"', '"version": "1.1.0"')
    .replaceFirst('"type": "hours", "min": 0, "default": 50', '"type": "hours", "min": 0, "default": 60');

/// 本机临时 HTTP 服务，按官方目录接口的格式应答；[supported] 为 false 时模拟旧版服务器（404）。
class FakeCatalogServer {
  FakeCatalogServer._(this._server);
  final HttpServer _server;
  bool supported = true;
  final List<Map<String, Object?>> institutions = [
    {'id': 'wenxiaoxing', 'name': '文小星', 'status': 'active', 'showInReviews': true},
    {'id': 'ruixue', 'name': '睿学', 'status': 'active', 'showInReviews': true},
    {'id': 'generic', 'name': '通用规则', 'status': 'active', 'showInReviews': false},
  ];
  final List<Map<String, Object?>> releases = [];
  final List<Map<String, Object?>> assignments = [];
  final List<String> revoked = [];
  final List<String> requests = [];

  String get base => 'http://127.0.0.1:${_server.port}';

  static Future<FakeCatalogServer> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final fake = FakeCatalogServer._(server);
    server.listen(fake._handle);
    return fake;
  }

  Future<void> _handle(HttpRequest request) async {
    final path = request.uri.path;
    requests.add(path);
    final res = request.response..headers.contentType = ContentType.json;
    void send(int status, Object body) {
      res.statusCode = status;
      res.write(jsonEncode(body));
    }

    if (!supported) {
      send(404, {'message': '接口不存在'});
    } else if (request.headers.value('authorization') == null) {
      send(401, {'message': '请先登录'});
    } else if (path == '/v1/rule-catalog') {
      send(200, {
        'format': 'ttm-rule-catalog-v1',
        'institutions': institutions,
        'packages': [
          for (final r in releases)
            if (r['status'] == 'published')
              {for (final e in r.entries) if (e.key != 'content' && e.key != 'status') e.key: e.value}
        ],
        'revokedKeyIds': revoked,
      });
    } else if (path == '/v1/rule-assignments') {
      send(200, {'rows': assignments});
    } else if (path.startsWith('/v1/rule-packages/')) {
      final parts = path.split('/');
      final hit = releases.where((r) =>
          r['id'] == Uri.decodeComponent(parts[3]) && r['version'] == Uri.decodeComponent(parts[4]));
      if (hit.isEmpty) {
        send(404, {'message': '规则包版本不存在'});
      } else {
        send(200, {...hit.first, 'revokedKeyIds': revoked});
      }
    } else {
      send(404, {'message': '接口不存在'});
    }
    await res.close();
  }

  Future<void> close() => _server.close(force: true);
}
