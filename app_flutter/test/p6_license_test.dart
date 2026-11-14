import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/domain/models/license.dart';
import 'package:teacher_time_manager/domain/services/license_service.dart';

void main() {
  late Directory temp;
  late LicenseService service;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('ttm-lic-');
    service = LicenseService(
      storeFile: File('${temp.path}/license-store.json'),
      clock: FixedAppClock(DateTime.utc(2026, 8, 15, 12)),
      fingerprint: () => 'dev-aaa',
    );
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  test('missing license allows app but blocks schedule write', () {
    final status = service.getStatus();
    expect(status.state, LicenseState.missing);
    expect(status.canEnterMain, isTrue);
    expect(status.canWriteSchedule, isFalse);
    expect(
      () => service.assertCanWriteSchedule(),
      throwsA(isA<AppException>()),
    );
  });

  test('invalid signature document is rejected', () {
    expect(
      () => service.importFromText('''
{
  "formatVersion": 1,
  "kid": "primary",
  "payload": {
    "licenseId": "x",
    "product": "teacher-time-manager",
    "edition": "std",
    "scopeType": "person",
    "issuedTo": "张三",
    "schoolNote": "",
    "issuedAt": "2026-01-01T00:00:00Z",
    "expiresAt": "2026-12-01T00:00:00Z",
    "termMonths": 6,
    "maxDevices": 1,
    "deviceBinding": "soft",
    "minAppVersion": null,
    "features": [],
    "notes": ""
  },
  "signature": "AAAA"
}
'''),
      throwsA(isA<AppException>()),
    );
  });

  test('device fingerprint is stable', () {
    expect(
      deviceFingerprint(host: 'PC', user: 'Ada'),
      deviceFingerprint(host: 'PC', user: 'Ada'),
    );
    expect(
      deviceFingerprint(host: 'PC', user: 'Ada'),
      isNot(deviceFingerprint(host: 'PC', user: 'Bob')),
    );
  });

  test('copied license store reports the current device fingerprint', () {
    service.storeFile
        .writeAsStringSync('{"deviceId":"copied-device","knownDevices":[]}');
    expect(service.getStatus().deviceId, 'dev-aaa');
  });

  test('valid .ttmlic from tools/licenses unlocks schedule write', () {
    final file = _sampleLicense('dev-internal.ttmlic');
    expect(file.existsSync(), isTrue);
    final status = service.importFromText(file.readAsStringSync());
    expect(status.state, LicenseState.valid);
    expect(status.canWriteSchedule, isTrue);
    expect(status.license?.issuedTo, '内部测试');
  });

  test('expired .ttmlic is readable but blocks write after grace', () {
    final expiredService = LicenseService(
      storeFile: File('${temp.path}/license-store-expired.json'),
      clock: FixedAppClock(DateTime.utc(2028, 1, 1)),
      fingerprint: () => 'dev-aaa',
    );
    final file = _sampleLicense('expired-unauthorized.ttmlic');
    expect(file.existsSync(), isTrue);
    final status = expiredService.importFromText(file.readAsStringSync());
    expect(status.canEnterMain, isTrue);
    expect(status.canWriteSchedule, isFalse);
    expect(status.state, LicenseState.expired);
  });
}

File _sampleLicense(String name) {
  final fromApp = File('../tools/licenses/$name');
  if (fromApp.existsSync()) return fromApp;
  return File('tools/licenses/$name');
}
