import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:teacher_time_manager/core/paths/app_paths.dart';

void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('ttm-paths-');
  });

  tearDown(() async {
    if (await temp.exists()) {
      await temp.delete(recursive: true);
    }
  });

  test('Windows uses Documents/TeacherTimeManager/data.db', () async {
    final documents = Directory(p.join(temp.path, 'Documents'));
    final support = Directory(p.join(temp.path, 'AppSupport'));
    final paths = DesktopAppPaths(
      documentsDir: documents,
      applicationSupportDir: support,
      platform: HostPlatform.windows,
    );

    final dataDir = await paths.dataDir();
    final db = await paths.dbFile();
    final logDir = await paths.logDir();

    expect(p.basename(dataDir.path), 'TeacherTimeManager');
    expect(dataDir.parent.path, documents.path);
    expect(p.basename(db.path), 'data.db');
    expect(db.parent.path, dataDir.path);
    expect(p.basename(logDir.path), 'logs');
    expect(
      p.join(documents.path, 'TeacherTimeManager', 'data.db'),
      db.path,
    );
    final license = await paths.licenseStoreFile();
    expect(p.basename(license.path), 'license-store.json');
    expect(license.parent.path, dataDir.path);
  });

  test('macOS defaults to Application Support when no copied db', () async {
    final documents = Directory(p.join(temp.path, 'Documents'));
    final support = Directory(p.join(temp.path, 'Application Support'));
    final paths = DesktopAppPaths(
      documentsDir: documents,
      applicationSupportDir: support,
      platform: HostPlatform.macos,
    );

    final dataDir = await paths.dataDir();
    expect(dataDir.path, p.join(support.path, 'TeacherTimeManager'));
  });

  test('macOS prefers Documents copy when data.db exists', () async {
    final documents = Directory(p.join(temp.path, 'Documents'));
    final support = Directory(p.join(temp.path, 'Application Support'));
    final copied = File(
      p.join(documents.path, 'TeacherTimeManager', 'data.db'),
    );
    await copied.parent.create(recursive: true);
    await copied.writeAsBytes([0, 1, 2]);

    final paths = DesktopAppPaths(
      documentsDir: documents,
      applicationSupportDir: support,
      platform: HostPlatform.macos,
    );

    final dataDir = await paths.dataDir();
    final db = await paths.dbFile();
    expect(dataDir.path, p.join(documents.path, 'TeacherTimeManager'));
    expect(db.path, copied.path);
  });
}

