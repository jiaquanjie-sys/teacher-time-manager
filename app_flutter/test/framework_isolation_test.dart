import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:crypto/crypto.dart';
import 'dart:convert';
import 'package:path/path.dart' as p;
import 'package:teacher_time_manager/core/paths/app_paths.dart';
import 'package:teacher_time_manager/data/remote/remembered_login.dart';
import 'package:teacher_time_manager/domain/services/offline_lease.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('official workspace keeps the TeacherTimeManager database', () async {
    final root = await Directory.systemTemp.createTemp('framework-isolation-');
    addTearDown(() => root.delete(recursive: true));
    final official = File(p.join(root.path, 'Documents', 'TeacherTimeManager', 'data.db'));
    await official.parent.create(recursive: true);
    await official.writeAsString('original-sentinel');
    for (final platform in [HostPlatform.windows, HostPlatform.macos]) {
      final paths = DesktopAppPaths(
        documentsDir: Directory(p.join(root.path, 'Documents')),
        applicationSupportDir: Directory(p.join(root.path, 'Support')),
        platform: platform,
      );
      final database = await paths.dbFile();
      expect(database.path, official.path);
      expect(p.basename(database.parent.path), 'TeacherTimeManager');
      expect(await official.readAsString(), 'original-sentinel');
    }
  });

  test('official login storage reuses TeacherTimeManager credentials', () async {
    const address = 'https://example.com';
    final origin = sha256.convert(utf8.encode(address)).toString();
    final officialKey = 'ttm.login.$origin';
    final officialValue = jsonEncode({'email': 'old@example.com', 'password': 'synthetic-only'});
    FlutterSecureStorage.setMockInitialValues({officialKey: officialValue});
    final login = RememberedLogin(address);
    expect(await login.read(), {'email': 'old@example.com', 'password': 'synthetic-only'});
    await login.save('new@example.com', 'synthetic-new');
    await login.clear();
    expect(await const FlutterSecureStorage().read(key: officialKey), isNull);
  });

  test('official offline lease reuses TeacherTimeManager device identity', () async {
    const address = 'https://example.com';
    final origin = sha256.convert(utf8.encode(address)).toString();
    final officialKey = 'ttm.offline.$origin.device';
    FlutterSecureStorage.setMockInitialValues({officialKey: 'old-device'});
    final lease = OfflineLease(address);
    expect(await lease.device(), 'old-device');
    expect(await const FlutterSecureStorage().read(key: officialKey), 'old-device');
  });
}
