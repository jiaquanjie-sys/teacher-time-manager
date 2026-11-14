import 'package:flutter_test/flutter_test.dart';

import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';
import 'package:teacher_time_manager/domain/services/occurrence_helpers.dart';

void main() {
  test('relocated occurrence is detected when actual date differs', () {
    final sessions = [
      TutoringSession(
        id: 's1',
        classId: 'c1',
        scheduledAt: DateTime(2026, 3, 2, 18).toUtc().toIso8601String(),
        actualStart: DateTime(2026, 3, 4, 18).toUtc().toIso8601String(),
        actualEnd: DateTime(2026, 3, 4, 19).toUtc().toIso8601String(),
        status: TutoringSessionStatus.rescheduled,
        durationMinutes: 60,
        lessonType: LessonType.regular,
        occurrenceKey: buildOccurrenceKey('sch1', '2026-03-02'),
        notes: '单次调时',
        linkedScheduleId: 'sch1',
        completionSnapshot: null,
      ),
    ];
    expect(isOccurrenceRelocated(sessions, 'sch1', '2026-03-02'), isTrue);
    expect(isOccurrenceRelocated(sessions, 'sch1', '2026-03-04'), isFalse);
  });

  test('skip note hides occurrence', () {
    final sessions = [
      TutoringSession(
        id: 's1',
        classId: 'c1',
        scheduledAt: '2026-03-02T10:00:00.000Z',
        actualStart: null,
        actualEnd: null,
        status: TutoringSessionStatus.cancelled,
        durationMinutes: 60,
        lessonType: LessonType.regular,
        occurrenceKey: 'sch1:2026-03-02',
        notes: occurrenceSkipNote,
        linkedScheduleId: 'sch1',
        completionSnapshot: null,
      ),
    ];
    expect(
      isOccurrenceSkipped(sessions, 'sch1:2026-03-02', 'sch1', '2026-03-02'),
      isTrue,
    );
  });

  test('toLocalDateString is calendar-local', () {
    final date = DateTime(2026, 8, 14, 23, 30);
    expect(toLocalDateString(date), '2026-08-14');
  });

  test('resolveOccurrenceSession prefers completed over rescheduled', () {
    final sessions = [
      TutoringSession(
        id: 'resched',
        classId: 'c1',
        scheduledAt: '2026-09-18T12:00:00.000Z',
        actualStart: null,
        actualEnd: null,
        status: TutoringSessionStatus.rescheduled,
        durationMinutes: 90,
        lessonType: LessonType.regular,
        occurrenceKey: 'sch1:2026-09-18',
        notes: '',
        linkedScheduleId: 'sch1',
        completionSnapshot: null,
      ),
      TutoringSession(
        id: 'done',
        classId: 'c1',
        scheduledAt: '2026-09-18T12:00:00.000Z',
        actualStart: '2026-09-18T12:00:00.000Z',
        actualEnd: '2026-09-18T13:30:00.000Z',
        status: TutoringSessionStatus.completed,
        durationMinutes: 90,
        lessonType: LessonType.regular,
        occurrenceKey: 'sch1:2026-09-18',
        notes: '',
        linkedScheduleId: 'sch1',
        completionSnapshot: null,
      ),
    ];
    final resolved = resolveOccurrenceSession(
      sessions,
      'sch1:2026-09-18',
      'sch1',
      '2026-09-18',
    );
    expect(resolved?.id, 'done');
    expect(
      resolveCompletedSession(
        sessions,
        'sch1:2026-09-18',
        'sch1',
        '2026-09-18',
      )?.id,
      'done',
    );
  });

  test('resolveCompletedSession matches moved lesson by display date', () {
    final sessions = [
      TutoringSession(
        id: 'resched',
        classId: 'c1',
        scheduledAt: '2026-09-19T00:50:00.000Z',
        actualStart: null,
        actualEnd: null,
        status: TutoringSessionStatus.rescheduled,
        durationMinutes: 60,
        lessonType: LessonType.regular,
        occurrenceKey: 'sch1:2026-09-16',
        notes: '',
        linkedScheduleId: 'sch1',
        completionSnapshot: null,
      ),
      TutoringSession(
        id: 'done',
        classId: 'c1',
        scheduledAt: '2026-09-19T00:50:00.000Z',
        actualStart: '2026-09-19T00:50:00.000Z',
        actualEnd: '2026-09-19T01:50:00.000Z',
        status: TutoringSessionStatus.completed,
        durationMinutes: 60,
        lessonType: LessonType.regular,
        occurrenceKey: 'sch1:2026-09-19',
        notes: '',
        linkedScheduleId: 'sch1',
        completionSnapshot: null,
      ),
    ];
    expect(
      resolveCompletedSession(
        sessions,
        'sch1:2026-09-16',
        'sch1',
        '2026-09-19',
      )?.id,
      'done',
    );
    expect(hasCompletedSiblingSession(sessions, sessions.first), isTrue);
  });

  test('resolveOccurrenceKeyToStore keeps template key for moved lesson', () {
    expect(
      resolveOccurrenceKeyToStore(
        scheduleId: 'sch1',
        displayDate: '2026-09-19',
        preferredKey: 'sch1:2026-09-16',
      ),
      'sch1:2026-09-16',
    );
    expect(
      resolveOccurrenceKeyToStore(
        scheduleId: 'sch1',
        displayDate: '2026-09-19',
        sessionKey: 'sch1:2026-09-16',
      ),
      'sch1:2026-09-16',
    );
    expect(
      occurrenceKeyTemplateDate('sch1:2026-09-16'),
      '2026-09-16',
    );
  });
}
