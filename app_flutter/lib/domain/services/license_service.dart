import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:ed25519_edwards/ed25519_edwards.dart' as ed;

import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/domain/models/license.dart';

List<int> _hexDecode(String hex) {
  final trimmed = hex.trim();
  if (trimmed.length % 2 != 0) {
    throw const AppException('无效十六进制');
  }
  return [
    for (var i = 0; i < trimmed.length; i += 2)
      int.parse(trimmed.substring(i, i + 2), radix: 16),
  ];
}

String deviceFingerprint({
  required String host,
  required String user,
}) {
  final raw = 'ttm-device|${host.trim()}|${user.trim()}';
  return sha256.convert(utf8.encode(raw)).toString();
}

String currentDeviceFingerprint() {
  final host = Platform.environment['COMPUTERNAME'] ??
      Platform.environment['HOSTNAME'] ??
      'unknown-host';
  final user = Platform.environment['USERNAME'] ??
      Platform.environment['USER'] ??
      'unknown-user';
  return deviceFingerprint(host: host, user: user);
}

Map<String, Object?> canonicalLicensePayload(Map<String, Object?> payload) {
  return {
    'licenseId': payload['licenseId'] ?? '',
    'product': payload['product'] ?? '',
    'edition': payload['edition'] ?? '',
    'scopeType': payload['scopeType'] ?? '',
    'issuedTo': payload['issuedTo'] ?? '',
    'schoolNote': payload['schoolNote'] ?? '',
    'issuedAt': payload['issuedAt'] ?? '',
    'expiresAt': payload['expiresAt'] ?? '',
    'termMonths': payload['termMonths'] ?? 0,
    'maxDevices': payload['maxDevices'] ?? 0,
    'deviceBinding': payload['deviceBinding'] ?? '',
    'minAppVersion': payload['minAppVersion'],
    'features': payload['features'] is List
        ? [for (final item in payload['features'] as List) '$item']
        : <String>[],
    'notes': payload['notes'] ?? '',
  };
}

void verifyLicenseDocument(Map<String, Object?> doc) {
  final formatVersion = doc['formatVersion'];
  if (formatVersion != 1) {
    throw AppException('不支持的授权格式 formatVersion: $formatVersion');
  }
  final kid = '${doc['kid'] ?? ''}';
  final payloadRaw = doc['payload'];
  if (payloadRaw is! Map) {
    throw const AppException('授权文件缺少 payload');
  }
  final payload = canonicalLicensePayload(payloadRaw.cast<String, Object?>());
  if (payload['product'] != licenseProductId) {
    throw const AppException('授权产品不匹配');
  }
  final scope = '${payload['scopeType']}';
  if (scope != 'person' && scope != 'school' && scope != 'device') {
    throw AppException('不支持的授权范围: $scope');
  }
  final term = payload['termMonths'];
  final termMonths = term is int ? term : int.tryParse('$term') ?? 0;
  if (termMonths != 1 && termMonths != 6) {
    throw const AppException('授权期限须为 1 或 6 个月');
  }
  if (kid != licensePrimaryKid) {
    throw AppException('未知签发密钥 kid=$kid');
  }
  final signature = '${doc['signature'] ?? ''}'.trim();
  late final List<int> sigBytes;
  try {
    sigBytes = base64.decode(signature);
  } catch (_) {
    throw const AppException('授权文件签名无法解析');
  }
  final pub = Uint8List.fromList(_hexDecode(licensePrimaryPublicKeyHex));
  final message = utf8.encode(jsonEncode(payload));
  final ok = ed.verify(
    ed.PublicKey(pub),
    Uint8List.fromList(message),
    Uint8List.fromList(sigBytes),
  );
  if (!ok) {
    throw const AppException('授权文件签名校验失败，请向管理员重新签发。');
  }
}

int? parseRfc3339Seconds(String value) {
  final parsed = DateTime.tryParse(value.trim());
  if (parsed == null) return null;
  return parsed.toUtc().millisecondsSinceEpoch ~/ 1000;
}

int calendarDaysBetweenSecs(int fromSecs, int toSecs) {
  return (toSecs ~/ 86400) - (fromSecs ~/ 86400);
}

class LicenseService {
  LicenseService({
    required this.storeFile,
    this.clock = const SystemAppClock(),
    this.appVersion = licenseAppVersion,
    String Function()? fingerprint,
  }) : fingerprint = fingerprint ?? currentDeviceFingerprint;

  final File storeFile;
  final AppClock clock;
  final String appVersion;
  final String Function() fingerprint;
  bool get isCloud => false;

  LicenseStatus getStatus() => _evaluate();

  LicenseStatus importFromText(String text) {
    late final Map<String, Object?> doc;
    try {
      final decoded = jsonDecode(text.trim());
      if (decoded is! Map) {
        throw const AppException('授权文件不是有效 JSON 对象');
      }
      doc = decoded.cast<String, Object?>();
    } on AppException {
      rethrow;
    } catch (error) {
      throw AppException('授权文件无法解析: $error');
    }
    verifyLicenseDocument(doc);
    final store = _loadStore();
    store['licenseDocument'] = doc;
    store['activatedAt'] = clock.now().toUtc().toIso8601String();
    _saveStore(store);
    return _evaluate();
  }

  Future<LicenseStatus> importFromPath(String path) async {
    final file = File(path);
    if (!await file.exists()) {
      throw const AppException('找不到授权文件');
    }
    return importFromText(await file.readAsString());
  }

  LicenseStatus clear() {
    final store = _loadStore();
    store['licenseDocument'] = null;
    store['activatedAt'] = null;
    store['knownDevices'] = <String>[];
    _saveStore(store);
    return _evaluate();
  }

  void assertCanWriteSchedule() {
    final status = getStatus();
    if (status.canWriteSchedule) return;
    throw AppException(
      '当前未获有效授权，排课数据无法保存或修改。\n${status.message}',
      code: 'LICENSE',
    );
  }

  LicenseStatus _evaluate() {
    final store = _loadStore();
    final now = clock.now().toUtc();
    final nowSecs = now.millisecondsSinceEpoch ~/ 1000;
    final lastSeen = parseRfc3339Seconds('${store['lastSeenAt'] ?? ''}');
    if (lastSeen != null &&
        nowSecs + licenseClockRollbackToleranceSecs < lastSeen) {
      return _status(
        store: store,
        state: LicenseState.clockRollback,
        canWrite: false,
        message: '检测到系统时间回拨，排课写入已暂停。请校正系统时间。',
      );
    }
    store['lastSeenAt'] = now.toIso8601String();
    String? deviceWarning;
    final doc = store['licenseDocument'];
    if (doc is! Map) {
      _saveStore(store);
      return _status(
        store: store,
        state: LicenseState.missing,
        canWrite: false,
        message: '未导入授权文件。请在设置中导入管理员签发的 .ttmlic。',
      );
    }
    final document = doc.cast<String, Object?>();
    try {
      verifyLicenseDocument(document);
    } on AppException catch (error) {
      _saveStore(store);
      return _status(
        store: store,
        state: LicenseState.invalid,
        canWrite: false,
        message: error.message,
      );
    }
    final payloadRaw = document['payload'];
    final payload = payloadRaw is Map
        ? payloadRaw.cast<String, Object?>()
        : <String, Object?>{};
    final minApp = '${payload['minAppVersion'] ?? ''}'.trim();
    if (minApp.isNotEmpty && _versionCmp(appVersion, minApp) < 0) {
      _saveStore(store);
      return _status(
        store: store,
        state: LicenseState.updateRequired,
        canWrite: false,
        message: '当前软件版本过低，授权要求 v$minApp。请先更新软件。',
        license: _view(payload),
      );
    }
    final binding = '${payload['deviceBinding'] ?? ''}';
    if (binding != 'none') {
      final deviceId = '${store['deviceId'] ?? ''}';
      final known = [
        for (final item in (store['knownDevices'] as List? ?? const []))
          '$item',
      ];
      if (!known.contains(deviceId) && deviceId.isNotEmpty) {
        known.add(deviceId);
      }
      store['knownDevices'] = known;
      final maxDevices = payload['maxDevices'] is int
          ? payload['maxDevices'] as int
          : int.tryParse('${payload['maxDevices']}') ?? 1;
      final allowed = maxDevices < 1 ? 1 : maxDevices;
      if (known.length > allowed) {
        deviceWarning = '本授权最多 $allowed 台设备，当前已记录 ${known.length} 台。';
      }
    }
    final expires = parseRfc3339Seconds('${payload['expiresAt'] ?? ''}');
    if (expires == null) {
      _saveStore(store);
      return _status(
        store: store,
        state: LicenseState.invalid,
        canWrite: false,
        message: '授权到期时间无效。',
      );
    }
    final graceEnd = expires + licenseGraceDays * 86400;
    final remaining = calendarDaysBetweenSecs(nowSecs, expires);
    if (nowSecs <= expires) {
      _saveStore(store);
      return _status(
        store: store,
        state: LicenseState.valid,
        canWrite: true,
        message: '授权有效。',
        license: _view(payload),
        daysRemaining: remaining < 0 ? 0 : remaining,
        graceDaysRemaining: licenseGraceDays,
        deviceWarning: deviceWarning,
      );
    }
    if (nowSecs <= graceEnd) {
      final graceLeft = calendarDaysBetweenSecs(nowSecs, graceEnd);
      _saveStore(store);
      return _status(
        store: store,
        state: LicenseState.grace,
        canWrite: true,
        message:
            '授权已于 ${payload['expiresAt']} 到期，宽限还剩 ${graceLeft < 0 ? 0 : graceLeft} 天。',
        license: _view(payload),
        daysRemaining: 0,
        graceDaysRemaining: graceLeft < 0 ? 0 : graceLeft,
        deviceWarning: deviceWarning,
      );
    }
    _saveStore(store);
    return _status(
      store: store,
      state: LicenseState.expired,
      canWrite: false,
      message: '授权已过期，请联系管理员续期。',
      license: _view(payload),
      deviceWarning: deviceWarning,
    );
  }

  LicenseStatus _status({
    required Map<String, Object?> store,
    required LicenseState state,
    required bool canWrite,
    required String message,
    LicensePayloadView? license,
    int daysRemaining = 0,
    int graceDaysRemaining = 0,
    String? deviceWarning,
  }) {
    return LicenseStatus(
      state: state,
      canEnterMain: true,
      canWriteSchedule: canWrite,
      message: message,
      license: license,
      daysRemaining: daysRemaining,
      graceDaysRemaining: graceDaysRemaining,
      deviceId: '${store['deviceId'] ?? ''}',
      deviceWarning: deviceWarning,
      packageVersion: '${store['packageVersion'] ?? appVersion}',
      packageInstalledAt: '${store['packageInstalledAt'] ?? ''}',
      versionCheckConfigured: false,
      contactHint: '',
    );
  }

  LicensePayloadView _view(Map<String, Object?> payload) {
    return LicensePayloadView(
      licenseId: '${payload['licenseId'] ?? ''}',
      scopeType: '${payload['scopeType'] ?? ''}',
      issuedTo: '${payload['issuedTo'] ?? ''}',
      schoolNote: '${payload['schoolNote'] ?? ''}',
      issuedAt: '${payload['issuedAt'] ?? ''}',
      expiresAt: '${payload['expiresAt'] ?? ''}',
      termMonths: payload['termMonths'] is int
          ? payload['termMonths'] as int
          : int.tryParse('${payload['termMonths']}') ?? 0,
      maxDevices: payload['maxDevices'] is int
          ? payload['maxDevices'] as int
          : int.tryParse('${payload['maxDevices']}') ?? 0,
      deviceBinding: '${payload['deviceBinding'] ?? ''}',
      edition: '${payload['edition'] ?? ''}',
      notes: '${payload['notes'] ?? ''}',
      features: payload['features'] is List
          ? [for (final item in payload['features'] as List) '$item']
          : const [],
    );
  }

  Map<String, Object?> _loadStore() {
    final nowIso = clock.now().toUtc().toIso8601String();
    Map<String, Object?> store;
    if (storeFile.existsSync()) {
      try {
        final decoded = jsonDecode(storeFile.readAsStringSync());
        store = decoded is Map
            ? decoded.cast<String, Object?>()
            : <String, Object?>{};
      } catch (_) {
        store = <String, Object?>{};
      }
    } else {
      store = <String, Object?>{};
    }
    // A copied store must identify the machine currently running the app.
    store['deviceId'] = fingerprint();
    if ('${store['packageVersion'] ?? ''}' != appVersion) {
      store['packageVersion'] = appVersion;
      store['packageInstalledAt'] = nowIso;
    }
    if ('${store['packageInstalledAt'] ?? ''}'.trim().isEmpty) {
      store['packageInstalledAt'] = nowIso;
    }
    store['knownDevices'] ??= <String>[];
    return store;
  }

  void _saveStore(Map<String, Object?> store) {
    storeFile.parent.createSync(recursive: true);
    storeFile.writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert(store),
    );
  }

  int _versionCmp(String a, String b) {
    List<int> parts(String value) => value
        .trim()
        .replaceFirst(RegExp(r'^v'), '')
        .split('.')
        .map((item) => int.tryParse(item) ?? 0)
        .toList();
    final pa = parts(a);
    final pb = parts(b);
    final len = pa.length > pb.length ? pa.length : pb.length;
    for (var i = 0; i < len; i++) {
      final x = i < pa.length ? pa[i] : 0;
      final y = i < pb.length ? pb[i] : 0;
      if (x != y) return x.compareTo(y);
    }
    return 0;
  }
}
