import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:teacher_time_manager/app/account_session.dart';
import 'package:teacher_time_manager/app/workspace_access.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  const address = 'https://example.com';
  const id = '00000000-0000-0000-0000-000000000001';

  test('no verified login cannot enter or write', () async {
    final store = VerifiedAccountStore(address);
    expect(await store.restore(), isNull);
    final account = AccountSession(accountId: id, client: CloudClient(address),
      logout: () {}, hasVerifiedLogin: false);
    final access = LocalWorkspaceAccess(account, isReadOnly: () => false);
    expect(access.canWrite, isFalse);
    expect(access.assertCanWrite, throwsStateError);
  });

  test('verified free account survives restart and expired token without business requests', () async {
    final client = CountingClient(address)..userId = id..token = 'expired-synthetic-token';
    await VerifiedAccountStore(address).recordLogin(client,
      profile: {'active': false, 'suspended': true, 'expiresAt': '2000-01-01'});
    final restored = await VerifiedAccountStore(address).restore();
    expect(restored, isNotNull);
    expect(restored!.accountId, id);
    final account = AccountSession(accountId: id, client: client,
      logout: () {}, hasVerifiedLogin: true);
    final access = LocalWorkspaceAccess(account, isReadOnly: () => false);
    access.assertCanWrite();
    expect(client.requests, isEmpty);
  });

  test('logout removes only the corresponding server and account qualification', () async {
    final first = CloudClient(address)..userId = id..token = 'synthetic';
    final other = CloudClient('https://other.example.com')..userId = id..token = 'synthetic';
    await VerifiedAccountStore(address).recordLogin(first);
    await VerifiedAccountStore(other.base.origin).recordLogin(other);
    await VerifiedAccountStore(address).forget(id);
    expect(await VerifiedAccountStore(address).restore(), isNull);
    expect(await VerifiedAccountStore(other.base.origin).restore(), isNotNull);
  });

  test('read-only database and revoked session remain blocked', () {
    final account = AccountSession(accountId: id, client: CloudClient(address),
      logout: () {}, hasVerifiedLogin: true);
    var readOnly = true;
    final access = LocalWorkspaceAccess(account, isReadOnly: () => readOnly);
    expect(access.assertCanWrite, throwsStateError);
    readOnly = false;
    access.assertCanWrite();
    account.revokeLocalAccess();
    expect(access.assertCanWrite, throwsStateError);
  });

  test('unidentified or unauthenticated clients cannot create qualification', () async {
    final store = VerifiedAccountStore(address);
    await expectLater(store.recordLogin(CloudClient(address)), throwsStateError);
    expect(await store.restore(), isNull);
  });
}

class CountingClient extends CloudClient {
  CountingClient(super.address);
  final requests = <String>[];
  @override
  Future<Map<String, dynamic>> request(String method, String path,
      [Map<String, dynamic>? payload]) async {
    requests.add('$method $path');
    throw CloudFailure('Synthetic offline failure');
  }
}
