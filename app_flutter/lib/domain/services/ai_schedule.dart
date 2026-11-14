import 'package:teacher_time_manager/data/db/transaction.dart';
import 'dart:convert';

import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/domain/models/llm_settings.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/ai_schedule_prompts.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';
import 'package:teacher_time_manager/domain/services/lesson_duration_presets.dart';
import 'package:teacher_time_manager/domain/services/semester_calendar.dart';
import 'package:teacher_time_manager/domain/services/student_search.dart';
import 'package:teacher_time_manager/domain/services/time_slot_utils.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';

const aiScheduleSystemPrompt = defaultAiScheduleSystemPrompt;

String resolveAiScheduleSystemPrompt(LlmSettings settings) {
  final custom = settings.schedulePrompt.trim();
  return custom.isEmpty ? defaultAiScheduleSystemPrompt : custom;
}

class AiScheduleSlotQuery {
  const AiScheduleSlotQuery({
    this.studentName = '',
    this.classId = '',
    this.dates = const [],
    this.weekdays = const [],
    this.needExisting = true,
    this.nextWeek = false,
  });

  final String studentName;
  final String classId;
  final List<String> dates;
  final List<int> weekdays;
  final bool needExisting;
  final bool nextWeek;

  bool get hasDays => dates.isNotEmpty || weekdays.isNotEmpty;
}

class AiScheduleItem {
  const AiScheduleItem({
    required this.studentName,
    this.classId = '',
    this.newStudent = false,
    this.gradeLevel = '',
    this.subject = '',
    required this.startTime,
    required this.endTime,
    required this.effectiveFrom,
    this.effectiveTo = '',
    required this.recurrence,
    this.weekday,
  });

  final String studentName;
  final String classId;
  final bool newStudent;
  final String gradeLevel;
  final String subject;
  final String startTime;
  final String endTime;
  final String effectiveFrom;
  final String effectiveTo;
  final TutoringRecurrence recurrence;
  final int? weekday;

  AiScheduleItem copyWith({
    String? studentName,
    String? classId,
    bool? newStudent,
    String? gradeLevel,
    String? subject,
    String? startTime,
    String? endTime,
    String? effectiveFrom,
    String? effectiveTo,
    TutoringRecurrence? recurrence,
    int? weekday,
  }) {
    return AiScheduleItem(
      studentName: studentName ?? this.studentName,
      classId: classId ?? this.classId,
      newStudent: newStudent ?? this.newStudent,
      gradeLevel: gradeLevel ?? this.gradeLevel,
      subject: subject ?? this.subject,
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
      effectiveFrom: effectiveFrom ?? this.effectiveFrom,
      effectiveTo: effectiveTo ?? this.effectiveTo,
      recurrence: recurrence ?? this.recurrence,
      weekday: weekday ?? this.weekday,
    );
  }
}

class AiScheduleReply {
  const AiScheduleReply({
    required this.kind,
    required this.reply,
    this.items = const [],
    this.slotQuery,
  });

  final String kind;
  final String reply;
  final List<AiScheduleItem> items;
  final AiScheduleSlotQuery? slotQuery;

  bool get isDraft => kind == 'draft' && items.isNotEmpty;
  bool get needsSlots => kind == 'need_slots';
}

class ResolvedScheduleDraft {
  const ResolvedScheduleDraft({
    required this.item,
    this.existing,
  });

  final AiScheduleItem item;
  final TutoringClass? existing;

  bool get willCreateStudent => existing == null;
}

String buildAiScheduleUserContext({
  required String today,
  required List<TutoringClass> students,
  required List<SalaryInstitution> institutions,
  String windowContext = '',
}) {
  final roster = students.where((item) => item.isActive).map((item) {
    final grade = gradeLevelLabels[item.gradeLevel] ?? item.gradeLevel;
    final minutes =
        item.defaultDurationMinutes > 0 ? item.defaultDurationMinutes : 60;
    final org = institutions
        .where((inst) => inst.id == item.institutionId)
        .map((inst) => inst.name)
        .firstOrNull;
    final presets =
        presetsForInstitutionId(item.institutionId, institutions).join('/');
    final orgPart = org == null || org.isEmpty ? '无机构' : org;
    return '${item.id}\t${item.name}\t${item.subject}\t$grade\t默认${minutes}分钟\t$orgPart\t常用$presets分钟';
  });
  final orgs = institutions.map((item) {
    final presets =
        resolveLessonDurationPresets(item.lessonDurationPresets).join('/');
    return '${item.id}\t${item.name}\t常用课时$presets分钟';
  });
  return [
    '今天：$today',
    '年级代码：junior_high=初中，senior_1=高一，senior_2=高二，senior_3=高三',
    '已有学生（id / 姓名 / 科目 / 年级 / 默认时长 / 机构 / 机构常用时长）：',
    if (roster.isEmpty) '（无）' else ...roster,
    '机构（含常用课时分钟）：',
    if (orgs.isEmpty) '（无）' else ...orgs,
    if (windowContext.trim().isNotEmpty) windowContext.trim(),
  ].join('\n');
}

List<Map<String, String>> buildAiScheduleMessages({
  required String today,
  required List<TutoringClass> students,
  required List<SalaryInstitution> institutions,
  required List<({bool fromUser, String text, String? protocol})> history,
  String windowContext = '',
  String? systemPrompt,
  String? lastSlotPack,
}) {
  return [
    {
      'role': 'system',
      'content': (systemPrompt == null || systemPrompt.trim().isEmpty)
          ? defaultAiScheduleSystemPrompt
          : systemPrompt.trim(),
    },
    {
      'role': 'user',
      'content': buildAiScheduleUserContext(
        today: today,
        students: students,
        institutions: institutions,
        windowContext: windowContext,
      ),
    },
    for (final turn in history)
      if (turn.fromUser ||
          (turn.protocol != null && turn.protocol!.trim().isNotEmpty))
        {
          'role': turn.fromUser ? 'user' : 'assistant',
          'content': turn.fromUser ? turn.text : turn.protocol!,
        },
    if (lastSlotPack != null && lastSlotPack.trim().isNotEmpty)
      {'role': 'user', 'content': lastSlotPack},
  ];
}

AiScheduleReply parseAiScheduleReply(String raw, {bool lenient = false}) {
  try {
    final decoded = jsonDecode(extractJsonObject(raw));
    if (decoded is! Map) {
      throw const AppException('模型没有返回可识别的排课草案');
    }
    final kind = '${decoded['kind'] ?? ''}'.trim();
    final reply = '${decoded['reply'] ?? ''}'.trim();
    final itemsRaw = decoded['items'];
    final items = <AiScheduleItem>[];
    if (itemsRaw is List) {
      for (final row in itemsRaw) {
        if (row is Map) {
          final item = _itemFrom(row);
          if (item != null) items.add(item);
        }
      }
    }
    if (kind == 'need_slots') {
      final query = _slotQueryFrom(decoded);
      return AiScheduleReply(
        kind: 'need_slots',
        reply: reply,
        slotQuery: query,
      );
    }
    final resolvedKind = kind == 'draft' && items.isNotEmpty ? 'draft' : 'ask';
    return AiScheduleReply(
      kind: resolvedKind,
      reply: reply.isEmpty
          ? (resolvedKind == 'draft' ? '请确认下面的排课草案。' : '请再补充学生、时间和周期。')
          : reply,
      items: resolvedKind == 'draft' ? items : const [],
    );
  } on AppException {
    if (!lenient) rethrow;
    return _askFromPlain(raw);
  } on FormatException {
    if (!lenient) {
      throw const AppException('模型没有返回可识别的排课草案');
    }
    return _askFromPlain(raw);
  }
}

AiScheduleReply _askFromPlain(String raw) {
  final text = raw.trim();
  if (text.isEmpty) {
    throw const AppException('模型没有返回内容');
  }
  return AiScheduleReply(kind: 'ask', reply: text);
}

String extractJsonObject(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    throw const AppException('模型没有返回内容');
  }
  final fence = RegExp(r'```(?:json)?\s*([\s\S]*?)```');
  final fenced = fence.firstMatch(trimmed);
  final text = (fenced?.group(1) ?? trimmed)
      .replaceAll('｛', '{')
      .replaceAll('｝', '}')
      .trim();
  final start = text.indexOf('{');
  final end = text.lastIndexOf('}');
  if (start < 0 || end <= start) {
    throw const AppException('模型没有返回 JSON 草案');
  }
  return text.substring(start, end + 1);
}

TutoringClass? matchAiScheduleStudent({
  required List<TutoringClass> students,
  required String name,
  String classId = '',
}) {
  final active = students.where((item) => item.isActive).toList();
  final id = classId.trim();
  if (id.isNotEmpty) {
    final byId = active.where((item) => item.id == id).firstOrNull;
    if (byId != null) return byId;
  }
  final trimmed = name.trim();
  if (trimmed.isEmpty) return null;
  final exact = active.where((item) => item.name == trimmed).toList();
  if (exact.length == 1) return exact.first;
  if (exact.length > 1) return null;
  final fuzzy = active
      .where(
          (item) => item.name.contains(trimmed) || trimmed.contains(item.name))
      .toList();
  if (fuzzy.length == 1) return fuzzy.first;
  final near = active
      .where(
        (item) =>
            isNearTypoName(item.name, trimmed) ||
            chineseNamesSharePinyin(item.name, trimmed),
      )
      .toList();
  if (near.length == 1) return near.first;
  return null;
}

List<TutoringClass> matchAiScheduleStudentsInText({
  required List<TutoringClass> students,
  required String text,
}) {
  final active = students.where((item) => item.isActive).toList();
  final hits = <TutoringClass>[];
  for (final student in active) {
    if (text.contains(student.name)) {
      hits.add(student);
      continue;
    }
    if (student.name.length < 2) continue;
    final tail = student.name.substring(student.name.length - 2);
    final sameTail = active.where((item) => item.name.endsWith(tail)).length;
    if (sameTail == 1 && text.contains(tail)) hits.add(student);
  }
  if (hits.isNotEmpty) return hits;
  final near = <TutoringClass>[];
  final runes = text.runes.toList();
  for (final student in active) {
    final nameRunes = student.name.runes.toList();
    if (nameRunes.length < 2 || runes.length < nameRunes.length) continue;
    for (var i = 0; i + nameRunes.length <= runes.length; i++) {
      final window =
          String.fromCharCodes(runes.sublist(i, i + nameRunes.length));
      if (window.runes.first != nameRunes.first) continue;
      if (isNearTypoName(student.name, window) ||
          chineseNamesSharePinyin(student.name, window)) {
        near.add(student);
        break;
      }
    }
  }
  return near;
}

String? explainMissingAiDraftStudents({
  required String userText,
  required List<AiScheduleItem> items,
  required List<TutoringClass> students,
}) {
  final mentioned = matchAiScheduleStudentsInText(
    students: students,
    text: userText,
  );
  if (mentioned.length <= 1) return null;
  final drafted = {
    for (final item in items)
      matchAiScheduleStudent(
        students: students,
        name: item.studentName,
        classId: item.classId,
      )?.id,
  };
  final missing = [
    for (final student in mentioned)
      if (!drafted.contains(student.id)) student.name,
  ];
  if (missing.isEmpty) return null;
  return '还缺：${missing.join('、')}。每人一节，默认用档案时长，优先夹缝。';
}

List<ResolvedScheduleDraft> resolveAiScheduleDrafts({
  required List<AiScheduleItem> items,
  required List<TutoringClass> students,
}) {
  return [
    for (final item in items)
      ResolvedScheduleDraft(
        item: item,
        existing: matchAiScheduleStudent(
          students: students,
          name: item.studentName,
          classId: item.classId,
        ),
      ),
  ];
}

String formatAiScheduleDraft(ResolvedScheduleDraft draft) {
  final item = normalizeAiScheduleItem(draft.item);
  final who = draft.existing == null
      ? '${item.studentName}（将新建学生）'
      : '${draft.existing!.name}（已有学生）';
  final period = switch (item.recurrence) {
    TutoringRecurrence.weekly => '每周',
    TutoringRecurrence.biweekly => '隔周',
    TutoringRecurrence.once => '单次',
    TutoringRecurrence.dates => '指定日期',
  };
  final weekday = dayOfWeekLabel(
    item.weekday ?? jsDateToDayOfWeek(parseDateOnly(item.effectiveFrom)),
  );
  final until =
      item.effectiveTo.trim().isEmpty ? '长期' : '至 ${item.effectiveTo}';
  return '$who\n$period $weekday ${item.startTime}–${item.endTime}\n自 ${item.effectiveFrom} 起，$until';
}

List<AiScheduleItem> pinAiScheduleItemsToLocalDate({
  required List<AiScheduleItem> items,
  String? date,
  int? weekday,
}) {
  final from = date?.trim() ?? '';
  if (from.isEmpty || dateOnlyError(from) != null) return items;
  final pinnedWeekday = weekday ?? jsDateToDayOfWeek(parseDateOnly(from));
  return [
    for (final item in items)
      item.copyWith(
        effectiveFrom: from,
        effectiveTo: item.recurrence == TutoringRecurrence.once
            ? from
            : item.effectiveTo,
        weekday: pinnedWeekday,
      ),
  ];
}

String alignAiScheduleReplyDates(String reply, List<AiScheduleItem> items) {
  if (reply.trim().isEmpty || items.isEmpty) return reply;
  final dates = {for (final item in items) item.effectiveFrom.trim()};
  dates.removeWhere((item) => item.isEmpty);
  if (dates.length != 1) return reply;
  final from = dates.single;
  final date = parseDateOnly(from);
  final chinese = '${date.month}月${date.day}日';
  return reply
      .replaceAll(RegExp(r'\d{1,2}月\d{1,2}日'), chinese)
      .replaceAll(RegExp(r'\d{4}-\d{2}-\d{2}'), from);
}

AiScheduleItem normalizeAiScheduleItem(AiScheduleItem item) {
  final start = normalizeHhmm(item.startTime);
  var end = item.endTime.trim().isEmpty ? '' : normalizeHhmm(item.endTime);
  if (end.isEmpty || diffMinutesHhmm(start, end) <= 0) {
    end = addMinutesToHhmm(start, 60);
  }
  var from = item.effectiveFrom.trim();
  if (from.isEmpty) {
    throw const AppException('草案缺少生效日期');
  }
  if (item.weekday != null && item.weekday! >= 1 && item.weekday! <= 7) {
    var date = parseDateOnly(from);
    while (jsDateToDayOfWeek(date) != item.weekday) {
      date = addCalendarDays(date, 1);
    }
    from = toLocalDateString(date);
  }
  final recurrence = item.recurrence == TutoringRecurrence.dates
      ? TutoringRecurrence.once
      : item.recurrence;
  final to =
      recurrence == TutoringRecurrence.once ? from : item.effectiveTo.trim();
  return AiScheduleItem(
    studentName: item.studentName.trim(),
    classId: item.classId.trim(),
    newStudent: item.newStudent,
    gradeLevel: item.gradeLevel.trim(),
    subject: item.subject.trim(),
    startTime: start,
    endTime: end,
    effectiveFrom: from,
    effectiveTo: to,
    recurrence: recurrence,
    weekday: item.weekday,
  );
}

Future<int> applyAiScheduleDrafts({
  required TutoringService tutoring,
  required List<ResolvedScheduleDraft> drafts,
  bool skipSchoolCheck = false,
}) async {
  return inTransaction(tutoring.repo.db, () {
    var saved = 0;
    for (final draft in drafts) {
      final item = normalizeAiScheduleItem(draft.item);
      if (item.studentName.isEmpty) {
        throw const AppException('草案缺少学生姓名');
      }
      var classId = draft.existing?.id;
      if (classId == null) {
        final grade = isGradeLevel(item.gradeLevel) ? item.gradeLevel : '';
        if (grade.isEmpty) {
          throw AppException('新建「${item.studentName}」需要年级（初中/高一/高二/高三）');
        }
        classId = tutoring
            .upsertStudent(
              name: item.studentName,
              subject: item.subject,
              gradeLevel: grade,
            )
            .id;
      }
      tutoring.upsertSchedule(
        classId: classId,
        startTime: item.startTime,
        endTime: item.endTime,
        effectiveFrom: item.effectiveFrom,
        effectiveTo: item.effectiveTo.isEmpty ? null : item.effectiveTo,
        recurrence: item.recurrence,
        skipSchoolCheck: skipSchoolCheck,
      );
      saved += 1;
    }
    return saved;
  });
}

AiScheduleSlotQuery _slotQueryFrom(Map<dynamic, dynamic> json) {
  final dates = <String>[];
  final datesRaw = json['dates'];
  if (datesRaw is List) {
    for (final item in datesRaw) {
      final text = '$item'.trim();
      if (dateOnlyError(text) == null) dates.add(text);
    }
  }
  final weekdays = <int>[];
  final weekdaysRaw = json['weekdays'];
  if (weekdaysRaw is List) {
    for (final item in weekdaysRaw) {
      final value = item is num ? item.toInt() : int.tryParse('$item');
      if (value != null && value >= 1 && value <= 7) weekdays.add(value);
    }
  }
  return AiScheduleSlotQuery(
    studentName: '${json['studentName'] ?? ''}'.trim(),
    classId: '${json['classId'] ?? ''}'.trim(),
    dates: dates,
    weekdays: weekdays,
    needExisting: json['needExisting'] != false,
    nextWeek: json['nextWeek'] == true,
  );
}

AiScheduleItem? _itemFrom(Map<dynamic, dynamic> json) {
  final name = '${json['studentName'] ?? ''}'.trim();
  final start = '${json['startTime'] ?? ''}'.trim();
  final from = '${json['effectiveFrom'] ?? ''}'.trim();
  if (name.isEmpty || start.isEmpty || from.isEmpty) return null;
  final recurrence = switch ('${json['recurrence'] ?? ''}'.trim()) {
    'biweekly' => TutoringRecurrence.biweekly,
    'once' => TutoringRecurrence.once,
    'dates' => TutoringRecurrence.once,
    _ => TutoringRecurrence.weekly,
  };
  final weekdayRaw = json['weekday'];
  final weekday =
      weekdayRaw is num ? weekdayRaw.toInt() : int.tryParse('$weekdayRaw');
  return AiScheduleItem(
    studentName: name,
    classId: '${json['classId'] ?? ''}'.trim(),
    newStudent: json['newStudent'] == true,
    gradeLevel: '${json['gradeLevel'] ?? ''}'.trim(),
    subject: '${json['subject'] ?? ''}'.trim(),
    startTime: start,
    endTime: '${json['endTime'] ?? ''}'.trim(),
    effectiveFrom: from,
    effectiveTo: '${json['effectiveTo'] ?? ''}'.trim(),
    recurrence: recurrence,
    weekday: weekday,
  );
}
