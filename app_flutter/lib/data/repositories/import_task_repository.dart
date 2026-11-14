import 'package:sqlite3/sqlite3.dart';

import 'package:teacher_time_manager/core/ids/id_generator.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/sqlite_row.dart';
import 'package:teacher_time_manager/domain/models/import_task.dart';

class ImportTaskRepository {
  ImportTaskRepository(this.db);

  final Database db;

  ImportBatch createBatch({
    required ImportSource source,
    required String rawContent,
    required String nowIso,
  }) {
    final id = newUuid();
    db.execute(
      'INSERT INTO import_batches (id, source, raw_content, status, created_at) '
      'VALUES (?, ?, ?, ?, ?)',
      [
        id,
        importSourceToSql(source),
        rawContent,
        importBatchStatusToSql(ImportBatchStatus.parsing),
        nowIso,
      ],
    );
    return getBatch(id);
  }

  ImportBatch getBatch(String id) {
    final rows = db.select(
      'SELECT id, source, raw_content, status, created_at FROM import_batches WHERE id = ?',
      [id],
    );
    if (rows.isEmpty) {
      throw AppException('导入批次不存在: $id');
    }
    return _batchFrom(rows.first);
  }

  ImportBatch updateBatchStatus(String id, ImportBatchStatus status) {
    db.execute(
      'UPDATE import_batches SET status = ? WHERE id = ?',
      [importBatchStatusToSql(status), id],
    );
    return getBatch(id);
  }

  List<ImportItem> listItems(String batchId) {
    final rows = db.select(
      'SELECT id, batch_id, raw_line, parsed_title, parsed_deadline, parsed_duration_minutes, '
      'parsed_type, parsed_priority, parsed_category, confidence, user_confirmed, '
      'target_module, target_entity_id, created_at '
      'FROM import_items WHERE batch_id = ? ORDER BY created_at ASC',
      [batchId],
    );
    return [for (final row in rows) _itemFrom(row)];
  }

  ImportItem upsertItem({
    String? id,
    required String batchId,
    required String rawLine,
    required String parsedTitle,
    String? parsedDeadline,
    int? parsedDurationMinutes,
    required ImportParsedType parsedType,
    required ImportPriority parsedPriority,
    required String parsedCategory,
    required double confidence,
    required bool userConfirmed,
    ImportTargetModule? targetModule,
    String? targetEntityId,
    required String nowIso,
  }) {
    final itemId = (id != null && id.trim().isNotEmpty) ? id.trim() : newUuid();
    final existing = db.select('SELECT 1 AS ok FROM import_items WHERE id = ?', [itemId]);
    if (existing.isNotEmpty) {
      db.execute(
        'UPDATE import_items SET raw_line = ?, parsed_title = ?, parsed_deadline = ?, '
        'parsed_duration_minutes = ?, parsed_type = ?, parsed_priority = ?, parsed_category = ?, '
        'confidence = ?, user_confirmed = ?, target_module = ?, target_entity_id = ? WHERE id = ?',
        [
          rawLine,
          parsedTitle,
          parsedDeadline,
          parsedDurationMinutes,
          importParsedTypeToSql(parsedType),
          importPriorityToSql(parsedPriority),
          parsedCategory,
          confidence,
          userConfirmed ? 1 : 0,
          importTargetModuleToSql(targetModule),
          targetEntityId,
          itemId,
        ],
      );
    } else {
      db.execute(
        'INSERT INTO import_items ('
        'id, batch_id, raw_line, parsed_title, parsed_deadline, parsed_duration_minutes, '
        'parsed_type, parsed_priority, parsed_category, confidence, user_confirmed, '
        'target_module, target_entity_id, created_at'
        ') VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          itemId,
          batchId,
          rawLine,
          parsedTitle,
          parsedDeadline,
          parsedDurationMinutes,
          importParsedTypeToSql(parsedType),
          importPriorityToSql(parsedPriority),
          parsedCategory,
          confidence,
          userConfirmed ? 1 : 0,
          importTargetModuleToSql(targetModule),
          targetEntityId,
          nowIso,
        ],
      );
    }
    final rows = db.select(
      'SELECT id, batch_id, raw_line, parsed_title, parsed_deadline, parsed_duration_minutes, '
      'parsed_type, parsed_priority, parsed_category, confidence, user_confirmed, '
      'target_module, target_entity_id, created_at FROM import_items WHERE id = ?',
      [itemId],
    );
    return _itemFrom(rows.first);
  }

  List<ImportItem> listPendingTodos() {
    final rows = db.select(
      "SELECT id, batch_id, raw_line, parsed_title, parsed_deadline, parsed_duration_minutes, "
      "parsed_type, parsed_priority, parsed_category, confidence, user_confirmed, "
      "target_module, target_entity_id, created_at "
      "FROM import_items WHERE user_confirmed = 1 AND target_module = 'task-import' "
      "ORDER BY created_at ASC",
    );
    return [for (final row in rows) _itemFrom(row)];
  }

  String createStudyProject({
    required String title,
    required String category,
    String? deadline,
    required int estimatedTotalMinutes,
    required String priority,
    required String nowIso,
  }) {
    final id = newUuid();
    db.execute(
      'INSERT INTO study_projects ('
      'id, title, category, description, deadline, estimated_total_minutes, spent_minutes, '
      'priority, status, linked_course_id, created_at, updated_at'
      ') VALUES (?, ?, ?, ?, ?, ?, 0, ?, ?, NULL, ?, ?)',
      [
        id,
        title,
        category,
        '',
        deadline,
        estimatedTotalMinutes,
        priority,
        'active',
        nowIso,
        nowIso,
      ],
    );
    return id;
  }

  String createFitnessPlan({
    required String activityType,
    required String scheduledAt,
    required int durationMinutes,
    required String notes,
    required String nowIso,
  }) {
    final goals = db.select(
      'SELECT id FROM fitness_goals WHERE activity_type = ? AND is_active = 1 LIMIT 1',
      [activityType],
    );
    late final String goalId;
    if (goals.isEmpty) {
      goalId = newUuid();
      db.execute(
        'INSERT INTO fitness_goals ('
        'id, activity_type, target_sessions_per_week, target_minutes_per_session, '
        'preferred_days, preferred_time_start, preferred_time_end, scheduling_mode, '
        'is_active, created_at, updated_at'
        ') VALUES (?, ?, 3, ?, ?, ?, ?, ?, 1, ?, ?)',
        [
          goalId,
          activityType,
          durationMinutes,
          '1,2,3,4,5',
          '06:30',
          '08:00',
          'flexible',
          nowIso,
          nowIso,
        ],
      );
    } else {
      goalId = goals.first.str('id');
    }

    final planId = newUuid();
    db.execute(
      'INSERT INTO fitness_plans ('
      'id, goal_id, scheduled_at, duration_minutes, source, is_locked, status, notes, '
      'created_at, updated_at'
      ') VALUES (?, ?, ?, ?, ?, 0, ?, ?, ?, ?)',
      [
        planId,
        goalId,
        scheduledAt,
        durationMinutes,
        'imported',
        'planned',
        notes,
        nowIso,
        nowIso,
      ],
    );
    return planId;
  }

  ImportBatch _batchFrom(Row row) {
    return ImportBatch(
      id: row.str('id'),
      source: parseImportSource(row.str('source')),
      rawContent: row.str('raw_content'),
      status: parseImportBatchStatus(row.str('status')),
      createdAt: row.str('created_at'),
    );
  }

  ImportItem _itemFrom(Row row) {
    return ImportItem(
      id: row.str('id'),
      batchId: row.str('batch_id'),
      rawLine: row.str('raw_line'),
      parsedTitle: row.str('parsed_title'),
      parsedDeadline: row.strOrNull('parsed_deadline'),
      parsedDurationMinutes: row.intOrNull('parsed_duration_minutes'),
      parsedType: parseImportParsedType(row.str('parsed_type')),
      parsedPriority: parseImportPriority(row.str('parsed_priority')),
      parsedCategory: row.str('parsed_category'),
      confidence: (row['confidence'] as num?)?.toDouble() ?? 0,
      userConfirmed: row.flag('user_confirmed'),
      targetModule: parseImportTargetModule(row.strOrNull('target_module')),
      targetEntityId: row.strOrNull('target_entity_id'),
      createdAt: row.str('created_at'),
    );
  }
}
