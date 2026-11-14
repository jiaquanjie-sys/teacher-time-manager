import 'package:teacher_time_manager/domain/models/schedule_import.dart';
import 'package:teacher_time_manager/domain/services/location_label.dart';
import 'package:teacher_time_manager/domain/services/period_timetable.dart';
import 'package:teacher_time_manager/domain/services/schedule_validation.dart';

final _cellLinePattern = RegExp(r'^(.+?)/\((\d+)-(\d+)节\)(.+?)/(.+)$');

const _dayColumnMap = <int, int>{
  2: 1,
  3: 2,
  4: 3,
  5: 4,
  6: 5,
};

/// 展开「1-4周,14-16周(双)」为教学周列表。对照旧 `parseWeekSegments`。
List<int> parseWeekSegments(String weekText, int maxWeeks) {
  final weeks = <int>{};
  final segments = weekText
      .split(RegExp('[,，]'))
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty);

  final parityGroup = r'(?:[\(（](单|双)[\)）])?';
  final rangePattern = RegExp('^(\\d+)-(\\d+)周$parityGroup\$');
  final singlePattern = RegExp('^(\\d+)周$parityGroup\$');

  for (final segment in segments) {
    final rangeMatch = rangePattern.firstMatch(segment);
    final singleMatch =
        rangeMatch == null ? singlePattern.firstMatch(segment) : null;

    int start;
    int end;
    String? parity;
    if (rangeMatch != null) {
      start = int.parse(rangeMatch.group(1)!);
      end = int.parse(rangeMatch.group(2)!);
      parity = rangeMatch.group(3);
    } else if (singleMatch != null) {
      start = int.parse(singleMatch.group(1)!);
      end = start;
      parity = singleMatch.group(2);
    } else {
      continue;
    }

    for (var week = start; week <= end; week++) {
      if (parity == '双' && week % 2 != 0) continue;
      if (parity == '单' && week % 2 == 0) continue;
      if (week >= 1 && week <= maxWeeks) {
        weeks.add(week);
      }
    }
  }

  final sorted = weeks.toList()..sort();
  return sorted;
}

bool looksLikeSchoolScheduleMatrix(List<List<String>> matrix) {
  if (matrix.length < 3) return false;
  final title = matrix.first.isEmpty ? '' : matrix.first.first;
  if (title.contains('老师的课表') || title.contains('学年第')) {
    return true;
  }
  for (final row in matrix.take(4)) {
    final joined = row.join(' ');
    if (joined.contains('节次') && joined.contains('星期一')) {
      return true;
    }
  }
  return false;
}

void markPreviewConflicts(List<ParsedScheduleRow> rows) {
  for (var index = 0; index < rows.length; index++) {
    final row = rows[index];
    for (var otherIndex = index + 1; otherIndex < rows.length; otherIndex++) {
      final other = rows[otherIndex];
      if (row.teachingWeek == other.teachingWeek && _rowsOverlap(row, other)) {
        row.hasConflict = true;
        row.conflictReason = '与预览中第 ${otherIndex + 1} 行时间重叠';
        other.hasConflict = true;
        other.conflictReason = '与预览中第 ${index + 1} 行时间重叠';
      }
    }
  }
}

ScheduleImportPreview parseScheduleMatrix(
  List<List<String>> matrix,
  String sheetName, [
  SchoolPeriodTimetable? timetable,
]) {
  final warnings = <String>[];
  final errors = <String>[];
  var meta = ScheduleImportMeta(sheetName: sheetName);
  final resolvedTimetable = timetable ?? cloneDefaultTimetable();

  if (matrix.length < 3) {
    errors.add('工作表行数不足，无法识别矩阵课表');
    return ScheduleImportPreview(
        meta: meta, rows: const [], warnings: warnings, errors: errors);
  }

  meta =
      meta.merge(_parseMetaFromTitleRow(matrix[0].isEmpty ? '' : matrix[0][0]));
  final footerRow = matrix.last;
  if (_isFooterRow(footerRow)) {
    meta = meta
        .merge(_parseMetaFromFooterRow(footerRow.isEmpty ? '' : footerRow[0]));
  }

  final maxWeeks = meta.totalWeeks ?? 20;
  final rows = <ParsedScheduleRow>[];

  for (var rowIndex = 1; rowIndex < matrix.length; rowIndex++) {
    final row = matrix[rowIndex];
    if (_isHeaderRow(row) || _isFooterRow(row)) continue;

    for (final entry in _dayColumnMap.entries) {
      final cellText = entry.key < row.length ? row[entry.key] : '';
      if (cellText.trim().isEmpty) continue;

      final lines = cellText
          .split(RegExp(r'\r?\n'))
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty);

      for (final line in lines) {
        rows.addAll(
          _parseCellLine(
            line: line,
            dayOfWeek: entry.value,
            maxWeeks: maxWeeks,
            warnings: warnings,
            timetable: resolvedTimetable,
          ),
        );
      }
    }
  }

  if (rows.isEmpty) {
    errors.add('未解析到任何课表条目，请确认文件为本校教师矩阵课表格式');
  }

  markPreviewConflicts(rows);
  return ScheduleImportPreview(
      meta: meta, rows: rows, warnings: warnings, errors: errors);
}

ScheduleImportMeta _parseMetaFromTitleRow(String text) {
  final semester = RegExp(r'(\d{4}-\d{4}学年第[12]学期)').firstMatch(text);
  final teacher = RegExp(r'([\u4e00-\u9fa5A-Za-z]+)老师的课表').firstMatch(text);
  final teacherId = RegExp(r'教工号[:：]\s*(\d+)').firstMatch(text);
  return ScheduleImportMeta(
    semesterLabel: semester?.group(1),
    teacherName: teacher?.group(1),
    teacherId: teacherId?.group(1),
  );
}

ScheduleImportMeta _parseMetaFromFooterRow(String text) {
  final weeks = RegExp(r'共\s*(\d+)\s*周').firstMatch(text);
  final dates = RegExp(
    r'(\d{4}-\d{2}-\d{2})正式上课至(\d{4}-\d{2}-\d{2})结束',
  ).firstMatch(text);
  final printDate = RegExp(r'打印时间[:：]\s*(\d{4}-\d{2}-\d{2})').firstMatch(text);
  return ScheduleImportMeta(
    totalWeeks: weeks == null ? null : int.tryParse(weeks.group(1)!),
    classStartDate: dates?.group(1),
    classEndDate: dates?.group(2),
    printDate: printDate?.group(1),
  );
}

({String campus, String location, String className}) _splitCampusRoomAndClass(
    String tail) {
  final trimmed = tail.trim();
  if (trimmed.isEmpty) {
    return (campus: '', location: '', className: '');
  }

  final spaceIndex = trimmed.indexOf(' ');
  if (spaceIndex >= 0) {
    final campus = trimmed.slice(0, spaceIndex).trim();
    final roomAndClass = trimmed.slice(spaceIndex + 1).trim();
    final slash = roomAndClass.indexOf('/');
    if (slash < 0) {
      return (campus: campus, location: roomAndClass, className: '');
    }
    return (
      campus: campus,
      location: roomAndClass.slice(0, slash).trim(),
      className: roomAndClass.slice(slash + 1).trim(),
    );
  }

  final slash = trimmed.indexOf('/');
  if (slash < 0) {
    return (campus: '', location: trimmed, className: '');
  }
  return (
    campus: '',
    location: trimmed.slice(0, slash).trim(),
    className: trimmed.slice(slash + 1).trim(),
  );
}

extension on String {
  String slice(int start, [int? end]) => substring(start, end ?? length);
}

List<ParsedScheduleRow> _parseCellLine({
  required String line,
  required int dayOfWeek,
  required int maxWeeks,
  required List<String> warnings,
  required SchoolPeriodTimetable timetable,
}) {
  final match = _cellLinePattern.firstMatch(line);
  if (match == null) {
    warnings.add('无法解析单元格行：$line');
    return const [];
  }

  final courseName = match.group(1)!.trim();
  final startPeriod = int.parse(match.group(2)!);
  final endPeriod = int.parse(match.group(3)!);
  final weekText = match.group(4)!.trim();
  final tail = match.group(5)!.trim();

  final periodTimes = resolvePeriodTimes(startPeriod, endPeriod, timetable);
  if (periodTimes == null) {
    warnings.add('未知节次 $startPeriod-$endPeriod：$line');
    return const [];
  }

  final duration = durationMinutesFromHhmmRange(
    periodTimes.startTime,
    periodTimes.endTime,
  );
  if (duration < 30 || duration > 180) {
    warnings.add(
      '节次 ${periodTimes.periodLabel} 时长 $duration 分钟超出 30～180：$line',
    );
  }

  final weeks = parseWeekSegments(weekText, maxWeeks);
  if (weeks.isEmpty) {
    warnings.add('未解析到有效周次「$weekText」：$line');
    return const [];
  }

  final split = _splitCampusRoomAndClass(tail);
  final roomCode = extractRoomCode(split.location);
  final classCode = extractClassCode(split.className);
  return [
    for (final teachingWeek in weeks)
      ParsedScheduleRow(
        teachingWeek: teachingWeek,
        dayOfWeek: dayOfWeek,
        startTime: periodTimes.startTime,
        endTime: periodTimes.endTime,
        courseName: courseName,
        className: classCode.isNotEmpty ? classCode : split.className,
        location: roomCode.isNotEmpty ? roomCode : split.location,
        campus: split.campus.isEmpty ? null : split.campus,
        periodLabel: periodTimes.periodLabel,
        rawCell: line,
      ),
  ];
}

bool _isFooterRow(List<String> row) {
  final first = row.isEmpty ? '' : row[0];
  return first.contains('注--') || first.contains('内容顺序为');
}

bool _isHeaderRow(List<String> row) {
  final first = row.isEmpty ? '' : row[0];
  return first == '节次' && row.any((cell) => cell.contains('星期一'));
}

bool _rowsOverlap(
  ParsedScheduleRow left,
  ParsedScheduleRow right,
) {
  if (left.dayOfWeek != right.dayOfWeek) return false;
  final overlap = [
        minutesFromHhmm(left.endTime),
        minutesFromHhmm(right.endTime),
      ].reduce((a, b) => a < b ? a : b) -
      [
        minutesFromHhmm(left.startTime),
        minutesFromHhmm(right.startTime),
      ].reduce((a, b) => a > b ? a : b);
  return overlap >= 1;
}
