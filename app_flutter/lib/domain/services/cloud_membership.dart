import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/domain/models/license.dart';
import 'package:teacher_time_manager/domain/services/license_service.dart';
import 'offline_lease.dart';

/// No persisted entitlement can be edited to enable membership. Time advances
/// from the last server response using a monotonic clock, not the PC wall clock.
class CloudMembership extends ChangeNotifier {
  CloudMembership(this.client, {this.grace = const Duration(hours: 24)});
  final CloudClient client;
  final Duration grace;
  final Stopwatch elapsed = Stopwatch();
  int? expiresAt;
  int serverTime = 0;
  bool known = false, suspended = false, offline = false, denied = false;
  bool trialEligible = false, showExpiryReminder = false;
  String? reminderDay;
  Future<void> Function()? openRedeem;
  int get remainingDays => expiresAt == null
      ? 0
      : ((expiresAt! - serverTime - elapsed.elapsedMilliseconds) / 86400000)
          .ceil()
          .clamp(0, 99999);
  bool _disposed = false;
  Timer? _timer;
  bool _refreshing = false;
  String? _lastNotification;
  void _notifyIfChanged() {
    if (_disposed) return;
    final state = '$known/$denied/$suspended/$offline/$expiresAt/'
        '$trialEligible/$showExpiryReminder/$reminderDay/$canWrite/$remainingDays';
    if (state == _lastNotification) return;
    _lastNotification = state;
    notifyListeners();
  }
  bool syncReadOnly = false;

  /// 强制更新下载期间只能查看（方案 15.2）；待提交的本机修改保留，更新后照常提交。
  bool updateReadOnly = false;
  void setUpdateReadOnly(bool value) {
    updateReadOnly = value;
    _notifyIfChanged();
  }

  int? offlineDeadline;
  void acceptOffline(Map<String,dynamic> lease) {
    accept({'serverTime':DateTime.now().millisecondsSinceEpoch,
      'expiresAt':lease['membershipExpires'],'suspended':false});
    offlineDeadline=lease['expires'] as int;
    offline=true;
    _notifyIfChanged();
  }
  bool get canWrite => entitled && !offline && !syncReadOnly && !updateReadOnly;
  bool get entitled =>
      known &&
      !denied &&
      !suspended &&
      expiresAt != null &&
      serverTime + elapsed.elapsedMilliseconds < expiresAt! &&
      (offlineDeadline==null || serverTime+elapsed.elapsedMilliseconds<offlineDeadline!) &&
      elapsed.elapsed < grace;
  String get message {
    if (updateReadOnly) return '正在下载必须安装的更新，当前资料只读';
    if (syncReadOnly) return '同步尚未恢复，当前资料只读';
    if (suspended) return '账号会员已停用，请联系管理员';
    if (!known || denied) return '会员状态尚未验证，请联网刷新';
    if (expiresAt == null) return '尚未开通会员，请兑换授权码';
    if (serverTime + elapsed.elapsedMilliseconds >= expiresAt!) {
      return '会员已到期，资料仍可查看和导出';
    }
    if (elapsed.elapsed >= grace) return '离线授权已到期，请联网验证；已有资料和草稿仍保留';
    if (offline) return '网络不可用，当前资料只读';
    final date = DateTime.fromMillisecondsSinceEpoch(expiresAt!).toLocal();
    return '${offline ? '暂时离线 · ' : ''}会员有效至 ${date.toString().split('.').first}';
  }

  void accept(Map<String, dynamic> state) {
    if (_disposed) return;
    final time = state['serverTime'];
    final expiry = state['expiresAt'];
    if (time is! int ||
        (expiry != null && expiry is! int) ||
        state['suspended'] is! bool) {
      throw CloudFailure('会员状态格式无效');
    }
    serverTime = time;
    offlineDeadline = null;
    final previousExpiry = expiresAt;
    expiresAt = expiry as int?;
    trialEligible = state['trialEligible'] == true;
    if (previousExpiry != expiry ||
        expiry == null ||
        expiry <= time ||
        expiry - time > 7 * 86400000) {
      showExpiryReminder = false;
    }
    suspended = state['suspended'] as bool;
    known = true;
    denied = false;
    offline = false;
    elapsed
      ..reset()
      ..start();
    _notifyIfChanged();
  }

  Future<void> refresh() async {
    if (_refreshing || _disposed) return;
    _refreshing = true;
    try {
      accept(await client.request('GET', '/v1/membership'));
      if(client.userId!=null && entitled) {
        try { await OfflineLease(client.base.origin).refresh(client,client.userId!); }
        catch (_) { /* Lease refresh does not invalidate a valid online session. */ }
      }
      if (canWrite && remainingDays <= 7) {
        try {
          final reminder =
              await client.request('POST', '/v1/membership/reminder');
          if (!_disposed && reminder['show'] == true) {
            showExpiryReminder = true;
            reminderDay = reminder['day'] as String?;
            _notifyIfChanged();
          }
        } catch (_) {/* A reminder failure must not invalidate membership. */}
      }
    } catch (e) {
      offline = true;
      if (e is CloudFailure && [401, 403].contains(e.status)) denied = true;
      if(denied && client.userId!=null) {
        try { await OfflineLease(client.base.origin).revoke(client.userId!); } catch (_) {}
      }
      _notifyIfChanged();
    } finally {
      _refreshing = false;
    }
  }

  Future<void> redeem(String code) async {
    accept(
        await client.request('POST', '/v1/membership/redeem', {'code': code}));
  }

  Future<void> activateTrial() async {
    accept(await client.request('POST', '/v1/membership/trial'));
  }

  void dismissReminder() {
    showExpiryReminder = false;
    _notifyIfChanged();
  }

  void start() {
    _timer ??= Timer.periodic(const Duration(seconds: 10), (_) {
      _notifyIfChanged();
      if (elapsed.elapsed >= const Duration(minutes: 1)) unawaited(refresh());
    });
  }

  void rejectWrite() {
    denied = true;
    _notifyIfChanged();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    elapsed.stop();
    super.dispose();
  }
}

class CloudLicenseService extends LicenseService {
  CloudLicenseService({required this.membership, required super.storeFile});
  final CloudMembership membership;
  @override
  bool get isCloud => true;
  @override
  LicenseStatus getStatus() => LicenseStatus(
        state: membership.canWrite ? LicenseState.valid : LicenseState.expired,
        canEnterMain: true,
        canWriteSchedule: membership.canWrite,
        message: membership.message,
        license: null,
        daysRemaining: 0,
        graceDaysRemaining: 0,
        deviceId: '',
        deviceWarning: null,
        packageVersion: appVersion,
        packageInstalledAt: '',
        versionCheckConfigured: true,
        contactHint: '',
      );
  @override
  LicenseStatus importFromText(String text) =>
      throw CloudFailure('云端账号请通过顶部“兑换授权码”开通会员');
  @override
  Future<LicenseStatus> importFromPath(String path) async => importFromText('');
  @override
  LicenseStatus clear() => getStatus();
}
