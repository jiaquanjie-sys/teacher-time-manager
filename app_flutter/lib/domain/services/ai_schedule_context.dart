import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/services/agenda_occupancy.dart';
import 'package:teacher_time_manager/domain/models/custom_task.dart';
import 'package:teacher_time_manager/domain/models/school_schedule.dart';
import 'package:teacher_time_manager/domain/models/semester.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/ai_schedule.dart';
import 'package:teacher_time_manager/domain/services/ai_schedule_prompts.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/lesson_duration_presets.dart';
import 'package:teacher_time_manager/domain/services/semester_calendar.dart';
import 'package:teacher_time_manager/domain/services/time_slot_utils.dart';

enum AiDayPart { any, morning, afternoon, evening }

class AiScheduleIntent {
  const AiScheduleIntent({
    this.weekday,
    this.nextWeek = false,
    this.studentHint = '',
    this.durationMinutes = 60,
    this.wantsFreeSlot = false,
    this.dayPart = AiDayPart.any,
    this.recurrence,
  });

  final int? weekday;
  final bool nextWeek;
  final String studentHint;
  final int durationMinutes;
  final bool wantsFreeSlot;
  final AiDayPart dayPart;
  final TutoringRecurrence? recurrence;
}

class LocalScheduleUnderstanding {
  const LocalScheduleUnderstanding({
    this.student,
    this.studentHint = '',
    this.weekday,
    this.nextWeek = false,
    this.date,
    this.hasClockTime = false,
  });

  final TutoringClass? student;
  final String studentHint;
  final int? weekday;
  final bool nextWeek;
  final String? date;
  final bool hasClockTime;

  bool get hasTargetDay => date != null && weekday != null;

  String get summary {
    final lines = <String>[
      '【本地已理解】按此为准，不要另算日期，不要因错字再问是谁。',
    ];
    if (student != null) {
      lines.add('学生：${student!.name}（已有，id=${student!.id}）');
    } else if (studentHint.isNotEmpty) {
      lines.add('学生：未在花名册唯一匹配（老师写了「$studentHint」）');
    }
    if (date != null && weekday != null) {
      final weekLabel = nextWeek ? '下周' : '';
      lines.add(
        '目标日：$date ${dayOfWeekLabel(weekday!)}'
        '（老师说$weekLabel${dayOfWeekLabel(weekday!)}；「周以」等近音视为周一至周日）',
      );
      lines.add(
        '目标日已锁定：items.effectiveFrom 必须是 $date，禁止改排到其它日期；'
        '只在 $date 当天找夹缝/空档，不要用其它星期的时段。',
      );
    }
    if (!hasClockTime && hasTargetDay) {
      lines.add('未给几点：禁止问安排在几点；从目标日空档选时间并 draft。');
    }
    if (hasClockTime) {
      lines.add('老师已给具体钟点：必须用该时间，不要改成空档里的其他时段。');
    }
    return lines.join('\n');
  }
}

class AiOccupiedSlot {
  const AiOccupiedSlot({
    required this.date,
    required this.start,
    required this.end,
    required this.title,
  });

  final String date;
  final String start;
  final String end;
  final String title;
}

class AiFreeCandidate {
  const AiFreeCandidate({required this.start, required this.end});

  final String start;
  final String end;
}

class AiFreeGap {
  const AiFreeGap({
    required this.date,
    required this.start,
    required this.end,
    required this.minutes,
    this.prevEnd,
    this.nextStart,
  });

  final String date;
  final String start;
  final String end;
  final int minutes;
  final String? prevEnd;
  final String? nextStart;
}

({String start, String end, int minutes})? gapUsableWindow(AiFreeGap gap) {
  final earliest = gap.prevEnd == null
      ? minutesFromHhmm(gap.start)
      : minutesFromHhmm(gap.prevEnd!) + aiScheduleBreakMinutes;
  final latest = gap.nextStart == null
      ? minutesFromHhmm(gap.end)
      : minutesFromHhmm(gap.nextStart!) - aiScheduleBreakMinutes;
  if (latest <= earliest) return null;
  return (
    start: hhmmFromMinutes(earliest),
    end: hhmmFromMinutes(latest),
    minutes: latest - earliest,
  );
}

bool isSandwichGap(AiFreeGap gap) =>
    gap.prevEnd != null && gap.nextStart != null;

bool slotFitsUsableWindow({
  required AiFreeGap gap,
  required String start,
  required String end,
}) {
  final usable = gapUsableWindow(gap);
  if (usable == null) return false;
  return minutesFromHhmm(start) >= minutesFromHhmm(usable.start) &&
      minutesFromHhmm(end) <= minutesFromHhmm(usable.end);
}

/// 用户文本里是否已明确给出了具体时间（如"16-17"、"18:00"）。
bool userExplicitlySpecifiedTime(String userText) {
  return RegExp(r'\d{1,2}[:：点]\d{0,2}|\d{1,2}\s*[-－~]\s*\d{1,2}')
      .hasMatch(userText);
}

({String start, String end})? pickUsableSlot(
    List<AiFreeGap> gaps, int minutes) {
  final wanted = minutes > 0 ? minutes : 60;
  final ordered = [
    ...gaps.where(isSandwichGap),
    ...gaps.where((gap) => !isSandwichGap(gap)),
  ];
  for (final gap in ordered) {
    final usable = gapUsableWindow(gap);
    if (usable == null || usable.minutes < wanted) continue;
    return (
      start: usable.start,
      end: addMinutesToHhmm(usable.start, wanted),
    );
  }
  return null;
}

bool slotFitsOnDate({
  required List<AiFreeGap> gaps,
  required String start,
  required String end,
}) {
  return gaps.any(
    (gap) => slotFitsUsableWindow(gap: gap, start: start, end: end),
  );
}

List<AiScheduleItem> fitAiScheduleItemsOnDate({
  required List<AiScheduleItem> items,
  required String date,
  required int weekday,
  required List<AiFreeGap> gaps,
  required bool userSpecifiedTime,
  int Function(AiScheduleItem item)? expectedMinutesFor,
}) {
  return [
    for (final item in items)
      _fitOneItemOnDate(
        item: item,
        date: date,
        weekday: weekday,
        gaps: gaps,
        userSpecifiedTime: userSpecifiedTime,
        minutes: expectedMinutesFor?.call(item) ?? 60,
      ),
  ];
}

AiScheduleItem _fitOneItemOnDate({
  required AiScheduleItem item,
  required String date,
  required int weekday,
  required List<AiFreeGap> gaps,
  required bool userSpecifiedTime,
  required int minutes,
}) {
  final wanted = minutes > 0 ? minutes : 60;
  var start = item.startTime.trim().isEmpty ? '16:00' : item.startTime;
  var end = item.endTime.trim().isEmpty ? '' : item.endTime;
  if (end.isEmpty || diffMinutesHhmm(start, end) <= 0) {
    end = addMinutesToHhmm(start, wanted);
  }
  final currentFits = slotFitsOnDate(gaps: gaps, start: start, end: end);
  if (!currentFits && !userSpecifiedTime) {
    final picked = pickUsableSlot(gaps, wanted);
    if (picked != null) {
      start = picked.start;
      end = picked.end;
    }
  }
  return item.copyWith(
    startTime: start,
    endTime: end,
    effectiveFrom: date,
    effectiveTo:
        item.recurrence == TutoringRecurrence.once ? date : item.effectiveTo,
    weekday: weekday,
  );
}

String? explainAiDraftSlotProblems({
  required List<AiScheduleItem> items,
  required Map<String, List<AiFreeGap>> gapsByDate,
  int Function(AiScheduleItem item)? expectedMinutesFor,
  bool userSpecifiedTime = false,
  bool sandwichSameDayOnly = false,
}) {
  final problems = <String>[];
  int expectedOf(AiScheduleItem item) {
    final value = expectedMinutesFor?.call(item) ?? 60;
    return value > 0 ? value : 60;
  }

  bool inSandwichWindow(AiScheduleItem item) {
    final expected = expectedOf(item);
    final gaps = gapsByDate[item.effectiveFrom] ?? const <AiFreeGap>[];
    for (final gap in gaps) {
      if (!isSandwichGap(gap)) continue;
      final usable = gapUsableWindow(gap);
      if (usable == null || usable.minutes < expected) continue;
      if (minutesFromHhmm(item.startTime) >= minutesFromHhmm(usable.start) &&
          minutesFromHhmm(item.endTime) <= minutesFromHhmm(usable.end)) {
        return true;
      }
    }
    return false;
  }

  for (final item in items) {
    final date = item.effectiveFrom;
    final weekday = dayOfWeekLabel(jsDateToDayOfWeek(parseDateOnly(date)));
    final label = '$weekday $date ${item.startTime}-${item.endTime}';
    final duration = diffMinutesHhmm(item.startTime, item.endTime);
    final expected = expectedOf(item);
    if (duration > expected + 10) {
      problems.add('$label 未要求加长，应为$expected分钟，不要把空档整段填满');
    }
    // 只在老师没有指定时间时才检查"是否落在课间后可排时段"和"优先夹缝"。
    // 老师说了具体时间（如 16-17），只检查是否与已有课冲突，不强制要求落在夹缝里。
    if (!userSpecifiedTime) {
      final gaps = gapsByDate[date] ?? const <AiFreeGap>[];
      final inGap = gaps.any(
        (gap) => slotFitsUsableWindow(
          gap: gap,
          start: item.startTime,
          end: item.endTime,
        ),
      );
      if (!inGap) {
        problems.add('$label 不在课间后可排时段内（会碰到已有课或课间不足10分钟）');
      }
    }
  }

  if (!userSpecifiedTime) {
    if (sandwichSameDayOnly) {
      for (final item in items) {
        if (inSandwichWindow(item)) continue;
        final date = item.effectiveFrom;
        final hints = <String>[];
        for (final gap in gapsByDate[date] ?? const <AiFreeGap>[]) {
          if (!isSandwichGap(gap)) continue;
          final usable = gapUsableWindow(gap);
          if (usable == null || usable.minutes < expectedOf(item)) continue;
          hints.add('${usable.start}-${usable.end}');
        }
        if (hints.isEmpty) continue;
        final weekday = dayOfWeekLabel(jsDateToDayOfWeek(parseDateOnly(date)));
        problems.add(
          '$weekday $date ${item.startTime}-${item.endTime} '
          '当天有夹缝 ${hints.join("；")}，不要排到晚上大空档',
        );
      }
    } else {
      final sandwichHints = <String>[];
      var sandwichCapacity = 0;
      for (final entry in gapsByDate.entries) {
        for (final gap in entry.value) {
          if (!isSandwichGap(gap)) continue;
          final usable = gapUsableWindow(gap);
          if (usable == null) continue;
          final fitsAny =
              items.any((item) => usable.minutes >= expectedOf(item));
          if (!fitsAny) continue;
          sandwichCapacity += 1;
          sandwichHints.add('${entry.key} ${usable.start}-${usable.end}');
        }
      }
      final placed = items.where(inSandwichWindow).length;
      if (sandwichCapacity > 0 &&
          placed < items.length &&
          placed < sandwichCapacity) {
        for (final item in items) {
          if (inSandwichWindow(item)) continue;
          final weekday = dayOfWeekLabel(
            jsDateToDayOfWeek(parseDateOnly(item.effectiveFrom)),
          );
          problems.add(
            '$weekday ${item.effectiveFrom} ${item.startTime}-${item.endTime} '
            '本周有夹缝 ${sandwichHints.join("；")}，不要排到晚上大空档',
          );
        }
      }
    }
  }

  for (var i = 0; i < items.length; i++) {
    for (var j = i + 1; j < items.length; j++) {
      final a = items[i];
      final b = items[j];
      if (a.effectiveFrom != b.effectiveFrom) continue;
      if (!rangesOverlap(
        minutesFromHhmm(a.startTime),
        minutesFromHhmm(a.endTime),
        minutesFromHhmm(b.startTime),
        minutesFromHhmm(b.endTime),
      )) {
        continue;
      }
      problems.add(
        '${a.studentName} 与 ${b.studentName} 在 ${a.effectiveFrom} ${a.startTime}-${a.endTime} 重叠',
      );
    }
  }
  return problems.isEmpty ? null : problems.join('\n');
}

class AiScheduleWindow {
  const AiScheduleWindow({
    this.targetDate,
    this.studentTemplates = const [],
    this.occupied = const [],
    this.candidates = const [],
  });

  final String? targetDate;
  final List<String> studentTemplates;
  final List<AiOccupiedSlot> occupied;
  final List<AiFreeCandidate> candidates;
}

const _weekdayWords = <String, int>{
  '周一': 1,
  '星期一': 1,
  '周二': 2,
  '星期二': 2,
  '周三': 3,
  '星期三': 3,
  '周四': 4,
  '星期四': 4,
  '周五': 5,
  '星期五': 5,
  '周六': 6,
  '星期六': 6,
  '周日': 7,
  '周天': 7,
  '星期日': 7,
  '星期天': 7,
};

const _weekdayCharValues = <String, int>{
  '一': 1,
  '以': 1,
  '意': 1,
  '已': 1,
  '壹': 1,
  '1': 1,
  '二': 2,
  '两': 2,
  '贰': 2,
  '2': 2,
  '三': 3,
  '3': 3,
  '四': 4,
  '4': 4,
  '五': 5,
  '5': 5,
  '六': 6,
  '6': 6,
  '日': 7,
  '天': 7,
  '7': 7,
};

final _weekdayMention = RegExp(r'(?:星期|周|礼拜)([一二三四五六日天以意已壹两贰1-7])');

({int start, int end}) dayPartWindow(AiDayPart part) {
  return switch (part) {
    AiDayPart.morning => (start: 8 * 60, end: 12 * 60),
    AiDayPart.afternoon => (start: 14 * 60, end: 18 * 60),
    AiDayPart.evening => (start: 18 * 60, end: 22 * 60),
    AiDayPart.any => (start: 8 * 60, end: 22 * 60),
  };
}

int minutesFromHhmm(String hhmm) {
  final parts = normalizeHhmm(hhmm).split(':').map(int.parse).toList();
  return parts[0] * 60 + parts[1];
}

String hhmmFromMinutes(int minutes) {
  final clamped = minutes.clamp(0, 24 * 60 - 1);
  final hour = clamped ~/ 60;
  final minute = clamped % 60;
  return '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
}

bool rangesOverlap(int startA, int endA, int startB, int endB) {
  return startA < endB && startB < endA;
}

AiScheduleIntent parseAiScheduleIntent(
  String text, {
  List<TutoringClass> students = const [],
}) {
  final raw = text.trim();
  var weekday = _parseWeekdayMention(raw);
  weekday ??= _weekdayWords.entries
      .where((item) => raw.contains(item.key))
      .map((item) => item.value)
      .firstOrNull;
  final nextWeek =
      raw.contains('下周') || raw.contains('下星期') || raw.contains('下礼拜');
  final evening =
      raw.contains('晚上') || raw.contains('傍晚') || raw.contains('夜里');
  final afternoon = raw.contains('下午');
  final morning = raw.contains('上午') || raw.contains('早上');
  final wantsFree = RegExp(r'最早|找个|空档|有空|你安排|你找|帮我排').hasMatch(raw);
  final once = RegExp(r'这一次|就这一次|单次|临时').hasMatch(raw);
  final weekly = raw.contains('每周') || raw.contains('每星期');
  var duration = 60;
  final hourMatch = RegExp(r'(\d+(?:\.\d+)?)\s*小时').firstMatch(raw);
  final minuteMatch = RegExp(r'(\d+)\s*分钟').firstMatch(raw);
  if (raw.contains('半小时') || raw.contains('半个小时')) {
    duration = 30;
  } else if (hourMatch != null) {
    duration = ((double.tryParse(hourMatch.group(1)!) ?? 1) * 60).round();
  } else if (minuteMatch != null) {
    duration = int.tryParse(minuteMatch.group(1)!) ?? 60;
  }
  var studentHint = '';
  final named = students.where((item) => item.isActive).toList()
    ..sort((a, b) => b.name.length.compareTo(a.name.length));
  for (final item in named) {
    if (item.name.isNotEmpty && raw.contains(item.name)) {
      studentHint = item.name;
      break;
    }
  }
  if (studentHint.isEmpty) {
    final mentioned =
        matchAiScheduleStudentsInText(students: students, text: raw);
    if (mentioned.length == 1) studentHint = mentioned.first.name;
  }
  if (studentHint.isEmpty) {
    final give = RegExp(r'(?:给|帮)([^，。,\s]{2,12})(?:排|上)').firstMatch(raw);
    if (give != null) studentHint = give.group(1)!.trim();
  }
  return AiScheduleIntent(
    weekday: weekday,
    nextWeek: nextWeek,
    studentHint: studentHint,
    durationMinutes: duration.clamp(
      kLessonDurationMinMinutes,
      kLessonDurationMaxMinutes,
    ),
    wantsFreeSlot: wantsFree,
    dayPart: evening
        ? AiDayPart.evening
        : afternoon
            ? AiDayPart.afternoon
            : morning
                ? AiDayPart.morning
                : AiDayPart.any,
    recurrence: once
        ? TutoringRecurrence.once
        : weekly
            ? TutoringRecurrence.weekly
            : null,
  );
}

int? _parseWeekdayMention(String raw) {
  final match = _weekdayMention.firstMatch(raw);
  if (match == null) return null;
  return _weekdayCharValues[match.group(1)!];
}

bool isScheduleDateChangeIntent(String text) {
  return RegExp(r'改到|改成|换到|改为|调整到|还是|就要').hasMatch(text) ||
      RegExp(r'\d{4}-\d{2}-\d{2}').hasMatch(text) ||
      RegExp(r'\d{1,2}月\d{1,2}日').hasMatch(text) ||
      RegExp(r'\d{1,2}号').hasMatch(text);
}

bool isNewAiScheduleIntent(
  String text, {
  List<TutoringClass> students = const [],
}) {
  final intent = parseAiScheduleIntent(text, students: students);
  return intent.weekday != null ||
      intent.nextWeek ||
      intent.studentHint.isNotEmpty ||
      isScheduleDateChangeIntent(text);
}

String? parseExplicitScheduleDate(String text, DateTime today) {
  final raw = text.trim();
  final iso = RegExp(r'(\d{4}-\d{2}-\d{2})').firstMatch(raw)?.group(1);
  if (iso != null && dateOnlyError(iso) == null) return iso;
  final md = RegExp(r'(\d{1,2})月(\d{1,2})日').firstMatch(raw);
  if (md != null) {
    final month = int.parse(md.group(1)!);
    final day = int.parse(md.group(2)!);
    var year = today.year;
    final candidate = DateTime(year, month, day);
    if (candidate.isBefore(DateTime(today.year, today.month, today.day))) {
      year += 1;
    }
    final date = toLocalDateString(DateTime(year, month, day));
    if (dateOnlyError(date) == null) return date;
  }
  final dom = RegExp(r'(\d{1,2})号').firstMatch(raw);
  if (dom != null) {
    final day = int.parse(dom.group(1)!);
    var month = today.month;
    var year = today.year;
    if (day < today.day) {
      month += 1;
      if (month > 12) {
        month = 1;
        year += 1;
      }
    }
    final date = toLocalDateString(DateTime(year, month, day));
    if (dateOnlyError(date) == null) return date;
  }
  return null;
}

bool replyAsksForClockTime(String reply) {
  return RegExp(r'几点|什么时候|哪个时段|安排在').hasMatch(reply);
}

bool replyAsksWhichStudent(String reply) {
  return RegExp(r'哪个学生|哪位|是谁').hasMatch(reply);
}

LocalScheduleUnderstanding resolveLocalScheduleUnderstanding({
  required String currentText,
  required DateTime today,
  required List<TutoringClass> students,
  List<String> previousUserTexts = const [],
}) {
  final current = parseAiScheduleIntent(currentText, students: students);
  var weekday = current.weekday;
  var nextWeek = current.nextWeek;
  var studentHint = current.studentHint;
  if (weekday == null || studentHint.isEmpty) {
    for (final prev in previousUserTexts.reversed) {
      final older = parseAiScheduleIntent(prev, students: students);
      weekday ??= older.weekday;
      nextWeek = nextWeek || older.nextWeek;
      if (studentHint.isEmpty) studentHint = older.studentHint;
      if (weekday != null && studentHint.isNotEmpty) break;
    }
  }
  final hasClockTime = userExplicitlySpecifiedTime(currentText) ||
      previousUserTexts.any(userExplicitlySpecifiedTime);
  final student = matchAiScheduleStudent(
    students: students,
    name: studentHint,
  );
  final explicitDate = parseExplicitScheduleDate(currentText, today);
  String? date;
  if (explicitDate != null) {
    date = explicitDate;
    weekday = jsDateToDayOfWeek(parseDateOnly(explicitDate));
  } else if (weekday != null) {
    date = toLocalDateString(
      resolveWeekdayDate(today, weekday, nextWeek: nextWeek),
    );
  }
  return LocalScheduleUnderstanding(
    student: student,
    studentHint: studentHint,
    weekday: weekday,
    nextWeek: nextWeek,
    date: date,
    hasClockTime: hasClockTime,
  );
}

AiScheduleSlotQuery overlaySlotQueryWithLocal({
  required AiScheduleSlotQuery query,
  required LocalScheduleUnderstanding understanding,
}) {
  return AiScheduleSlotQuery(
    studentName: understanding.student?.name ??
        (query.studentName.trim().isNotEmpty
            ? query.studentName
            : understanding.studentHint),
    classId: understanding.student?.id ?? query.classId,
    dates: understanding.date != null ? [understanding.date!] : query.dates,
    weekdays: understanding.weekday != null
        ? [understanding.weekday!]
        : query.weekdays,
    needExisting: query.needExisting,
    nextWeek: understanding.nextWeek,
  );
}

DateTime resolveWeekdayDate(DateTime today, int weekday,
    {bool nextWeek = false}) {
  final day = DateTime(today.year, today.month, today.day);
  if (nextWeek) {
    final monday = addCalendarDays(day, 1 - day.weekday);
    final nextMonday = addCalendarDays(monday, 7);
    return addCalendarDays(nextMonday, weekday - 1);
  }
  var delta = (weekday - day.weekday) % 7;
  return addCalendarDays(day, delta);
}

List<AiFreeCandidate> findFreeCandidates({
  required List<AiOccupiedSlot> occupied,
  required String date,
  required int durationMinutes,
  required AiDayPart dayPart,
  int limit = 3,
  int stepMinutes = 30,
}) {
  final window = dayPartWindow(dayPart);
  final busy = [
    for (final item in occupied)
      if (item.date == date)
        (start: minutesFromHhmm(item.start), end: minutesFromHhmm(item.end)),
  ];
  final found = <AiFreeCandidate>[];
  for (var start = window.start;
      start + durationMinutes <= window.end;
      start += stepMinutes) {
    final end = start + durationMinutes;
    final hit =
        busy.any((item) => rangesOverlap(start, end, item.start, item.end));
    if (hit) continue;
    found.add(AiFreeCandidate(
        start: hhmmFromMinutes(start), end: hhmmFromMinutes(end)));
    if (found.length >= limit) break;
  }
  return found;
}

AiScheduleWindow buildAiScheduleWindow({
  required DateTime today,
  required AiScheduleIntent intent,
  required List<TutoringClass> students,
  required List<TutoringSchedule> schedules,
  required List<ScheduleEntryWithCourse> schoolEntries,
  List<AgendaBlock> schoolOverrides = const [],
  Set<String> hiddenSchoolKeys = const {},
  required List<CustomTask> customTasks,
  List<TutoringSession> sessions = const [],
  Semester? semester,
}) {
  final matched = matchNamedStudent(students, intent.studentHint);
  final templates = [
    if (matched != null)
      for (final schedule
          in schedules.where((item) => item.classId == matched.id))
        _templateLine(matched.name, schedule),
  ];
  final target = _resolveTargetDate(
    today: today,
    intent: intent,
    students: students,
    schedules: schedules,
    schoolEntries: schoolEntries,
    schoolOverrides: schoolOverrides,
    hiddenSchoolKeys: hiddenSchoolKeys,
    customTasks: customTasks,
    sessions: sessions,
    semester: semester,
  );
  if (target == null) {
    return AiScheduleWindow(studentTemplates: templates);
  }
  final dateKey = toLocalDateString(target);
  final occupied = collectOccupiedOnDate(
    date: target,
    students: students,
    schedules: schedules,
    schoolEntries: schoolEntries,
    schoolOverrides: schoolOverrides,
    hiddenSchoolKeys: hiddenSchoolKeys,
    customTasks: customTasks,
    sessions: sessions,
    semester: semester,
  );
  final shown = intent.dayPart == AiDayPart.any
      ? occupied
      : occupied.where((item) {
          final window = dayPartWindow(intent.dayPart);
          return rangesOverlap(
            minutesFromHhmm(item.start),
            minutesFromHhmm(item.end),
            window.start - 60,
            window.end + 30,
          );
        }).toList();
  final candidates = intent.wantsFreeSlot
      ? findFreeCandidates(
          occupied: occupied,
          date: dateKey,
          durationMinutes: intent.durationMinutes,
          dayPart: intent.dayPart == AiDayPart.any
              ? AiDayPart.evening
              : intent.dayPart,
        )
      : const <AiFreeCandidate>[];
  return AiScheduleWindow(
    targetDate: dateKey,
    studentTemplates: templates,
    occupied: shown,
    candidates: candidates,
  );
}

TutoringClass? matchNamedStudent(List<TutoringClass> students, String hint) {
  return matchAiScheduleStudent(students: students, name: hint);
}

List<AiOccupiedSlot> collectOccupiedOnDate({
  required DateTime date,
  required List<TutoringClass> students,
  required List<TutoringSchedule> schedules,
  required List<ScheduleEntryWithCourse> schoolEntries,
  List<AgendaBlock> schoolOverrides = const [],
  Set<String> hiddenSchoolKeys = const {},
  required List<CustomTask> customTasks,
  List<TutoringSession> sessions = const [],
  Semester? semester,
}) {
  final start = DateTime(date.year, date.month, date.day);
  final end = addCalendarDays(start, 1);
  return [
    for (final interval in collectAgendaBusyIntervals(
        rangeStart: start,
        rangeEnd: end,
        semester: semester,
        schoolEntries: schoolEntries,
        schoolOverrides: schoolOverrides,
        hiddenSchoolKeys: hiddenSchoolKeys,
        tutoringSchedules: schedules,
        sessions: sessions,
        customTasks: customTasks,
        tutoringClasses: students))
      AiOccupiedSlot(
          date: toLocalDateString(start),
          start: interval.start.isBefore(start)
              ? '00:00'
              : formatHm(interval.start),
          end: !interval.end.isBefore(end) ? '24:00' : formatHm(interval.end),
          title: interval.label)
  ];
}

String formatAiScheduleWindow(AiScheduleWindow window) {
  if (window.targetDate == null &&
      window.studentTemplates.isEmpty &&
      window.occupied.isEmpty &&
      window.candidates.isEmpty) {
    return '';
  }
  final lines = <String>[
    '相关占用（仅本窗，不是全部课表）：',
    if (window.targetDate != null)
      '目标日：${window.targetDate} ${dayOfWeekLabel(jsDateToDayOfWeek(parseDateOnly(window.targetDate!)))}',
    if (window.studentTemplates.isNotEmpty) ...[
      '该生已有：',
      ...window.studentTemplates.take(8),
    ],
    if (window.occupied.isEmpty)
      '当日已占：（无）'
    else ...[
      '当日已占：',
      for (final item in window.occupied.take(20))
        '${item.start}-${item.end} ${item.title}',
    ],
    if (window.candidates.isNotEmpty) ...[
      '本地空档候选（开始时间必须从这里选，不要另编已占时间）：',
      for (var i = 0; i < window.candidates.length; i++)
        '${i + 1}) ${window.candidates[i].start}-${window.candidates[i].end}',
    ],
    if (window.candidates.isEmpty && window.targetDate != null)
      '本窗没有算出空档。不要排进「当日已占」时段。',
  ];
  return lines.join('\n');
}

List<String> resolveAiSlotDates({
  required DateTime today,
  required List<String> dates,
  required List<int> weekdays,
  bool nextWeek = false,
}) {
  final found = <String>{};
  for (final item in dates) {
    if (dateOnlyError(item) == null) found.add(item);
  }
  for (final weekday in weekdays) {
    if (weekday < 1 || weekday > 7) continue;
    found.add(
      toLocalDateString(resolveWeekdayDate(today, weekday, nextWeek: nextWeek)),
    );
  }
  final list = found.toList()..sort();
  if (list.length > 14) return list.sublist(0, 14);
  return list;
}

List<AiOccupiedSlot> mergeOccupiedSlots(List<AiOccupiedSlot> occupied) {
  final sorted = [...occupied]..sort(
      (a, b) => minutesFromHhmm(a.start).compareTo(minutesFromHhmm(b.start)));
  final merged = <AiOccupiedSlot>[];
  for (final item in sorted) {
    if (merged.isEmpty ||
        minutesFromHhmm(item.start) > minutesFromHhmm(merged.last.end)) {
      merged.add(item);
      continue;
    }
    final last = merged.removeLast();
    final end = minutesFromHhmm(item.end) > minutesFromHhmm(last.end)
        ? item.end
        : last.end;
    merged.add(
      AiOccupiedSlot(
        date: last.date,
        start: last.start,
        end: end,
        title: last.title,
      ),
    );
  }
  return merged;
}

List<AiFreeGap> listUncutGaps({
  required List<AiOccupiedSlot> occupied,
  required String date,
  int dayStartMinutes = aiScheduleDayStartMinutes,
  int dayEndMinutes = aiScheduleDayEndMinutes,
  int minExclusiveMinutes = aiScheduleMinGapMinutes,
}) {
  final merged = mergeOccupiedSlots([
    for (final item in occupied)
      if (item.date == date) item,
  ]);
  final gaps = <AiFreeGap>[];
  var cursor = dayStartMinutes;
  String? prevEnd;
  for (final item in merged) {
    final startRaw = minutesFromHhmm(item.start);
    final endRaw = minutesFromHhmm(item.end);
    final start = startRaw < dayStartMinutes
        ? dayStartMinutes
        : (startRaw > dayEndMinutes ? dayEndMinutes : startRaw);
    final end = endRaw < dayStartMinutes
        ? dayStartMinutes
        : (endRaw > dayEndMinutes ? dayEndMinutes : endRaw);
    if (start > cursor) {
      final minutes = start - cursor;
      if (minutes > minExclusiveMinutes) {
        gaps.add(
          AiFreeGap(
            date: date,
            prevEnd: prevEnd,
            nextStart: hhmmFromMinutes(start),
            start: hhmmFromMinutes(cursor),
            end: hhmmFromMinutes(start),
            minutes: minutes,
          ),
        );
      }
    }
    if (end > cursor) {
      cursor = end;
      prevEnd = hhmmFromMinutes(end);
    }
  }
  if (dayEndMinutes > cursor) {
    final minutes = dayEndMinutes - cursor;
    if (minutes > minExclusiveMinutes) {
      gaps.add(
        AiFreeGap(
          date: date,
          prevEnd: prevEnd,
          start: hhmmFromMinutes(cursor),
          end: hhmmFromMinutes(dayEndMinutes),
          minutes: minutes,
        ),
      );
    }
  }
  return gaps;
}

String buildAiScheduleSlotPack({
  required DateTime today,
  required AiScheduleSlotQuery query,
  required List<TutoringClass> students,
  required List<TutoringSchedule> schedules,
  required List<ScheduleEntryWithCourse> schoolEntries,
  List<AgendaBlock> schoolOverrides = const [],
  Set<String> hiddenSchoolKeys = const {},
  required List<CustomTask> customTasks,
  List<TutoringSession> sessions = const [],
  Semester? semester,
}) {
  final dates = resolveAiSlotDates(
    today: today,
    dates: query.dates,
    weekdays: query.weekdays,
    nextWeek: query.nextWeek,
  );
  final matched = matchAiScheduleStudent(
    students: students,
    name: query.studentName,
    classId: query.classId,
  );
  final templates = [
    if (query.needExisting && matched != null)
      for (final schedule
          in schedules.where((item) => item.classId == matched.id))
        _templateLine(matched.name, schedule),
  ];
  final lines = <String>[
    '课表数据（本地原样，未挑选时间）',
    '该生已排：',
    if (templates.isEmpty) '（无）' else ...templates.take(12),
  ];
  if (dates.isEmpty) {
    lines.add('空档：未给出 dates/weekdays');
  } else {
    lines.add('空档（完整连续段，时长>$aiScheduleMinGapMinutes分钟，未切割）');
    for (final date in dates) {
      final occupied = collectOccupiedOnDate(
        date: parseDateOnly(date),
        students: students,
        schedules: schedules,
        schoolEntries: schoolEntries,
        schoolOverrides: schoolOverrides,
        hiddenSchoolKeys: hiddenSchoolKeys,
        customTasks: customTasks,
        sessions: sessions,
        semester: semester,
      );
      final gaps = listUncutGaps(occupied: occupied, date: date);
      final weekday = dayOfWeekLabel(jsDateToDayOfWeek(parseDateOnly(date)));
      lines.add('$date $weekday');
      if (gaps.isEmpty) {
        lines.add('（无大于$aiScheduleMinGapMinutes分钟的完整空档）');
      } else {
        for (final gap in gaps) {
          final prev = gap.prevEnd == null ? '无上节' : '上节下课=${gap.prevEnd}';
          final next = gap.nextStart == null ? '无下节' : '下节=${gap.nextStart}';
          final usable = gapUsableWindow(gap);
          final usableText = usable == null
              ? '课间后不可排'
              : '课间后可排=${usable.start}-${usable.end}(${usable.minutes}分钟)';
          final flag = isSandwichGap(gap) ? '【优先夹缝】' : '';
          lines.add(
            '$flag$prev $next 空档=${gap.start}-${gap.end} 共${gap.minutes}分钟 $usableText',
          );
        }
      }
    }
  }
  lines.add(
    '规则：课间必须$aiScheduleBreakMinutes分钟（start>=上节下课+$aiScheduleBreakMinutes，end<=下节-$aiScheduleBreakMinutes）。'
    '有【优先夹缝】必须先用；没说时长用档案默认或机构常用课时，不要把空档整段填满。'
    '${dates.length == 1 ? "目标日已锁定为 ${dates.single}，禁止改排到其它日期，只能从该日空档选时间。" : ""}'
    '请输出 draft。',
  );
  return lines.join('\n');
}

DateTime? _resolveTargetDate({
  required DateTime today,
  required AiScheduleIntent intent,
  required List<TutoringClass> students,
  required List<TutoringSchedule> schedules,
  required List<ScheduleEntryWithCourse> schoolEntries,
  List<AgendaBlock> schoolOverrides = const [],
  Set<String> hiddenSchoolKeys = const {},
  required List<CustomTask> customTasks,
  List<TutoringSession> sessions = const [],
  Semester? semester,
}) {
  if (intent.weekday != null) {
    return resolveWeekdayDate(today, intent.weekday!,
        nextWeek: intent.nextWeek);
  }
  if (!intent.wantsFreeSlot) return null;
  final part =
      intent.dayPart == AiDayPart.any ? AiDayPart.evening : intent.dayPart;
  for (var i = 0; i < 7; i++) {
    final date =
        addCalendarDays(DateTime(today.year, today.month, today.day), i);
    final occupied = collectOccupiedOnDate(
      date: date,
      students: students,
      schedules: schedules,
      schoolEntries: schoolEntries,
      schoolOverrides: schoolOverrides,
      hiddenSchoolKeys: hiddenSchoolKeys,
      customTasks: customTasks,
      sessions: sessions,
      semester: semester,
    );
    final free = findFreeCandidates(
      occupied: occupied,
      date: toLocalDateString(date),
      durationMinutes: intent.durationMinutes,
      dayPart: part,
      limit: 1,
    );
    if (free.isNotEmpty) return date;
  }
  return addCalendarDays(DateTime(today.year, today.month, today.day), 0);
}

String _templateLine(String name, TutoringSchedule schedule) {
  final period = switch (schedule.recurrence) {
    TutoringRecurrence.weekly => '每周',
    TutoringRecurrence.biweekly => '隔周',
    TutoringRecurrence.once => '单次',
    TutoringRecurrence.dates => '指定日期',
  };
  return '$name $period${dayOfWeekLabel(schedule.dayOfWeek)} ${normalizeHhmm(schedule.startTime)}-${normalizeHhmm(schedule.endTime)}';
}
