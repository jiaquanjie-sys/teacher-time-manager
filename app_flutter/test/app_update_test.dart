import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:teacher_time_manager/domain/services/app_update.dart';
import 'package:teacher_time_manager/domain/services/update_install.dart';

void main() {
  final fixture =
      jsonDecode(File('test/fixtures/update-test.json').readAsStringSync())
          as Map<String, dynamic>;
  UpdateManifest manifest() => UpdateManifest.verify(
      Map<String, dynamic>.from(fixture['envelope'] as Map),
      publicKey: fixture['publicKey'] as String);
  test('running app build gates installation', () {
    expect(() => ensureUpdateIncreases(61, 58), returnsNormally);
    expect(() => ensureUpdateIncreases(61, 61), throwsStateError);
    expect(() => ensureUpdateIncreases(59, 61), throwsStateError);
  });
  test('signature and Windows path constraints reject unsafe updates', () {
    expect(manifest().build, 25);
    final corrupt = Map<String, dynamic>.from(fixture['envelope'] as Map)
      ..['signature'] = base64Encode(List.filled(64, 0));
    expect(
        () => UpdateManifest.verify(corrupt,
            publicKey: fixture['publicKey'] as String),
        throwsFormatException);
    expect(
        () => UpdateManifest.verify(
            Map<String, dynamic>.from(fixture['envelope'] as Map)),
        throwsFormatException);
    for (final path in [
      '../data.db',
      'C:/data/app.so',
      'data/NUL',
      'data/a:stream',
      'data/a\\b',
      'data//b',
      'data/con.txt',
      'data/a.'
    ]) {
      expect(safeUpdatePath(path), false, reason: path);
    }
  });
  test('downloads only changed files and resumes an interrupted file',
      () async {
    final root = Directory.systemTemp.createTempSync('ttm-update-download-');
    final installed = Directory(p.join(root.path, 'installed'))..createSync();
    final stage = Directory(p.join(root.path, 'stage'))..createSync();
    final release = manifest();
    final contents = Map<String, dynamic>.from(fixture['contents'] as Map);
    File(p.join(installed.path, 'teacher_time_manager.exe'))
        .writeAsStringSync(contents['teacher_time_manager.exe'] as String);
    Directory(p.join(stage.path, 'data')).createSync();
    File(p.join(stage.path, 'data/app.so.part'))
        .writeAsStringSync((contents['data/app.so'] as String).substring(0, 3));
    final requests = <String>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final file = release.files
          .singleWhere((f) => req.uri.path.endsWith(f['sha256'] as String));
      final bytes = utf8.encode(contents[file['path']] as String);
      requests.add(file['path'] as String);
      if (requests.length == 1) {
        req.response.statusCode = 503;
        await req.response.close();
        return;
      }
      final range = req.headers.value('range');
      final offset =
          range == null ? 0 : int.parse(RegExp(r'\d+').firstMatch(range)![0]!);
      if (file['path'] == 'data/app.so') expect(offset, 3);
      req.response.statusCode = range == null ? 200 : 206;
      if (range != null)
        req.response.headers.set('Content-Range',
            'bytes $offset-${bytes.length - 1}/${bytes.length}');
      req.response.add(bytes.sublist(offset));
      await req.response.close();
    });
    try {
      await prepareUpdate(release, Uri.parse('http://127.0.0.1:${server.port}'),
          installed, stage, (_, __, ___) {});
      expect(requests.toSet(), {'data/app.so', 'ttm_updater.exe'});
      expect(requests.length, 3);
      for (final f in release.files)
        expect(
            await updateFileHash(File(p.join(stage.path, f['path'] as String))),
            f['sha256']);
    } finally {
      await server.close(force: true);
      root.deleteSync(recursive: true);
    }
  });
  for (final fail in [true, false]) {
    test(
        'installation ${fail ? 'rolls back partial replacement' : 'installs verified files and can roll back'}',
        () async {
      final root = Directory.systemTemp.createTempSync('ttm-update-install-');
      final install = Directory(p.join(root.path, 'installed'))..createSync();
      final stage = Directory(p.join(root.path, 'stage'))..createSync();
      final backup = Directory(p.join(root.path, 'rollback'));
      for (final entry in (fixture['contents'] as Map).entries) {
        final file = File(p.join(stage.path, entry.key as String));
        file.parent.createSync(recursive: true);
        file.writeAsStringSync(entry.value as String);
        final old = File(p.join(install.path, entry.key as String));
        old.parent.createSync(recursive: true);
        old.writeAsStringSync('old-${entry.key}');
      }
      try {
        if (fail) {
          await expectLater(
              applyUpdateFiles(manifest(), stage, install, backup,
                  beforeCopy: (path) {
                if (path == 'data/app.so')
                  throw StateError('simulated disk failure');
              }),
              throwsStateError);
        } else {
          await applyUpdateFiles(manifest(), stage, install, backup);
          expect(File(p.join(install.path, 'data/app.so')).readAsStringSync(),
              'new-data/app.so');
          await rollbackUpdate(install, backup);
        }
        for (final path in (fixture['contents'] as Map).keys)
          expect(File(p.join(install.path, path as String)).readAsStringSync(),
              'old-$path');
        expect(File(p.join(install.path, 'installed-update.json')).existsSync(),
            false);
      } finally {
        root.deleteSync(recursive: true);
      }
    });
  }
}
