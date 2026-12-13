import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/domain/services/cloud_membership.dart';

class FakeMembershipApi extends CloudClient {
  FakeMembershipApi() : super('https://example.com');
  Map<String, dynamic> state = {
    'serverTime': 1000,
    'expiresAt': 1000000,
    'suspended': false
  };
  CloudFailure? failure;
  @override
  Future<Map<String, dynamic>> request(String method, String path,
      [Map<String, dynamic>? payload]) async {
    if (failure != null) throw failure!;
    return state;
  }
}

void main() {
  test('server time and account expiry govern rights; legacy files are ignored',
      () async {
    final api = FakeMembershipApi();
    final member = CloudMembership(api);
    addTearDown(member.dispose);
    expect(member.canWrite, false);
    await member.refresh();
    expect(member.canWrite, true);
    final license = CloudLicenseService(
        membership: member, storeFile: File('unused-license-file'));
    expect(license.getStatus().canWriteSchedule, true);
    expect(() => license.importFromText('{}'), throwsA(isA<CloudFailure>()));
    api.state = {'serverTime': 1000, 'expiresAt': 1000, 'suspended': false};
    await member.refresh();
    expect(member.canWrite, false);
    expect(() => license.assertCanWriteSchedule(), throwsException);
  });
  test(
      'temporary network failure preserves short grace; authentication failures revoke it',
      () async {
    final api = FakeMembershipApi();
    final member = CloudMembership(api);
    addTearDown(member.dispose);
    await member.refresh();
    api.failure = CloudFailure('offline');
    await member.refresh();
    expect(member.canWrite, false);
    expect(member.offline, true);
    expect(member.message, '网络不可用，当前资料只读');
    api.failure = CloudFailure('expired session', 401);
    await member.refresh();
    expect(member.canWrite, false);
    api.failure = null;
    await member.refresh();
    expect(member.canWrite, true);
  });
  test('offline grace cannot extend expiry or suspended membership', () async {
    final api = FakeMembershipApi();
    final member = CloudMembership(api, grace: Duration.zero);
    addTearDown(member.dispose);
    await member.refresh();
    expect(member.canWrite, false);
    final other = CloudMembership(api);
    addTearDown(other.dispose);
    api.state = {'serverTime': 1000, 'expiresAt': 2000, 'suspended': true};
    await other.refresh();
    expect(other.canWrite, false);
    api.state = {'serverTime': 1000, 'expiresAt': null, 'suspended': false};
    await other.refresh();
    expect(other.canWrite, false);
    api.state = {'serverTime': 1000, 'expiresAt': 1000000, 'suspended': false};
    await other.redeem('test');
    expect(other.canWrite, true);
  });
}
