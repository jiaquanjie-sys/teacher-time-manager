import 'package:sqlite3/sqlite3.dart';
import 'package:timezone/data/latest.dart' as timezone_data;
import 'package:timezone/timezone.dart' as timezone;
import '../../core/result/app_exception.dart';
import '../../data/db/write_access.dart';
import '../ports/salary_operations.dart';

/// Shared immutable-history protection; never executes a salary rule.
class FixedSalaryGuard {
  FixedSalaryGuard(this.db);
  final Database db;
  static bool _zonesReady = false;

  bool isFixedSession(String sessionId) {
    final rows = db.select('SELECT class_id,actual_start,scheduled_at FROM tutoring_sessions WHERE id=?', [sessionId]);
    if (rows.isEmpty) return false;
    final row = rows.first;
    try {
      _assertNotFixed(classId: row['class_id'] as String? ?? '', sessionId: sessionId,
        utcTimes: [row['actual_start'] as String? ?? row['scheduled_at'] as String]);
      return false;
    } on AppException catch (error) {
      if (error.code == 'SALARY_FIXED') return true;
      rethrow;
    }
  }

  String? institutionFor(String classId, String? sessionId) {
    final session = db.select('SELECT institution_id FROM tutoring_sessions WHERE id=?', [sessionId]);
    final own = session.isEmpty ? null : session.first['institution_id'] as String?;
    if (own != null && own.isNotEmpty) return own;
    final rows = db.select('SELECT institution_id FROM tutoring_classes WHERE id=?', [classId]);
    return rows.isEmpty ? null : rows.first['institution_id'] as String?;
  }

  void assertEditable({required String classId, String? sessionId, required List<String> utcTimes}) {
    assertDatabaseWritable(db);
    _assertNotFixed(classId: classId, sessionId: sessionId, utcTimes: utcTimes);
  }

  void _assertNotFixed({required String classId, String? sessionId, required List<String> utcTimes}) {
    if (sessionId != null) {
      if (db.select('SELECT 1 FROM salary_records WHERE session_id=? AND is_settled=1', [sessionId]).isNotEmpty ||
          db.select("SELECT 1 FROM salary_ledger_entries e WHERE source_type='session' AND source_id=? AND status='settled' AND entry_kind<>'reversal' AND NOT EXISTS (SELECT 1 FROM salary_ledger_entries r WHERE r.reverses_entry_id=e.id)", [sessionId]).isNotEmpty) {
        throw const AppException('已固定工资的课次只能查看', code: 'SALARY_FIXED');
      }
    }
    final institution = institutionFor(classId, sessionId);
    if (institution == null) return;
    if (!_zonesReady) { timezone_data.initializeTimeZones(); _zonesReady = true; }
    for (final period in db.select("SELECT * FROM salary_period_records WHERE status IN ('locked','settled')")) {
      for (final raw in utcTimes) {
        final instant = DateTime.tryParse(raw);
        if (instant == null) throw const AppException('无法确认历史工资所属日期');
        final local = timezone.TZDateTime.from(instant, timezone.getLocation(period['period_timezone'] as String));
        final date = '${local.year.toString().padLeft(4, '0')}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')}';
        if (date.compareTo(period['period_start'] as String) < 0 || date.compareTo(period['period_end'] as String) >= 0) continue;
        var belongs = period['calculation_scope'] == 'institution' && period['scope_id'] == institution;
        if (period['calculation_scope'] == 'group') {
          final events = db.select("SELECT e.action FROM salary_group_membership_events e WHERE e.group_id=? AND e.institution_id=? AND e.effective_from<=? AND NOT EXISTS (SELECT 1 FROM salary_group_membership_events newer WHERE newer.supersedes_event_id=e.id) ORDER BY effective_from DESC,created_at DESC,id DESC LIMIT 1", [period['scope_id'], institution, date]);
          belongs = events.isNotEmpty && events.first['action'] == 'join';
        }
        if (belongs) throw const AppException('该机构期间工资已固定，只能查看原记录', code: 'SALARY_FIXED');
      }
    }
  }
}

class BasicSalaryWritePolicy implements SalaryWritePolicy {
  BasicSalaryWritePolicy(this.db) : guard = FixedSalaryGuard(db);
  final Database db;
  final FixedSalaryGuard guard;
  @override
  void beforeSessionWrite({required String classId, String? sessionId,
      required List<String> utcTimes, required bool touchesCompleted}) {
    assertDatabaseWritable(db);
    if (!touchesCompleted) return;
    guard.assertEditable(classId: classId, sessionId: sessionId, utcTimes: utcTimes);
    final institution = guard.institutionFor(classId, sessionId);
    final advanced = db.select("SELECT 1 FROM salary_institutions WHERE id=? AND (calc_mode='rules' OR COALESCE(salary_rule_kind,'grade_hourly')<>'grade_hourly')", [institution]);
    if (advanced.isNotEmpty) throw const AppException('此课次需要高级计薪实现；基础框架保留原资料和已存金额');
  }
  @override
  void afterSessionWrite(String sessionId) {}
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
