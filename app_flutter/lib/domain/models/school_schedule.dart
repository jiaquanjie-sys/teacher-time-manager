class Course {
  const Course({
    required this.id,
    required this.name,
    required this.className,
    required this.location,
    required this.durationMinutes,
    required this.color,
    required this.createdAt,
    required this.updatedAt,
    this.blockFillColor,
    this.blockAccentColor,
  });

  final String id;
  final String name;
  final String className;
  final String location;
  final int durationMinutes;
  final String color;
  final String createdAt;
  final String updatedAt;
  final String? blockFillColor;
  final String? blockAccentColor;
}

class ScheduleEntry {
  const ScheduleEntry({
    required this.id,
    required this.teachingWeek,
    required this.courseId,
    required this.dayOfWeek,
    required this.startTime,
    required this.endTime,
    required this.isCancelled,
    required this.notes,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final int teachingWeek;
  final String courseId;
  final int dayOfWeek;
  final String startTime;
  final String endTime;
  final bool isCancelled;
  final String notes;
  final String createdAt;
  final String updatedAt;
}

class ScheduleEntryWithCourse {
  const ScheduleEntryWithCourse({
    required this.id,
    required this.teachingWeek,
    required this.courseId,
    required this.dayOfWeek,
    required this.startTime,
    required this.endTime,
    required this.isCancelled,
    required this.courseName,
    required this.className,
    required this.location,
    this.notes = '',
    this.color = '#3b82f6',
    this.durationMinutes = 45,
    this.createdAt = '',
    this.updatedAt = '',
    this.blockFillColor,
    this.blockAccentColor,
  });

  final String id;
  final int teachingWeek;
  final String courseId;
  final int dayOfWeek;
  final String startTime;
  final String endTime;
  final bool isCancelled;
  final String courseName;
  final String className;
  final String location;
  final String notes;
  final String color;
  final int durationMinutes;
  final String createdAt;
  final String updatedAt;
  final String? blockFillColor;
  final String? blockAccentColor;
}

class ConflictResult {
  const ConflictResult({
    required this.hasHardConflict,
    required this.hasSoftConflict,
    this.message,
  });

  final bool hasHardConflict;
  final bool hasSoftConflict;
  final String? message;

  static const none = ConflictResult(
    hasHardConflict: false,
    hasSoftConflict: false,
  );
}

class NextClass {
  const NextClass({
    required this.courseName,
    required this.className,
    required this.location,
    required this.startAt,
    required this.minutesUntilStart,
  });

  final String courseName;
  final String className;
  final String location;
  final DateTime startAt;
  final int minutesUntilStart;
}

class HardTimeBlock {
  const HardTimeBlock({
    required this.id,
    required this.sourceEntityId,
    required this.start,
    required this.end,
  });

  final String id;
  final String sourceEntityId;
  final DateTime start;
  final DateTime end;
}
