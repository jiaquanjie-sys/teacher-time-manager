import 'package:flutter_test/flutter_test.dart';

import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/models/custom_task.dart';
import 'package:teacher_time_manager/domain/models/semester.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/agenda_day_stats.dart';
import 'package:teacher_time_manager/domain/services/month_agenda_aggregator.dart';
import 'package:teacher_time_manager/domain/services/student_hour_bonus.dart';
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

  test('week index before semester uses floor weeks, not first teaching week',
      () {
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

  test('未完成课的预计薪资不因缺少机构而漏计，且不混入已赚', () {
    final pair = _session(
      id: 'pair',
      classId: 'pair-class',
      at: DateTime(2026, 12, 22, 14, 30),
      minutes: 180,
    );
    final qihang = _session(
      id: 'qihang',
      classId: 'qihang-class',
      at: DateTime(2026, 12, 22, 18, 30),
      minutes: 180,
    );
    final zero = _session(
      id: 'zero',
      classId: 'zero-class',
      at: DateTime(2026, 12, 22, 9, 0),
      minutes: 60,
    );
    final unpriced = _session(
      id: 'unpriced',
      classId: 'unpriced-class',
      at: DateTime(2026, 12, 22, 11, 0),
      minutes: 60,
    );
    final institutionLesson = _session(
      id: 'inst',
      classId: 'inst-class',
      at: DateTime(2026, 12, 23, 10, 0),
      minutes: 60,
    );
    final trial = _session(
      id: 'trial',
      classId: 'inst-class',
      at: DateTime(2026, 12, 23, 16, 0),
      minutes: 40,
      lessonType: LessonType.trial,
      trialKind: trialKindNewSign,
    );
    final completed = _session(
      id: 'done',
      classId: 'pair-class',
      at: DateTime(2026, 12, 21, 14, 30),
      minutes: 180,
      status: TutoringSessionStatus.completed,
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
            conversionRewardHours: 1,
            sortOrder: 1,
          ),
        ],
        studentHourBonusRule: StudentHourBonusRule(
          enabled: true,
          tiers: [StudentHourBonusTier(afterHours: 0, addPerHour: 10)],
        ),
      ),
    ];
    final classes = [
      _student(id: 'pair-class', name: '专升本一对一', customHourlyRate: 110),
      _student(
        id: 'qihang-class',
        name: '启航专升本',
        gradeLevel: '',
        customHourlyRate: 133.3333333333,
      ),
      _student(id: 'zero-class', name: '零时薪', customHourlyRate: 0),
      _student(id: 'unpriced-class', name: '未定价', gradeLevel: ''),
      _student(
        id: 'inst-class',
        name: '机构生',
        institutionId: 'inst-a',
      ),
    ];
    final sessions = [
      pair,
      qihang,
      zero,
      unpriced,
      institutionLesson,
      trial,
      completed,
    ];
    final task = CustomTask(
      id: 'task-1',
      typeLabel: '事务',
      title: '未完成有薪任务',
      color: '#2563EB',
      scheduledAt: DateTime(2026, 12, 22, 8, 0).toUtc().toIso8601String(),
      durationMinutes: 30,
      status: CustomTaskStatus.planned,
      notes: '',
      salaryAmount: 45,
    );
    final week = buildWeekAgenda(
      snapshot: WeekAgendaSnapshot(
        semester: null,
        schoolEntries: const [],
        tutoringBlocks: const [],
        classes: classes,
        schedules: const [],
        weekSessions: sessions,
        allSessions: sessions,
        salaryRecords: const [
          SalaryRecord(
            id: 'rec-done',
            sessionId: 'done',
            calculatedAmount: 330,
            adjustedAmount: 300,
            isSettled: false,
          ),
        ],
        institutions: institutions,
        customTasks: [task],
      ),
      anchor: DateTime(2026, 12, 22),
    );
    final month = buildMonthAgenda(
      snapshot: MonthAgendaSnapshot(
        tutoringBlocks: const [],
        classes: classes,
        schedules: const [],
        sessions: sessions,
        allSessions: sessions,
        institutions: institutions,
        salaryRecords: const [
          SalaryRecord(
            id: 'rec-done',
            sessionId: 'done',
            calculatedAmount: 330,
            adjustedAmount: 300,
            isSettled: false,
          ),
        ],
        customTasks: [task],
      ),
      yearMonth: '2026-12',
      todayDateOnly: '2026-12-22',
    );

    AgendaBlock weekBlock(String id) => week.days
        .expand((day) => day.blocks)
        .singleWhere((block) => block.meta?.sessionId == id);
    AgendaBlock monthBlock(String id) => month.days
        .expand((day) => day.blocks)
        .singleWhere((block) => block.meta?.sessionId == id);

    expect(weekBlock('pair').meta?.salaryAmount, 330);
    expect(weekBlock('qihang').meta?.salaryAmount, 400);
    expect(weekBlock('zero').meta?.salaryAmount, 0);
    expect(weekBlock('unpriced').meta?.salaryAmount, isNull);
    expect(weekBlock('inst').meta?.salaryAmount, 130);
    expect(weekBlock('trial').meta?.salaryAmount, 40);
    expect(weekBlock('done').meta?.salaryAmount, 300);

    expect(monthBlock('pair').meta?.salaryAmount, 330);
    expect(monthBlock('qihang').meta?.salaryAmount, 400);
    expect(monthBlock('zero').meta?.salaryAmount, 0);
    expect(monthBlock('unpriced').meta?.salaryAmount, isNull);
    expect(monthBlock('inst').meta?.salaryAmount, 130);
    expect(monthBlock('trial').meta?.salaryAmount, 40);
    expect(monthBlock('done').meta?.salaryAmount, 300);

    expect(blockSalaryLabel(weekBlock('pair')), '¥330.00');
    expect(blockSalaryLabel(weekBlock('qihang')), '¥400.00');
    expect(blockSalaryLabel(weekBlock('zero')), '¥0.00');
    expect(blockSalaryLabel(weekBlock('unpriced')), '待核算');
    expect(blockSalaryLabel(weekBlock('done')), '¥300.00');

    final taskBlock = week.days
        .expand((day) => day.blocks)
        .singleWhere((block) => block.id == 'custom:task-1');
    expect(taskBlock.meta?.completionStatus, 'pending');
    expect(taskBlock.meta?.salaryAmount, 45);
    expect(blockSalaryLabel(taskBlock), '¥45.00');

    final tuesday = week.days.singleWhere((day) => day.date == '2026-12-22');
    final tuesdayStats = summarizeTutoringDayBlocks(tuesday.blocks);
    expect(tuesdayStats.earnedSalary, 0);
    expect(tuesdayStats.projectedSalary, 330 + 400 + 0 + 45);
    expect(tuesdayStats.unknownSalaryCount, 1);
    expect(
        formatTutoringDayStatsLines(tuesday.blocks)!.money, contains('待核算1'));
    expect(formatTutoringDayStatsLines(tuesday.blocks)!.money,
        isNot(contains('¥0/¥0')));

    final monday = week.days.singleWhere((day) => day.date == '2026-12-21');
    final mondayStats = summarizeTutoringDayBlocks(monday.blocks);
    expect(mondayStats.earnedSalary, 300);
    expect(mondayStats.projectedSalary, 300);

    final monthTuesday =
        month.days.singleWhere((day) => day.date == '2026-12-22');
    expect(
      summarizeTutoringDayBlocks(monthTuesday.blocks).projectedSalary,
      tuesdayStats.projectedSalary,
    );
    expect(summarizeTutoringDayBlocks(monthTuesday.blocks).earnedSalary, 0);
  });

  test('排课块在仅有自定义时薪时也能预计，已完成课用调整后的薪资记录', () {
    final start = DateTime(2026, 12, 22, 14, 30);
    final end = start.add(const Duration(minutes: 180));
    const schedule = TutoringSchedule(
      id: 'sch-custom',
      classId: 'bare-class',
      dayOfWeek: 2,
      startTime: '14:30',
      endTime: '17:30',
      effectiveFrom: '2026-12-22',
      effectiveTo: '2026-12-22',
      recurrence: TutoringRecurrence.once,
    );
    final agenda = buildWeekAgenda(
      snapshot: WeekAgendaSnapshot(
        semester: null,
        schoolEntries: const [],
        tutoringBlocks: [
          TimeBlock(
            id: 'sch-custom:2026-12-22',
            sourceEntityId: 'sch-custom',
            start: start.toUtc().toIso8601String(),
            end: end.toUtc().toIso8601String(),
          ),
        ],
        classes: [
          _student(
            id: 'bare-class',
            name: '无年级自定义',
            gradeLevel: '',
            customHourlyRate: 110,
          ),
        ],
        schedules: const [schedule],
        weekSessions: const [],
        allSessions: const [],
        salaryRecords: const [],
        institutions: const [],
        customTasks: const [],
      ),
      anchor: DateTime(2026, 12, 22),
    );
    final block = agenda.days
        .expand((day) => day.blocks)
        .singleWhere((item) => item.category == AgendaCategory.tutoring);
    expect(block.meta?.salaryAmount, 330);
    expect(block.meta?.completionStatus, 'pending');
    expect(blockSalaryLabel(block), '¥330.00');
  });

  test('未完成课的手动金额优先于时薪估算，且不计入已赚', () {
    final at = DateTime(2026, 12, 22, 14, 30);
    final session = _session(
      id: 'pair',
      classId: 'pair-class',
      at: at,
      minutes: 180,
    );
    final agenda = buildWeekAgenda(
      snapshot: WeekAgendaSnapshot(
        semester: null,
        schoolEntries: const [],
        tutoringBlocks: const [],
        classes: [
          _student(
            id: 'pair-class',
            name: '专升本一对一',
            customHourlyRate: 110,
          ),
        ],
        schedules: const [],
        weekSessions: [session],
        allSessions: [session],
        salaryRecords: const [
          SalaryRecord(
            id: 'manual',
            sessionId: 'pair',
            calculatedAmount: 280,
            adjustedAmount: 280,
            isSettled: false,
          ),
        ],
        institutions: const [],
        customTasks: const [],
      ),
      anchor: DateTime(2026, 12, 22),
    );
    final month = buildMonthAgenda(
      snapshot: MonthAgendaSnapshot(
        tutoringBlocks: const [],
        classes: [
          _student(
            id: 'pair-class',
            name: '专升本一对一',
            customHourlyRate: 110,
          ),
        ],
        schedules: const [],
        sessions: [session],
        allSessions: [session],
        institutions: const [],
        salaryRecords: const [
          SalaryRecord(
            id: 'manual',
            sessionId: 'pair',
            calculatedAmount: 280,
            adjustedAmount: 280,
            isSettled: false,
          ),
        ],
        customTasks: const [],
      ),
      yearMonth: '2026-12',
      todayDateOnly: '2026-12-22',
    );
    final weekBlock = agenda.days
        .expand((day) => day.blocks)
        .singleWhere((block) => block.meta?.sessionId == 'pair');
    final monthBlock = month.days
        .expand((day) => day.blocks)
        .singleWhere((block) => block.meta?.sessionId == 'pair');
    expect(weekBlock.meta?.salaryAmount, 280);
    expect(monthBlock.meta?.salaryAmount, 280);
    expect(weekBlock.meta?.completionStatus, 'pending');
    expect(blockSalaryLabel(weekBlock), '¥280.00');
    final stats = summarizeTutoringDayBlocks(
      agenda.days.singleWhere((day) => day.date == '2026-12-22').blocks,
    );
    expect(stats.earnedSalary, 0);
    expect(stats.projectedSalary, 280);
  });
}

TutoringClass _student({
  required String id,
  required String name,
  String gradeLevel = 'senior_1',
  double? customHourlyRate,
  String? institutionId,
}) {
  return TutoringClass(
    id: id,
    name: name,
    subject: '',
    gradeLevel: gradeLevel,
    customHourlyRate: customHourlyRate,
    institutionId: institutionId,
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

TutoringSession _session({
  required String id,
  required String classId,
  required DateTime at,
  required int minutes,
  TutoringSessionStatus status = TutoringSessionStatus.scheduled,
  LessonType lessonType = LessonType.regular,
  String? trialKind,
}) {
  return TutoringSession(
    id: id,
    classId: classId,
    scheduledAt: at.toUtc().toIso8601String(),
    actualStart: null,
    actualEnd: null,
    status: status,
    durationMinutes: minutes,
    lessonType: lessonType,
    occurrenceKey: null,
    notes: '',
    linkedScheduleId: null,
    completionSnapshot: null,
    trialKind: trialKind,
  );
}
