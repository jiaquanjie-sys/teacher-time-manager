import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/domain/models/data_pack.dart';
import 'package:teacher_time_manager/domain/services/local_snapshot_replace.dart';

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('ttm-replace-');
  });

  tearDown(() async {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  Map<String, Object?> pack({
    Map<String, Object?>? tables,
    String? userId = 'me',
  }) =>
      {
        'format': dataPackFormat,
        'version': dataPackVersion,
        if (userId != null) 'userId': userId,
        'tables': tables ??
            {
              'tutoring_classes': <Object?>[],
              'tutoring_sessions': <Object?>[],
              'salary_institutions': <Object?>[],
            },
      };

  test('a snapshot without an account identity is rejected', () {
    expect(
      () => LocalSnapshotReplace.verifyPack(pack(userId: null), accountId: 'me'),
      throwsA(isA<AppException>().having(
          (error) => error.message, 'message', '云端快照不属于当前账号')),
    );
  });

  test('a snapshot that omits the core tables is rejected', () {
    expect(
      () => LocalSnapshotReplace.verifyPack(
        pack(tables: <String, Object?>{}),
        accountId: 'me',
      ),
      throwsA(isA<AppException>().having(
          (error) => error.message, 'message', '云端快照不完整')),
    );
  });

  test('a snapshot for another account is rejected', () {
    expect(
      () => LocalSnapshotReplace.verifyPack(pack(userId: 'other'), accountId: 'me'),
      throwsA(isA<AppException>().having(
          (error) => error.message, 'message', '云端快照不属于当前账号')),
    );
  });

  test('a lesson that points at a missing class is rejected', () {
    expect(
      () => LocalSnapshotReplace.verifyPack(
        pack(tables: {
          'tutoring_classes': <Object?>[],
          'tutoring_sessions': [
            {'id': 's1', 'class_id': 'missing'},
          ],
          'salary_institutions': <Object?>[],
        }),
        accountId: 'me',
      ),
      throwsA(isA<AppException>().having(
          (error) => error.message, 'message', '云端快照里的课次找不到对应班级')),
    );
  });

  test('a classless trial is accepted when the institution exists', () {
    LocalSnapshotReplace.verifyPack(
      pack(tables: {
        'salary_institutions': [
          {'id': 'inst-x'},
        ],
        'tutoring_classes': <Object?>[],
        'tutoring_sessions': [
          {'id': 's1', 'class_id': null, 'institution_id': 'inst-x'},
        ],
      }),
      accountId: 'me',
    );
  });

  test('a bad snapshot leaves the current database untouched', () async {
    final current = File('${dir.path}/data.db')..writeAsStringSync('local');
    final incoming = File('${dir.path}/${LocalSnapshotReplace.incomingName}')
      ..writeAsStringSync('remote');
    File('${dir.path}/${LocalSnapshotReplace.receiptName}').writeAsStringSync(
      jsonEncode({
        'accountId': 'me',
        'revision': 3,
        'sha256': 'not-the-file',
        'generation': LocalSnapshotReplace.generation,
      }),
    );

    expect(await LocalSnapshotReplace.commitIfStaged(dir), isFalse);
    expect(current.readAsStringSync(), 'local');
    expect(incoming.existsSync(), isFalse);
    expect(Directory('${dir.path}/recovery').existsSync(), isFalse);
  });

  test('a crash that leaves only the retiring database restores it', () async {
    final current = File('${dir.path}/data.db');
    final retiring = File('${dir.path}/${LocalSnapshotReplace.retiringName}')
      ..writeAsStringSync('safe-local');
    expect(await LocalSnapshotReplace.commitIfStaged(dir), isFalse);
    expect(current.readAsStringSync(), 'safe-local');
    expect(retiring.existsSync(), isFalse);
  });

  test('a verified snapshot replaces the database and keeps no backup', () async {
    final incoming = File('${dir.path}/${LocalSnapshotReplace.incomingName}')
      ..writeAsStringSync('remote');
    File('${dir.path}/data.db').writeAsStringSync('local');
    File('${dir.path}/data.db-wal').writeAsStringSync('old-journal');
    File('${dir.path}/${LocalSnapshotReplace.receiptName}').writeAsStringSync(
      jsonEncode({
        'accountId': 'me',
        'revision': 4,
        'sha256': sha256.convert(incoming.readAsBytesSync()).toString(),
        'generation': LocalSnapshotReplace.generation,
      }),
    );

    expect(await LocalSnapshotReplace.commitIfStaged(dir), isTrue);
    expect(File('${dir.path}/data.db').readAsStringSync(), 'remote');
    expect(incoming.existsSync(), isFalse);
    expect(File('${dir.path}/${LocalSnapshotReplace.retiringName}').existsSync(), isFalse);
    expect(File('${dir.path}/data.db-wal').existsSync(), isFalse);
    expect(File('${dir.path}/${LocalSnapshotReplace.receiptName}').existsSync(), isFalse);
    expect(Directory('${dir.path}/recovery').existsSync(), isFalse);
    expect(LocalSnapshotReplace.accepted(dir), isTrue);
  });
}
