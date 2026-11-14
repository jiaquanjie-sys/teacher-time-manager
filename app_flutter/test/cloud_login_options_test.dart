import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_time_manager/app/cloud_gate.dart';
import 'package:teacher_time_manager/core/paths/app_paths.dart';
import 'package:teacher_time_manager/data/remote/remembered_login.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';

class FakeLogin extends RememberedLogin {
  FakeLogin(this.saved) : super('https://example.com');
  Map<String, String>? saved;
  @override
  Future<List<Map<String, String>>> accounts() async => saved == null
      ? []
      : [
          {...saved!, 'name': '', 'id': ''}
        ];
  @override
  Future<void> rememberAccount(
      String identifier, String name, String id, String? password) async {}
  @override
  Future<void> clearActive() async {
    saved = null;
  }

  @override
  Future<void> clearPassword(String identifier) async {
    saved = null;
  }

  @override
  Future<Map<String, String>?> read() async => saved;
  @override
  Future<void> save(String email, String password) async {
    saved = {'email': email, 'password': password};
  }

  @override
  Future<void> clear() async {
    saved = null;
  }
}

class LoginClient extends CloudClient {
  LoginClient({this.fail = false}) : super('https://example.com');
  final bool fail;
  int calls = 0;
  @override
  Future<Map<String, dynamic>> request(String method, String path,
      [Map<String, dynamic>? payload]) async {
    calls++;
    expect(path, '/v1/login');
    expect(payload!['password'], 'saved-password');
    if (fail) throw CloudFailure('密码已失效', 401);
    return {
      'userId': '00000000-0000-0000-0000-000000000001',
      'token': 'test-token'
    };
  }
}

class CommonLogin extends FakeLogin {
  CommonLogin() : super(null);
  @override
  Future<List<Map<String, String>>> accounts() async => [
    {'email': 'first@example.com', 'name': '常用甲', 'id': 'first'},
    {'email': 'second@example.com', 'name': '常用乙', 'id': 'second', 'password': 'saved-password'},
  ];
}

void main() {
  Widget gate(FakeLogin store, LoginClient client) => MaterialApp(
          home: CloudGate(
        address: 'https://example.com',
        rememberedLogin: store,
        clientFactory: (_) => client,
        paths: DesktopAppPaths(
            documentsDir: Directory.systemTemp,
            applicationSupportDir: Directory.systemTemp),
        builder: (paths, client, logout) => Scaffold(
            body: TextButton(onPressed: logout, child: const Text('退出测试账号'))),
      ));
  testWidgets('account selection only auto logs in when its password is saved', (tester) async {
    final store = CommonLogin();
    final client = LoginClient();
    await tester.pumpWidget(gate(store, client));
    await tester.pumpAndSettle();
    expect(client.calls, 0);
    await tester.tap(find.textContaining('常用甲'));
    await tester.pumpAndSettle();
    expect(client.calls, 0);
    expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text, 'first@example.com');
    await tester.tap(find.textContaining('常用乙'));
    await tester.pumpAndSettle();
    expect(client.calls, 1);
    expect(find.text('退出测试账号'), findsOneWidget);
  });
  testWidgets(
      'remembered credentials log in automatically; explicit logout stays signed out',
      (tester) async {
    final store =
        FakeLogin({'email': 'test@example.com', 'password': 'saved-password'});
    final client = LoginClient();
    await tester.pumpWidget(gate(store, client));
    await tester.pumpAndSettle();
    expect(client.calls, 1);
    expect(find.text('退出测试账号'), findsOneWidget);
    await tester.tap(find.text('退出测试账号'));
    await tester.pumpAndSettle();
    expect(client.calls, 1);
    expect(find.text('登录云端账号'), findsOneWidget);
    await tester.tap(find.text('记住账号密码'));
    await tester.pumpAndSettle();
    expect(store.saved, isNull);
  });
  testWidgets(
      'failed automatic login returns to editable form without retry loop',
      (tester) async {
    final store =
        FakeLogin({'email': 'test@example.com', 'password': 'saved-password'});
    final client = LoginClient(fail: true);
    await tester.pumpWidget(gate(store, client));
    await tester.pumpAndSettle();
    expect(client.calls, 1);
    expect(find.textContaining('密码已失效'), findsOneWidget);
    expect(
        tester.widget<TextField>(find.byType(TextField).first).enabled, true);
    expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '登录'))
            .onPressed,
        isNotNull);
  });
  testWidgets('first login still requires consent and does not auto log in',
      (tester) async {
    final client = LoginClient();
    await tester.pumpWidget(gate(FakeLogin(null), client));
    await tester.pumpAndSettle();
    expect(client.calls, 0);
    expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '登录'))
            .onPressed,
        isNull);
  });
  test('remembered credentials are isolated by server origin', () {
    expect(RememberedLogin('https://one.example.com').key,
        isNot(RememberedLogin('https://two.example.com').key));
    expect(RememberedLogin('https://one.example.com/path').key,
        RememberedLogin('https://one.example.com').key);
  });
}
