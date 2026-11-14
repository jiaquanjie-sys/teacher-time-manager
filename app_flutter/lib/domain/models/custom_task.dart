enum CustomTaskStatus { planned, done, skipped }

class CustomTask {
  const CustomTask({
    required this.id,
    required this.typeLabel,
    required this.title,
    required this.color,
    required this.scheduledAt,
    required this.durationMinutes,
    required this.status,
    required this.notes,
  });

  final String id;
  final String typeLabel;
  final String title;
  final String color;
  final String scheduledAt;
  final int durationMinutes;
  final CustomTaskStatus status;
  final String notes;
}

CustomTaskStatus parseCustomTaskStatus(String raw) {
  return switch (raw) {
    'done' => CustomTaskStatus.done,
    'skipped' => CustomTaskStatus.skipped,
    _ => CustomTaskStatus.planned,
  };
}

String customTaskStatusToSql(CustomTaskStatus value) {
  return switch (value) {
    CustomTaskStatus.planned => 'planned',
    CustomTaskStatus.done => 'done',
    CustomTaskStatus.skipped => 'skipped',
  };
}

class CustomTasksWeekSummary {
  const CustomTasksWeekSummary({
    required this.taskCount,
    required this.completedCount,
    required this.plannedMinutes,
    required this.completedMinutes,
  });

  final int taskCount;
  final int completedCount;
  final int plannedMinutes;
  final int completedMinutes;

  static const empty = CustomTasksWeekSummary(
    taskCount: 0,
    completedCount: 0,
    plannedMinutes: 0,
    completedMinutes: 0,
  );
}
