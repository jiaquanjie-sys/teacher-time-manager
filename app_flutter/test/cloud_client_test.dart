import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';

void main() {
  test('a reset after receiving a mutation never retries the request',
      () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var requests = 0;
    final listener = server.listen((request) async {
      requests++;
      await utf8.decoder.bind(request).join();
      final socket = await request.response.detachSocket(writeHeaders: false);
      socket.destroy();
    });
    try {
      final client = CloudClient('http://127.0.0.1:${server.port}');
      await expectLater(client.request('PUT', '/v1/snapshot', {'revision': 1}),
          throwsA(isA<CloudFailure>()));
      expect(requests, 1);
    } finally {
      await listener.cancel();
      await server.close(force: true);
    }
  });
  test('TLS compatibility retries once and never sends plaintext credentials',
      () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    var connections = 0;
    final received = <int>[];
    final sockets = <Socket>[];
    final listener = server.listen((socket) {
      connections++;
      sockets.add(socket);
      socket.listen((bytes) {
        received.addAll(bytes);
        socket.destroy();
      }, onError: (_) {});
    });
    try {
      final client = CloudClient('https://127.0.0.1:${server.port}');
      await expectLater(
          client.request('POST', '/v1/login', {
            'email': 'private@example.com',
            'password': 'never-send-plaintext'
          }),
          throwsA(isA<CloudFailure>().having((e) => e.status, 'status', 0)));
      expect(connections, 2);
      expect(received, isNotEmpty);
      expect(received.first, 22); // TLS handshake record, not HTTP.
      expect(utf8.decode(received, allowMalformed: true),
          isNot(contains('never-send-plaintext')));
    } finally {
      for (final socket in sockets) {
        socket.destroy();
      }
      await listener.cancel();
      await server.close();
    }
  });
  test('cloud client refuses plaintext remote servers and embedded credentials',
      () {
    expect(
        () => CloudClient('http://example.com'), throwsA(isA<CloudFailure>()));
    expect(() => CloudClient('https://user:secret@example.com'),
        throwsA(isA<CloudFailure>()));
    expect(() => CloudClient('https://example.com/api'),
        throwsA(isA<CloudFailure>()));
    expect(CloudClient('https://example.com').base.host, 'example.com');
  });
  test('a timed out request finishes and the next request can succeed', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var hits = 0;
    final listener = server.listen((request) async {
      hits++;
      if (hits == 1) {
        await Future<void>.delayed(const Duration(seconds: 2));
        try {
          request.response.write(jsonEncode({'late': true}));
          await request.response.close();
        } catch (_) {}
        return;
      }
      request.response.headers.set('X-TTM-Server-Now', '1000');
      request.response.write(jsonEncode({'ok': true}));
      await request.response.close();
    });
    final client = CloudClient('http://127.0.0.1:${server.port}')
      ..requestTimeout = const Duration(milliseconds: 200);
    try {
      await expectLater(client.request('GET', '/v1/membership'),
          throwsA(isA<CloudFailure>().having((e) => e.message, 'message', contains('超时'))));
      final body = await client.request('GET', '/health');
      expect(body['ok'], true);
      expect(hits, greaterThanOrEqualTo(2));
    } finally {
      await listener.cancel();
      await server.close(force: true);
    }
  });
  test('a write refreshes a stale server clock before the mutation', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final paths = <String>[];
    final listener = server.listen((request) async {
      paths.add(request.uri.path);
      await utf8.decoder.bind(request).join();
      request.response.headers.set('X-TTM-Server-Now', '1700000000000');
      request.response.write(jsonEncode({'ok': true}));
      await request.response.close();
    });
    final client = CloudClient('http://127.0.0.1:${server.port}')
      ..token = 'session'
      ..serverSeenFreshness = Duration.zero;
    try {
      await client.request('GET', '/v1/membership');
      paths.clear();
      await client.request('POST', '/v2/sync/push', {'operationId': 'abcdefghijklmnop'});
      expect(paths, ['/health', '/v2/sync/push']);
    } finally {
      await listener.cancel();
      await server.close(force: true);
    }
  });
  test('cloud client declares app and schema versions only when configured',
      () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final seen = <List<String?>>[];
    final listener = server.listen((request) async {
      seen.add([
        request.headers.value('X-TTM-App-Version'),
        request.headers.value('X-TTM-Schema')
      ]);
      request.response.write(jsonEncode({'ok': true}));
      await request.response.close();
    });
    final client = CloudClient('http://127.0.0.1:${server.port}');
    try {
      await client.request('GET', '/v1/snapshot');
      client
        ..appVersion = '0.2.34'
        ..schemaVersion = 49;
      await client.request('POST', '/v2/sync/pull', {'cursor': 0});
      expect(seen, [
        [null, null],
        ['0.2.34', '49']
      ]);
    } finally {
      await listener.cancel();
      await server.close(force: true);
    }
  });
  test('cloud client sends bearer token and preserves conflict errors',
      () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final listener = server.listen((request) async {
      if (request.uri.path == '/health') {
        request.response.headers.set('X-TTM-Server-Now', '1000');
        request.response.write(jsonEncode({'ok': true}));
        await request.response.close();
        return;
      }
      expect(request.headers.value('Authorization'), 'Bearer test-token');
      final payload = jsonDecode(await utf8.decoder.bind(request).join());
      expect(payload['revision'], 3);
      request.response.statusCode = 409;
      request.response.write(jsonEncode({'message': 'conflict preserved'}));
      await request.response.close();
    });
    final client = CloudClient('http://127.0.0.1:${server.port}')
      ..token = 'test-token';
    try {
      await expectLater(
          client.request('PUT', '/v1/snapshot', {'revision': 3}),
          throwsA(isA<CloudFailure>()
              .having((e) => e.status, 'status', 409)
              .having((e) => e.message, 'message', 'conflict preserved')));
    } finally {
      await listener.cancel();
      await server.close(force: true);
    }
  });
  test('timeout_after_send_is_marked_unknown', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final listener = server.listen((request) async {
      if (request.uri.path == '/health') {
        request.response.headers.set('X-TTM-Server-Now', '1000');
        request.response.write(jsonEncode({'ok': true}));
        await request.response.close();
        return;
      }
      await utf8.decoder.bind(request).join();
      await Future<void>.delayed(const Duration(seconds: 2));
      request.response.write(jsonEncode({'ok': true}));
      await request.response.close();
    });
    final client = CloudClient('http://127.0.0.1:${server.port}')
      ..token = 'test-token'
      ..requestTimeout = const Duration(milliseconds: 200);
    try {
      await expectLater(
          client.request('POST', '/v2/sync/push', {'operationId': 'abcdefghijklmnop'}),
          throwsA(isA<CloudFailure>()
              .having((e) => e.unknown, 'unknown', isTrue)));
    } finally {
      await listener.cancel();
      await server.close(force: true);
    }
  });
  test('preserves_server_code', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final listener = server.listen((request) async {
      if (request.uri.path == '/health') {
        request.response.headers.set('X-TTM-Server-Now', '1000');
        request.response.write(jsonEncode({'ok': true}));
        await request.response.close();
        return;
      }
      await utf8.decoder.bind(request).join();
      request.response.statusCode = 409;
      request.response.write(jsonEncode({
        'message': '重复操作内容不一致',
        'code': 'E_OPERATION_REUSED',
      }));
      await request.response.close();
    });
    final client = CloudClient('http://127.0.0.1:${server.port}')
      ..token = 'test-token';
    try {
      await expectLater(
          client.request('POST', '/v2/sync/push', {'operationId': 'abcdefghijklmnop'}),
          throwsA(isA<CloudFailure>()
              .having((e) => e.status, 'status', 409)
              .having((e) => e.message, 'message', '重复操作内容不一致')
              .having((e) => e.code, 'code', 'E_OPERATION_REUSED')));
    } finally {
      await listener.cancel();
      await server.close(force: true);
    }
  });
  test('preserves_server_code_and_retry_after', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final listener = server.listen((request) async {
      request.response.statusCode = 429;
      request.response.headers.set('Retry-After', '17');
      request.response.write(
          jsonEncode({'message': '请求过于频繁，请稍后重试', 'code': 'E_RATE_LIMIT'}));
      await request.response.close();
    });
    final client = CloudClient('http://127.0.0.1:${server.port}');
    try {
      await expectLater(
          client.request('GET', '/v1/membership'),
          throwsA(isA<CloudFailure>()
              .having((e) => e.status, 'status', 429)
              .having((e) => e.code, 'code', 'E_RATE_LIMIT')
              .having((e) => e.retryAfter, 'retryAfter',
                  const Duration(seconds: 17))));
    } finally {
      await listener.cancel();
      await server.close(force: true);
    }
  });
}
