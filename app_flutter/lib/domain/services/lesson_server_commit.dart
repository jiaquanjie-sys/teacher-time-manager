import 'dart:async';
import 'dart:convert';

import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/domain/services/record_sync_store.dart';

/// The server saved the lesson but could not confirm its amount yet.
class LessonAmountPending implements Exception {
  const LessonAmountPending(this.message);
  final String message;
}

/// A completed lesson is saved only after the server accepts that operation.
class LessonServerCommit {
  static void requireSaved(Map<dynamic, dynamic> receipt) {
    if (receipt['conflicts'] != null) {
      throw const AppException('本机已记为完成，云端尚未接受，修改已保留并等待处理');
    }
    final salary = receipt['salary'];
    if (salary is Map && salary['status'] == 'deferred') {
      throw const LessonAmountPending('记课已提交，金额尚未确认');
    }
  }

  static Future<void> confirm({
    required CloudClient client,
    required RecordSyncStore store,
    required String sessionId,
  }) async {
    if (client.token == null || store.generation == null) return;
    final operation = store.sealRecord('tutoring_sessions', jsonEncode([sessionId]));
    if (operation == null) return;
    final operationId = operation['operationId'] as String;
    if (!store.beginSend(operationId)) return;
    try {
      final receipt = await _post(client, store, operation);
      try {
        requireSaved(receipt);
      } on LessonAmountPending {
        store.accept({...receipt, 'operationId': operationId});
        rethrow;
      }
      store.accept({...receipt, 'operationId': operationId});
    } on CloudFailure catch (error) {
      if (error.unknown || error.status == 0) {
        throw const AppException('尚未确认是否已保存，请稍后查看；不会重复记课');
      }
      if (_notSaved(error) ||
          error.code == 'E_LESSON_CONFLICT' ||
          error.code == 'E_LESSON_UNPRICED') {
        throw const AppException('本机已记为完成，云端尚未接受，修改已保留并等待处理');
      }
      rethrow;
    } on TimeoutException {
      throw const AppException('尚未确认是否已保存，请稍后查看；不会重复记课');
    } finally {
      store.endSend(operationId);
    }
  }

  static bool _notSaved(CloudFailure error) =>
      error.message.contains('本次记课没有保存') ||
      error.message.contains('记课金额暂时无法确认');

  static Future<Map<String, dynamic>> _post(CloudClient client,
      RecordSyncStore store, Map<String, dynamic> operation) async {
    final operationId = operation['operationId'] as String;
    final route = store.operationRoute(operationId);
    final payload = store.dispatchPayload(operation);
    try {
      return await client.request('POST', route, payload);
    } on CloudFailure catch (error) {
      if (route == '/v2/lessons/complete' &&
          (error.status == 404 || error.status == 405)) {
        return client.request('POST', '/v2/sync/push', operation);
      }
      rethrow;
    }
  }
}
