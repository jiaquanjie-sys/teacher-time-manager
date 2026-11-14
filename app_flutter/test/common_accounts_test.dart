import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:teacher_time_manager/data/remote/remembered_login.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  test('multiple accounts retain separate passwords and optional remembering',
      () async {
    final store = RememberedLogin('https://example.com');
    await store.save('13800000001', 'first-password');
    await store.rememberAccount('13800000001', '同名', 'one', 'first-password');
    await store.save('13800000002', 'second-password');
    await store.rememberAccount('13800000002', '同名', 'two', 'second-password');
    expect((await store.accounts()).length, 2);
    expect((await store.accounts()).last['password'], 'first-password');
    await store.clearActive();
    await store.rememberAccount('13800000003', '第三人', 'three', null);
    expect(await store.read(), isNull);
    expect((await store.accounts()).first.containsKey('password'), false);
    expect((await store.accounts())[1]['password'], 'second-password');
    await store.clearPassword('13800000001');
    expect((await store.accounts()).last.containsKey('password'), false);
    await store.forget('13800000002');
    expect((await store.accounts()).length, 2);
    expect(
        await RememberedLogin('https://other.example.com').accounts(), isEmpty);
  });
  test(
      'old single-account credentials migrate and changed identifiers deduplicate by ID',
      () async {
    final store = RememberedLogin('https://example.com');
    FlutterSecureStorage.setMockInitialValues(
        {store.key: '{"email":"old@example.com","password":"secret"}'});
    expect((await store.accounts()).single['password'], 'secret');
    await store.rememberAccount('old@example.com', '旧账号', 'one', 'secret');
    await store.rememberAccount('13800000001', '旧账号', 'one', 'secret');
    expect((await store.accounts()).single['email'], '13800000001');
  });
}
