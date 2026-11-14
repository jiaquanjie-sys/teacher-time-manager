import 'package:flutter_test/flutter_test.dart';

import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';
import 'package:teacher_time_manager/domain/services/month_agenda_aggregator.dart';

void main() {
  const student = TutoringClass(
    id: 'c1',
    name: '小明',
    subject: '数学',
    gradeLevel: 'senior_1',
    customHourlyRate: 100,
    institutionId: null,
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
  const schedule = TutoringSchedule(
    id: 'sch1',
    classId: 'c1',
    dayOfWeek: 1,
    startTime: '10:00',
    endTime: '11:00',
    effectiveFrom: '2026-09-07',
    effectiveTo: null,
    recurrence: TutoringRecurrence.weekly,
  );

  test('month agenda includes rescheduled and orphan sessions with action meta',
      () {
    final rescheduled = TutoringSession(
      id: 'moved',
      classId: 'c1',
      scheduledAt: DateTime(2026, 9, 9, 10).toUtc().toIso8601String(),
      actualStart: null,
      actualEnd: null,
      status: TutoringSessionStatus.rescheduled,
      durationMinutes: 60,
      lessonType: LessonType.regular,
      occurrenceKey: buildOccurrenceKey('sch1', '2026-09-07'),
      notes: '',
      linkedScheduleId: 'sch1',
      completionSnapshot: null,
    );
    final orphan = TutoringSession(
      id: 'orphan',
      classId: 'c1',
      scheduledAt: DateTime(2026, 9, 10, 14).toUtc().toIso8601String(),
      actualStart: null,
      actualEnd: null,
      status: TutoringSessionStatus.scheduled,
      durationMinutes: 60,
      lessonType: LessonType.regular,
      occurrenceKey: null,
      notes: '',
      linkedScheduleId: null,
      completionSnapshot: null,
    );

    final agenda = buildMonthAgenda(
      snapshot: MonthAgendaSnapshot(
        tutoringBlocks: const [],
        classes: const [student],
        schedules: const [schedule],
        sessions: [rescheduled, orphan],
        allSessions: [rescheduled, orphan],
        institutions: const [],
        salaryRecords: const [],
      ),
      yearMonth: '2026-09',
      todayDateOnly: '2026-09-01',
    );

    final movedBlock = agenda.days
        .expand((day) => day.blocks)
        .singleWhere((block) => block.meta?.sessionId == 'moved');
    expect(movedBlock.meta?.occurrenceDate, '2026-09-09');
    expect(movedBlock.meta?.occurrenceKey, 'sch1:2026-09-07');
    expect(movedBlock.meta?.rescheduledSession, isTrue);
    expect(movedBlock.meta?.orphanSession, isFalse);

    final orphanBlock = agenda.days
        .expand((day) => day.blocks)
        .singleWhere((block) => block.meta?.sessionId == 'orphan');
    expect(orphanBlock.meta?.occurrenceDate, '2026-09-10');
    expect(orphanBlock.meta?.orphanSession, isTrue);
  });
}
