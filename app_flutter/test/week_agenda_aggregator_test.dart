import 'package:flutter_test/flutter_test.dart';

import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/models/semester.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/week_agenda_aggregator.dart';
import 'package:teacher_time_manager/domain/services/week_agenda_layout.dart';

void main() {
  const semester = Semester(
    id: 'sem1',
    name: '测试学期',
    startDate: '2026-03-02',
    endDate: '2026-07-05',
    totalTeachingWeeks: 18,
    week1StartDate: '2026-03-02',
    isActive: true,
  );

  test('week agenda places school, tutoring, custom blocks and gradeLabel', () {
    final weekStart = DateTime(2026, 3, 2, 18);
    final weekEnd = DateTime(2026, 3, 2, 19);
    const tutoringClass = TutoringClass(
      id: 'c1',
      name: '小明',
      subject: '数学',
      gradeLevel: 'senior_1',
      customHourlyRate: null,
      institutionId: 'inst-a',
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
      startTime: '18:00',
      endTime: '19:00',
      effectiveFrom: '2026-03-02',
      effectiveTo: null,
      recurrence: TutoringRecurrence.weekly,
    );
    const institutions = [
      SalaryInstitution(
        id: 'inst-a',
        name: '机构甲',
        teacherName: '',
        isDefault: false,
        gradeRates: [
          InstitutionGradeRate(
            gradeLevel: 'senior_1',
            gradeLabel: '高一提高班',
            hourlyRate: 120,
            trialRate: 40,
            conversionRewardHours: 0,
            sortOrder: 1,
          ),
        ],
      ),
    ];

    final agenda = buildWeekAgenda(
      snapshot: WeekAgendaSnapshot(
        semester: semester,
        schoolEntries: const [],
        tutoringBlocks: [
          TimeBlock(
            id: 'sch1:2026-03-02',
            sourceEntityId: 'sch1',
            start: weekStart.toUtc().toIso8601String(),
            end: weekEnd.toUtc().toIso8601String(),
          ),
        ],
        classes: const [tutoringClass],
        schedules: const [schedule],
        weekSessions: const [],
        allSessions: const [],
        salaryRecords: const [],
        institutions: institutions,
        customTasks: const [],
      ),
      teachingWeek: 1,
    );

    expect(agenda.days.length, 7);
    final monday = agenda.days.first;
    expect(monday.blocks.length, 1);
    expect(monday.blocks.first.category, AgendaCategory.tutoring);
    expect(monday.blocks.first.meta?.gradeLabel, '高一提高班');
    expect(tutoringGradeLabel(monday.blocks.first), '高一提高班');
    expect(monday.blocks.first.meta?.gradeLabel, isNot('高一'));
  });

  test('no semester uses calendar week Mon–Sun with date range only', () {
    final agenda = buildWeekAgenda(
      snapshot: const WeekAgendaSnapshot(
        semester: null,
        schoolEntries: [],
        tutoringBlocks: [],
        classes: [],
        schedules: [],
        weekSessions: [],
        allSessions: [],
        salaryRecords: [],
        institutions: [],
        customTasks: [],
      ),
      anchor: DateTime(2026, 9, 3), // Wednesday
    );
    expect(agenda.days.length, 7);
    expect(agenda.days.first.date, '2026-08-31');
    expect(agenda.days.last.date, '2026-09-06');
    expect(agenda.teachingWeek, isNull);
    expect(agenda.weekIndex, isNull);
    expect(agenda.rangeLabel, '2026-08-31 — 2026-09-06');
    expect(agenda.alignmentWarning, isNull);
  });

  test('week index before semester uses floor weeks, not first teaching week', () {
    const fall = Semester(
      id: 'sem-fall',
      name: '2026第二学期',
      startDate: '2026-08-30',
      endDate: '2027-01-16',
      totalTeachingWeeks: 18,
      week1StartDate: '2026-08-31',
      isActive: true,
    );
    expect(computeWeekIndexFromDate(DateTime(2026, 8, 17), fall), -1);
    expect(computeWeekIndexFromDate(DateTime(2026, 8, 15), fall), -2);
    expect(computeWeekIndexFromDate(DateTime(2026, 8, 10), fall), -2);

    final prev = buildWeekAgenda(
      snapshot: const WeekAgendaSnapshot(
        semester: fall,
        schoolEntries: [],
        tutoringBlocks: [],
        classes: [],
        schedules: [],
        weekSessions: [],
        allSessions: [],
        salaryRecords: [],
        institutions: [],
        customTasks: [],
      ),
      teachingWeek: -2,
    );
    expect(prev.days.first.date, '2026-08-10');
    expect(prev.days.last.date, '2026-08-16');
    expect(prev.teachingWeek, isNull);
  });

  test('reloading from UTC weekStart stays on the same week', () {
    const fall = Semester(
      id: 'sem-fall',
      name: '2026第二学期',
      startDate: '2026-08-30',
      endDate: '2027-01-16',
      totalTeachingWeeks: 20,
      week1StartDate: '2026-08-31',
      isActive: true,
    );
    const snapshot = WeekAgendaSnapshot(
      semester: fall,
      schoolEntries: [],
      tutoringBlocks: [],
      classes: [],
      schedules: [],
      weekSessions: [],
      allSessions: [],
      salaryRecords: [],
      institutions: [],
      customTasks: [],
    );
    final first = buildWeekAgenda(
      snapshot: snapshot,
      anchor: DateTime(2026, 11, 19, 21),
    );
    final storedUtc = DateTime.parse(first.weekStart);
    final replay = buildWeekAgenda(snapshot: snapshot, anchor: storedUtc);
    expect(replay.days.first.date, first.days.first.date);
    expect(replay.weekIndex, first.weekIndex);

    final noSemester = buildWeekAgenda(
      snapshot: const WeekAgendaSnapshot(
        semester: null,
        schoolEntries: [],
        tutoringBlocks: [],
        classes: [],
        schedules: [],
        weekSessions: [],
        allSessions: [],
        salaryRecords: [],
        institutions: [],
        customTasks: [],
      ),
      anchor: DateTime(2026, 11, 19, 21),
    );
    final replayNatural = buildWeekAgenda(
      snapshot: const WeekAgendaSnapshot(
        semester: null,
        schoolEntries: [],
        tutoringBlocks: [],
        classes: [],
        schedules: [],
        weekSessions: [],
        allSessions: [],
        salaryRecords: [],
        institutions: [],
        customTasks: [],
      ),
      anchor: DateTime.parse(noSemester.weekStart),
    );
    expect(replayNatural.days.first.date, noSemester.days.first.date);
  });
}
