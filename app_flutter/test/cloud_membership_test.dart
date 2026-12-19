import 'dart:async';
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
  int membershipGets = 0;
  int failGets = 0;
  Future<void>? pauseGet;
  @override
  Future<Map<String, dynamic>> request(String method, String path,
      [Map<String, dynamic>? payload]) async {
    if (method == 'GET' && path == '/v1/membership') {
      membershipGets++;
      final paused = pauseGet;
      pauseGet = null;
      if (paused != null) await paused;
      if (failGets > 0) {
        failGets--;
        throw failure ?? CloudFailure('无法连接云端，请检查网络后重试');
      }
      return state;
    }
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
      'one network failure keeps editing; auth, expiry and the grace end do not',
      () async {
    final api = FakeMembershipApi()
      ..state = {
        'serverTime': 1000,
        'expiresAt': 1000 + 10 * 86400000,
        'suspended': false
      };
    final member = CloudMembership(api, requestDeadline: const Duration(milliseconds: 40));
    addTearDown(member.dispose);
    await member.refresh();
    api.failGets = 1;
    await member.refresh();
    expect(member.canWrite, true);
    expect(member.offline, true);
    expect(member.showNetworkNotice, true);
    expect(member.message, contains('修改已保存在本机'));
    expect(member.message, isNot(contains('购买')));
    expect(member.showCommercePrompt, false);
    api.failGets = 5;
    await member.refresh();
    await member.refresh();
    expect(member.canWrite, true);
    member.debugElapse(const Duration(minutes: -5));
    expect(member.canWrite, true);
    member.debugElapse(const Duration(hours: 1));
    expect(member.canWrite, false);
    expect(member.offlineWriteExpired, true);
    expect(member.message, contains('离线编辑宽限已结束'));
    expect(member.showCommercePrompt, false);
  });
  test('authentication and explicit denial end the grace immediately', () async {
    final api = FakeMembershipApi();
    final member = CloudMembership(api);
    addTearDown(member.dispose);
    await member.refresh();
    api.failure = CloudFailure('登录已过期，请重新登录', 401);
    api.failGets = 1;
    await member.refresh();
    expect(member.canWrite, false);
    expect(member.denied, true);
    expect(member.message, contains('登录已失效'));
    expect(member.showCommercePrompt, false);
    api.failure = null;
    await member.refresh();
    expect(member.canWrite, true);
    expect(member.offline, false);
    expect(member.showNetworkNotice, false);
    api.failure = CloudFailure('账号会员已停用，请联系管理员', 403);
    api.failGets = 1;
    await member.refresh();
    expect(member.canWrite, false);
    expect(member.denied, true);
  });
  test('server expiry and suspension are not treated as a network grace', () async {
    final api = FakeMembershipApi();
    final member = CloudMembership(api);
    addTearDown(member.dispose);
    api.state = {
      'serverTime': 1000,
      'expiresAt': 1000 + 20 * 60 * 1000,
      'suspended': false
    };
    await member.refresh();
    api.failGets = 1;
    await member.refresh();
    expect(member.canWrite, true);
    member.debugElapse(const Duration(minutes: 21));
    expect(member.canWrite, false);
    expect(member.message, contains('会员已到期'));
    api.failure = null;
    api.failGets = 0;
    api.state = {
      'serverTime': 1000,
      'expiresAt': 1000 + 86400000,
      'suspended': true
    };
    await member.refresh();
    expect(member.canWrite, false);
    expect(member.suspended, true);
    expect(member.showCommercePrompt, false);
  });
  test('a stored offline lease does not grant editing', () async {
    final api = FakeMembershipApi();
    final member = CloudMembership(api);
    addTearDown(member.dispose);
    member.acceptOffline({
      'expires': 1000 + 86400000,
      'membershipExpires': 1000 + 86400000
    });
    expect(member.offline, true);
    expect(member.canWrite, false);
  });
  test('manual refresh waits, then retries once after a failed attempt', () async {
    final api = FakeMembershipApi();
    final member = CloudMembership(api);
    addTearDown(member.dispose);
    await member.refresh();
    final gate = Completer<void>();
    api.pauseGet = gate.future;
    api.failGets = 1;
    final first = member.refresh();
    final manual = member.refreshManually();
    expect(api.membershipGets, 2);
    gate.complete();
    await first;
    await manual;
    expect(api.membershipGets, 3);
    expect(member.offline, false);
    expect(member.canWrite, true);
    expect(member.refreshing, false);
  });
  test('a stuck membership request times out and can be refreshed again', () async {
    final api = FakeMembershipApi();
    final member = CloudMembership(api, requestDeadline: const Duration(milliseconds: 30));
    addTearDown(member.dispose);
    await member.refresh();
    api.pauseGet = Completer<void>().future;
    final stuck = member.refresh();
    await stuck;
    expect(member.refreshing, false);
    expect(member.canWrite, true);
    expect(member.offline, true);
    expect(member.refreshDetail, contains('超时'));
    await member.refreshManually();
    expect(member.offline, false);
    expect(member.canWrite, true);
    expect(member.refreshing, false);
  });
  test('returning to the foreground verifies again and clears the notice', () async {
    final api = FakeMembershipApi();
    final member = CloudMembership(api);
    addTearDown(member.dispose);
    await member.refresh();
    api.failGets = 1;
    await member.refresh();
    expect(member.showNetworkNotice, true);
    final before = api.membershipGets;
    await member.onAppResumed();
    expect(api.membershipGets, before + 1);
    expect(member.offline, false);
    expect(member.showNetworkNotice, false);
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
