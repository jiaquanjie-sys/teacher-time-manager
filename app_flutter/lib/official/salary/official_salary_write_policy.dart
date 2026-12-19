import 'package:sqlite3/sqlite3.dart';
import '../../data/db/write_access.dart';
import '../../domain/ports/salary_operations.dart';
import '../../domain/salary_framework/rules_framework.dart';

class OfficialSalaryWritePolicy implements SalaryWritePolicy {
  OfficialSalaryWritePolicy(this.db);
  final Database db;
  RulesFramework? get _rules {
    try {
      return db.select("SELECT 1 FROM salary_institutions WHERE calc_mode='rules' LIMIT 1").isEmpty ? null : RulesFramework(db);
    } on SqliteException { return null; }
  }
  @override
  void beforeSessionWrite({required String classId, String? sessionId,
      required List<String> utcTimes, required bool touchesCompleted}) {
    assertDatabaseWritable(db);
    if (!touchesCompleted) return;
    if (legacyCompatibilityEnded?.call() == true) {
      assertLegacyRecordingOpen(db, classId: classId, sessionId: sessionId);
    }
    _rules?.assertEditable(classId: classId, sessionId: sessionId, utcTimes: utcTimes);
  }
  @override
  void afterSessionWrite(String sessionId) => _rules?.stampSession(sessionId);
  @override
  void beforeSessionDelete(String sessionId) {
    assertDatabaseWritable(db);
    final rows = db.select('SELECT class_id,actual_start,scheduled_at,status FROM tutoring_sessions WHERE id=?', [sessionId]);
    if (rows.isEmpty) return;
    final row = rows.first;
    beforeSessionWrite(classId: row['class_id'] as String? ?? '', sessionId: sessionId,
      utcTimes: [row['actual_start'] as String? ?? row['scheduled_at'] as String], touchesCompleted: row['status']=='completed');
  }
}
