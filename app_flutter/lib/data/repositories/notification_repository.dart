import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';

import 'package:teacher_time_manager/core/ids/id_generator.dart';
import 'package:teacher_time_manager/data/db/sqlite_row.dart';
import 'package:teacher_time_manager/domain/models/notification.dart';

class NotificationRepository {
  NotificationRepository(this.db);

  final Database db;

  List<NotificationJob> listJobs({
    String? fromIso,
    String? toIso,
    String? status,
  }) {
    if (!_hasTable('notification_jobs')) return const [];
    final sql = StringBuffer(
      'SELECT id, rule_id, event_type, fire_at, status, payload, sent_at, created_at '
      'FROM notification_jobs WHERE 1=1',
    );
    final binds = <Object?>[];
    if (fromIso != null) {
      sql.write(' AND fire_at >= ?');
      binds.add(fromIso);
    }
    if (toIso != null) {
      sql.write(' AND fire_at <= ?');
      binds.add(toIso);
    }
    if (status != null) {
      sql.write(' AND status = ?');
      binds.add(status);
    }
    sql.write(' ORDER BY fire_at ASC');
    final rows = db.select(sql.toString(), binds);
    return [for (final row in rows) _jobFrom(row)];
  }

  NotificationJob upsertJob(UpsertNotificationJobInput input, {required String nowIso}) {
    final existing = db.select(
      'SELECT created_at FROM notification_jobs WHERE id = ?',
      [input.id],
    );
    final createdAt =
        existing.isEmpty ? nowIso : existing.first.strOrNull('created_at') ?? nowIso;
    final payload = jsonEncode(input.payload.toJson());
    db.execute(
      'INSERT OR REPLACE INTO notification_jobs '
      '(id, rule_id, event_type, fire_at, status, payload, sent_at, created_at) '
      'VALUES (?, ?, ?, ?, ?, ?, '
      '(SELECT sent_at FROM notification_jobs WHERE id = ?), ?)',
      [
        input.id,
        input.ruleId,
        input.eventType,
        input.fireAt,
        input.status,
        payload,
        input.id,
        createdAt,
      ],
    );
    return listJobs().firstWhere((item) => item.id == input.id);
  }

  NotificationJob markJobSent(String id, String sentAt) {
    db.execute(
      "UPDATE notification_jobs SET status = 'sent', sent_at = ? WHERE id = ?",
      [sentAt, id],
    );
    return listJobs().firstWhere((item) => item.id == id);
  }

  NotificationJob markJobFailed(String id) {
    db.execute(
      "UPDATE notification_jobs SET status = 'failed' WHERE id = ?",
      [id],
    );
    return listJobs().firstWhere((item) => item.id == id);
  }

  int cancelJobsForEntity(String sourceModule, String sourceEntityId) {
    db.execute(
      "UPDATE notification_jobs SET status = 'cancelled' "
      "WHERE status = 'pending' "
      "AND json_extract(payload, '\$.sourceModule') = ? "
      "AND json_extract(payload, '\$.sourceEntityId') = ?",
      [sourceModule, sourceEntityId],
    );
    return db.updatedRows;
  }

  NotificationJob _jobFrom(Row row) {
    Map<String, Object?> payloadMap = {};
    final raw = row.str('payload');
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        payloadMap = decoded.cast<String, Object?>();
      }
    } catch (_) {}
    return NotificationJob(
      id: row.str('id'),
      ruleId: row.strOrNull('rule_id'),
      eventType: row.str('event_type'),
      fireAt: row.str('fire_at'),
      status: row.str('status'),
      payload: NotificationPayload.fromJson(payloadMap),
      sentAt: row.strOrNull('sent_at'),
      createdAt: row.str('created_at'),
    );
  }

  bool _hasTable(String name) {
    final rows = db.select(
      "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
      [name],
    );
    return rows.isNotEmpty;
  }
}

String newNotificationJobId() => 'job-${newUuid()}';
