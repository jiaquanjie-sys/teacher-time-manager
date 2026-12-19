import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/domain/services/lesson_server_commit.dart';
import 'package:teacher_time_manager/domain/services/record_sync_store.dart';

class ScriptedCloud extends CloudClient {
  ScriptedCloud(this.handler) : super('http://127.0.0.1:9');
  final Future<Map<String, dynamic>> Function(
      String method, String path, Map<String, dynamic>? payload) handler;

  @override
  Future<Map<String, dynamic>> request(String method, String path,
          [Map<String, dynamic>? payload]) =>
      handler(method, path, payload);
}

void main() {
  late Database db;
  late RecordSyncStore store;

  setUp(() {
    db = sqlite3.openInMemory();
    db.execute(
        'CREATE TABLE tutoring_sessions(id TEXT PRIMARY KEY, status TEXT NOT NULL, scheduled_at TEXT)');
    store = RecordSyncStore(db)..install({'tutoring_sessions': ['id']});
    store.initialize({'generation': 'g', 'cursor': 0, 'records': []});
    db.execute(
        "INSERT INTO tutoring_sessions VALUES('s1','completed','2026-12-19T02:00:00.000Z')");
  });
  tearDown(() => db.dispose());

  test('timeout_after_commit_keeps_sealed_operation', () async {
    final client = ScriptedCloud((method, path, payload) async {
      throw CloudFailure('云端连接超时，请检查网络后重试', 0, null, true);
    })
      ..token = 'test-token';
    await expectLater(
      LessonServerCommit.confirm(
          client: client, store: store, sessionId: 's1'),
      throwsA(isA<AppException>().having((e) => e.message, 'message',
          contains('尚未确认是否已保存'))),
    );
    expect(store.hasOpenBatch, isTrue);
    final pending = store.prepare()!;
    expect((pending['records'] as List).single['row']['status'], 'completed');
    expect(store.operationRoute(pending['operationId'] as String),
        '/v2/lessons/complete');
  });

  test('lesson_reject_keeps_sealed_operation', () async {
    final client = ScriptedCloud((method, path, payload) async {
      throw CloudFailure('云端资料已变化，本次记课没有保存', 409, 'E_LESSON_CONFLICT');
    })
      ..token = 'test-token';
    await expectLater(
      LessonServerCommit.confirm(
          client: client, store: store, sessionId: 's1'),
      throwsA(isA<AppException>().having((e) => e.message, 'message',
          contains('本机已记为完成，云端尚未接受'))),
    );
    expect(store.hasOpenBatch, isTrue);
    expect(
        db.select('SELECT status FROM tutoring_sessions').single['status'],
        'completed');
    final pending = db.select('SELECT body FROM sync_pending').single;
    expect(jsonDecode(pending['body'] as String)['records'], isNotEmpty);
  });
}
