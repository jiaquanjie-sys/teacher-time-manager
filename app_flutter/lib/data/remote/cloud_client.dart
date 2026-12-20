import 'dart:convert';
import 'dart:io';
import 'dart:async';

import 'package:teacher_time_manager/domain/services/sync_request_budget.dart';

const protocolGeneration = '2026-12-06';

String get devicePlatform {
  if (Platform.isWindows) return 'windows';
  if (Platform.isMacOS) return 'macos';
  if (Platform.isAndroid) return 'android';
  if (Platform.isIOS) return 'ios';
  throw UnsupportedError('无法确认设备类别');
}

class CloudFailure implements Exception {
  CloudFailure(this.message,
      [this.status = 0, this.code, this.unknown = false, this.retryAfter]);
  final String message;
  final int status;
  final String? code;
  /// True when the request may already have reached the server.
  final bool unknown;
  /// Server-declared wait before the next request, if any.
  final Duration? retryAfter;
  @override
  String toString() => message;
}

class CloudClient {
  CloudClient(String address) : base = Uri.parse(address) {
    if (base.scheme != 'https' &&
        !(base.scheme == 'http' &&
            ['127.0.0.1', 'localhost'].contains(base.host))) {
      throw CloudFailure('云端服务必须使用 HTTPS');
    }
    if (base.userInfo.isNotEmpty ||
        base.hasQuery ||
        base.hasFragment ||
        (base.path.isNotEmpty && base.path != '/')) {
      throw CloudFailure('请使用云端服务的根地址');
    }
  }
  final Uri base;
  String? token;
  String? userId;
  String? supportToken;

  /// Sent as X-TTM-App-Version / X-TTM-Schema. Without both, the server treats
  /// the client as the oldest supported schema.
  String? appVersion;
  int? schemaVersion;
  /// Stable workspace id of this computer. The server uses it to recognise the payroll device.
  String? deviceId;
  Map<String, dynamic>? offlineAuthorization;
  bool offlineReadOnly = false;
  /// Byte size of the most recent successful or failed HTTP response body.
  /// Used for startup diagnostics; never includes credentials.
  int? lastResponseBytes;
  String? _serverNow;
  int? _serverNowAtLocal;
  Duration requestTimeout = const Duration(seconds: 20);
  Duration connectionTimeout = const Duration(seconds: 8);
  /// A write echoes X-TTM-Server-Seen. Refresh it before this age so a long
  /// background stay does not fail the next save with a stale clock token.
  Duration serverSeenFreshness = const Duration(minutes: 4);
  bool get _serverSeenStale {
    if (_serverNow == null || _serverNowAtLocal == null) return true;
    return DateTime.now().millisecondsSinceEpoch - _serverNowAtLocal! >=
        serverSeenFreshness.inMilliseconds;
  }
  Future<Map<String, dynamic>> request(String method, String path,
      [Map<String, dynamic>? payload]) async {
    final writing = method != 'GET' && method != 'HEAD';
    if (writing && token != null && _serverSeenStale) {
      try {
        await _request('GET', '/health', null);
      } catch (_) {
        // Warm X-TTM-Server-Now when possible; the write still carries skew checks.
      }
    }
    try {
      return await _request(method, path, payload);
    } on HandshakeException {
      // Some network paths reset a full Dart TLS ClientHello. Retry only
      // handshake failures, before any HTTP request could have been sent.
      final relay = await HandshakeRelay.open(base);
      try {
        return await _request(method, path, payload, relay: relay);
      } finally {
        relay.destroy();
      }
    } on SocketException {
      throw CloudFailure('无法连接云端，请检查网络后重试');
    }
  }

  Future<Map<String, dynamic>> _request(
      String method, String path, Map<String, dynamic>? payload,
      {HandshakeRelay? relay}) async {
    final client = HttpClient()
      ..connectionTimeout = connectionTimeout;
    var opened = false;
    if (relay != null) client.connectionFactory = relay.connect;
    final operation = (() async {
      try {
        final req = await client.openUrl(method, base.resolve(path));
        opened = true;
        if (token != null) req.headers.set('Authorization', 'Bearer $token');
        if (supportToken != null && path.startsWith('/v1/support/')) {
          req.headers.set('X-TTM-Support-Token', supportToken!);
        }
        if (appVersion != null)
          req.headers.set('X-TTM-App-Version', appVersion!);
        if (schemaVersion != null) {
          req.headers.set('X-TTM-Schema', '$schemaVersion');
        }
        if (deviceId != null && deviceId!.isNotEmpty) {
          req.headers.set('X-TTM-Device-Id', deviceId!);
        }
        req.headers.set('X-TTM-Protocol', protocolGeneration);
        req.headers.set('X-TTM-Platform', devicePlatform);
        req.headers.set(
            'X-TTM-Client-Now', '${DateTime.now().millisecondsSinceEpoch}');
        if (_serverNow != null) {
          req.headers.set('X-TTM-Server-Seen', _serverNow!);
        }
        if (payload != null) {
          req.headers.contentType = ContentType.json;
          req.add(utf8.encode(jsonEncode(payload)));
        }
        final res = await req.close();
        final bytes = <int>[];
        await for (final part in res) {
          bytes.addAll(part);
          if (bytes.length > 21 * 1024 * 1024) throw CloudFailure('云端资料过大');
        }
        lastResponseBytes = bytes.length;
        final issued = res.headers.value('x-ttm-server-now');
        if (issued != null && issued.isNotEmpty) {
          _serverNow = issued;
          _serverNowAtLocal = DateTime.now().millisecondsSinceEpoch;
        }
        final result = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
        if (res.statusCode >= 400) {
          throw CloudFailure(
              result['message'] as String? ?? '云端请求失败',
              res.statusCode,
              result['code'] as String?,
              false,
              parseRetryAfterHeader(res.headers.value('retry-after')));
        }
        return result;
      } finally {
        client.close(force: true);
      }
    })();
    // The timed-out socket can still complete later. Observe it so the next
    // request is not blocked and the late error is not unhandled.
    unawaited(operation.then((_) {}, onError: (_) {}));
    try {
      return await operation.timeout(requestTimeout, onTimeout: () {
        client.close(force: true);
        throw TimeoutException('cloud request');
      });
    } on CloudFailure {
      rethrow;
    } on HandshakeException {
      if (relay == null) rethrow;
      throw CloudFailure('云端安全连接失败，请检查网络或稍后重试');
    } on SocketException {
      // Android can report a TLS reset as SocketException rather than
      // HandshakeException. openUrl has not returned, so no HTTP request could
      // have been transmitted; the same safe handshake-only retry applies.
      if (!opened && relay == null && base.scheme == 'https') {
        throw const HandshakeException('Cloud connection establishment failed');
      }
      throw CloudFailure('无法连接云端，请检查网络后重试', 0, null, opened);
    } on TimeoutException {
      throw CloudFailure('云端连接超时，请检查网络后重试', 0, null, opened);
    } on FormatException {
      throw CloudFailure('云端响应格式无效，请稍后重试', 0, null, opened);
    } on HttpException {
      throw CloudFailure('云端连接中断，请稍后重试', 0, null, opened);
    } catch (_) {
      throw CloudFailure('无法连接云端，请检查网络后重试', 0, null, opened);
    } finally {
      client.close(force: true);
    }
  }
}

/// A request-scoped, loopback-only byte relay. TLS remains end-to-end and
/// SecureSocket still verifies the original hostname using trusted roots.
class HandshakeRelay {
  HandshakeRelay(this.server, this.target) {
    server.listen((socket) {
      if (_accepted || _closed) {
        socket.destroy();
        return;
      }
      _accepted = true;
      unawaited(_forward(socket));
    });
  }
  final ServerSocket server;
  final Uri target;
  final List<Socket> _sockets = [];
  bool _closed = false, _accepted = false;
  static Future<HandshakeRelay> open(Uri target) async => HandshakeRelay(
      await ServerSocket.bind(InternetAddress.loopbackIPv4, 0), target);

  Future<void> _forward(Socket local) async {
    _sockets.add(local);
    try {
      final remote = await Socket.connect(target.host, target.port,
          timeout: const Duration(seconds: 15));
      if (_closed) {
        remote.destroy();
        return;
      }
      _sockets.add(remote);
      unawaited(_copy(remote, local));
      var first = true;
      await for (final bytes in local) {
        if (first) {
          first = false;
          for (var i = 0; i < bytes.length; i += 32) {
            remote.add(bytes.sublist(i, (i + 32).clamp(0, bytes.length)));
            await remote.flush();
            await Future<void>.delayed(const Duration(milliseconds: 5));
          }
        } else {
          remote.add(bytes);
        }
      }
      remote.destroy();
    } catch (_) {
      local.destroy();
    }
  }

  Future<void> _copy(Socket source, Socket destination) async {
    try {
      await for (final bytes in source) {
        destination.add(bytes);
      }
    } catch (_) {/* The request reports the TLS/network error. */} finally {
      destination.destroy();
    }
  }

  Future<ConnectionTask<Socket>> connect(
      Uri url, String? proxyHost, int? proxyPort) async {
    final task =
        await Socket.startConnect(InternetAddress.loopbackIPv4, server.port);
    final secured = task.socket.then((socket) {
      if (_closed) {
        socket.destroy();
        throw const SocketException('Request closed');
      }
      _sockets.add(socket);
      return SecureSocket.secure(socket, host: target.host);
    });
    return ConnectionTask.fromSocket(secured, task.cancel);
  }

  /// Never waits on the listening socket. A stuck close used to leave membership
  /// refresh running, so later manual refreshes returned without doing anything.
  void destroy() {
    if (_closed) return;
    _closed = true;
    for (final socket in List<Socket>.of(_sockets)) {
      try {
        socket.destroy();
      } catch (_) {}
    }
    unawaited(server.close().then((_) {}, onError: (_) {}));
  }

  Future<void> close() async {
    destroy();
  }
}
