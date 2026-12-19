import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/domain/models/license.dart';
import 'package:teacher_time_manager/domain/services/license_service.dart';
import 'offline_lease.dart';

/// No persisted entitlement can be edited to enable membership. Time advances
/// from the last server response using a monotonic clock, not the PC wall clock.
///
/// A verified member keeps local editing for [offlineWriteGrace] after a
/// network failure. That window cannot pass the server-confirmed expiry or the
/// longer [grace] freshness limit. Login rejection and an explicit server
/// denial end it immediately. [debugElapse] only moves this clock forward.
class CloudMembership extends ChangeNotifier {
  CloudMembership(this.client,
      {this.grace = const Duration(hours: 24),
      this.offlineWriteGrace = const Duration(hours: 1),
      this.requestDeadline = const Duration(seconds: 25)});
  final CloudClient client;
  final Duration grace;
  final Duration offlineWriteGrace;
  final Duration requestDeadline;
  final Stopwatch elapsed = Stopwatch();
  Duration _forward = Duration.zero;
  int? expiresAt;
  int serverTime = 0;
  bool known = false, suspended = false, offline = false, denied = false;
  bool _onlineVerified = false;
  bool trialEligible = false, showExpiryReminder = false;
  String? reminderDay;
  Future<void> Function()? openRedeem;
  VoidCallback? onVerified;
  int _transientFailures = 0;
  String? _refreshDetail;
  Duration get verifiedFor => elapsed.elapsed + _forward;
  int get verifiedElapsedMilliseconds => verifiedFor.inMilliseconds;
  int get remainingDays => expiresAt == null
      ? 0
      : ((expiresAt! - serverTime - verifiedElapsedMilliseconds) / 86400000)
          .ceil()
          .clamp(0, 99999);
  /// Test-only. Advances the monotonic clock and can only shorten rights.
  void debugElapse(Duration by) {
    if (by <= Duration.zero) return;
    _forward += by;
    _notifyIfChanged();
  }
  bool _disposed = false;
  Timer? _timer;
  bool _refreshing = false;
  Future<void>? _inFlight;
  final Stopwatch _attemptWatch = Stopwatch();
  Duration _retryAfter = const Duration(seconds: 60);
  String? _lastNotification;
  bool get refreshing => _refreshing;
  String? get refreshDetail => _refreshDetail;
  void _notifyIfChanged() {
    if (_disposed) return;
    final state = '$known/$denied/$suspended/$offline/$expiresAt/'
        '$trialEligible/$showExpiryReminder/$reminderDay/$canWrite/$remainingDays/'
        '$_refreshing/$_refreshDetail/$_transientFailures/$showNetworkNotice/'
        '$showCommercePrompt';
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
    // A stored lease may open the cached workspace. It is not a fresh online
    // verification, so it does not start the offline editing window.
    _onlineVerified = false;
    offlineDeadline=lease['expires'] as int;
    offline=true;
    _notifyIfChanged();
  }
  bool get offlineEditAllowed =>
      offline && _onlineVerified && verifiedFor < offlineWriteGrace;
  bool get canWrite =>
      entitled &&
      !syncReadOnly &&
      !updateReadOnly &&
      (!offline || offlineEditAllowed);
  bool get offlineWriteExpired =>
      _onlineVerified &&
      offline &&
      !denied &&
      !suspended &&
      known &&
      expiresAt != null &&
      serverTime + verifiedElapsedMilliseconds < expiresAt! &&
      verifiedFor >= offlineWriteGrace;
  bool get showNetworkNotice => canWrite && offline;
  bool get showCommercePrompt =>
      !updateReadOnly &&
      !syncReadOnly &&
      !suspended &&
      !denied &&
      !offline &&
      known &&
      (expiresAt == null ||
          serverTime + verifiedElapsedMilliseconds >= expiresAt!);
  String get networkNotice {
    final reason = _refreshDetail;
    const base = '网络异常，修改已保存在本机，尚未同步到云端。';
    if (refreshing) return '正在重新验证会员状态…修改仍保存在本机。';
    if (reason == null || reason.isEmpty) return base;
    return '$base$reason';
  }
  bool get entitled =>
      known &&
      !denied &&
      !suspended &&
      expiresAt != null &&
      serverTime + verifiedElapsedMilliseconds < expiresAt! &&
      (offlineDeadline==null || serverTime+verifiedElapsedMilliseconds<offlineDeadline!) &&
      verifiedFor < grace;
  String get message {
    if (updateReadOnly) return '正在下载必须安装的更新，当前资料只读';
    if (syncReadOnly) return '同步尚未恢复，当前资料只读';
    if (suspended) return '账号会员已停用，请联系管理员';
    if (denied) return '登录已失效，请重新登录后再编辑';
    if (!known) return '会员状态尚未验证，请联网刷新';
    if (expiresAt == null) return '尚未开通会员，请兑换授权码';
    if (serverTime + verifiedElapsedMilliseconds >= expiresAt!) {
      return '会员已到期，资料仍可查看和导出';
    }
    if (verifiedFor >= grace) return '离线授权已到期，请联网验证；已有资料和草稿仍保留';
    if (offlineWriteExpired) return '离线编辑宽限已结束，请联网验证。已有修改仍保存在本机';
    if (offline) return networkNotice;
    final date = DateTime.fromMillisecondsSinceEpoch(expiresAt!).toLocal();
    return '会员有效至 ${date.toString().split('.').first}';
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
    _onlineVerified = true;
    _transientFailures = 0;
    _forward = Duration.zero;
    elapsed
      ..reset()
      ..start();
    _notifyIfChanged();
  }

  Future<void> refresh() => _refresh(manual: false);

  /// Waits for an in-flight check. If that check failed, runs one new attempt.
  Future<void> refreshManually() => _refresh(manual: true);

  Future<void> onAppResumed() {
    _retryAfter = Duration.zero;
    return refresh();
  }

  bool _hardDenial(Object error) =>
      error is CloudFailure && (error.status == 401 || error.status == 403);

  String _failureText(Object error) {
    if (error is CloudFailure && error.message.trim().isNotEmpty) {
      return error.message.trim();
    }
    if (error is TimeoutException) return '云端连接超时，请检查网络后重试';
    return '无法连接云端，请检查网络后重试';
  }

  void _scheduleNext(Duration wait) {
    _retryAfter = wait;
    _attemptWatch
      ..reset()
      ..start();
  }

  Duration _backoff() {
    const seconds = [15, 30, 60];
    final index = (_transientFailures - 1).clamp(0, seconds.length - 1);
    return Duration(seconds: seconds[index]);
  }

  Future<void> _refresh({required bool manual}) async {
    if (_disposed) return;
    final current = _inFlight;
    if (current != null) {
      await current;
      if (!manual || _disposed || !offline || denied) return;
      if (_inFlight != null) return;
    }
    late final Future<void> tracked;
    tracked = _refreshBody(manual: manual).whenComplete(() {
      if (identical(_inFlight, tracked)) _inFlight = null;
    });
    _inFlight = tracked;
    await tracked;
  }

  Future<void> _refreshBody({required bool manual}) async {
    if (_disposed) return;
    _refreshing = true;
    _refreshDetail = null;
    _notifyIfChanged();
    final wasOffline = offline;
    try {
      final state = await client
          .request('GET', '/v1/membership')
          .timeout(requestDeadline, onTimeout: () {
        throw CloudFailure('云端连接超时，请检查网络后重试');
      });
      if (_disposed) return;
      accept(state);
      _refreshDetail = manual ? '会员状态已更新' : null;
      _scheduleNext(const Duration(seconds: 60));
      if (wasOffline) {
        try {
          onVerified?.call();
        } catch (_) {/* Sync restore must not undo a verified membership. */}
      }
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
      _refreshDetail = _failureText(e);
      if (_hardDenial(e)) {
        denied = true;
        if (client.userId != null) {
          try { await OfflineLease(client.base.origin).revoke(client.userId!); } catch (_) {}
        }
      } else {
        _transientFailures++;
      }
      _scheduleNext(_hardDenial(e) ? const Duration(seconds: 60) : _backoff());
    } finally {
      _refreshing = false;
      _notifyIfChanged();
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
    if (!_attemptWatch.isRunning) _attemptWatch.start();
    _timer ??= Timer.periodic(const Duration(seconds: 10), (_) {
      _notifyIfChanged();
      if (_disposed || _inFlight != null) return;
      if (_attemptWatch.elapsed >= _retryAfter) unawaited(refresh());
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
