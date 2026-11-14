import 'package:teacher_time_manager/domain/models/semester.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';

const week1ExpectedDayOfWeek = 1;

const dayOfWeekLabels = {
  1: '周一',
  2: '周二',
  3: '周三',
  4: '周四',
  5: '周五',
  6: '周六',
  7: '周日',
};

int jsDateToDayOfWeek(DateTime date) {
  // Dart DateTime.weekday is 1=Monday … 7=Sunday, matching the legacy JS helper.
  return date.weekday;
}

int dayOfWeekFromDateOnly(String dateKey) =>
    jsDateToDayOfWeek(parseDateOnly(dateKey));

String dayOfWeekLabel(int dayOfWeek) =>
    dayOfWeekLabels[dayOfWeek] ?? '周$dayOfWeek';

String formatWeekdayDateLabel(DateTime date) {
  return '${dayOfWeekLabel(jsDateToDayOfWeek(date))} ${date.month}/${date.day}';
}

class Week1ValidationResult {
  const Week1ValidationResult({
    required this.valid,
    required this.actualDayOfWeek,
    required this.message,
  });

  final bool valid;
  final int actualDayOfWeek;
  final String message;
}

Week1ValidationResult validateWeek1StartDate(String week1StartDate) {
  final actualDayOfWeek = dayOfWeekFromDateOnly(week1StartDate);
  if (actualDayOfWeek == week1ExpectedDayOfWeek) {
    return Week1ValidationResult(
      valid: true,
      actualDayOfWeek: actualDayOfWeek,
      message: '',
    );
  }
  return Week1ValidationResult(
    valid: false,
    actualDayOfWeek: actualDayOfWeek,
    message:
        '第 1 教学周起始日必须是周一，当前 $week1StartDate 为${dayOfWeekLabel(actualDayOfWeek)}。课表「周几」与日期将无法对应。',
  );
}

/// 将第 1 周起始日回退到最近的周一（含当日若已是周一）。
String snapWeek1StartToMonday(String week1StartDate) {
  final date = parseDateOnly(week1StartDate);
  final dow = jsDateToDayOfWeek(date);
  final delta =
      dow == week1ExpectedDayOfWeek ? 0 : dow - week1ExpectedDayOfWeek;
  return toLocalDateString(addCalendarDays(date, -delta));
}

class SemesterAlignmentReport {
  const SemesterAlignmentReport({
    required this.week1Valid,
    required this.week1Message,
    required this.week1ActualDayOfWeek,
  });

  final bool week1Valid;
  final String week1Message;
  final int week1ActualDayOfWeek;
}

SemesterAlignmentReport checkSemesterAlignment(Semester semester) {
  final week1 = validateWeek1StartDate(semester.week1StartDate);
  return SemesterAlignmentReport(
    week1Valid: week1.valid,
    week1Message: week1.message,
    week1ActualDayOfWeek: week1.actualDayOfWeek,
  );
}

class WeekDayAlignment {
  const WeekDayAlignment({
    required this.date,
    required this.actualDayOfWeek,
    required this.expectedDayOfWeek,
    required this.weekdayMismatch,
  });

  final String date;
  final int actualDayOfWeek;
  final int expectedDayOfWeek;
  final bool weekdayMismatch;
}

List<WeekDayAlignment> alignWeekDays(String weekStartDate) {
  final weekStart = parseDateOnly(weekStartDate);
  return List.generate(7, (index) {
    final date = addCalendarDays(weekStart, index);
    final dateKey = toLocalDateString(date);
    final actual = jsDateToDayOfWeek(date);
    final expected = index + 1;
    return WeekDayAlignment(
      date: dateKey,
      actualDayOfWeek: actual,
      expectedDayOfWeek: expected,
      weekdayMismatch: actual != expected,
    );
  });
}

bool weekHasDayMismatch(String weekStartDate) {
  return alignWeekDays(weekStartDate).any((day) => day.weekdayMismatch);
}

String? buildWeekAlignmentWarning(Semester semester, String weekStartDate) {
  final actual = jsDateToDayOfWeek(parseDateOnly(semester.week1StartDate));
  if (actual != week1ExpectedDayOfWeek) {
    return '学期第 1 周起始日（${semester.week1StartDate}）不是周一，而是${dayOfWeekLabel(actual)}。周视图列与课表「周几」可能错位，请在设置中改为周一。';
  }
  if (weekHasDayMismatch(weekStartDate)) {
    return '本周日期与「周几」列假设不一致，请检查学期第 1 周起始日是否为周一。';
  }
  return null;
}
