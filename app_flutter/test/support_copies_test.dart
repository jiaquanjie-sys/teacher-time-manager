import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/official/cloud_workspace.dart';
import 'package:teacher_time_manager/app/shell.dart';
import 'package:teacher_time_manager/data/db/bootstrap.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/domain/models/data_pack.dart';
import 'package:teacher_time_manager/domain/services/data_pack_service.dart';
import 'package:teacher_time_manager/domain/services/support_copies.dart';
import 'package:teacher_time_manager/modules/settings/ui/support_diagnostics_page.dart';

class CopyClient extends CloudClient {
  CopyClient(this.pack) : super('https://example.com');
  final Map<String, dynamic> pack;
  final calls = <String>[];
  @override
  Future<Map<String, dynamic>> request(String method, String path,
      [Map<String, dynamic>? payload]) async {
    calls.add(path);
    if (path != '/v1/support/copy')
      throw StateError('unexpected network request');
    return {
      'source': {
        'id': 'source-user',
        'name': '老师',
        'phone': '13800000000',
        'revision': 7,
        'copiedAt': 100000
      },
      'pack': pack
    };
  }
}

void main() {
  late Directory dir;
  late Database source;
  late FilesystemMigrationSource migrations;
  setUp(() async {
    dir = Directory.systemTemp.createTempSync('support-copy-test-');
    source = sqlite3.openInMemory();
    migrations = FilesystemMigrationSource(findRepoRoot()!);
    const MigrationRunner().run(source, await migrations.loadAll());
    source.execute(
        "INSERT INTO semesters(id,name,start_date,end_date,total_teaching_weeks,week1_start_date,is_active) VALUES('s','原始资料','2026-01-01','2026-06-01',20,'2026-01-01',1)");
  });
  tearDown(() {
    source.dispose();
    dir.deleteSync(recursive: true);
  });
  test(
      'copies remain independent, editable and cannot delete outside the copy root',
      () async {
    final packFile = File('${dir.path}/source.json');
    DataPackService(source, dataDir: dir.path)
        .exportToPath(packFile.path, const DataPackExportOptions());
    final client = CopyClient(Map<String, dynamic>.from(
        jsonDecode(packFile.readAsStringSync()) as Map));
    final operator = Directory('${dir.path}/operator')..createSync();
    final sentinel = File('${operator.path}/data.db')
      ..writeAsStringSync('operator-original');
    final store = SupportCopies(operator.path, migrationSource: migrations);
    final first = await store.create(client, 'source-user', '排查');
    first.bootstrap.database.execute("UPDATE semesters SET name='副本修改'");
    final second = await store.create(client, 'source-user', '重新获取');
    expect(
        second.bootstrap.database
            .select('SELECT name FROM semesters')
            .single['name'],
        '原始资料');
    expect(source.select('SELECT name FROM semesters').single['name'], '原始资料');
    expect(sentinel.readAsStringSync(), 'operator-original');
    expect(store.list().length, 2);
    final id = first.directory.uri.pathSegments.where((e) => e.isNotEmpty).last;
    first.close();
    second.close();
    final reopened = await store.open(id);
    expect(
        reopened.bootstrap.database
            .select('SELECT name FROM semesters')
            .single['name'],
        '副本修改');
    reopened.close();
    expect(() => store.delete('../data.db'), throwsStateError);
    store.delete(id);
    expect(store.list().length, 1);
    expect(client.calls, everyElement('/v1/support/copy'));
  });
  testWidgets(
      'diagnostic shell shadows the real account client and disables background tasks',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final copy = SupportCopy(
        dir,
        {
          'name': '老师',
          'phone': '13800000000',
          'revision': 7,
          'copiedAt': 100000
        },
        BootstrapSuccess(
            dataDir: dir.path,
            dbPath: '',
            database: source,
            appliedCount: 0,
            schemaVersionCount: 0,
            licenseStorePath: '',
            curriculumStatePath: '${dir.path}/curriculum.json'));
    await tester.pumpWidget(MaterialApp(
        home: CloudAccountScope(
            client: CloudClient('https://example.com'),
            panel: const Text('real-account'),
            child: SupportDiagnosticWorkspace(
                copy: copy, onExit: () {}, onRefresh: () {}))));
    await tester.pumpAndSettle();
    final shell = find.byType(AppShell);
    expect(tester.widget<AppShell>(shell).cloud, isNull);
    expect(tester.widget<AppShell>(shell).diagnostic, isTrue);
    expect(CloudAccountScope.clientOf(tester.element(shell)), isNull);
    expect(CloudAccountScope.connectionOf(tester.element(shell))!.reconnect,
        isNull);
    expect(find.textContaining('修改仅在本机保存'), findsOneWidget);
    expect(find.text('用户问题排查'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}

