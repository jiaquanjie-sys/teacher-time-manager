import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:ed25519_edwards/ed25519_edwards.dart' as ed;
import 'package:path/path.dart' as p;
import 'update_trust.dart';
import '../../data/remote/cloud_client.dart';

/// 更新器确认可以接手后写入此文件，主程序看到后才退出。
const updateReadyFileName = 'accepted.txt';

bool safeUpdatePath(String path) {
  if (path.length > 200 || !RegExp(r'^[a-zA-Z0-9_./-]+$').hasMatch(path))
    return false;
  if (path.split('/').any((s) =>
      s.isEmpty ||
      s == '.' ||
      s == '..' ||
      s.endsWith('.') ||
      RegExp(r'^(con|prn|aux|nul|com[0-9]|lpt[0-9])(\.|$)',
              caseSensitive: false)
          .hasMatch(s))) return false;
  return path == 'teacher_time_manager.exe' ||
      path == 'ttm_updater.exe' ||
      RegExp(r'^[\w-]+\.dll$', caseSensitive: false).hasMatch(path) ||
      path.startsWith('data/');
}

class UpdateManifest {
  UpdateManifest._(this.envelope, this.data);
  final Map<String, dynamic> envelope, data;
  int get build => data['build'] as int;
  String get version => data['version'] as String;
  String get notes => data['notes'] as String;
  List<Map<String, dynamic>> get files => (data['files'] as List)
      .map((v) => Map<String, dynamic>.from(v as Map))
      .toList();
  static UpdateManifest verify(Map<String, dynamic> envelope,
      {String publicKey = updatePublicKey}) {
    final encoded = envelope['payload'];
    if (encoded is! String || encoded.length > 2 * 1024 * 1024)
      throw const FormatException('更新清单过大或格式无效');
    final bytes = base64Decode(encoded);
    if (!ed.verify(
        ed.PublicKey(base64Decode(publicKey)),
        Uint8List.fromList(bytes),
        base64Decode(envelope['signature'] as String)))
      throw const FormatException('更新签名验证失败');
    final data = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    if (data['format'] != 'ttm-update-v1' ||
        data['platform'] != 'windows-x64' ||
        data['build'] is! int ||
        (data['build'] as int) < 1 ||
        data['version'] is! String ||
        !RegExp(r'^\d+\.\d+\.\d+$').hasMatch(data['version'] as String) ||
        data['notes'] is! String ||
        (data['notes'] as String).length > 10000 ||
        data['files'] is! List) throw const FormatException('更新版本或平台无效');
    final result = UpdateManifest._(envelope, data), paths = <String>{};
    var total = 0;
    if (result.files.isEmpty || result.files.length > 10000)
      throw const FormatException('更新清单无效');
    for (final f in result.files) {
      if (f['path'] is! String ||
          !safeUpdatePath(f['path'] as String) ||
          !paths.add((f['path'] as String).toLowerCase()) ||
          f['size'] is! int ||
          (f['size'] as int) < 0 ||
          (f['size'] as int) > 256 * 1024 * 1024 ||
          f['sha256'] is! String ||
          !RegExp(r'^[a-f0-9]{64}$').hasMatch(f['sha256'] as String))
        throw const FormatException('更新文件清单无效');
      total += f['size'] as int;
    }
    if (total > 1024 * 1024 * 1024 ||
        !paths.containsAll(
            ['teacher_time_manager.exe', 'ttm_updater.exe', 'data/app.so']))
      throw const FormatException('更新包不完整或过大');
    return result;
  }
}

Future<String> updateFileHash(File file) async =>
    (await sha256.bind(file.openRead()).first).toString();

/// Disallow junctions/symlinks, including ancestors, before reading or writing.
void checkUpdateTarget(String root, String relative) {
  if (!safeUpdatePath(relative)) throw const FormatException('更新路径无效');
  var current = p.absolute(root);
  final ancestry = <String>[];
  while (p.dirname(current) != current) {
    ancestry.add(current);
    current = p.dirname(current);
  }
  for (final item in ancestry) {
    if (FileSystemEntity.typeSync(item, followLinks: false) ==
        FileSystemEntityType.link)
      throw const FileSystemException('更新路径不能包含链接');
  }
  current = p.absolute(root);
  for (final part in relative.split('/')) {
    current = p.join(current, part);
    if (FileSystemEntity.typeSync(current, followLinks: false) ==
        FileSystemEntityType.link)
      throw const FileSystemException('更新路径不能包含链接');
  }
}

Future<void> prepareUpdate(
    UpdateManifest manifest,
    Uri base,
    Directory installed,
    Directory staging,
    void Function(int, int, String) progress) async {
  final total = manifest.files.fold<int>(0, (n, f) => n + (f['size'] as int));
  var completed = 0;
  var http = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  HandshakeRelay? relay;
  var compatibleHandshake = false;
  try {
    for (final f in manifest.files) {
      final name = f['path'] as String,
          sha = f['sha256'] as String,
          size = f['size'] as int;
      checkUpdateTarget(installed.path, name);
      checkUpdateTarget(staging.path, name);
      final target = File(p.join(staging.path, name));
      target.parent.createSync(recursive: true);
      final local = File(p.join(installed.path, name));
      if (target.existsSync() &&
          target.lengthSync() == size &&
          await updateFileHash(target) == sha) {
        completed += size;
        progress(completed, total, name);
        continue;
      }
      if (local.existsSync() &&
          local.lengthSync() == size &&
          await updateFileHash(local) == sha) {
        await local.copy(target.path);
        completed += size;
        progress(completed, total, name);
        continue;
      }
      final part = File('${target.path}.part');
      for (var attempt = 0;; attempt++) {
        try {
          if (compatibleHandshake) {
            http.close(force: true);
            await relay?.close();
            relay = await HandshakeRelay.open(base);
            http = HttpClient()
              ..connectionTimeout = const Duration(seconds: 15);
            http.connectionFactory = relay.connect;
          }
          if (FileSystemEntity.typeSync(part.path, followLinks: false) ==
              FileSystemEntityType.link)
            throw const FileSystemException('下载暂存文件不能为链接');
          if (part.existsSync() && part.lengthSync() >= size) part.deleteSync();
          var offset = part.existsSync() ? part.lengthSync() : 0;
          final request = await http
              .getUrl(base.resolve('/v1/updates/files/$sha'))
              .timeout(const Duration(seconds: 20));
          request.followRedirects = false;
          if (offset > 0) request.headers.set('Range', 'bytes=$offset-');
          final response =
              await request.close().timeout(const Duration(seconds: 45));
          if (response.statusCode != 200 && response.statusCode != 206)
            throw HttpException('更新下载失败：${response.statusCode}');
          if (response.statusCode == 200) offset = 0;
          if (response.statusCode == 206 &&
              response.headers.value('content-range') !=
                  'bytes $offset-${size - 1}/$size')
            throw const FormatException('更新分块范围错误');
          final sink = part.openWrite(
              mode: offset > 0 ? FileMode.append : FileMode.write);
          var count = offset;
          try {
            await for (final bytes
                in response.timeout(const Duration(seconds: 45))) {
              count += bytes.length;
              if (count > size) throw const FormatException('更新文件长度超限');
              sink.add(bytes);
              progress(completed + count, total, name);
            }
          } finally {
            await sink.close();
          }
          if (count != size) throw const HttpException('更新连接提前结束');
          if (await updateFileHash(part) != sha) {
            if (part.existsSync()) part.deleteSync();
            throw const FormatException('更新文件校验失败，请重新下载');
          }
          if (target.existsSync()) target.deleteSync();
          part.renameSync(target.path);
          break;
        } catch (error) {
          final transient = error is SocketException ||
              error is HandshakeException ||
              error is TimeoutException ||
              error is HttpException;
          if (!transient || attempt >= 2) rethrow;
          if (base.scheme == 'https' &&
              (error is HandshakeException || error is SocketException)) {
            compatibleHandshake = true;
          }
          http.close(force: true);
          http = HttpClient()..connectionTimeout = const Duration(seconds: 15);
          await Future<void>.delayed(Duration(seconds: attempt + 1));
        }
      }
      completed += size;
      progress(completed, total, name);
    }
    File(p.join(staging.path, 'manifest.json'))
        .writeAsStringSync(jsonEncode(manifest.envelope), flush: true);
  } finally {
    http.close(force: true);
    await relay?.close();
  }
}
