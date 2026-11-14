import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_time_manager/domain/services/period_timetable.dart';
import 'package:teacher_time_manager/domain/services/schedule_excel_parser.dart';

import 'fixtures/school_schedule_sample.dart';

void main() {
  group('parseWeekSegments', () {
    test('expands continuous ranges and odd/even markers', () {
      expect(parseWeekSegments('1周', 20), [1]);
      expect(parseWeekSegments('1-4周', 20), [1, 2, 3, 4]);
      expect(parseWeekSegments('14-16周(双)', 20), [14, 16]);
      expect(parseWeekSegments('14-16周（双）', 20), [14, 16]);
      expect(parseWeekSegments('1-4周,6-8周', 20), [1, 2, 3, 4, 6, 7, 8]);
      expect(parseWeekSegments('1-3周，5周', 20), [1, 2, 3, 5]);
    });
  });

  group('period timetable', () {
    test('maps connected periods to docs/samples times', () {
      expect(resolvePeriodTimes(1, 2)?.startTime, '08:00');
      expect(resolvePeriodTimes(1, 2)?.endTime, '09:20');
      expect(resolvePeriodTimes(5, 6)?.startTime, '11:10');
      expect(resolvePeriodTimes(5, 6)?.endTime, '12:30');
      expect(resolvePeriodTimes(11, 12)?.startTime, '19:30');
      expect(resolvePeriodTimes(11, 12)?.endTime, '20:50');
    });
  });

  group('parseScheduleMatrix sample', () {
    test('reads teacher meta, weeks, class/room codes and period times', () {
      final preview = parseScheduleMatrix(sampleTeacherScheduleMatrix(), '张三');
      expect(preview.errors, isEmpty);
      expect(preview.meta.semesterLabel, '2025-2026学年第2学期');
      expect(preview.meta.teacherName, '张三');
      expect(preview.meta.teacherId, '12345');
      expect(preview.meta.totalWeeks, 20);
      expect(preview.meta.classStartDate, '2026-03-09');
      expect(preview.meta.classEndDate, '2026-07-25');
      expect(looksLikeSchoolScheduleMatrix(sampleTeacherScheduleMatrix()), isTrue);

      final monday = preview.rows.where(
        (row) => row.courseName == '机械基础' && row.dayOfWeek == 1,
      );
      expect(monday, isNotEmpty);
      expect(monday.first.startTime, '08:00');
      expect(monday.first.endTime, '09:20');
      expect(monday.first.className, '0021');
      expect(monday.first.location, 'B811');
      expect(
        monday.map((row) => row.teachingWeek).toList(),
        [1, 2, 3, 4, 6, 7, 8, 10, 11, 14, 15, 16, 17, 18],
      );

      final tuesdayEven = preview.rows.where(
        (row) =>
            row.courseName == '机械基础' &&
            row.dayOfWeek == 2 &&
            row.teachingWeek >= 14 &&
            row.teachingWeek <= 16,
      );
      expect(tuesdayEven.map((row) => row.teachingWeek), [14, 16]);
      expect(tuesdayEven.first.startTime, '09:35');

      final evening = preview.rows.where((row) => row.courseName.startsWith('SolidWorks'));
      expect(evening, isNotEmpty);
      expect(evening.first.dayOfWeek, 3);
      expect(evening.first.startTime, '19:30');
      expect(evening.first.endTime, '20:50');
      expect(evening.first.className, '0003');
      expect(evening.length, 18);
    });

    test('same class in different rooms keeps distinct locations', () {
      final preview = parseScheduleMatrix(sameClassDifferentRoomsMatrix(), '课表');
      expect(preview.errors, isEmpty);

      final class0006 = preview.rows
          .where((row) => row.courseName == '机械产品数字化设计' && row.className == '0006')
          .map((row) => row.location)
          .toSet();
      expect(class0006, containsAll(['2S321', '2S322']));

      final thursday = preview.rows.where(
        (row) =>
            row.courseName == '机械产品数字化设计' &&
            row.className == '0006' &&
            row.dayOfWeek == 4,
      );
      expect(thursday.first.location, '2S321');
      expect(
        preview.rows
            .where(
              (row) =>
                  row.courseName == '机械产品数字化设计' &&
                  row.className == '0006' &&
                  row.dayOfWeek == 3,
            )
            .first
            .location,
        '2S322',
      );
    });
  });
}
