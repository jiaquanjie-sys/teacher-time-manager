import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/transaction.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import '../models/tutoring.dart';
import '../models/salary_summary.dart';
import '../ports/salary_operations.dart';
import 'basic_salary.dart';
import 'salary_history_reader.dart';

class BasicSalaryOperations implements SalaryOperations {
  const BasicSalaryOperations(this.repo);
  final AgendaRepository repo;
  @override
  T runConsistent<T>(String nowIso, T Function() action) => inTransaction(repo.db, action);
  @override
  MonthSalarySummary loadMonthSummary(String yearMonth) => SalaryHistoryReader(repo).readMonth(yearMonth);
  @override
  void syncSession({required TutoringSession session, required TutoringClass tutoringClass, required String nowIso}) {
    repo.salaryWritePolicy.beforeSessionWrite(classId: tutoringClass.id, sessionId: session.id,
      utcTimes: [session.actualStart ?? session.scheduledAt], touchesCompleted: true);
    if (session.lessonType != LessonType.regular || session.isNoShow) {
      throw const AppException('此课次需要高级计薪实现，原金额保持不变');
    }
    if (session.status != TutoringSessionStatus.completed) {
      if (!repo.isManualSalaryRecord(session.id)) repo.deleteSalaryRecordForSession(session.id);
      return;
    }
    double? institutionRate;
    if (tutoringClass.customHourlyRate == null) {
      final rates = repo.db.select('SELECT hourly_rate FROM salary_institution_grade_rates WHERE institution_id=? AND grade_level=?',
        [tutoringClass.institutionId, tutoringClass.gradeLevel]);
      if (rates.isNotEmpty) institutionRate = (rates.first['hourly_rate'] as num).toDouble();
      if (institutionRate == null) throw const AppException('缺少已设置的固定时薪，原金额保持不变');
    }
    final rate = tutoringClass.customHourlyRate ?? institutionRate!;
    final amount = calculateBasicSessionSalary(hourlyRate: rate, durationMinutes: session.durationMinutes ?? 0);
    repo.upsertUnsettledSalaryRecord(sessionId: session.id, calculatedAmount: amount, nowIso: nowIso);
    repo.markCompletedSalarySettled(sessionId: session.id, nowIso: nowIso);
  }
}
