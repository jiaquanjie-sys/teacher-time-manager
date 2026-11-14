import 'package:flutter_test/flutter_test.dart';

import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';
import 'package:teacher_time_manager/domain/services/next_agenda_task.dart';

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

  test('focus follows a regular session moved away from its template date', () {
    final templateStart = DateTime(2026, 9, 7, 10);
    final movedStart = DateTime(2026, 9, 9, 10);
    final session = TutoringSession(
      id: 'moved',
      classId: 'c1',
      scheduledAt: movedStart.toUtc().toIso8601String(),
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

    final focus = buildAgendaTaskFocus(
      snapshot: NextAgendaSnapshot(
        semester: null,
        schoolEntriesByWeek: const {},
        tutoringBlocks: [
          TimeBlock(
            id: 'sch1:2026-09-07',
            sourceEntityId: 'sch1',
            start: templateStart.toUtc().toIso8601String(),
            end: templateStart
                .add(const Duration(hours: 1))
                .toUtc()
                .toIso8601String(),
          ),
        ],
        classes: const [student],
        schedules: const [schedule],
        sessions: [session],
        customTasks: const [],
      ),
      now: DateTime(2026, 9, 8, 9),
    );

    expect(focus.next?.title, '小明');
    expect(focus.next?.startAt, movedStart.toUtc().toIso8601String());
  });

  test('trial focus defaults to forty minutes', () {
    final start = DateTime(2026, 9, 8, 10);
    final focus = buildAgendaTaskFocus(
      snapshot: NextAgendaSnapshot(
        semester: null,
        schoolEntriesByWeek: const {},
        tutoringBlocks: const [],
        classes: const [],
        schedules: const [],
        sessions: [
          TutoringSession(
            id: 'trial',
            classId: 'trial-pool',
            scheduledAt: start.toUtc().toIso8601String(),
            actualStart: null,
            actualEnd: null,
            status: TutoringSessionStatus.scheduled,
            durationMinutes: null,
            lessonType: LessonType.trial,
            occurrenceKey: null,
            notes: '试听生',
            linkedScheduleId: null,
            completionSnapshot: null,
          ),
        ],
        customTasks: const [],
      ),
      now: DateTime(2026, 9, 8, 9),
    );

    final task = focus.next!;
    expect(
      DateTime.parse(task.endAt).difference(DateTime.parse(task.startAt)),
      const Duration(minutes: 40),
    );
  });
}
