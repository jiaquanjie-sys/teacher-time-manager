class StudyProject {
  const StudyProject({
    required this.id,
    required this.title,
    required this.category,
    required this.deadline,
    required this.status,
  });

  final String id;
  final String title;
  final String category;
  final String? deadline;
  final String status;
}

class StudySession {
  const StudySession({
    required this.id,
    required this.projectId,
    required this.scheduledStart,
    required this.scheduledEnd,
    required this.durationMinutes,
    required this.status,
  });

  final String id;
  final String projectId;
  final String? scheduledStart;
  final String? scheduledEnd;
  final int? durationMinutes;
  final String status;
}

class FitnessGoal {
  const FitnessGoal({
    required this.id,
    required this.activityType,
    required this.targetSessionsPerWeek,
    required this.targetMinutesPerSession,
    required this.isActive,
  });

  final String id;
  final String activityType;
  final int targetSessionsPerWeek;
  final int targetMinutesPerSession;
  final bool isActive;
}

class FitnessPlan {
  const FitnessPlan({
    required this.id,
    required this.goalId,
    required this.scheduledAt,
    required this.durationMinutes,
    required this.status,
  });

  final String id;
  final String goalId;
  final String scheduledAt;
  final int durationMinutes;
  final String status;
}

class FitnessLog {
  const FitnessLog({
    required this.id,
    required this.planId,
    required this.startedAt,
    required this.durationMinutes,
  });

  final String id;
  final String? planId;
  final String startedAt;
  final int durationMinutes;
}
