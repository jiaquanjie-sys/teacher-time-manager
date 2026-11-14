import 'package:flutter_test/flutter_test.dart';

import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/ai_schedule.dart';
import 'package:teacher_time_manager/domain/services/ai_schedule_context.dart';

TutoringClass _student({
  required String id,
  required String name,
}) {
  return TutoringClass(
    id: id,
    name: name,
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
  );
}

void main() {
  test('resolveWeekdayDate: Sunday 周三 is this coming Wednesday', () {
    final today = DateTime(2026, 8, 16);
    expect(resolveWeekdayDate(today, 3), DateTime(2026, 8, 19));
  });

  test('周以 and 下周 resolve to next Monday', () {
    final students = [_student(id: 'c-xin', name: '徐芯')];
    final intent = parseAiScheduleIntent(
      '徐欣下周以排一节课',
      students: students,
    );
    expect(intent.weekday, 1);
    expect(intent.nextWeek, isTrue);
    expect(intent.studentHint, '徐芯');
    expect(
      resolveWeekdayDate(DateTime(2026, 8, 19), 1, nextWeek: true),
      DateTime(2026, 8, 24),
    );
    expect(
      resolveAiSlotDates(
        today: DateTime(2026, 8, 19),
        dates: const [],
        weekdays: const [1],
        nextWeek: true,
      ),
      ['2026-08-24'],
    );
  });

  test('local understanding pins 下周一 and unique typo name', () {
    final understanding = resolveLocalScheduleUnderstanding(
      currentText: '下午4点20',
      previousUserTexts: const ['徐芯下周一排一节课'],
      today: DateTime(2026, 8, 19),
      students: [_student(id: 'c-xin', name: '徐芯')],
    );
    expect(understanding.student?.id, 'c-xin');
    expect(understanding.date, '2026-08-24');
    expect(understanding.weekday, 1);
    expect(understanding.hasClockTime, isTrue);
    expect(understanding.summary, contains('2026-08-24'));
    expect(userExplicitlySpecifiedTime('下午4点20'), isTrue);
    expect(isNewAiScheduleIntent('下午4点20'), isFalse);
    expect(
      isNewAiScheduleIntent(
        '徐芯下周一排一节课',
        students: [_student(id: 'c-xin', name: '徐芯')],
      ),
      isTrue,
    );
  });

  test('overlay slot query prefers local next Monday', () {
    final understanding = resolveLocalScheduleUnderstanding(
      currentText: '徐芯下周一排一节课',
      today: DateTime(2026, 8, 19),
      students: [_student(id: 'c-xin', name: '徐芯')],
    );
    final query = overlaySlotQueryWithLocal(
      query: const AiScheduleSlotQuery(
        dates: ['2026-08-25'],
        weekdays: [1],
      ),
      understanding: understanding,
    );
    expect(query.dates, ['2026-08-24']);
    expect(query.classId, 'c-xin');
    expect(query.nextWeek, isTrue);
  });

  test('explicit 24号 overrides weekday date on follow-up', () {
    final understanding = resolveLocalScheduleUnderstanding(
      currentText: '改到24号周一',
      previousUserTexts: const ['徐欣下周以排一节课'],
      today: DateTime(2026, 8, 19),
      students: [_student(id: 'c-xin', name: '徐芯')],
    );
    expect(understanding.date, '2026-08-24');
    expect(understanding.weekday, 1);
    expect(isScheduleDateChangeIntent('改到24号周一'), isTrue);
    expect(parseExplicitScheduleDate('改到24号周一', DateTime(2026, 8, 19)), '2026-08-24');
  });

  test('fit draft time onto target day when Sunday slot copied to Monday', () {
    const occupiedMonday = [
      AiOccupiedSlot(
        date: '2026-08-24',
        start: '10:00',
        end: '11:00',
        title: '已有课',
      ),
      AiOccupiedSlot(
        date: '2026-08-24',
        start: '17:30',
        end: '18:30',
        title: '辅导 姜昊跃',
      ),
    ];
    final mondayGaps = listUncutGaps(occupied: occupiedMonday, date: '2026-08-24');
    final fitted = fitAiScheduleItemsOnDate(
      items: const [
        AiScheduleItem(
          studentName: '徐芯',
          startTime: '10:00',
          endTime: '11:00',
          effectiveFrom: '2026-08-23',
          recurrence: TutoringRecurrence.once,
          weekday: 7,
        ),
      ],
      date: '2026-08-24',
      weekday: 1,
      gaps: mondayGaps,
      userSpecifiedTime: false,
    );
    expect(fitted.single.effectiveFrom, '2026-08-24');
    expect(fitted.single.weekday, 1);
    expect(fitted.single.startTime, isNot('10:00'));
    expect(slotFitsOnDate(
      gaps: mondayGaps,
      start: fitted.single.startTime,
      end: fitted.single.endTime,
    ), isTrue);
  });

  test('sandwichSameDayOnly ignores other-day gaps', () {
    const occupiedSunday = [
      AiOccupiedSlot(
        date: '2026-08-23',
        start: '08:50',
        end: '09:50',
        title: '辅导 邓晋晖',
      ),
      AiOccupiedSlot(
        date: '2026-08-23',
        start: '11:10',
        end: '12:10',
        title: '辅导 汐汐',
      ),
    ];
    const occupiedMonday = [
      AiOccupiedSlot(
        date: '2026-08-24',
        start: '17:30',
        end: '18:30',
        title: '辅导 姜昊跃',
      ),
    ];
    final mondayGaps = listUncutGaps(occupied: occupiedMonday, date: '2026-08-24');
    final problems = explainAiDraftSlotProblems(
      items: const [
        AiScheduleItem(
          studentName: '徐芯',
          startTime: '18:40',
          endTime: '19:40',
          effectiveFrom: '2026-08-24',
          recurrence: TutoringRecurrence.once,
          weekday: 1,
        ),
      ],
      gapsByDate: {
        '2026-08-23': listUncutGaps(occupied: occupiedSunday, date: '2026-08-23'),
        '2026-08-24': mondayGaps,
      },
      sandwichSameDayOnly: true,
    );
    expect(problems, isNot(contains('2026-08-23')));
  });

  test('uncut gaps keep full span and drop 70-minute or shorter', () {
    const occupied = [
      AiOccupiedSlot(
        date: '2026-08-17',
        start: '10:00',
        end: '11:00',
        title: '学校课',
      ),
      AiOccupiedSlot(
        date: '2026-08-17',
        start: '14:00',
        end: '15:00',
        title: '辅导',
      ),
      AiOccupiedSlot(
        date: '2026-08-17',
        start: '16:10',
        end: '17:20',
        title: '短空档后',
      ),
    ];
    final gaps = listUncutGaps(occupied: occupied, date: '2026-08-17');
    expect(
      gaps.map((item) => '${item.start}-${item.end}'),
      containsAll(['08:00-10:00', '11:00-14:00']),
    );
    expect(gaps.where((item) => item.start == '08:00').single.prevEnd, isNull);
    expect(gaps.where((item) => item.start == '11:00').single.prevEnd, '11:00');
    expect(gaps.any((item) => item.start == '15:00' && item.end == '16:10'), isFalse);
  });

  test('sandwich gap 09:50-11:10 is usable 10:00-11:00 after breaks', () {
    const occupied = [
      AiOccupiedSlot(
        date: '2026-08-23',
        start: '08:50',
        end: '09:50',
        title: '辅导 邓晋晖',
      ),
      AiOccupiedSlot(
        date: '2026-08-23',
        start: '11:10',
        end: '12:10',
        title: '辅导 汐汐',
      ),
    ];
    final gap = listUncutGaps(occupied: occupied, date: '2026-08-23')
        .singleWhere((item) => item.start == '09:50');
    expect(gap.end, '11:10');
    expect(gap.minutes, 80);
    expect(gap.prevEnd, '09:50');
    expect(gap.nextStart, '11:10');
    final usable = gapUsableWindow(gap)!;
    expect(usable.start, '10:00');
    expect(usable.end, '11:00');
    expect(usable.minutes, 60);
  });

  test('draft 16:00 is rejected when a morning sandwich fits one hour', () {
    const occupied = [
      AiOccupiedSlot(
        date: '2026-08-23',
        start: '08:50',
        end: '09:50',
        title: '辅导 邓晋晖',
      ),
      AiOccupiedSlot(
        date: '2026-08-23',
        start: '11:10',
        end: '12:10',
        title: '辅导 汐汐',
      ),
    ];
    final gaps = listUncutGaps(occupied: occupied, date: '2026-08-23');
    final problems = explainAiDraftSlotProblems(
      items: const [
        AiScheduleItem(
          studentName: '暄暄',
          startTime: '16:00',
          endTime: '17:00',
          effectiveFrom: '2026-08-23',
          recurrence: TutoringRecurrence.once,
          weekday: 7,
        ),
      ],
      gapsByDate: {'2026-08-23': gaps},
    );
    expect(problems, isNotNull);
    expect(problems, contains('10:00-11:00'));
    expect(problems, contains('夹缝'));
  });

  test('draft 10:00-11:00 in sandwich is accepted', () {
    const occupied = [
      AiOccupiedSlot(
        date: '2026-08-23',
        start: '08:50',
        end: '09:50',
        title: '辅导 邓晋晖',
      ),
      AiOccupiedSlot(
        date: '2026-08-23',
        start: '11:10',
        end: '12:10',
        title: '辅导 汐汐',
      ),
    ];
    final gaps = listUncutGaps(occupied: occupied, date: '2026-08-23');
    expect(
      explainAiDraftSlotProblems(
        items: const [
          AiScheduleItem(
            studentName: '暄暄',
            startTime: '10:00',
            endTime: '11:00',
            effectiveFrom: '2026-08-23',
            recurrence: TutoringRecurrence.once,
            weekday: 7,
          ),
        ],
        gapsByDate: {'2026-08-23': gaps},
      ),
      isNull,
    );
  });

  test('draft overlapping occupied time is rejected', () {
    const occupied = [
      AiOccupiedSlot(
        date: '2026-08-17',
        start: '16:20',
        end: '17:20',
        title: '辅导 梓轩',
      ),
    ];
    final gaps = listUncutGaps(occupied: occupied, date: '2026-08-17');
    final problems = explainAiDraftSlotProblems(
      items: const [
        AiScheduleItem(
          studentName: '暄暄',
          startTime: '16:00',
          endTime: '17:00',
          effectiveFrom: '2026-08-17',
          recurrence: TutoringRecurrence.once,
          weekday: 1,
        ),
      ],
      gapsByDate: {'2026-08-17': gaps},
    );
    expect(problems, isNotNull);
    expect(problems, contains('不在课间后可排'));
  });

  test('two-hour draft is rejected when default is 60 minutes', () {
    const occupied = [
      AiOccupiedSlot(
        date: '2026-08-17',
        start: '17:30',
        end: '18:30',
        title: '辅导 姜昊跃',
      ),
    ];
    final gaps = listUncutGaps(occupied: occupied, date: '2026-08-17');
    final problems = explainAiDraftSlotProblems(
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
      gapsByDate: {'2026-08-17': gaps},
    );
    expect(problems, isNotNull);
    expect(problems, contains('应为60分钟'));
  });

  test('evening trailing gap is rejected when another day has sandwich', () {
    final sunday = listUncutGaps(
      occupied: const [
        AiOccupiedSlot(
          date: '2026-08-23',
          start: '08:50',
          end: '09:50',
          title: '辅导 邓晋晖',
        ),
        AiOccupiedSlot(
          date: '2026-08-23',
          start: '11:10',
          end: '12:10',
          title: '辅导 汐汐',
        ),
      ],
      date: '2026-08-23',
    );
    final monday = listUncutGaps(
      occupied: const [
        AiOccupiedSlot(
          date: '2026-08-17',
          start: '17:30',
          end: '18:30',
          title: '辅导 姜昊跃',
        ),
      ],
      date: '2026-08-17',
    );
    final problems = explainAiDraftSlotProblems(
      items: const [
        AiScheduleItem(
          studentName: '王潇然',
          startTime: '18:40',
          endTime: '19:40',
          effectiveFrom: '2026-08-17',
          recurrence: TutoringRecurrence.once,
          weekday: 1,
        ),
      ],
      gapsByDate: {
        '2026-08-17': monday,
        '2026-08-23': sunday,
      },
    );
    expect(problems, isNotNull);
    expect(problems, contains('夹缝'));
    expect(problems, contains('10:00-11:00'));
  });

  test('slot pack lists student templates and previous class end', () {
    final student = _student(id: 'c-wang', name: '王潇然');
    final text = buildAiScheduleSlotPack(
      today: DateTime(2026, 8, 16),
      query: const AiScheduleSlotQuery(
        studentName: '潇然',
        classId: 'c-wang',
        weekdays: [1],
      ),
      students: [student],
      schedules: const [
        TutoringSchedule(
          id: 's1',
          classId: 'c-wang',
          dayOfWeek: 3,
          startTime: '16:10',
          endTime: '17:10',
          effectiveFrom: '2026-08-01',
          effectiveTo: null,
          recurrence: TutoringRecurrence.weekly,
        ),
        TutoringSchedule(
          id: 's2',
          classId: 'c-other',
          dayOfWeek: 1,
          startTime: '18:00',
          endTime: '19:00',
          effectiveFrom: '2026-08-01',
          effectiveTo: null,
          recurrence: TutoringRecurrence.weekly,
        ),
      ],
      schoolEntries: const [],
      customTasks: const [],
    );
    expect(text, contains('王潇然'));
    expect(text, contains('16:10-17:10'));
    expect(text, contains('2026-08-17'));
    expect(text, contains('上节下课=19:00'));
    expect(text, contains('课间后可排='));
    expect(text, contains('空档=19:00-23:00'));
    expect(text, contains('未切割'));
    expect(text, contains('课间必须10分钟'));
    expect(text, isNot(contains('19:00-20:00')));
  });

  test('slot pack marks sandwich gaps as priority', () {
    final student = _student(id: 'c-xuan', name: '暄暄');
    final other = _student(id: 'c-deng', name: '邓晋晖');
    final xixi = _student(id: 'c-xixi', name: '汐汐');
    final text = buildAiScheduleSlotPack(
      today: DateTime(2026, 8, 17),
      query: const AiScheduleSlotQuery(
        studentName: '暄暄',
        classId: 'c-xuan',
        dates: ['2026-08-23'],
      ),
      students: [student, other, xixi],
      schedules: const [
        TutoringSchedule(
          id: 's-deng',
          classId: 'c-deng',
          dayOfWeek: 7,
          startTime: '08:50',
          endTime: '09:50',
          effectiveFrom: '2026-08-23',
          effectiveTo: '2026-08-23',
          recurrence: TutoringRecurrence.once,
        ),
        TutoringSchedule(
          id: 's-xixi',
          classId: 'c-xixi',
          dayOfWeek: 7,
          startTime: '11:10',
          endTime: '12:10',
          effectiveFrom: '2026-08-23',
          effectiveTo: '2026-08-23',
          recurrence: TutoringRecurrence.once,
        ),
      ],
      schoolEntries: const [],
      customTasks: const [],
    );
    expect(text, contains('【优先夹缝】'));
    expect(text, contains('课间后可排=10:00-11:00'));
  });

  test('occupancy uses session clock time, not leftover template', () {
    final student = _student(id: 'c-su', name: '苏锦星');
    const schedule = TutoringSchedule(
      id: 's-su',
      classId: 'c-su',
      dayOfWeek: 1,
      startTime: '18:40',
      endTime: '19:40',
      effectiveFrom: '2026-08-17',
      effectiveTo: '2026-08-17',
      recurrence: TutoringRecurrence.once,
    );
    final moved = DateTime(2026, 8, 17, 11, 10).toUtc().toIso8601String();
    final session = TutoringSession(
      id: 'sess-su',
      classId: 'c-su',
      scheduledAt: moved,
      actualStart: null,
      actualEnd: null,
      status: TutoringSessionStatus.scheduled,
      durationMinutes: 60,
      lessonType: LessonType.regular,
      occurrenceKey: 's-su:2026-08-17',
      notes: '',
      linkedScheduleId: 's-su',
      completionSnapshot: null,
    );
    final occupied = collectOccupiedOnDate(
      date: DateTime(2026, 8, 17),
      students: [student],
      schedules: const [schedule],
      schoolEntries: const [],
      customTasks: const [],
      sessions: [session],
    );
    expect(occupied.single.start, '11:10');
    expect(occupied.single.end, '12:10');
    expect(occupied.any((item) => item.start == '18:40'), isFalse);
  });

  test('cancelled occurrence does not occupy', () {
    final student = _student(id: 'c1', name: '汐汐');
    const schedule = TutoringSchedule(
      id: 's1',
      classId: 'c1',
      dayOfWeek: 1,
      startTime: '11:10',
      endTime: '12:10',
      effectiveFrom: '2026-08-17',
      effectiveTo: '2026-08-17',
      recurrence: TutoringRecurrence.once,
    );
    const session = TutoringSession(
      id: 'sess1',
      classId: 'c1',
      scheduledAt: '2026-08-17T03:10:00.000Z',
      actualStart: '2026-08-17T03:10:00.000Z',
      actualEnd: null,
      status: TutoringSessionStatus.cancelled,
      durationMinutes: 60,
      lessonType: LessonType.regular,
      occurrenceKey: 's1:2026-08-17',
      notes: '单次取消',
      linkedScheduleId: 's1',
      completionSnapshot: null,
    );
    final occupied = collectOccupiedOnDate(
      date: DateTime(2026, 8, 17),
      students: [student],
      schedules: const [schedule],
      schoolEntries: const [],
      customTasks: const [],
      sessions: const [session],
    );
    expect(occupied, isEmpty);
  });
}
