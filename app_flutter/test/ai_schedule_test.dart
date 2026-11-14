import 'package:flutter_test/flutter_test.dart';

import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/domain/models/llm_settings.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/ai_schedule.dart';
import 'package:teacher_time_manager/domain/services/ai_schedule_prompts.dart';

void main() {
  test('parseAiScheduleReply reads draft items and strips fences', () {
    const raw = '''
```json
{"kind":"draft","reply":"请确认","items":[{"studentName":"邓晋晖","classId":"c1","startTime":"16:10","endTime":"17:10","effectiveFrom":"2026-08-19","recurrence":"weekly","weekday":3}]}
```
''';
    final parsed = parseAiScheduleReply(raw);
    expect(parsed.isDraft, isTrue);
    expect(parsed.items.single.studentName, '邓晋晖');
    expect(parsed.items.single.recurrence, TutoringRecurrence.weekly);
    expect(parsed.items.single.weekday, 3);
  });

  test('parseAiScheduleReply treats incomplete draft as ask', () {
    final parsed = parseAiScheduleReply(
      '{"kind":"draft","reply":"还缺时间","items":[]}',
    );
    expect(parsed.isDraft, isFalse);
    expect(parsed.reply, '还缺时间');
  });

  test('match student prefers exact name and unique near typo', () {
    const students = [
      TutoringClass(
        id: 'c1',
        name: '邓晋晖',
        subject: '数学',
        gradeLevel: 'senior_1',
        customHourlyRate: null,
        institutionId: 'inst-default',
        defaultDurationMinutes: 60,
        defaultLocation: '',
        province: '',
        city: '',
        textbookVersionPreset: '',
        textbookVersionCustom: '',
        academicPerformance: '',
        schoolProgress: '',
        isActive: true,
      ),
      TutoringClass(
        id: 'c-xin',
        name: '徐芯',
        subject: '物理',
        gradeLevel: 'senior_1',
        customHourlyRate: null,
        institutionId: 'inst-default',
        defaultDurationMinutes: 60,
        defaultLocation: '',
        province: '',
        city: '',
        textbookVersionPreset: '',
        textbookVersionCustom: '',
        academicPerformance: '',
        schoolProgress: '',
        isActive: true,
      ),
    ];
    expect(
      matchAiScheduleStudent(students: students, name: '邓晋晖')?.id,
      'c1',
    );
    expect(matchAiScheduleStudent(students: students, name: '不存在'), isNull);
    expect(
      matchAiScheduleStudent(students: students, name: '徐欣')?.id,
      'c-xin',
    );
    expect(
      matchAiScheduleStudentsInText(
        students: students,
        text: '徐欣下周以排一节课',
      ).single.id,
      'c-xin',
    );
  });

  test('pin draft date and align reply to local Monday', () {
    final pinned = pinAiScheduleItemsToLocalDate(
      items: const [
        AiScheduleItem(
          studentName: '徐芯',
          startTime: '16:20',
          endTime: '17:20',
          effectiveFrom: '2026-08-25',
          recurrence: TutoringRecurrence.once,
          weekday: 1,
        ),
      ],
      date: '2026-08-24',
      weekday: 1,
    );
    expect(pinned.single.effectiveFrom, '2026-08-24');
    expect(pinned.single.effectiveTo, '2026-08-24');
    expect(
      alignAiScheduleReplyDates('徐芯下周一（8月25日）16:20-17:20', pinned),
      '徐芯下周一（8月24日）16:20-17:20',
    );
  });

  test('builtin prompt covers homophone and target-day lock', () {
    expect(defaultAiScheduleSystemPrompt, contains('周以'));
    expect(defaultAiScheduleSystemPrompt, contains('禁止问"安排在几点"'));
    expect(defaultAiScheduleSystemPrompt, contains('目标日已锁定'));
    expect(defaultAiScheduleSystemPrompt, contains('禁止改排到其它日期'));
  });

  test('normalize snaps weekday and fills missing end time', () {
    final item = normalizeAiScheduleItem(
      const AiScheduleItem(
        studentName: '吴优',
        startTime: '16:10',
        endTime: '',
        effectiveFrom: '2026-08-16',
        recurrence: TutoringRecurrence.weekly,
        weekday: 3,
      ),
    );
    expect(item.endTime, '17:10');
    expect(item.effectiveFrom, '2026-08-19');
  });

  test('parseAiScheduleReply reads need_slots template', () {
    final parsed = parseAiScheduleReply(
      '{"kind":"need_slots","studentName":"王潇然","classId":"c-wang","dates":["2026-08-17"],"weekdays":[1,3],"needExisting":true}',
    );
    expect(parsed.needsSlots, isTrue);
    expect(parsed.isDraft, isFalse);
    expect(parsed.slotQuery?.studentName, '王潇然');
    expect(parsed.slotQuery?.classId, 'c-wang');
    expect(parsed.slotQuery?.dates, ['2026-08-17']);
    expect(parsed.slotQuery?.weekdays, [1, 3]);
  });

  test('custom schedule prompt overrides builtin when non-empty', () {
    expect(
      resolveAiScheduleSystemPrompt(LlmSettings.empty),
      defaultAiScheduleSystemPrompt,
    );
    const custom = LlmSettings(schedulePrompt: '只输出 JSON');
    expect(resolveAiScheduleSystemPrompt(custom), '只输出 JSON');
  });

  test('plain text without JSON becomes ask when lenient', () {
    expect(
      () => parseAiScheduleReply('一天一次，每次一小时可以。'),
      throwsA(isA<AppException>()),
    );
    final parsed = parseAiScheduleReply(
      '一天一次，每次一小时可以。',
      lenient: true,
    );
    expect(parsed.isDraft, isFalse);
    expect(parsed.needsSlots, isFalse);
    expect(parsed.reply, contains('一小时'));
  });

  test('chat messages skip local welcome and send assistant JSON', () {
    final messages = buildAiScheduleMessages(
      today: '2026-08-17',
      students: const [],
      institutions: const [],
      history: const [
        (fromUser: false, text: '说学生和需求即可。', protocol: null),
        (fromUser: true, text: '暄暄本周加五节课', protocol: null),
        (
          fromUser: false,
          text: '每节课是1小时吗？',
          protocol: '{"kind":"ask","reply":"每节课是1小时吗？","items":[]}',
        ),
      ],
    );
    final assistant = [
      for (final item in messages)
        if (item['role'] == 'assistant') item['content'],
    ];
    expect(assistant, isNot(contains('说学生和需求即可。')));
    expect(assistant.single, contains('"kind":"ask"'));
  });

  test('chat messages keep last slot pack after follow-up', () {
    final messages = buildAiScheduleMessages(
      today: '2026-08-17',
      students: const [],
      institutions: const [],
      history: const [
        (fromUser: true, text: '不要太晚，课表排的整齐一点', protocol: null),
      ],
      lastSlotPack: '【优先夹缝】课间后可排=10:00-11:00',
    );
    expect(messages.last['role'], 'user');
    expect(messages.last['content'], contains('10:00-11:00'));
  });

  test('roster lists default duration', () {
    const students = [
      TutoringClass(
        id: 'c1',
        name: '王潇然',
        subject: '数学',
        gradeLevel: 'senior_1',
        customHourlyRate: null,
        institutionId: 'inst-default',
        defaultDurationMinutes: 60,
        defaultLocation: '',
        province: '',
        city: '',
        textbookVersionPreset: '',
        textbookVersionCustom: '',
        academicPerformance: '',
        schoolProgress: '',
        isActive: true,
      ),
    ];
    final text = buildAiScheduleUserContext(
      today: '2026-08-17',
      students: students,
      institutions: const [],
    );
    expect(text, contains('60分钟'));
  });

  test('match nicknames in teacher message', () {
    const students = [
      TutoringClass(
        id: 'c-wang',
        name: '王潇然',
        subject: '数学',
        gradeLevel: 'senior_1',
        customHourlyRate: null,
        institutionId: 'inst-default',
        defaultDurationMinutes: 60,
        defaultLocation: '',
        province: '',
        city: '',
        textbookVersionPreset: '',
        textbookVersionCustom: '',
        academicPerformance: '',
        schoolProgress: '',
        isActive: true,
      ),
      TutoringClass(
        id: 'c-hao',
        name: '姜昊跃',
        subject: '数学',
        gradeLevel: 'senior_2',
        customHourlyRate: null,
        institutionId: 'inst-default',
        defaultDurationMinutes: 60,
        defaultLocation: '',
        province: '',
        city: '',
        textbookVersionPreset: '',
        textbookVersionCustom: '',
        academicPerformance: '',
        schoolProgress: '',
        isActive: true,
      ),
      TutoringClass(
        id: 'c-zi',
        name: '梓轩',
        subject: '数学',
        gradeLevel: 'senior_2',
        customHourlyRate: null,
        institutionId: 'inst-default',
        defaultDurationMinutes: 60,
        defaultLocation: '',
        province: '',
        city: '',
        textbookVersionPreset: '',
        textbookVersionCustom: '',
        academicPerformance: '',
        schoolProgress: '',
        isActive: true,
      ),
    ];
    final found = matchAiScheduleStudentsInText(
      students: students,
      text: '潇然，昊跃，梓轩这三位同学本周要个加一次课',
    );
    expect(found.map((item) => item.id), ['c-wang', 'c-hao', 'c-zi']);
    final missing = explainMissingAiDraftStudents(
      userText: '潇然，昊跃，梓轩这三位同学本周要个加一次课',
      items: const [
        AiScheduleItem(
          studentName: '王潇然',
          startTime: '18:40',
          endTime: '20:40',
          effectiveFrom: '2026-08-17',
          recurrence: TutoringRecurrence.once,
          weekday: 1,
        ),
      ],
      students: students,
    );
    expect(missing, contains('姜昊跃'));
    expect(missing, contains('梓轩'));
  });
}
