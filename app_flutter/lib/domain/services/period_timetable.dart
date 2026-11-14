import 'dart:convert';

import 'package:teacher_time_manager/domain/services/schedule_validation.dart';

class PeriodSlot {
  const PeriodSlot({
    required this.period,
    required this.startTime,
    required this.endTime,
  });

  final int period;
  final String startTime;
  final String endTime;
}

class SchoolPeriodTimetable {
  const SchoolPeriodTimetable({required this.slots});

  final List<PeriodSlot> slots;
}

class PeriodTimeRange {
  const PeriodTimeRange({
    required this.startTime,
    required this.endTime,
    required this.periodLabel,
  });

  final String startTime;
  final String endTime;
  final String periodLabel;
}

/// 默认节次：对照 `docs/samples/school-period-times.md`（每节 40 分钟）。
const defaultPeriodSlots = [
  PeriodSlot(period: 1, startTime: '08:00', endTime: '08:40'),
  PeriodSlot(period: 2, startTime: '08:40', endTime: '09:20'),
  PeriodSlot(period: 3, startTime: '09:35', endTime: '10:15'),
  PeriodSlot(period: 4, startTime: '10:15', endTime: '10:55'),
  PeriodSlot(period: 5, startTime: '11:10', endTime: '11:50'),
  PeriodSlot(period: 6, startTime: '11:50', endTime: '12:30'),
  PeriodSlot(period: 7, startTime: '14:30', endTime: '15:10'),
  PeriodSlot(period: 8, startTime: '15:10', endTime: '15:50'),
  PeriodSlot(period: 9, startTime: '16:05', endTime: '16:45'),
  PeriodSlot(period: 10, startTime: '16:45', endTime: '17:25'),
  PeriodSlot(period: 11, startTime: '19:30', endTime: '20:10'),
  PeriodSlot(period: 12, startTime: '20:10', endTime: '20:50'),
];

final _timePattern = RegExp(r'^([01]\d|2[0-3]):([0-5]\d)$');

SchoolPeriodTimetable cloneDefaultTimetable() {
  return SchoolPeriodTimetable(
    slots: [for (final slot in defaultPeriodSlots) slot],
  );
}

SchoolPeriodTimetable normalizeTimetable(SchoolPeriodTimetable? timetable) {
  if (timetable == null || timetable.slots.isEmpty) {
    return cloneDefaultTimetable();
  }
  final byPeriod = <int, PeriodSlot>{};
  for (final slot in timetable.slots) {
    if (slot.period < 1 ||
        slot.period > 12 ||
        !_timePattern.hasMatch(slot.startTime) ||
        !_timePattern.hasMatch(slot.endTime)) {
      continue;
    }
    byPeriod[slot.period] = slot;
  }
  return SchoolPeriodTimetable(
    slots: [
      for (final fallback in defaultPeriodSlots)
        byPeriod[fallback.period] ?? fallback,
    ],
  );
}

SchoolPeriodTimetable parseSchoolPeriodTimetableJson(String? raw) {
  if (raw == null || raw.trim().isEmpty) {
    return cloneDefaultTimetable();
  }
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return cloneDefaultTimetable();
    final slotsRaw = decoded['slots'];
    if (slotsRaw is! List) return cloneDefaultTimetable();
    final slots = <PeriodSlot>[];
    for (final item in slotsRaw) {
      if (item is! Map) continue;
      final period = item['period'];
      final start = item['startTime'] ?? item['start_time'];
      final end = item['endTime'] ?? item['end_time'];
      if (period is! num || start is! String || end is! String) continue;
      slots.add(
        PeriodSlot(
          period: period.toInt(),
          startTime: start.trim(),
          endTime: end.trim(),
        ),
      );
    }
    return normalizeTimetable(SchoolPeriodTimetable(slots: slots));
  } catch (_) {
    return cloneDefaultTimetable();
  }
}

PeriodTimeRange? resolvePeriodTimes(
  int startPeriod,
  int endPeriod, [
  SchoolPeriodTimetable? timetable,
]) {
  if (startPeriod < 1 || endPeriod > 12 || startPeriod > endPeriod) {
    return null;
  }
  final slots = normalizeTimetable(timetable).slots;
  PeriodSlot? startSlot;
  PeriodSlot? endSlot;
  for (final slot in slots) {
    if (slot.period == startPeriod) startSlot = slot;
    if (slot.period == endPeriod) endSlot = slot;
  }
  if (startSlot == null || endSlot == null) return null;
  return PeriodTimeRange(
    startTime: startSlot.startTime,
    endTime: endSlot.endTime,
    periodLabel: '$startPeriod-$endPeriod',
  );
}

int durationMinutesFromHhmmRange(String startTime, String endTime) {
  return minutesFromHhmm(endTime) - minutesFromHhmm(startTime);
}
