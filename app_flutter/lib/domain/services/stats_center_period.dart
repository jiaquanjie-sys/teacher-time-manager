import 'package:teacher_time_manager/domain/models/semester.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/period_resolver.dart';

enum StatsCenterPeriodKind { week, month, year, all }

class StatsCenterBounds {
  const StatsCenterBounds({
    required this.kind,
    required this.start,
    required this.end,
    required this.label,
  });

  final StatsCenterPeriodKind kind;

  /// 含起始。
  final DateTime start;

  /// 开区间终点。全部统计截止到锚点次日 0 点，不含未来。
  final DateTime end;
  final String label;
}

/// 周界沿用统计周期：有学期且能算出教学周时用教学周，否则周一至下周一。
StatsCenterBounds statsCenterBounds({
  required StatsCenterPeriodKind kind,
  required DateTime anchor,
  Semester? semester,
}) {
  switch (kind) {
    case StatsCenterPeriodKind.week:
      final teaching = teachingWeekBounds(anchor, semester);
      final bounds = teaching ?? isoWeekBounds(anchor);
      return StatsCenterBounds(
        kind: kind,
        start: bounds.start,
        end: bounds.end,
        label: _weekLabel(bounds.start, teaching == null ? null : semester),
      );
    case StatsCenterPeriodKind.month:
      final bounds = monthBounds(anchor);
      return StatsCenterBounds(
        kind: kind,
        start: bounds.start,
        end: bounds.end,
        label: '${bounds.start.year}年${bounds.start.month}月',
      );
    case StatsCenterPeriodKind.year:
      return StatsCenterBounds(
        kind: kind,
        start: DateTime(anchor.year, 1, 1),
        end: DateTime(anchor.year + 1, 1, 1),
        label: '${anchor.year}年',
      );
    case StatsCenterPeriodKind.all:
      final today = DateTime(anchor.year, anchor.month, anchor.day);
      return StatsCenterBounds(
        kind: kind,
        start: DateTime(1970, 1, 1),
        end: addCalendarDays(today, 1),
        label: '全部已完成',
      );
  }
}

StatsCenterBounds? previousStatsCenterBounds(
  StatsCenterBounds current, {
  Semester? semester,
}) {
  switch (current.kind) {
    case StatsCenterPeriodKind.week:
      return statsCenterBounds(
        kind: current.kind,
        anchor: addCalendarDays(current.start, -1),
        semester: semester,
      );
    case StatsCenterPeriodKind.month:
      return statsCenterBounds(
        kind: current.kind,
        anchor: DateTime(current.start.year, current.start.month - 1, 1),
      );
    case StatsCenterPeriodKind.year:
      return statsCenterBounds(
        kind: current.kind,
        anchor: DateTime(current.start.year - 1, 6, 1),
      );
    case StatsCenterPeriodKind.all:
      return null;
  }
}

/// 下一自然周期。全部没有下一总计周期。
StatsCenterBounds? nextStatsCenterBounds(
  StatsCenterBounds current, {
  Semester? semester,
}) {
  switch (current.kind) {
    case StatsCenterPeriodKind.week:
      return statsCenterBounds(
        kind: current.kind,
        anchor: current.end,
        semester: semester,
      );
    case StatsCenterPeriodKind.month:
      return statsCenterBounds(
        kind: current.kind,
        anchor: DateTime(current.start.year, current.start.month + 1, 1),
      );
    case StatsCenterPeriodKind.year:
      return statsCenterBounds(
        kind: current.kind,
        anchor: DateTime(current.start.year + 1, 6, 1),
      );
    case StatsCenterPeriodKind.all:
      return null;
  }
}

String statsCenterPeriodKindLabel(StatsCenterPeriodKind kind) {
  return switch (kind) {
    StatsCenterPeriodKind.week => '本周',
    StatsCenterPeriodKind.month => '本月',
    StatsCenterPeriodKind.year => '本年',
    StatsCenterPeriodKind.all => '全部',
  };
}

String _weekLabel(DateTime start, Semester? semester) {
  final end = addCalendarDays(start, 6);
  final range = '${start.month}/${start.day}–${end.month}/${end.day}';
  if (semester == null) return '周 $range';
  return '教学周 $range';
}
