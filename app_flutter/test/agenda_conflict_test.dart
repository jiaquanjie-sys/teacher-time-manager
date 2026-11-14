import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_time_manager/domain/models/school_schedule.dart';
import 'package:teacher_time_manager/domain/models/semester.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/agenda_conflict.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';
import 'package:teacher_time_manager/domain/services/occurrence_helpers.dart';

void main() {
  const semester = Semester(
    id: 's1',
    name: '测试学期',
    startDate: '2026-03-01',
    endDate: '2026-07-01',
    totalTeachingWeeks: 18,
    week1StartDate: '2026-03-02',
    isActive: true,
  );

  test('skipped tutoring occurrence is not busy and allows rebooking', () {
    const schedule = TutoringSchedule(
      id: 'sch1',
      classId: 'c1',
      dayOfWeek: 1,
      startTime: '18:00',
      endTime: '19:00',
      effectiveFrom: '2026-03-02',
      effectiveTo: '2026-03-30',
      recurrence: TutoringRecurrence.weekly,
    );
    final skipSession = TutoringSession(
      id: 'sess1',
      classId: 'c1',
      scheduledAt: DateTime(2026, 3, 9, 18).toUtc().toIso8601String(),
      actualStart: DateTime(2026, 3, 9, 18).toUtc().toIso8601String(),
      actualEnd: DateTime(2026, 3, 9, 19).toUtc().toIso8601String(),
      status: TutoringSessionStatus.cancelled,
      durationMinutes: 60,
      lessonType: LessonType.regular,
      occurrenceKey: buildOccurrenceKey('sch1', '2026-03-09'),
      notes: occurrenceSkipNote,
      linkedScheduleId: 'sch1',
      completionSnapshot: null,
    );

    final conflict = checkProposedScheduleAgainstAgenda(
      effectiveFrom: '2026-03-09',
      dayOfWeek: 1,
      startTime: '18:00',
      endTime: '19:00',
      recurrence: TutoringRecurrence.once,
      semester: semester,
      schoolEntries: const <ScheduleEntryWithCourse>[],
      tutoringSchedules: const [schedule],
      sessions: [skipSession],
      customTasks: const [],
      tutoringClasses: const [
        TutoringClass(
          id: 'c1',
          name: '张三',
          subject: '数学',
          gradeLevel: 'senior_1',
          institutionId: 'default',
          isActive: true,
          customHourlyRate: null,
          defaultDurationMinutes: 60,
          defaultLocation: '',
          province: '',
          city: '',
          textbookVersionPreset: '',
          textbookVersionCustom: '',
          academicPerformance: '',
          schoolProgress: '',
        ),
      ],
    );

    expect(conflict.hasHardConflict, isFalse);
  });
}
