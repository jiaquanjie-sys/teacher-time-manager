import 'package:sqlite3/sqlite3.dart';

import 'package:teacher_time_manager/domain/services/salary_write_guard.dart';

class DataIntegrityCleaner {
  // Empty class_id denotes a global salary rule. These are not orphans.
  static const requiredRelations = [
    [
      'tutoring_schedule_dates',
      'schedule_id',
      'tutoring_schedules',
      'required'
    ],
    ['lesson_feedback_records', 'session_id', 'tutoring_sessions', 'required'],
    ['salary_rules', 'class_id', 'tutoring_classes', 'allow-empty'],
  ];
  // Historical records stay useful after these optional sources are removed.
  static const optionalRelations = [
    ['study_sessions', 'task_id', 'study_tasks', 'optional', 'project_id'],
    ['notification_jobs', 'rule_id', 'notification_rules', 'optional'],
    ['fitness_logs', 'plan_id', 'fitness_plans', 'optional'],
    [
      'tutoring_sessions',
      'linked_schedule_id',
      'tutoring_schedules',
      'optional'
    ],
    ['study_projects', 'linked_course_id', 'courses', 'optional'],
    ['lesson_feedback_records', 'class_id', 'tutoring_classes', 'optional'],
    [
      'lesson_feedback_records',
      'template_id',
      'lesson_feedback_templates',
      'optional'
    ],
    [
      'salary_institutions',
      'calculation_group_id',
      'salary_calculation_groups',
      'optional'
    ],
  ];
  static String condition(List<String> r) =>
      '"${r[1]}" IS NOT NULL ${r[3] == 'allow-empty' || r[3] == 'optional' ? 'AND "${r[1]}" <> \'\'' : ''} '
      'AND NOT EXISTS (SELECT 1 FROM "${r[2]}" p WHERE p.id="${r[0]}"."${r[1]}"${r.length > 4 ? ' AND p."${r[4]}"="${r[0]}"."${r[4]}"' : ''})';
  static bool _exists(Database db, String table) => db.select(
      "SELECT 1 FROM sqlite_master WHERE type='table' AND name=?",
      [table]).isNotEmpty;
  static bool hasIssues(Database db) {
    if (db.select('PRAGMA foreign_key_check').isNotEmpty) return true;
    for (final r in [...requiredRelations, ...optionalRelations]) {
      if (_exists(db, r[0]) &&
          _exists(db, r[2]) &&
          db
              .select('SELECT 1 FROM "${r[0]}" WHERE ${condition(r)} LIMIT 1')
              .isNotEmpty) return true;
    }
    return false;
  }

  static bool changed(Map<String, dynamic> report) => ['removed', 'detached']
      .any((key) => report[key] is Map && (report[key] as Map).isNotEmpty);
  static String summary(Map<String, dynamic> report) {
    int total(String key) => report[key] is Map
        ? (report[key] as Map)
            .values
            .fold<int>(0, (sum, n) => sum + (n is int ? n : 0))
        : 0;
    return '已清理 ${total('removed')} 条孤立记录，解除 ${total('detached')} 处失效引用';
  }

  static Map<String, dynamic> combine(
      Map<String, dynamic> a, Map<String, dynamic> b) {
    final result = <String, dynamic>{
      'removed': <String, int>{},
      'detached': <String, int>{}
    };
    for (final kind in ['removed', 'detached'])
      for (final source in [a, b]) {
        if (source[kind] is! Map) continue;
        for (final entry in (source[kind] as Map).entries) {
          final counts = result[kind] as Map<String, int>;
          counts[entry.key as String] =
              (counts[entry.key] ?? 0) + (entry.value as int);
        }
      }
    return result;
  }

  static Map<String, dynamic> clean(Database db,
      {bool withinTransaction = false}) {
    final report = <String, dynamic>{
      'removed': <String, int>{},
      'detached': <String, int>{}
    };
    final foreignKeys = db.select('PRAGMA foreign_keys').first.values.first;
    if (!withinTransaction) {
      db.execute('PRAGMA foreign_keys=OFF');
      db.execute('BEGIN');
    }
    void count(String kind, String table, int amount) {
      if (amount > 0)
        (report[kind] as Map<String, int>)[table] =
            ((report[kind] as Map<String, int>)[table] ?? 0) + amount;
    }

    try {
      // Orphans of confirmed salary history are removed as a repair.
      SalaryWriteGuard.maintenance(db, () => _repair(db, count));
      if (hasIssues(db)) throw StateError('资料关联清理不完整');
      if (!withinTransaction) db.execute('COMMIT');
      return report;
    } catch (_) {
      if (!withinTransaction) db.execute('ROLLBACK');
      rethrow;
    } finally {
      if (!withinTransaction) db.execute('PRAGMA foreign_keys=$foreignKeys');
    }
  }

  static void _repair(
      Database db, void Function(String kind, String table, int amount) count) {
    for (var pass = 0; pass < 100; pass++) {
      var removed = 0;
      final seen = <String>{};
      for (final violation in db.select('PRAGMA foreign_key_check')) {
        final table = violation['table'] as String;
        final rowid = violation['rowid'];
        if (!seen.add('$table:$rowid')) continue;
        db.execute('DELETE FROM "$table" WHERE rowid=?', [rowid]);
        final n = db.updatedRows;
        removed += n;
        count('removed', table, n);
      }
      for (final r in requiredRelations) {
        if (!_exists(db, r[0]) || !_exists(db, r[2])) continue;
        db.execute('DELETE FROM "${r[0]}" WHERE ${condition(r)}');
        final n = db.updatedRows;
        removed += n;
        count('removed', r[0], n);
      }
      if (removed == 0) break;
      if (pass == 99) throw StateError('资料关联清理未收敛');
    }
    for (final r in optionalRelations) {
      if (!_exists(db, r[0]) || !_exists(db, r[2])) continue;
      db.execute('UPDATE "${r[0]}" SET "${r[1]}"=NULL WHERE ${condition(r)}');
      count('detached', r[0], db.updatedRows);
    }
  }
}
