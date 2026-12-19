import '../models/tutoring.dart';
import '../models/salary_summary.dart';

abstract interface class SalaryWritePolicy {
  void beforeSessionWrite({required String classId, String? sessionId,
    required List<String> utcTimes, required bool touchesCompleted});
  void afterSessionWrite(String sessionId);
  void beforeSessionDelete(String sessionId);
}

abstract interface class SalaryOperations {
  T runConsistent<T>(String nowIso, T Function() action);
  void syncSession({required TutoringSession session,
    required TutoringClass tutoringClass, required String nowIso});
  MonthSalarySummary loadMonthSummary(String yearMonth);
}
