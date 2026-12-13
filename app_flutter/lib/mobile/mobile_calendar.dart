import '../domain/services/period_timetable.dart';
import 'mobile_event.dart';

enum CourseFilter { all, school, tutoring }

enum PayScope { day, week, custom }

CourseFilter courseFilterFromName(String? raw) => switch (raw) {
      'school' => CourseFilter.school,
      'tutoring' => CourseFilter.tutoring,
      _ => CourseFilter.all,
    };

String courseFilterName(CourseFilter filter) => switch (filter) {
      CourseFilter.all => 'all',
      CourseFilter.school => 'school',
      CourseFilter.tutoring => 'tutoring',
    };

String courseFilterLabel(CourseFilter filter) => switch (filter) {
      CourseFilter.all => '全部',
      CourseFilter.school => '学校课',
      CourseFilter.tutoring => '辅导课',
    };

DateTime dateOnly(DateTime value) =>
    DateTime(value.year, value.month, value.day);

DateTime mondayOf(DateTime value) {
  final day = dateOnly(value);
  return day.subtract(Duration(days: day.weekday - 1));
}

/// 只在用户保存的节次表上做起止时间精确匹配。空表不使用默认节次。
String? exactPeriodLabel(String start, String end, List<PeriodSlot> slots) {
  if (slots.isEmpty || start.isEmpty || end.isEmpty) return null;
  for (var i = 0; i < slots.length; i++) {
    if (slots[i].startTime != start) continue;
    for (var j = i; j < slots.length; j++) {
      if (j > i &&
          (slots[j].period != slots[j - 1].period + 1 ||
              slots[j - 1].endTime != slots[j].startTime)) {
        break;
      }
      if (slots[j].endTime != end) continue;
      if (i == j) return '${slots[i].period}';
      return '${slots[i].period}-${slots[j].period}';
    }
  }
  return null;
}

String roomShort(String location) {
  final trimmed = location.trim();
  if (trimmed.isEmpty) return '';
  final parts = trimmed.split(RegExp(r'\s+'));
  return parts.length >= 2 ? parts.last : trimmed;
}

class CalendarQuery {
  const CalendarQuery({
    required this.rangeStart,
    required this.rangeEnd,
    required this.startMinute,
    required this.endMinute,
    required this.filter,
    required this.scope,
  });

  final DateTime rangeStart;
  final DateTime rangeEnd;
  final int startMinute;
  final int endMinute;
  final CourseFilter filter;
  final PayScope scope;

  int get windowMinutes => endMinute - startMinute;

  bool get validWindow =>
      startMinute >= 0 && endMinute <= 24 * 60 && startMinute < endMinute;

  bool containsDate(DateTime day) {
    final date = dateOnly(day);
    return !date.isBefore(dateOnly(rangeStart)) &&
        !date.isAfter(dateOnly(rangeEnd));
  }
}

class CalendarBlock {
  const CalendarBlock({
    required this.event,
    required this.sliceStart,
    required this.sliceEnd,
    required this.lane,
    required this.lanes,
    required this.continuation,
    required this.top,
    required this.height,
  });

  final MobileEvent event;
  final DateTime sliceStart, sliceEnd;
  final int lane, lanes;
  final bool continuation;
  final double top, height;
}

class DayColumn {
  const DayColumn({
    required this.date,
    required this.inRange,
    required this.weekend,
    required this.blocks,
    required this.overflow,
  });

  final DateTime date;
  final bool inRange, weekend;
  final List<CalendarBlock> blocks;
  final int overflow;
}

class WeekBoard {
  const WeekBoard({required this.monday, required this.days});
  final DateTime monday;
  final List<DayColumn> days;
}

class DayItem {
  const DayItem({required this.event, required this.continuation});
  final MobileEvent event;
  final bool continuation;
}

class PayRollup {
  const PayRollup({
    required this.courseCount,
    required this.schoolCount,
    required this.tutoringCount,
    required this.pendingCount,
    required this.knownFen,
    required this.periodAdjustment,
    required this.partialWindow,
    required this.scope,
    required this.filter,
  });

  final int courseCount, schoolCount, tutoringCount, pendingCount;
  final int? knownFen;
  final bool periodAdjustment, partialWindow;
  final PayScope scope;
  final CourseFilter filter;

  String get headline => switch (scope) {
        PayScope.day => '当日预计课酬',
        PayScope.week => '本周预计课酬',
        PayScope.custom => '所选范围预计课酬',
      };

  String amountText({required bool hide}) {
    if (hide) return '已隐藏';
    if (courseCount == 0) return formatFen(0);
    if (pendingCount >= courseCount || knownFen == null) return '待核算';
    if (pendingCount > 0) {
      return '已核算 ${formatFen(knownFen!)} · $pendingCount 次待核算';
    }
    return formatFen(knownFen!);
  }
}

class CacheSpan {
  const CacheSpan({this.start, this.end, this.synced = false});
  final DateTime? start, end;
  final bool synced;

  bool covers(DateTime from, DateTime to) {
    if (start == null || end == null) return false;
    return !dateOnly(from).isBefore(start!) && !dateOnly(to).isAfter(end!);
  }
}

/// 旧缓存没有覆盖区间时，不能把空白周当成确实无课。
bool rangeIsKnown(CalendarQuery query, CacheSpan span, List<MobileEvent> events) {
  if (span.covers(query.rangeStart, query.rangeEnd)) return true;
  if (span.start != null || span.end != null || !span.synced) return false;
  final start = dateOnly(query.rangeStart);
  final end = dateOnly(query.rangeEnd).add(const Duration(days: 1));
  return events.any((event) =>
      !event.start.isBefore(start) && event.start.isBefore(end));
}

String emptyCopy(CourseFilter filter, {required bool day}) {
  final scope = day ? '今天' : '本周';
  return switch (filter) {
    CourseFilter.all => '$scope没有安排',
    CourseFilter.school => '$scope没有学校课',
    CourseFilter.tutoring => '$scope没有辅导课',
  };
}

String formatFen(int fen) {
  final negative = fen < 0;
  final abs = fen.abs();
  final cents = abs % 100;
  final digits = (abs ~/ 100).toString();
  final buf = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buf.write(',');
    buf.write(digits[i]);
  }
  final tail = cents == 0 ? '' : '.${cents.toString().padLeft(2, '0')}';
  return '${negative ? '-' : ''}¥$buf$tail';
}

bool matchesFilter(MobileEvent event, CourseFilter filter) => switch (filter) {
      CourseFilter.all => true,
      CourseFilter.school => event.kind == MobileKind.school,
      CourseFilter.tutoring => event.kind == MobileKind.tutoring,
    };

bool intersectsWindow(MobileEvent event, int startMinute, int endMinute) {
  var day = dateOnly(event.start);
  final last = dateOnly(event.end.subtract(const Duration(microseconds: 1)));
  while (!day.isAfter(last)) {
    final winStart = day.add(Duration(minutes: startMinute));
    final winEnd = day.add(Duration(minutes: endMinute));
    final segStart = event.start.isBefore(day) ? day : event.start;
    final next = day.add(const Duration(days: 1));
    final segEnd = event.end.isAfter(next) ? next : event.end;
    final from = segStart.isBefore(winStart) ? winStart : segStart;
    final to = segEnd.isAfter(winEnd) ? winEnd : segEnd;
    if (to.isAfter(from)) return true;
    day = next;
  }
  return false;
}

bool clippedByWindow(MobileEvent event, int startMinute, int endMinute) {
  final day = dateOnly(event.start);
  final winStart = day.add(Duration(minutes: startMinute));
  final winEnd = day.add(Duration(minutes: endMinute));
  final next = day.add(const Duration(days: 1));
  final segEnd = event.end.isAfter(next) ? next : event.end;
  return event.start.isBefore(winStart) || segEnd.isAfter(winEnd);
}

List<MobileEvent> deduped(Iterable<MobileEvent> events) {
  final byKey = <String, MobileEvent>{};
  for (final event in events) {
    final previous = byKey[event.instanceKey];
    if (previous == null) {
      byKey[event.instanceKey] = event;
      continue;
    }
    final conflict = previous.payFen != event.payFen ||
        previous.payTrust != event.payTrust;
    if (conflict) {
      byKey[event.instanceKey] = previous.copyWith(
          clearPay: true,
          payTrustName: PayTrust.missing.name,
          paySummary: '重复记录金额不一致',
          settled: false);
    }
  }
  return byKey.values.toList();
}

PayRollup rollup(List<MobileEvent> events, CalendarQuery query) {
  final seen = deduped(events.where((event) =>
      event.countsAsCourse &&
      matchesFilter(event, query.filter) &&
      query.containsDate(event.start) &&
      intersectsWindow(event, query.startMinute, query.endMinute)));
  var school = 0, tutoring = 0, pending = 0, known = 0, knownCount = 0;
  var period = false, partial = false;
  for (final event in seen) {
    if (event.kind == MobileKind.school) school++;
    if (event.kind == MobileKind.tutoring) tutoring++;
    if (clippedByWindow(event, query.startMinute, query.endMinute)) {
      partial = true;
    }
    if (event.payTrust == PayTrust.lesson && event.payFen != null) {
      known += event.payFen!;
      knownCount++;
    } else {
      pending++;
      if (event.payTrust == PayTrust.period) period = true;
    }
  }
  return PayRollup(
      courseCount: seen.length,
      schoolCount: school,
      tutoringCount: tutoring,
      pendingCount: pending,
      knownFen: knownCount == 0 ? null : known,
      periodAdjustment: period,
      partialWindow: partial,
      scope: query.scope,
      filter: query.filter);
}

WeekBoard buildWeekBoard({
  required List<MobileEvent> events,
  required DateTime weekMonday,
  required CalendarQuery query,
}) {
  final monday = mondayOf(weekMonday);
  final unique = deduped(events);
  final days = <DayColumn>[];
  for (var index = 0; index < 7; index++) {
    final date = monday.add(Duration(days: index));
    final slices = <_Slice>[];
    for (final event in unique) {
      if (!matchesFilter(event, query.filter)) continue;
      final slice = _sliceOn(event, date, query.startMinute, query.endMinute);
      if (slice != null) slices.add(slice);
    }
    slices.sort((a, b) => a.start.compareTo(b.start));
    final laneEnds = <DateTime>[];
    for (final slice in slices) {
      var placed = false;
      for (var lane = 0; lane < laneEnds.length; lane++) {
        if (!slice.start.isBefore(laneEnds[lane])) {
          slice.lane = lane;
          laneEnds[lane] = slice.end;
          placed = true;
          break;
        }
      }
      if (!placed) {
        slice.lane = laneEnds.length;
        laneEnds.add(slice.end);
      }
    }
    final overflow = slices.where((slice) => slice.lane >= 2).length;
    final visible = slices.where((slice) => slice.lane < 2);
    final lanes = laneEnds.isEmpty ? 1 : laneEnds.length.clamp(1, 2);
    final span = query.windowMinutes;
    days.add(DayColumn(
        date: date,
        inRange: query.containsDate(date),
        weekend: date.weekday >= DateTime.saturday,
        overflow: overflow,
        blocks: [
          for (final slice in visible)
            CalendarBlock(
                event: slice.event,
                sliceStart: slice.start,
                sliceEnd: slice.end,
                lane: slice.lane,
                lanes: lanes,
                continuation: dateOnly(slice.event.start) != date,
                top: slice.start.difference(date.add(Duration(minutes: query.startMinute))).inMinutes /
                    span,
                height: slice.end.difference(slice.start).inMinutes / span)
        ]));
  }
  return WeekBoard(monday: monday, days: days);
}

List<DayItem> dayItems(List<MobileEvent> events, DateTime day, CalendarQuery query) {
  final date = dateOnly(day);
  final items = <DayItem>[];
  for (final event in deduped(events)) {
    if (!matchesFilter(event, query.filter)) continue;
    if (_sliceOn(event, date, query.startMinute, query.endMinute) == null) {
      continue;
    }
    items.add(DayItem(
        event: event, continuation: dateOnly(event.start) != date));
  }
  items.sort((a, b) => a.event.start.compareTo(b.event.start));
  return items;
}

class _Slice {
  _Slice(this.event, this.start, this.end);
  final MobileEvent event;
  final DateTime start, end;
  int lane = 0;
}

_Slice? _sliceOn(MobileEvent event, DateTime day, int startMinute, int endMinute) {
  final date = dateOnly(day);
  final next = date.add(const Duration(days: 1));
  if (!event.end.isAfter(date) || !event.start.isBefore(next)) return null;
  final winStart = date.add(Duration(minutes: startMinute));
  final winEnd = date.add(Duration(minutes: endMinute));
  final segStart = event.start.isBefore(date) ? date : event.start;
  final segEnd = event.end.isAfter(next) ? next : event.end;
  final from = segStart.isBefore(winStart) ? winStart : segStart;
  final to = segEnd.isAfter(winEnd) ? winEnd : segEnd;
  if (!to.isAfter(from)) return null;
  return _Slice(event, from, to);
}

String statusLabel(MobileEvent event) {
  if (event.rescheduled) return '已调课';
  return switch (event.status) {
    'completed' => '已完成',
    'scheduled' => '已排课',
    'cancelled' => '已取消',
    'rescheduled' => '已调课',
    'no_show' => '未到',
    'pending' => '未记课',
    '' => '',
    _ => event.status,
  };
}

String semesterLine(String name, String week1Start, int totalWeeks, DateTime day) {
  if (name.trim().isEmpty || week1Start.trim().isEmpty) return '未设置学期';
  final start = DateTime.tryParse(week1Start.length == 10 ? '${week1Start}T00:00:00' : week1Start);
  if (start == null) return '未设置学期';
  final offset = dateOnly(day).difference(dateOnly(start)).inDays;
  final index = (offset / 7).floor() + 1;
  if (totalWeeks > 0 && (index < 1 || index > totalWeeks)) {
    return '$name · 非教学周';
  }
  return '$name · 第 $index 周';
}
