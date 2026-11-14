import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/domain/models/school_schedule.dart';
import 'package:teacher_time_manager/domain/models/semester.dart';
import 'package:teacher_time_manager/domain/services/entry_date_time.dart';
import 'package:teacher_time_manager/domain/services/location_label.dart';
import 'package:teacher_time_manager/domain/services/schedule_conflict.dart';
import 'package:teacher_time_manager/domain/services/schedule_validation.dart';
import 'package:teacher_time_manager/domain/services/teaching_week.dart';

Semester _sampleSemester({
  String week1 = '2025-09-01',
  String end = '2026-01-18',
  int weeks = 20,
}) {
  return Semester(
    id: 'sem-1',
    name: '2025秋',
    startDate: week1,
    endDate: end,
    totalTeachingWeeks: weeks,
    week1StartDate: week1,
    isActive: true,
  );
}

ScheduleEntryWithCourse _entry({
  required String id,
  required int week,
  required int day,
  required String start,
  required String end,
  String name = '高等数学',
  bool cancelled = false,
}) {
  return ScheduleEntryWithCourse(
    id: id,
    teachingWeek: week,
    courseId: 'c1',
    dayOfWeek: day,
    startTime: start,
    endTime: end,
    isCancelled: cancelled,
    courseName: name,
    className: '机械-0022',
    location: 'B301多媒体',
  );
}

void main() {
  group('computeTeachingWeek', () {
    test('week1 start is teaching week 1', () {
      final semester = _sampleSemester();
      expect(computeTeachingWeek(DateTime(2025, 9, 1), semester), 1);
    });

    test('7 days later is week 2', () {
      final semester = _sampleSemester();
      expect(computeTeachingWeek(DateTime(2025, 9, 8), semester), 2);
    });

    test('before week1 returns null', () {
      final semester = _sampleSemester();
      expect(computeTeachingWeek(DateTime(2025, 8, 31), semester), isNull);
    });

    test('after endDate returns null', () {
      final semester = _sampleSemester();
      expect(computeTeachingWeek(DateTime(2026, 1, 19), semester), isNull);
    });

    test('clamps beyond totalTeachingWeeks', () {
      final semester = _sampleSemester(weeks: 2, end: '2025-10-01');
      expect(computeTeachingWeek(DateTime(2025, 9, 20), semester), 2);
    });
  });

  group('schedule validation S-002/S-003/S-011', () {
    test('rejects out-of-range teaching week', () {
      expect(
        () => validateTeachingWeekRange(0, 18),
        throwsA(isA<AppException>().having((e) => e.code, 'code', 'S-002')),
      );
    });

    test('rejects duration under 30 minutes', () {
      expect(
        () => validateEntryTimes('08:00', '08:20'),
        throwsA(isA<AppException>().having((e) => e.code, 'code', 'S-011')),
      );
    });

    test('hard overlap on same day throws S-003', () {
      final existing = [
        _entry(id: 'a', week: 1, day: 1, start: '08:00', end: '08:45'),
      ];
      expect(
        () => assertNoTimeOverlap(
          existing,
          dayOfWeek: 1,
          startTime: '08:30',
          endTime: '09:15',
        ),
        throwsA(isA<AppException>().having((e) => e.code, 'code', 'S-003')),
      );
    });

    test('cancelled entries are ignored for overlap', () {
      final existing = [
        _entry(
          id: 'a',
          week: 1,
          day: 1,
          start: '08:00',
          end: '08:45',
          cancelled: true,
        ),
      ];
      expect(
        () => assertNoTimeOverlap(
          existing,
          dayOfWeek: 1,
          startTime: '08:00',
          endTime: '08:45',
        ),
        returnsNormally,
      );
    });
  });

  group('S-030 / S-032 conflict', () {
    test('overlap >= 1 minute is hard conflict', () {
      final flags = checkIntervalConflict(
        proposedStartMs: DateTime(2025, 9, 1, 8, 0).millisecondsSinceEpoch,
        proposedEndMs: DateTime(2025, 9, 1, 9, 0).millisecondsSinceEpoch,
        entryStartMs: DateTime(2025, 9, 1, 8, 30).millisecondsSinceEpoch,
        entryEndMs: DateTime(2025, 9, 1, 9, 15).millisecondsSinceEpoch,
      );
      expect(flags.hard, isTrue);
      expect(flags.soft, isFalse);
    });

    test('gap under 15 minutes is soft conflict', () {
      final flags = checkIntervalConflict(
        proposedStartMs: DateTime(2025, 9, 1, 9, 0).millisecondsSinceEpoch,
        proposedEndMs: DateTime(2025, 9, 1, 10, 0).millisecondsSinceEpoch,
        entryStartMs: DateTime(2025, 9, 1, 8, 0).millisecondsSinceEpoch,
        entryEndMs: DateTime(2025, 9, 1, 8, 50).millisecondsSinceEpoch,
      );
      expect(flags.hard, isFalse);
      expect(flags.soft, isTrue);
    });

    test('checkSchoolConflictAgainstEntries uses teaching-week calendar', () {
      final semester = _sampleSemester(week1: '2025-09-01');
      // Week 1 Monday = 2025-09-01, 08:00-08:45
      final entries = [
        _entry(id: 'a', week: 1, day: 1, start: '08:00', end: '08:45'),
      ];
      final hard = checkSchoolConflictAgainstEntries(
        semester: semester,
        entries: entries,
        datetime: DateTime(2025, 9, 1, 8, 15),
        durationMin: 60,
      );
      expect(hard.hasHardConflict, isTrue);
      expect(hard.message, contains('高等数学'));

      final soft = checkSchoolConflictAgainstEntries(
        semester: semester,
        entries: entries,
        datetime: DateTime(2025, 9, 1, 8, 50),
        durationMin: 60,
      );
      expect(soft.hasHardConflict, isFalse);
      expect(soft.hasSoftConflict, isTrue);
    });
  });

  group('entry datetime + labels', () {
    test('entryStartAt aligns teaching week to calendar', () {
      final semester = _sampleSemester(week1: '2025-09-01');
      final start = entryStartAt(
        semester,
        teachingWeek: 2,
        dayOfWeek: 2,
        startTime: '10:00',
      );
      // week2 Tuesday = 2025-09-09
      expect(start, DateTime(2025, 9, 9, 10, 0));
    });

    test('location and class codes', () {
      expect(extractRoomCode('B301多媒体'), 'B301');
      expect(extractClassCode('机械制造技术-0022'), '0022');
      expect(formatSchoolPlaceLine('B301多媒体', '机械-0022'), 'B301 · 0022');
    });
  });
}
