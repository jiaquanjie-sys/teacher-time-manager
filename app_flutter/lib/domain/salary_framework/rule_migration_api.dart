import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:teacher_time_manager/data/remote/cloud_client.dart';

/// 迁移助手的服务器接口（任务 11）。旧版服务器没有这些接口（404），迁移助手不会自动运行（D55）。
class RuleMigrationApi {
  RuleMigrationApi(this.client);
  final CloudClient client;

  /// 服务器不支持迁移协议时返回 null。
  Future<Map<String, dynamic>?> status() async {
    try {
      final result = await client.request('GET', '/v2/rule-migration/status');
      return result['supported'] == true ? result : null;
    } on CloudFailure catch (e) {
      if (e.status == 404) return null;
      rethrow;
    }
  }

  Future<Map<String, dynamic>> begin(
          {required String idempotencyKey,
          required int stateVersion,
          required String device,
          String kind = 'switch'}) =>
      client.request('POST', '/v2/rule-migration/begin', {
        'idempotencyKey': idempotencyKey,
        'stateVersion': stateVersion,
        'device': device,
        'kind': kind,
      });

  Future<void> abandon(String operationId) async {
    await client.request('POST', '/v2/rule-migration/abandon', {'operationId': operationId});
  }

  Future<Map<String, dynamic>> uploadBackup(
          {required String operationId, required String keyId, required Uint8List sealed}) =>
      client.request('POST', '/v2/rule-migration/backup', {
        'operationId': operationId,
        'keyId': keyId,
        'contentHash': sha256.convert(sealed).toString(),
        'data': base64Encode(sealed),
      });

  /// 取回某次切换的加密迁移前快照（回退用；换设备后同样可以取回，D61）。
  Future<Map<String, dynamic>> downloadBackup(String operationId) =>
      client.request('GET', '/v2/rule-migration/backup?operationId=${Uri.encodeQueryComponent(operationId)}');

  Future<Map<String, dynamic>> commit(Map<String, dynamic> body) =>
      client.request('POST', '/v2/rule-migration/commit', body);

  Future<Map<String, dynamic>> report(Map<String, dynamic> report) =>
      client.request('POST', '/v2/rule-migration/reports', report);

  /// 旧代码已结算、新旧金额相同的课：切换后由服务器把新账本记录标为已结算（任务 07 的结算接口）。
  Future<Map<String, dynamic>> settleSession(String sessionId) =>
      client.request('POST', '/v2/salary/settle', {'kind': 'session', 'sessionId': sessionId});
}

/// 迁移前快照的加密（ttm-migration-snapshot-v1）：HMAC-SHA256 计数器模式生成密钥流，再对
/// 「头 + 随机数 + 密文」做 HMAC-SHA256 认证（先加密后认证），加密与认证密钥由主密钥分别派生。
/// 只用于上传的回退快照；主密钥随账号迁移状态同步到本账号的其他电脑，换设备后仍可解密回退。
class MigrationSnapshotCipher {
  static const _magic = [0x54, 0x54, 0x4d, 0x53, 0x01]; // "TTMS" + 版本 1

  static Uint8List newKey() {
    final random = Random.secure();
    return Uint8List.fromList(List.generate(32, (_) => random.nextInt(256)));
  }

  static String keyId(List<int> key) => sha256.convert(key).toString().substring(0, 32);

  static List<int> _derive(List<int> key, String label) =>
      Hmac(sha256, key).convert(utf8.encode(label)).bytes;

  static Uint8List _stream(List<int> key, List<int> nonce, Uint8List data) {
    final mac = Hmac(sha256, _derive(key, 'ttm-migration-snapshot/enc'));
    final out = Uint8List(data.length);
    final block = Uint8List(nonce.length + 8)..setAll(0, nonce);
    for (var offset = 0, counter = 0; offset < data.length; offset += 32, counter++) {
      ByteData.sublistView(block).setUint64(nonce.length, counter);
      final pad = mac.convert(block).bytes;
      for (var i = 0; i < 32 && offset + i < data.length; i++) {
        out[offset + i] = data[offset + i] ^ pad[i];
      }
    }
    return out;
  }

  static Uint8List seal(List<int> key, List<int> plaintext) {
    if (key.length != 32) throw ArgumentError('快照密钥长度必须为 32 字节');
    final random = Random.secure();
    final nonce = List<int>.generate(16, (_) => random.nextInt(256));
    final cipher = _stream(key, nonce, Uint8List.fromList(plaintext));
    final body = [..._magic, ...nonce, ...cipher];
    final tag = Hmac(sha256, _derive(key, 'ttm-migration-snapshot/mac')).convert(body).bytes;
    return Uint8List.fromList([...body, ...tag]);
  }

  static Uint8List open(List<int> key, List<int> sealed) {
    if (sealed.length < _magic.length + 16 + 32) throw const FormatException('迁移快照已损坏');
    for (var i = 0; i < _magic.length; i++) {
      if (sealed[i] != _magic[i]) throw const FormatException('不是迁移快照文件');
    }
    final body = sealed.sublist(0, sealed.length - 32);
    final tag = sealed.sublist(sealed.length - 32);
    final expected = Hmac(sha256, _derive(key, 'ttm-migration-snapshot/mac')).convert(body).bytes;
    var diff = 0;
    for (var i = 0; i < 32; i++) {
      diff |= expected[i] ^ tag[i];
    }
    if (diff != 0) throw const FormatException('迁移快照校验失败（密钥不符或内容被改动）');
    final nonce = body.sublist(_magic.length, _magic.length + 16);
    return _stream(key, nonce, Uint8List.fromList(body.sublist(_magic.length + 16)));
  }
}

/// 迁移助手在账号目录下的本机文件：未上传的报告（下次联网自动重试）与待续传的切换操作。
class RuleMigrationLocalStore {
  RuleMigrationLocalStore(String dataDir) : root = Directory(p.join(dataDir, 'rule-migration'));
  final Directory root;

  Directory get _reports => Directory(p.join(root.path, 'reports'));
  File get _pendingCommit => File(p.join(root.path, 'pending-commit.json'));
  File get _session => File(p.join(root.path, 'session.json'));

  void _write(File file, Object value) {
    file.parent.createSync(recursive: true);
    final temp = File('${file.path}.tmp');
    temp.writeAsStringSync(jsonEncode(value), flush: true);
    temp.renameSync(file.path);
  }

  Map<String, dynamic>? _read(File file) {
    try {
      if (!file.existsSync()) return null;
      final decoded = jsonDecode(file.readAsStringSync());
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } catch (_) {
      return null;
    }
  }

  /// 本机正在进行的迁移（幂等键、服务器操作 ID），中途关闭后重新打开沿用同一操作。
  Map<String, dynamic>? get session => _read(_session);
  set session(Map<String, dynamic>? value) {
    if (value == null) {
      if (_session.existsSync()) _session.deleteSync();
    } else {
      _write(_session, value);
    }
  }

  /// 已发出、尚未在本机应用回执的切换提交：断线或崩溃后按同一操作重试，服务器返回同一回执。
  Map<String, dynamic>? get pendingCommit => _read(_pendingCommit);
  set pendingCommit(Map<String, dynamic>? value) {
    if (value == null) {
      if (_pendingCommit.existsSync()) _pendingCommit.deleteSync();
    } else {
      _write(_pendingCommit, value);
    }
  }

  void queueReport(Map<String, dynamic> report) =>
      _write(File(p.join(_reports.path, '${report['id']}.json')), report);

  List<Map<String, dynamic>> pendingReports() {
    if (!_reports.existsSync()) return const [];
    return [
      for (final f in _reports.listSync().whereType<File>())
        if (f.path.endsWith('.json'))
          if (_read(f) case final report?) report,
    ];
  }

  /// 逐份上传未上传的报告；失败的保留，下次再试。返回成功上传的份数。
  Future<int> flushReports(RuleMigrationApi api) async {
    var sent = 0;
    for (final report in pendingReports()) {
      try {
        await api.report(report);
        final file = File(p.join(_reports.path, '${report['id']}.json'));
        if (file.existsSync()) file.deleteSync();
        sent++;
      } on CloudFailure catch (e) {
        // 内容被服务器拒绝（例如格式问题）时不再无限重试，改名保留以便排查。
        if (e.status == 400 || e.status == 413) {
          final file = File(p.join(_reports.path, '${report['id']}.json'));
          if (file.existsSync()) file.renameSync('${file.path}.rejected');
        }
      } catch (_) {}
    }
    return sent;
  }
}

String randomMigrationToken([int bytes = 16]) {
  final random = Random.secure();
  return List.generate(bytes, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}
