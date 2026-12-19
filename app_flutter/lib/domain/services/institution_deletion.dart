import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/domain/services/trial_helpers.dart';

/// Institution deletion and the 2027 automatic cleanup.
/// Both switches default to off. The product never turns them on.
class InstitutionDeletion {
  static const notBefore = '2027-01-01T00:00:00+08:00';
  static const states = [
    'pending',
    'locked',
    'verifying',
    'converting',
    'completed',
  ];

  static bool _table(Database db, String name) => db
      .select(
          "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
          [name])
      .isNotEmpty;

  static bool enabled(Database db) {
    if (!_table(db, 'institution_deletion_control')) return false;
    final rows = db.select(
        'SELECT enabled FROM institution_deletion_control WHERE id = 1');
    return rows.isNotEmpty && rows.first['enabled'] == 1;
  }

  static bool autoCleanEnabled(Database db) {
    if (!_table(db, 'institution_deletion_control')) return false;
    final rows = db.select(
        'SELECT auto_clean_enabled FROM institution_deletion_control WHERE id = 1');
    return rows.isNotEmpty && rows.first['auto_clean_enabled'] == 1;
  }

  static void start(Database db, String institutionId, DateTime now) {
    if (!enabled(db)) throw const AppException('机构删除尚未开放');
    if (!_table(db, 'institution_deletion_jobs')) {
      throw const AppException('机构删除尚未开放');
    }
    final existing = db.select(
        'SELECT state FROM institution_deletion_jobs WHERE institution_id = ?',
        [institutionId]);
    if (existing.isNotEmpty) return;
    db.execute(
        'INSERT INTO institution_deletion_jobs(institution_id, state, updated_at) VALUES (?,?,?)',
        [institutionId, 'pending', now.toUtc().toIso8601String()]);
  }

  static String? stateOf(Database db, String institutionId) {
    if (!_table(db, 'institution_deletion_jobs')) return null;
    final rows = db.select(
        'SELECT state FROM institution_deletion_jobs WHERE institution_id = ?',
        [institutionId]);
    if (rows.isEmpty) return null;
    return rows.first['state'] as String?;
  }

  /// Move one job to the next state. Completing hides the old name and code.
  static String advance(Database db, String institutionId, DateTime now) {
    if (!enabled(db)) throw const AppException('机构删除尚未开放');
    final current = stateOf(db, institutionId);
    if (current == null) throw const AppException('没有进行中的删除');
    if (current == 'completed' || current == 'cancelled' || current == 'failed') {
      return current;
    }
    final index = states.indexOf(current);
    if (index < 0 || index + 1 >= states.length) {
      throw const AppException('删除状态无法继续');
    }
    final next = states[index + 1];
    if (next == 'completed') _assertCanFinish(db, institutionId);
    final stamp = now.toUtc().toIso8601String();
    db.execute(
        'UPDATE institution_deletion_jobs SET state = ?, updated_at = ? WHERE institution_id = ?',
        [next, stamp, institutionId]);
    if (next == 'locked') _freeze(db, institutionId, stamp);
    if (next == 'converting') _convert(db, institutionId, stamp);
    if (next == 'completed') _hide(db, institutionId, stamp);
    return next;
  }

  /// 最终完成前可以取消。完成后不能取消。
  static void cancel(Database db, String institutionId, DateTime now) {
    if (!enabled(db)) throw const AppException('机构删除尚未开放');
    final current = stateOf(db, institutionId);
    if (current == null || current == 'cancelled' || current == 'failed') {
      throw const AppException('没有进行中的删除');
    }
    if (current == 'completed') throw const AppException('删除已完成，不能取消');
    db.execute(
        'UPDATE institution_deletion_jobs SET state = ?, updated_at = ? WHERE institution_id = ?',
        ['cancelled', now.toUtc().toIso8601String(), institutionId]);
    if (_table(db, 'institution_deletion_frozen')) {
      db.execute(
          'DELETE FROM institution_deletion_frozen WHERE institution_id = ?',
          [institutionId]);
    }
  }

  static void assertCanCreateSchedule(Database db, String? institutionId) {
    final state = _blockingState(db, institutionId);
    if (state == null) return;
    if (state == 'completed') {
      throw const AppException('该机构已删除，不能再排课或记课');
    }
    throw const AppException('该机构已锁定，不能新增课程');
  }

  /// 锁定后只能记锁定前已经存在的课次。没有冻结键的新课次会被拒绝。
  static void assertCanCreateSession(
    Database db, {
    required String? institutionId,
    String? occurrenceKey,
  }) {
    final state = _blockingState(db, institutionId);
    if (state == null) return;
    if (state == 'completed') {
      throw const AppException('该机构已删除，不能再排课或记课');
    }
    final key = occurrenceKey?.trim() ?? '';
    if (key.isNotEmpty &&
        _table(db, 'institution_deletion_frozen') &&
        db
            .select(
                'SELECT 1 FROM institution_deletion_frozen WHERE institution_id = ? AND occurrence_key = ?',
                [institutionId, key])
            .isNotEmpty) {
      return;
    }
    throw const AppException('该机构已锁定，不能新增课程');
  }

  static String? _blockingState(Database db, String? institutionId) {
    if (!enabled(db)) return null;
    final id = institutionId?.trim() ?? '';
    if (id.isEmpty) return null;
    final state = stateOf(db, id);
    if (state == null ||
        state == 'pending' ||
        state == 'cancelled' ||
        state == 'failed') {
      return null;
    }
    return state;
  }

  /// 完成前必须先处理的事项。开关关闭时也只读列出，不改数据。
  static List<String> blockers(Database db, String institutionId) {
    final reasons = <String>[];
    final classes = db.select(
        'SELECT id FROM tutoring_classes WHERE institution_id = ?',
        [institutionId]);
    final classIds = {for (final row in classes) row['id'] as String};
    final sessions = db.select(
        'SELECT class_id, institution_id, status, lesson_type, notes, completion_snapshot FROM tutoring_sessions');
    var openLesson = false;
    for (final row in sessions) {
      final classId = row['class_id'] as String?;
      final belongs = row['institution_id'] == institutionId ||
          (classId != null && classIds.contains(classId));
      if (!belongs || openLesson) continue;
      final status = row['status'] as String?;
      if (status == 'scheduled' || status == 'rescheduled') {
        reasons.add('还有未记课的课程，不能完成删除');
        openLesson = true;
      }
    }
    if (db.select(
        'SELECT 1 FROM tutoring_schedules WHERE class_id IN (SELECT id FROM tutoring_classes WHERE institution_id = ?) LIMIT 1',
        [institutionId]).isNotEmpty) {
      reasons.add('还有排课模板，不能完成删除');
    }
    final periodTable = _table(db, 'salary_period_records');
    if (periodTable &&
        db.select(
            "SELECT 1 FROM salary_period_records WHERE scope_id = ? AND status = 'preview' LIMIT 1",
            [institutionId]).isNotEmpty) {
      reasons.add('还有未结算的奖金周期，不能完成删除');
    }
    return reasons;
  }

  static void _assertCanFinish(Database db, String institutionId) {
    final reasons = blockers(db, institutionId);
    if (reasons.isNotEmpty) throw AppException(reasons.first);
    final rows = db.select(
      'SELECT s.status, s.lesson_type, s.notes, s.completion_snapshot '
      'FROM tutoring_sessions s LEFT JOIN tutoring_classes c ON c.id = s.class_id '
      'WHERE s.institution_id = ? OR c.institution_id = ?',
      [institutionId, institutionId],
    );
    for (final row in rows) {
      final status = row['status'] as String? ?? '';
      if (status == 'scheduled' || status == 'rescheduled') {
        throw const AppException('还有未记课的课程，不能完成删除');
      }
      if (row['lesson_type'] != 'trial') continue;
      final notes = row['notes'] as String? ?? '';
      if (notes.contains(trialConversionPrefix) &&
          extractConvertedClassId(notes) == null) {
        throw const AppException('试听备注无法识别，不能完成删除');
      }
      if (notes.contains(trialRewardPendingPrefix)) {
        final hours = extractTrialConversionRewardPendingHours(notes);
        if (hours == null) {
          throw const AppException('试听奖励备注无法识别，不能完成删除');
        }
        if (!isTrialConversionRewardGranted(notes)) {
          throw const AppException('还有未确定的奖励，不能完成删除');
        }
      }
      final snapshot = row['completion_snapshot'] as String?;
      if (snapshot != null && snapshot.trim().isNotEmpty) {
        try {
          final decoded = jsonDecode(snapshot);
          if (decoded is! Map) throw const FormatException();
        } catch (_) {
          throw const AppException('试听快照无法识别，不能完成删除');
        }
      }
    }
  }

  static void _freeze(Database db, String institutionId, String stamp) {
    if (_table(db, 'institution_deletion_jobs')) {
      final columns = {
        for (final row in db.select('PRAGMA table_info(institution_deletion_jobs)'))
          row['name'] as String
      };
      if (columns.contains('locked_at')) {
        db.execute(
            'UPDATE institution_deletion_jobs SET locked_at = ? WHERE institution_id = ? AND locked_at IS NULL',
            [stamp, institutionId]);
      }
    }
    if (!_table(db, 'institution_deletion_frozen')) return;
    db.execute(
        'INSERT OR IGNORE INTO institution_deletion_frozen(institution_id, occurrence_key) '
        'SELECT ?, occurrence_key FROM tutoring_sessions '
        'WHERE occurrence_key IS NOT NULL AND occurrence_key != \'\' AND ('
        'institution_id = ? OR class_id IN (SELECT id FROM tutoring_classes WHERE institution_id = ?))',
        [institutionId, institutionId, institutionId]);
    db.execute(
        "INSERT OR IGNORE INTO institution_deletion_frozen(institution_id, occurrence_key) "
        "SELECT ?, 'schedule:' || id FROM tutoring_schedules "
        "WHERE class_id IN (SELECT id FROM tutoring_classes WHERE institution_id = ?)",
        [institutionId, institutionId]);
  }

  static void _convert(Database db, String institutionId, String stamp) {
    if (_table(db, 'salary_obligations')) {
      db.execute(
          "UPDATE salary_obligations SET status = 'cancelled' "
          "WHERE institution_id = ? AND status = 'active'",
          [institutionId]);
    }
    final sessions = db.select(
      'SELECT s.id, s.notes FROM tutoring_sessions s '
      'LEFT JOIN tutoring_classes c ON c.id = s.class_id '
      "WHERE s.lesson_type = 'trial' AND (s.institution_id = ? OR c.institution_id = ?)",
      [institutionId, institutionId],
    );
    for (final row in sessions) {
      final notes = row['notes'] as String? ?? '';
      if (!notes.contains(trialRewardPendingPrefix) ||
          isTrialConversionRewardGranted(notes) ||
          notes.contains('｜奖励禁用')) {
        continue;
      }
      db.execute(
          'UPDATE tutoring_sessions SET notes = ?, updated_at = ? WHERE id = ?',
          ['$notes｜奖励禁用', stamp, row['id']]);
    }
  }

  static void _hide(Database db, String institutionId, String stamp) {
    final columns = {
      for (final row in db.select('PRAGMA table_info(salary_institutions)'))
        row['name'] as String
    };
    if (!columns.contains('deletion_state')) return;
    db.execute(
        "UPDATE salary_institutions SET name = '已删除机构', public_code = NULL, "
        "deletion_state = 'completed', user_visible = 0, updated_at = ? WHERE id = ?",
        [stamp, institutionId]);
    db.execute(
        'UPDATE tutoring_classes SET institution_id = NULL, updated_at = ? WHERE institution_id = ?',
        [stamp, institutionId]);
  }

  /// Automatic cleanup does nothing until both switches are on and the date
  /// has arrived. It only advances jobs that were already queued.
  static int run(Database db, DateTime now) {
    if (!autoCleanEnabled(db) || !enabled(db)) return 0;
    if (now.isBefore(DateTime.parse(notBefore))) return 0;
    if (!_table(db, 'institution_deletion_jobs')) return 0;
    final rows = db.select(
        "SELECT institution_id FROM institution_deletion_jobs WHERE state NOT IN ('completed','cancelled','failed')");
    var moved = 0;
    for (final row in rows) {
      advance(db, row['institution_id'] as String, now);
      moved++;
    }
    return moved;
  }
}
