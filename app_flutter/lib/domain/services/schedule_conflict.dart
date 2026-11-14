import 'package:teacher_time_manager/domain/models/school_schedule.dart';
import 'package:teacher_time_manager/domain/models/semester.dart';
import 'package:teacher_time_manager/domain/services/entry_date_time.dart';
import 'package:teacher_time_manager/domain/services/semester_calendar.dart';

class IntervalConflictFlags {
  const IntervalConflictFlags({required this.hard, required this.soft});

  final bool hard;
  final bool soft;
}

/// S-030：重叠 ≥ 1 分钟为硬冲突；S-032：间隔 < 15 分钟为软冲突。
IntervalConflictFlags checkIntervalConflict({
  required int proposedStartMs,
  required int proposedEndMs,
  required int entryStartMs,
  required int entryEndMs,
}) {
  final overlapStart =
      proposedStartMs > entryStartMs ? proposedStartMs : entryStartMs;
  final overlapEnd = proposedEndMs < entryEndMs ? proposedEndMs : entryEndMs;
  if (overlapEnd - overlapStart >= 60 * 1000) {
    return const IntervalConflictFlags(hard: true, soft: false);
  }

  var gapMs = 0;
  if (proposedEndMs <= entryStartMs) {
    gapMs = entryStartMs - proposedEndMs;
  } else if (entryEndMs <= proposedStartMs) {
    gapMs = proposedStartMs - entryEndMs;
  }

  if (gapMs > 0 && gapMs < 15 * 60 * 1000) {
    return const IntervalConflictFlags(hard: false, soft: true);
  }
  return const IntervalConflictFlags(hard: false, soft: false);
}

String formatSchoolConflictMessage(
  Semester semester,
  ScheduleEntryWithCourse entry,
  String kind,
) {
  final startAt = entryStartAt(
    semester,
    teachingWeek: entry.teachingWeek,
    dayOfWeek: entry.dayOfWeek,
    startTime: entry.startTime,
  );
  final y = startAt.year.toString().padLeft(4, '0');
  final m = startAt.month.toString().padLeft(2, '0');
  final d = startAt.day.toString().padLeft(2, '0');
  final weekday = dayOfWeekLabel(entry.dayOfWeek);
  final classLabel = entry.className.isEmpty ? '' : ' · ${entry.className}';
  final location = entry.location.isEmpty ? '' : ' · ${entry.location}';
  final suffix = kind == 'hard' ? '时间重叠' : '间隔不足 15 分钟';
  return '与学校课程「${entry.courseName}」$classLabel（第 ${entry.teachingWeek} 教学周，'
      '$y-$m-$d $weekday ${entry.startTime}–${entry.endTime}$location）$suffix';
}

NextClass? pickNextClass(
  Semester semester,
  List<ScheduleEntryWithCourse> entries,
  DateTime from,
) {
  ScheduleEntryWithCourse? bestEntry;
  DateTime? bestStart;

  for (final entry in entries) {
    if (entry.isCancelled) continue;
    final startAt = entryStartAt(
      semester,
      teachingWeek: entry.teachingWeek,
      dayOfWeek: entry.dayOfWeek,
      startTime: entry.startTime,
    );
    if (!startAt.isAfter(from)) continue;
    if (bestStart == null || startAt.isBefore(bestStart)) {
      bestEntry = entry;
      bestStart = startAt;
    }
  }

  if (bestEntry == null || bestStart == null) return null;

  final ms = bestStart.difference(from).inMilliseconds;
  final ceilMinutes = ms <= 0 ? 0 : ((ms + 59999) ~/ 60000);

  return NextClass(
    courseName: bestEntry.courseName,
    className: bestEntry.className,
    location: bestEntry.location,
    startAt: bestStart,
    minutesUntilStart: ceilMinutes,
  );
}

ConflictResult checkSchoolConflictAgainstEntries({
  required Semester semester,
  required List<ScheduleEntryWithCourse> entries,
  required DateTime datetime,
  required int durationMin,
}) {
  final proposedStartMs = datetime.millisecondsSinceEpoch;
  final proposedEndMs = proposedStartMs + durationMin * 60 * 1000;

  var hasHardConflict = false;
  var hasSoftConflict = false;
  final messages = <String>[];

  for (final entry in entries) {
    if (entry.isCancelled) continue;
    final entryStartMs = entryStartAt(
      semester,
      teachingWeek: entry.teachingWeek,
      dayOfWeek: entry.dayOfWeek,
      startTime: entry.startTime,
    ).millisecondsSinceEpoch;
    final entryEndMs = entryEndAt(
      semester,
      teachingWeek: entry.teachingWeek,
      dayOfWeek: entry.dayOfWeek,
      endTime: entry.endTime,
    ).millisecondsSinceEpoch;
    final result = checkIntervalConflict(
      proposedStartMs: proposedStartMs,
      proposedEndMs: proposedEndMs,
      entryStartMs: entryStartMs,
      entryEndMs: entryEndMs,
    );
    if (result.hard) {
      hasHardConflict = true;
      messages.add(formatSchoolConflictMessage(semester, entry, 'hard'));
    } else if (result.soft) {
      hasSoftConflict = true;
      messages.add(formatSchoolConflictMessage(semester, entry, 'soft'));
    }
  }

  return ConflictResult(
    hasHardConflict: hasHardConflict,
    hasSoftConflict: hasSoftConflict,
    message: messages.isEmpty ? null : messages.join('；'),
  );
}

List<HardTimeBlock> hardBlocksInRange({
  required Semester semester,
  required List<ScheduleEntryWithCourse> entries,
  required DateTime rangeStart,
  required DateTime rangeEnd,
}) {
  final blocks = <HardTimeBlock>[];
  for (final entry in entries) {
    if (entry.isCancelled) continue;
    final start = entryStartAt(
      semester,
      teachingWeek: entry.teachingWeek,
      dayOfWeek: entry.dayOfWeek,
      startTime: entry.startTime,
    );
    final end = entryEndAt(
      semester,
      teachingWeek: entry.teachingWeek,
      dayOfWeek: entry.dayOfWeek,
      endTime: entry.endTime,
    );
    if (!end.isAfter(rangeStart) || !start.isBefore(rangeEnd)) continue;
    blocks.add(
      HardTimeBlock(
        id: entry.id,
        sourceEntityId: entry.id,
        start: start,
        end: end,
      ),
    );
  }
  blocks.sort((left, right) => left.start.compareTo(right.start));
  return blocks;
}

ConflictResult mergeConflictResults(ConflictResult left, ConflictResult right) {
  final messages = <String>[
    if (left.message != null && left.message!.isNotEmpty) left.message!,
    if (right.message != null && right.message!.isNotEmpty) right.message!,
  ];
  return ConflictResult(
    hasHardConflict: left.hasHardConflict || right.hasHardConflict,
    hasSoftConflict: left.hasSoftConflict || right.hasSoftConflict,
    message: messages.isEmpty ? null : messages.join('；'),
  );
}
