import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';

import 'package:teacher_time_manager/core/ids/id_generator.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/sqlite_row.dart';
import 'package:teacher_time_manager/domain/models/lesson_feedback.dart';

class LessonFeedbackRepository {
  LessonFeedbackRepository(this.db);

  final Database db;

  List<LessonFeedbackTemplate> listTemplates({bool includeInactive = false}) {
    if (!_hasTable('lesson_feedback_templates')) return const [];
    final rows = db.select(
      includeInactive
          ? 'SELECT * FROM lesson_feedback_templates ORDER BY sort_order ASC, name ASC'
          : 'SELECT * FROM lesson_feedback_templates WHERE is_active = 1 '
              'ORDER BY sort_order ASC, name ASC',
    );
    return [for (final row in rows) _templateFrom(row)];
  }

  List<LessonFeedbackVocab> listVocab({bool includeInactive = false}) {
    if (!_hasTable('lesson_feedback_vocab')) return const [];
    final rows = db.select(
      includeInactive
          ? 'SELECT * FROM lesson_feedback_vocab ORDER BY group_key, sort_order, label'
          : 'SELECT * FROM lesson_feedback_vocab WHERE is_active = 1 '
              'ORDER BY group_key, sort_order, label',
    );
    return [for (final row in rows) _vocabFrom(row)];
  }

  LessonFeedbackVocab upsertVocab({
    String? id,
    required String groupKey,
    required String label,
    int? sortOrder,
    bool isActive = true,
    required String nowIso,
  }) {
    if (!_hasTable('lesson_feedback_vocab')) {
      throw const AppException('课后反馈词库尚未初始化');
    }
    final trimmedLabel = label.trim();
    if (trimmedLabel.isEmpty) {
      throw const AppException('请填写词条');
    }
    final trimmedGroup = groupKey.trim();
    if (trimmedGroup.isEmpty) {
      throw const AppException('词汇分组不能为空');
    }
    final existingId = (id ?? '').trim();
    String vocabId;
    if (existingId.isEmpty) {
      vocabId = 'fb-vocab-${newUuid()}';
      db.execute(
        'INSERT INTO lesson_feedback_vocab '
        '(id, group_key, label, sort_order, is_active, created_at, updated_at) '
        'VALUES (?, ?, ?, ?, ?, ?, ?)',
        [
          vocabId,
          trimmedGroup,
          trimmedLabel,
          sortOrder ?? _nextVocabSortOrder(trimmedGroup),
          isActive ? 1 : 0,
          nowIso,
          nowIso,
        ],
      );
    } else {
      vocabId = existingId;
      final exists = db.select(
        'SELECT sort_order FROM lesson_feedback_vocab WHERE id = ?',
        [vocabId],
      );
      if (exists.isEmpty) {
        db.execute(
          'INSERT INTO lesson_feedback_vocab '
          '(id, group_key, label, sort_order, is_active, created_at, updated_at) '
          'VALUES (?, ?, ?, ?, ?, ?, ?)',
          [
            vocabId,
            trimmedGroup,
            trimmedLabel,
            sortOrder ?? _nextVocabSortOrder(trimmedGroup),
            isActive ? 1 : 0,
            nowIso,
            nowIso,
          ],
        );
      } else {
        db.execute(
          'UPDATE lesson_feedback_vocab '
          'SET group_key = ?, label = ?, sort_order = ?, is_active = ?, updated_at = ? '
          'WHERE id = ?',
          [
            trimmedGroup,
            trimmedLabel,
            sortOrder ?? exists.first.integer('sort_order'),
            isActive ? 1 : 0,
            nowIso,
            vocabId,
          ],
        );
      }
    }
    return listVocab(includeInactive: true).firstWhere((item) => item.id == vocabId);
  }

  void deleteVocab(String id) {
    final trimmed = id.trim();
    if (trimmed.isEmpty) {
      throw const AppException('词条不存在');
    }
    db.execute('DELETE FROM lesson_feedback_vocab WHERE id = ?', [trimmed]);
  }

  int _nextVocabSortOrder(String groupKey) {
    final rows = db.select(
      'SELECT COALESCE(MAX(sort_order), 0) AS m FROM lesson_feedback_vocab WHERE group_key = ?',
      [groupKey],
    );
    return rows.first.integer('m') + 10;
  }

  LessonFeedbackRecord? getBySession(String sessionId) {
    if (!_hasTable('lesson_feedback_records')) return null;
    final rows = db.select(
      'SELECT * FROM lesson_feedback_records WHERE session_id = ?',
      [sessionId],
    );
    if (rows.isEmpty) return null;
    return _recordFrom(rows.first);
  }

  LessonFeedbackRecord upsertRecord({
    required String sessionId,
    String? classId,
    required String studentName,
    String? templateId,
    required Map<String, String> fieldValues,
    required List<String> selectedVocabIds,
    required String generatedText,
    required String teacherSignature,
    required String nowIso,
  }) {
    final existing = getBySession(sessionId);
    final id = existing?.id ?? 'fb-${newUuid()}';
    db.execute(
      'INSERT OR REPLACE INTO lesson_feedback_records '
      '(id, session_id, class_id, student_name, template_id, field_values_json, '
      'selected_vocab_ids_json, generated_text, teacher_signature, created_at, updated_at) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        id,
        sessionId,
        classId,
        studentName,
        templateId,
        jsonEncode(fieldValues),
        jsonEncode(selectedVocabIds),
        generatedText,
        teacherSignature,
        existing?.createdAt ?? nowIso,
        nowIso,
      ],
    );
    return getBySession(sessionId)!;
  }

  LessonFeedbackTemplate _templateFrom(Row row) {
    return LessonFeedbackTemplate(
      id: row.str('id'),
      name: row.str('name'),
      kind: row.str('kind'),
      structureJson: row.str('structure_json'),
      bodyTemplate: row.str('body_template'),
      isBuiltin: row.flag('is_builtin'),
      isActive: row.flag('is_active'),
      sortOrder: row.integer('sort_order'),
    );
  }

  LessonFeedbackVocab _vocabFrom(Row row) {
    return LessonFeedbackVocab(
      id: row.str('id'),
      groupKey: row.str('group_key'),
      label: row.str('label'),
      sortOrder: row.integer('sort_order'),
      isActive: row.flag('is_active'),
    );
  }

  LessonFeedbackRecord _recordFrom(Row row) {
    return LessonFeedbackRecord(
      id: row.str('id'),
      sessionId: row.str('session_id'),
      classId: row.strOrNull('class_id'),
      studentName: row.str('student_name'),
      templateId: row.strOrNull('template_id'),
      fieldValuesJson: row.str('field_values_json'),
      selectedVocabIdsJson: row.str('selected_vocab_ids_json'),
      generatedText: row.str('generated_text'),
      teacherSignature: row.str('teacher_signature'),
      createdAt: row.str('created_at'),
      updatedAt: row.str('updated_at'),
    );
  }

  bool _hasTable(String name) {
    return db
        .select(
          "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
          [name],
        )
        .isNotEmpty;
  }
}
