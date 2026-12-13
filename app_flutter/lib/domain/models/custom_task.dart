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
    this.salaryAmount,
  });

  final String id;
  final String typeLabel;
  final String title;
  final String color;
  final String scheduledAt;
  final int durationMinutes;
  final CustomTaskStatus status;
  final String notes;

  /// 固定金额。空或 0 表示没有薪资，不换算成课时或时薪。
  final double? salaryAmount;

  double get payableSalary =>
      salaryAmount != null && salaryAmount! > 0 ? salaryAmount! : 0;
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

/// 常用日常任务模板（可拖到周视图生成真实任务）。
class CommonTaskTemplate {
  const CommonTaskTemplate({
    required this.id,
    required this.typeLabel,
    required this.title,
    required this.color,
    required this.durationMinutes,
    this.sortOrder = 0,
  });

  final String id;
  final String typeLabel;
  final String title;
  final String color;
  final int durationMinutes;
  final int sortOrder;
}

class CommonTaskType {
  const CommonTaskType({
    required this.id,
    required this.label,
    this.sortOrder = 0,
  });

  final String id;
  final String label;
  final int sortOrder;
}

class CommonTaskColor {
  const CommonTaskColor({
    required this.id,
    required this.color,
    this.sortOrder = 0,
  });

  final String id;
  final String color;
  final int sortOrder;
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
