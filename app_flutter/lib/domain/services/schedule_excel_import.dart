import 'package:teacher_time_manager/data/db/transaction.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/domain/models/schedule_import.dart';
import 'package:teacher_time_manager/domain/models/school_schedule.dart';
import 'package:teacher_time_manager/domain/services/period_timetable.dart';
import 'package:teacher_time_manager/domain/services/schedule_excel_parser.dart';
import 'package:teacher_time_manager/domain/services/schedule_validation.dart';
import 'package:teacher_time_manager/domain/services/school_schedule_service.dart';

const _courseColors = [
  '#3b82f6',
  '#10b981',
  '#f59e0b',
  '#8b5cf6',
  '#ec4899',
  '#06b6d4',
];

class ScheduleExcelImportService {
  ScheduleExcelImportService({
    required this.schedule,
    required this.settings,
  });

  final SchoolScheduleService schedule;
  final UserSettingsRepository settings;

  ScheduleImportPreview parseMatrix(
    List<List<String>> matrix, {
    String sheetName = '',
  }) {
    final timetable = parseSchoolPeriodTimetableJson(
      settings.getPreferences().schoolPeriodTimetableJson,
    );
    return parseScheduleMatrix(matrix, sheetName, timetable);
  }

  ScheduleImportResult importParsed(
    ScheduleImportPreview preview, {
    required ScheduleImportMode mode,
    bool dryRun = false,
    bool matchSemester = true,
  }) {
    final semesterOk = _applySemesterWarnings(preview, matchSemester);
    if (!semesterOk) {
      return _emptyResult(preview, dryRun: dryRun, matched: false);
    }

    final semester = schedule.activeSemester;
    if (semester == null) {
      preview.errors.add('未设置当前学期，无法导入');
      return _emptyResult(preview, dryRun: dryRun, matched: false);
    }

    if (preview.errors.isNotEmpty) {
      return _emptyResult(preview, dryRun: dryRun, matched: true);
    }

    final validRows = [
      for (final row in preview.rows)
        if (row.teachingWeek >= 1 &&
            row.teachingWeek <= semester.totalTeachingWeeks)
          row,
    ];
    if (validRows.length < preview.rows.length) {
      preview.warnings.add(
        '已过滤 ${preview.rows.length - validRows.length} 条超出当前学期教学周范围的条目',
      );
    }

    if (dryRun) {
      return _emptyResult(preview, dryRun: true, matched: true);
    }

    return inTransaction(schedule.repo.db, () {
      var entriesDeleted = 0;
      if (mode == ScheduleImportMode.replace) {
        entriesDeleted = _deleteReplaceTargets(
            validRows.where((row) => !row.hasConflict).toList());
      }

      final courseCache = <String, Course>{};
      final createdCourseKeys = <String>{};
      final updatedCourseKeys = <String>{};
      var entriesWritten = 0;
      var entriesSkipped = 0;
      final writtenSlots = <String>{};

      for (final row in validRows) {
        if (row.hasConflict) {
          entriesSkipped++;
          continue;
        }
        final slot = _slotKey(row);
        if (writtenSlots.contains(slot)) {
          entriesSkipped++;
          continue;
        }

        try {
          final key = _courseKey(row.courseName, row.className, row.location);
          final resolved = _resolveCourse(row, courseCache);
          if (resolved.created) {
            createdCourseKeys.add(key);
          } else if (resolved.updated) {
            updatedCourseKeys.add(key);
          }

          final notes = row.campus == null || row.campus!.isEmpty
              ? ''
              : '校区：${row.campus}';

          if (mode == ScheduleImportMode.merge) {
            final weekEntries = schedule.getScheduleForWeek(row.teachingWeek);
            final overlaps =
                weekEntries.any((entry) => _rowsOverlapExisting(row, entry));
            if (overlaps) {
              entriesSkipped++;
              continue;
            }
          }

          schedule.upsertScheduleEntry(
            teachingWeek: row.teachingWeek,
            courseId: resolved.course.id,
            dayOfWeek: row.dayOfWeek,
            startTime: row.startTime,
            endTime: row.endTime,
            notes: notes,
          );
          writtenSlots.add(slot);
          entriesWritten++;
        } on AppException catch (error) {
          if (error.code == 'S-003' && mode == ScheduleImportMode.merge) {
            entriesSkipped++;
            continue;
          }
          rethrow;
        }
      }

      return ScheduleImportResult(
        preview: preview,
        coursesCreated: createdCourseKeys.length,
        coursesUpdated: updatedCourseKeys.length,
        entriesWritten: entriesWritten,
        entriesSkipped: entriesSkipped,
        entriesDeleted: entriesDeleted,
        semesterMatched: true,
        dryRun: false,
      );
    });
  }

  bool _applySemesterWarnings(
      ScheduleImportPreview preview, bool matchSemester) {
    if (!matchSemester) return true;
    final semester = schedule.activeSemester;
    if (semester == null) {
      preview.errors.add('未设置当前学期，请先在设置页创建并激活学期');
      return false;
    }
    if (preview.meta.totalWeeks != null &&
        preview.meta.totalWeeks != semester.totalTeachingWeeks) {
      preview.warnings.add(
        'Excel 标注共 ${preview.meta.totalWeeks} 周，当前学期为 ${semester.totalTeachingWeeks} 周，超出范围的周次将被忽略',
      );
    }
    if (preview.meta.semesterLabel != null) {
      preview.warnings.add(
        'Excel 学期：${preview.meta.semesterLabel}；当前活跃学期：${semester.name}',
      );
    }
    return true;
  }

  int _deleteReplaceTargets(List<ParsedScheduleRow> rows) {
    final weeks = {for (final row in rows) row.teachingWeek};
    var deleted = 0;
    for (final week in weeks) {
      final existing = schedule.getScheduleForWeek(week);
      for (final entry in existing) {
        final shouldDelete = rows.any(
          (row) => row.teachingWeek == week && _rowsOverlapExisting(row, entry),
        );
        if (shouldDelete) {
          schedule.deleteScheduleEntry(entry.id);
          deleted++;
        }
      }
    }
    return deleted;
  }

  ({Course course, bool created, bool updated}) _resolveCourse(
    ParsedScheduleRow row,
    Map<String, Course> cache,
  ) {
    final key = _courseKey(row.courseName, row.className, row.location);
    final cached = cache[key];
    if (cached != null) {
      return (course: cached, created: false, updated: false);
    }

    final location = row.location.trim();
    final existing = schedule.listCourses().where(
          (course) =>
              course.name == row.courseName &&
              course.className == row.className &&
              course.location == location,
        );
    final durationMinutes =
        durationMinutesFromHhmmRange(row.startTime, row.endTime);
    final found = existing.isEmpty ? null : existing.first;

    if (found != null) {
      final updated = schedule.upsertCourse(
        id: found.id,
        name: row.courseName,
        className: row.className,
        location: location.isEmpty ? found.location : location,
        durationMinutes:
            durationMinutes < 30 ? found.durationMinutes : durationMinutes,
        color: found.color,
      );
      cache[key] = updated;
      final changed = updated.durationMinutes != found.durationMinutes;
      return (course: updated, created: false, updated: changed);
    }

    final created = schedule.upsertCourse(
      name: row.courseName,
      className: row.className,
      location: location,
      durationMinutes: durationMinutes < 30 ? 45 : durationMinutes,
      color: _colorForCourse(row.courseName),
    );
    cache[key] = created;
    return (course: created, created: true, updated: false);
  }

  ScheduleImportResult _emptyResult(
    ScheduleImportPreview preview, {
    required bool dryRun,
    required bool matched,
  }) {
    return ScheduleImportResult(
      preview: preview,
      coursesCreated: 0,
      coursesUpdated: 0,
      entriesWritten: 0,
      entriesSkipped: 0,
      entriesDeleted: 0,
      semesterMatched: matched,
      dryRun: dryRun,
    );
  }
}

String _courseKey(String courseName, String className, String location) =>
    '$courseName::$className::$location';

String _slotKey(ParsedScheduleRow row) =>
    '${row.teachingWeek}|${row.dayOfWeek}|${row.startTime}|${row.endTime}';

String _colorForCourse(String courseName) {
  var hash = 0;
  for (var index = 0; index < courseName.length; index++) {
    hash = (hash + courseName.codeUnitAt(index) * (index + 1)) %
        _courseColors.length;
  }
  return _courseColors[hash];
}

bool _rowsOverlapExisting(
    ParsedScheduleRow row, ScheduleEntryWithCourse entry) {
  if (row.teachingWeek != entry.teachingWeek ||
      row.dayOfWeek != entry.dayOfWeek) {
    return false;
  }
  final overlap = [
        minutesFromHhmm(row.endTime),
        minutesFromHhmm(entry.endTime),
      ].reduce((a, b) => a < b ? a : b) -
      [
        minutesFromHhmm(row.startTime),
        minutesFromHhmm(entry.startTime),
      ].reduce((a, b) => a > b ? a : b);
  return overlap >= 1;
}
