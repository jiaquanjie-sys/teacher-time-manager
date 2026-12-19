import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:teacher_time_manager/app/cloud_gate.dart';
import 'package:teacher_time_manager/app/account_session.dart';
import 'package:teacher_time_manager/core/paths/app_paths.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';

class LocalGateClient extends CloudClient {
  LocalGateClient() : super('https://example.com');
  final calls = <String>[];
  Completer<Map<String, dynamic>>? profileResponse;
  @override
  Future<Map<String, dynamic>> request(String method, String path,
      [Map<String, dynamic>? payload]) async {
    calls.add('$method $path');
    if (path == '/v1/profile' && profileResponse != null) return profileResponse!.future;
    if (path == '/v1/login') return {
      'userId': '00000000-0000-0000-0000-000000000001',
      'token': 'synthetic-token',
      'profile': {'needsProfile': false},
      'active': false, 'expiresAt': '2000-01-01',
    };
    throw CloudFailure('Synthetic unavailable endpoint', 401);
  }
}

class CountingAccountStore extends VerifiedAccountStore {
  CountingAccountStore(super.address);
  int loginWrites = 0;
  @override
  Future<void> recordLogin(CloudClient client, {Map<String, dynamic>? profile}) {
    loginWrites++;
    return super.recordLogin(client, profile: profile);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  late LocalGateClient client;
  late VerifiedAccountStore store;
  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    temp = await Directory.systemTemp.createTemp('public-gate-');
    client = LocalGateClient();
    store = VerifiedAccountStore(client.base.origin);
  });
  tearDown(() async => temp.delete(recursive: true));

  Widget gate() => MaterialApp(home: CloudGate(
    address: client.base.origin,
    paths: DesktopAppPaths(documentsDir: temp, applicationSupportDir: temp),
    clientFactory: (_) => client, localAccounts: store,
    builder: (_, __, logout) => Scaffold(body: TextButton(
      onPressed: logout, child: const Text('Local workspace'))),
  ));

  testWidgets('first use remains at login; account login starts no business requests', (tester) async {
    await tester.pumpWidget(gate());
    await tester.pumpAndSettle();
    expect(find.text('Local workspace'), findsNothing);
    await tester.enterText(find.byType(TextField).at(0), 'synthetic-user');
    await tester.enterText(find.byType(TextField).at(1), 'synthetic-password');
    await tester.tap(find.byType(Checkbox).last);
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '登录'));
    await tester.pumpAndSettle();
    expect(find.text('Local workspace'), findsOneWidget);
    expect(client.calls, ['POST /v1/login']);
    expect(await store.restore(), isNotNull);
    await tester.tap(find.text('Local workspace'));
    await tester.pumpAndSettle();
    expect(find.text('Local workspace'), findsNothing);
    expect(await store.restore(), isNull);
  });

  testWidgets('restart with expired token enters local workspace without password or business sync', (tester) async {
    client.userId = '00000000-0000-0000-0000-000000000001';
    client.token = 'expired-token';
    await store.recordLogin(client);
    await tester.pumpWidget(gate());
    await tester.pumpAndSettle();
    expect(find.text('Local workspace'), findsOneWidget);
    expect(client.calls.where((call) => call != 'GET /v1/profile'), isEmpty);
    expect(await store.restore(), isNotNull);
  });
  testWidgets('background profile refresh never recreates local login proof', (tester) async {
    final counting = CountingAccountStore(client.base.origin);
    store = counting;
    client.userId = '00000000-0000-0000-0000-000000000001';
    client.token = 'synthetic-token';
    await store.recordLogin(client);
    client.profileResponse = Completer<Map<String, dynamic>>();
    await tester.pumpWidget(gate());
    await tester.pumpAndSettle();
    expect(find.text('Local workspace'), findsOneWidget);
    client.profileResponse!.complete({'needsProfile': false});
    await tester.pumpAndSettle();
    expect(counting.loginWrites, 1);
    await tester.tap(find.text('Local workspace'));
    await tester.pumpAndSettle();
    expect(await store.restore(), isNull);
  });}
