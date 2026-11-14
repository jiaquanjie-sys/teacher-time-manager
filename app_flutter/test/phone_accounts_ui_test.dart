import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_time_manager/app/cloud_gate.dart';
import 'package:teacher_time_manager/core/paths/account_paths.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/data/remote/remembered_login.dart';
import 'package:teacher_time_manager/modules/settings/ui/cloud_profile_panel.dart';

class ProfileStore extends RememberedLogin {
  ProfileStore(this.value) : super('https://example.com');
  Map<String, String>? value;
  @override
  Future<List<Map<String, String>>> accounts() async => value == null
      ? []
      : [
          {...value!, 'name': '', 'id': ''}
        ];
  @override
  Future<void> rememberAccount(
      String identifier, String name, String id, String? password) async {}
  @override
  Future<void> clearActive() async {
    value = null;
  }

  @override
  Future<void> clearPassword(String identifier) async {
    value = null;
  }

  @override
  Future<Map<String, String>?> read() async => value;
  @override
  Future<void> save(String identifier, String password) async {
    value = {'email': identifier, 'password': password};
  }

  @override
  Future<void> clear() async {
    value = null;
  }
}

class ProfileClient extends CloudClient {
  ProfileClient({this.legacy = false}) : super('https://example.com');
  final bool legacy;
  String? path;
  Map<String, dynamic>? payload;
  @override
  Future<Map<String, dynamic>> request(String method, String path,
      [Map<String, dynamic>? payload]) async {
    this.path = path;
    this.payload = payload;
    if (path == '/v1/profile')
      return {
        'userId': '00000000-0000-0000-0000-000000000001',
        'phone': payload?['phone'] ?? '13800000001',
        'realName': payload?['realName'] ?? '张三',
        'email': payload?['email'] ?? 'old@example.com',
        'needsProfile': false
      };
    return {
      'userId': '00000000-0000-0000-0000-000000000001',
      'token': 'test-token',
      'profile': {
        'phone': legacy ? '' : '13800000001',
        'realName': legacy ? '' : '张三',
        'email': legacy ? 'old@example.com' : '',
        'needsProfile': legacy
      }
    };
  }
}

void main() {
  Widget gate(ProfileClient api, ProfileStore store) => MaterialApp(
      home: CloudGate(
          address: 'https://example.com',
          paths: AccountPaths(Directory.systemTemp),
          rememberedLogin: store,
          clientFactory: (_) => api,
          builder: (paths, client, logout) =>
              const Scaffold(body: Text('进入原账号'))));
  testWidgets(
      'registration requires phone/name fields and submits them instead of email',
      (tester) async {
    final api = ProfileClient();
    final store = ProfileStore(null);
    await tester.pumpWidget(gate(api, store));
    await tester.pumpAndSettle();
    await tester.tap(find.text('没有账号，去注册'));
    await tester.pumpAndSettle();
    expect(find.text('手机号（必填）'), findsOneWidget);
    expect(find.text('真实姓名（必填）'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(0), '13800000001');
    await tester.enterText(find.byType(TextField).at(1), '张三');
    await tester.enterText(find.byType(TextField).at(2), 'long-user-password');
    await tester.tap(find.byType(Checkbox).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('注册并登录'));
    await tester.pumpAndSettle();
    expect(api.path, '/v1/register');
    expect(api.payload!['phone'], '13800000001');
    expect(api.payload!['realName'], '张三');
    expect(api.payload!.containsKey('email'), false);
    expect(find.text('进入原账号'), findsOneWidget);
  });
  testWidgets(
      'legacy login completes profile before workspace and updates remembered login to phone',
      (tester) async {
    final api = ProfileClient(legacy: true);
    final store = ProfileStore(
        {'email': 'old@example.com', 'password': 'long-user-password'});
    await tester.pumpWidget(gate(api, store));
    await tester.pumpAndSettle();
    expect(api.payload!['identifier'], 'old@example.com');
    expect(find.text('进入原账号'), findsNothing);
    await tester.enterText(find.byType(TextField).at(0), '13800000001');
    await tester.enterText(find.byType(TextField).at(1), '张三');
    await tester.enterText(find.byType(TextField).at(3), 'long-user-password');
    await tester.tap(find.text('保存并进入'));
    await tester.pumpAndSettle();
    expect(api.path, '/v1/profile');
    expect(store.value!['email'], '13800000001');
    expect(find.text('进入原账号'), findsOneWidget);
  });
  testWidgets('settings binds email and verifies current password',
      (tester) async {
    final api = ProfileClient();
    final store = ProfileStore(null);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child:
                    CloudProfilePanel(client: api, rememberedLogin: store)))));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(2), 'new@example.com');
    await tester.enterText(find.byType(TextField).at(3), 'long-user-password');
    await tester.tap(find.text('保存账号资料'));
    await tester.pumpAndSettle();
    expect(api.payload!['email'], 'new@example.com');
    expect(api.payload!['password'], 'long-user-password');
    expect(store.value, null);
  });
}
