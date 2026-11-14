import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/domain/services/data_pack_service.dart';
import 'package:teacher_time_manager/domain/services/cloud_data_pack_transfer.dart';
import 'package:teacher_time_manager/modules/settings/ui/data_pack_panel.dart';

class ImportCloud extends CloudClient {
  ImportCloud() : super('https://example.com');
  CloudFailure? failure;
  Map<String, dynamic>? saved;
  int calls = 0;
  @override
  Future<Map<String, dynamic>> request(String method, String path,
      [Map<String, dynamic>? payload]) async {
    calls++;
    expect(method, 'PUT');
    expect(path, '/v1/snapshot');
    if (failure != null) throw failure!;
    saved = payload;
    return {'revision': (payload!['revision'] as int) + 1};
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Database db;
  late Directory directory;
  late DataPackService service;
  setUp(() async {
    db = sqlite3.openInMemory();
    const MigrationRunner()
        .run(db, await FilesystemMigrationSource(findRepoRoot()!).loadAll());
    db.execute(
        "INSERT INTO semesters(id,name,start_date,end_date,total_teaching_weeks,week1_start_date,is_active) VALUES('cloud','原资料','2026-08-31','2027-01-17',18,'2026-08-31',1)");
    directory = await Directory.systemTemp.createTemp('ttm-direct-pack-test-');
    File('${directory.path}/lesson-feedback-curriculum.json')
        .writeAsStringSync('{"existing":true}');
    service = DataPackService(db, dataDir: directory.path);
  });
  tearDown(() {
    db.dispose();
    directory.deleteSync(recursive: true);
  });
  String input({bool invalid = false}) {
    final pack = {
      'format': 'teacher-time-manager-datapack',
      'version': 1,
      'schemaVersion': 46,
      'tables': invalid
          ? {
              'salary_records': [
                {
                  'id': 'bad',
                  'session_id': 'missing',
                  'calculated_amount': 100,
                  'created_at': '0'
                }
              ]
            }
          : {
              'semesters': [
                {
                  'id': 'legacy',
                  'name': '旧版资料',
                  'start_date': '2026-08-31',
                  'end_date': '2027-01-17',
                  'total_teaching_weeks': 18,
                  'week1_start_date': '2026-08-31',
                  'is_active': 1
                }
              ]
            },
      'files': {}
    };
    final file = File('${directory.path}/旧版资料.ttmpack')
      ..writeAsStringSync(jsonEncode(pack));
    return file.path;
  }

  test(
      'old .ttmpack imports directly without approval and leaves current cache unchanged until commit application',
      () async {
    final api = ImportCloud();
    final imported = await CloudDataPackTransfer(service, api)
        .importFromPath(input(), revision: 7);
    expect(api.calls, 1);
    expect(api.saved!['revision'], 7);
    expect(imported.remote['revision'], 8);
    final pack = api.saved!['pack'] as Map;
    expect(pack['version'], 2);
    expect((pack['tables'] as Map)['semesters'][0]['id'], 'legacy');
    expect(
        (pack['files'] as Map).containsKey('lesson-feedback-curriculum.json'),
        true);
    expect(db.select('SELECT id FROM semesters').single['id'], 'cloud');
    expect(imported.result.mode, 'replace');
  });
  test(
      'merge keeps unrelated current records and publishes one validated snapshot',
      () async {
    final api = ImportCloud();
    await CloudDataPackTransfer(service, api)
        .importFromPath(input(), revision: 0, mode: 'merge');
    final semesters =
        (api.saved!['pack']['tables']['semesters'] as List).map((r) => r['id']);
    expect(semesters, containsAll(['cloud', 'legacy']));
    expect(db.select('SELECT id FROM semesters').single['id'], 'cloud');
  });
  for (final status in [403, 409, 503]) {
    test('server $status rejects import without changing current data',
        () async {
      final api = ImportCloud()..failure = CloudFailure('rejected', status);
      await expectLater(
          CloudDataPackTransfer(service, api)
              .importFromPath(input(), revision: 0),
          throwsA(isA<CloudFailure>()));
      expect(db.select('SELECT id FROM semesters').single['id'], 'cloud');
      expect(db.select('PRAGMA foreign_key_check'), isEmpty);
    });
  }
  test(
      'missing parent is purified in the candidate before direct server upload',
      () async {
    final api = ImportCloud();
    final result = await CloudDataPackTransfer(service, api)
        .importFromPath(input(invalid: true), revision: 0);
    expect(api.calls, 1);
    expect(result.result.cleanup['removed']['salary_records'], 1);
    expect(api.saved!['pack']['tables']['salary_records'], isEmpty);
    expect(db.select('SELECT id FROM semesters').single['id'], 'cloud');
  });
  testWidgets(
      'settings exposes direct .ttmpack export and read-only import gate without approval controls',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: DataPackPanel(service: service, canImport: false)))));
    expect(find.text('导出数据包'), findsOneWidget);
    expect(find.text('导入数据包'), findsOneWidget);
    expect(find.text('申请导出'), findsNothing);
    expect(find.text('申请原因 / 导入资料说明'), findsNothing);
    expect(
        tester
            .widget<OutlinedButton>(
                find.widgetWithText(OutlinedButton, '导入数据包'))
            .onPressed,
        isNull);
    expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '导出数据包'))
            .onPressed,
        isNotNull);
  });
}
