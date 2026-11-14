class ScheduleImportMeta {
  const ScheduleImportMeta({
    this.semesterLabel,
    this.teacherName,
    this.teacherId,
    this.totalWeeks,
    this.printDate,
    this.classStartDate,
    this.classEndDate,
    this.sheetName,
  });

  final String? semesterLabel;
  final String? teacherName;
  final String? teacherId;
  final int? totalWeeks;
  final String? printDate;
  final String? classStartDate;
  final String? classEndDate;
  final String? sheetName;

  ScheduleImportMeta merge(ScheduleImportMeta other) {
    return ScheduleImportMeta(
      semesterLabel: other.semesterLabel ?? semesterLabel,
      teacherName: other.teacherName ?? teacherName,
      teacherId: other.teacherId ?? teacherId,
      totalWeeks: other.totalWeeks ?? totalWeeks,
      printDate: other.printDate ?? printDate,
      classStartDate: other.classStartDate ?? classStartDate,
      classEndDate: other.classEndDate ?? classEndDate,
      sheetName: other.sheetName ?? sheetName,
    );
  }
}

class ParsedScheduleRow {
  ParsedScheduleRow({
    required this.teachingWeek,
    required this.dayOfWeek,
    required this.startTime,
    required this.endTime,
    required this.courseName,
    required this.className,
    required this.location,
    this.campus,
    this.periodLabel,
    required this.rawCell,
    this.hasConflict = false,
    this.conflictReason,
  });

  final int teachingWeek;
  final int dayOfWeek;
  final String startTime;
  final String endTime;
  final String courseName;
  final String className;
  final String location;
  final String? campus;
  final String? periodLabel;
  final String rawCell;
  bool hasConflict;
  String? conflictReason;
}

class ScheduleImportPreview {
  ScheduleImportPreview({
    required this.meta,
    required this.rows,
    required this.warnings,
    required this.errors,
  });

  ScheduleImportMeta meta;
  final List<ParsedScheduleRow> rows;
  final List<String> warnings;
  final List<String> errors;
}

enum ScheduleImportMode { merge, replace }

class ScheduleImportResult {
  const ScheduleImportResult({
    required this.preview,
    required this.coursesCreated,
    required this.coursesUpdated,
    required this.entriesWritten,
    required this.entriesSkipped,
    required this.entriesDeleted,
    required this.semesterMatched,
    required this.dryRun,
  });

  final ScheduleImportPreview preview;
  final int coursesCreated;
  final int coursesUpdated;
  final int entriesWritten;
  final int entriesSkipped;
  final int entriesDeleted;
  final bool semesterMatched;
  final bool dryRun;
}
