enum StatsPeriodKind { day, week, month, semester, year, all }

class StatsPeriod {
  const StatsPeriod({
    required this.kind,
    required this.anchor,
    this.useTeachingWeek = true,
  });

  final StatsPeriodKind kind;
  final DateTime anchor;
  final bool useTeachingWeek;
}

class ResolvedPeriodBounds {
  const ResolvedPeriodBounds({
    required this.kind,
    required this.start,
    required this.end,
  });

  final StatsPeriodKind kind;
  final DateTime start;
  final DateTime end;
}

class TutoringSalarySessionRow {
  const TutoringSalarySessionRow({
    required this.sessionId,
    required this.date,
    required this.className,
    required this.durationMinutes,
    required this.calculatedAmount,
    required this.adjustedAmount,
    required this.isSettled,
    required this.notes,
  });

  final String sessionId;
  final String date;
  final String className;
  final int durationMinutes;
  final double calculatedAmount;
  final double adjustedAmount;
  final bool isSettled;
  final String notes;
}

class TutoringSalaryClassRow {
  const TutoringSalaryClassRow({
    required this.classId,
    required this.className,
    required this.sessions,
    required this.hours,
    required this.calculated,
    required this.adjusted,
  });

  final String classId;
  final String className;
  final int sessions;
  final double hours;
  final double calculated;
  final double adjusted;
}

class TutoringSalaryReport {
  const TutoringSalaryReport({
    required this.totalSessions,
    required this.totalHours,
    required this.calculatedSalary,
    required this.adjustedSalary,
    required this.settledSalary,
    required this.unsettledSalary,
    required this.currency,
    required this.byClass,
    required this.sessions,
    required this.period,
  });

  final int totalSessions;
  final double totalHours;
  final double calculatedSalary;
  final double adjustedSalary;
  final double settledSalary;
  final double unsettledSalary;
  final String currency;
  final List<TutoringSalaryClassRow> byClass;
  final List<TutoringSalarySessionRow> sessions;
  final ResolvedPeriodBounds period;
}

class StudyCategoryRow {
  const StudyCategoryRow({
    required this.category,
    required this.minutes,
    required this.sessions,
  });

  final String category;
  final int minutes;
  final int sessions;
}

class StudyReport {
  const StudyReport({
    required this.totalMinutes,
    required this.averageDailyMinutes,
    required this.byCategory,
    required this.projectsCompleted,
    required this.projectsOverdue,
    required this.period,
  });

  final int totalMinutes;
  final int averageDailyMinutes;
  final List<StudyCategoryRow> byCategory;
  final int projectsCompleted;
  final int projectsOverdue;
  final ResolvedPeriodBounds period;
}

class FitnessReport {
  const FitnessReport({
    required this.sessionsCompleted,
    required this.targetSessions,
    required this.totalMinutes,
    required this.achievementRate,
    required this.period,
  });

  final int sessionsCompleted;
  final int targetSessions;
  final int totalMinutes;
  final double achievementRate;
  final ResolvedPeriodBounds period;
}

const studyCategoryLabels = <String, String>{
  'lesson_prep': '备课',
  'research': '科研',
  'certification': '考证',
  'skill': '技能',
  'other': '其他',
};

String studyCategoryLabel(String value) => studyCategoryLabels[value] ?? value;
