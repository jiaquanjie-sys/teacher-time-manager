import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:teacher_time_manager/domain/models/semester.dart';
import 'package:teacher_time_manager/domain/models/stats_center.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';
import 'package:teacher_time_manager/domain/services/stats_center_period.dart';
import 'package:teacher_time_manager/domain/services/stats_center_service.dart';
import 'package:teacher_time_manager/domain/services/trial_helpers.dart';
import 'package:teacher_time_manager/modules/stats/ui/stats_charts.dart';
import 'package:teacher_time_manager/modules/stats/ui/stats_dashboard.dart';

void main() {
  const service = StatsCenterService();
  final now = DateTime(2026, 11, 15, 12);

  test('month bounds are calendar month and all has no next period', () {
    final month = statsCenterBounds(
      kind: StatsCenterPeriodKind.month,
      anchor: now,
    );
    expect(month.start, DateTime(2026, 11, 1));
    expect(month.end, DateTime(2026, 12, 1));
    expect(
      nextStatsCenterBounds(month)!.start,
      DateTime(2026, 12, 1),
    );
    expect(
      previousStatsCenterBounds(month)!.start,
      DateTime(2026, 10, 1),
    );
    final all = statsCenterBounds(kind: StatsCenterPeriodKind.all, anchor: now);
    expect(nextStatsCenterBounds(all), isNull);
    expect(previousStatsCenterBounds(all), isNull);
    expect(all.end, DateTime(2026, 11, 16));
  });

  test('teaching week is used when the semester covers the anchor', () {
    const semester = Semester(
      id: 'sem',
      name: '秋',
      startDate: '2026-03-02',
      endDate: '2026-07-05',
      totalTeachingWeeks: 18,
      week1StartDate: '2026-03-02',
      isActive: true,
    );
    final week = statsCenterBounds(
      kind: StatsCenterPeriodKind.week,
      anchor: DateTime(2026, 3, 4, 12),
      semester: semester,
    );
    expect(week.start, DateTime(2026, 3, 2));
    expect(week.end, DateTime(2026, 3, 9));
  });

  test('completed salary follows records and ignores the next scheduled lesson',
      () {
    final source = _source(
      now: now,
      sessions: [
        _session(
          id: 'done',
          at: DateTime(2026, 11, 7, 12),
          status: TutoringSessionStatus.completed,
          minutes: 60,
        ),
        _session(
          id: 'later',
          at: DateTime(2026, 12, 3, 12),
          status: TutoringSessionStatus.scheduled,
          minutes: 60,
        ),
      ],
      records: [
        const SalaryRecord(
          id: 'r1',
          sessionId: 'done',
          calculatedAmount: 100,
          adjustedAmount: 80,
          isSettled: false,
        ),
      ],
    );
    final bundle =
        service.build(source: source, kind: StatsCenterPeriodKind.month);
    expect(bundle.current.sessionsCount, 1);
    expect(bundle.current.adjusted, 80);
    expect(bundle.current.calculated, 100);
    expect(bundle.current.unsettled, 80);
    expect(bundle.current.countedHours, 1);
    expect(bundle.forecast.sessions, 1);
    expect(bundle.forecast.estimatedSalary, 90);
    expect(bundle.current.sessions.map((line) => line.id),
        isNot(contains('later')));
  });

  test('dropping a scheduled lesson changes the forecast and not the actuals',
      () {
    final kept = service.build(
      source: _source(
        now: now,
        sessions: [
          _session(
            id: 'done',
            at: DateTime(2026, 11, 7, 12),
            status: TutoringSessionStatus.completed,
            minutes: 60,
          ),
          _session(
            id: 'later',
            at: DateTime(2026, 12, 3, 12),
            status: TutoringSessionStatus.scheduled,
            minutes: 90,
          ),
        ],
      ),
      kind: StatsCenterPeriodKind.month,
    );
    final dropped = service.build(
      source: _source(
        now: now,
        sessions: [
          _session(
            id: 'done',
            at: DateTime(2026, 11, 7, 12),
            status: TutoringSessionStatus.completed,
            minutes: 60,
          ),
        ],
      ),
      kind: StatsCenterPeriodKind.month,
    );
    expect(kept.current.sessionsCount, dropped.current.sessionsCount);
    expect(kept.forecast.sessions, 1);
    expect(dropped.forecast.none, isTrue);
    expect(dropped.forecast.estimatedSalary, isNull);
  });

  test('missing institution stays separate from the default institution', () {
    final bundle = service.build(
      source: _source(
        now: now,
        classes: [
          _class(id: 'c1', name: '小明', institutionId: null),
          _class(id: 'c2', name: '小红', institutionId: 'inst-default'),
        ],
        sessions: [
          _session(
            id: 'a',
            classId: 'c1',
            at: DateTime(2026, 11, 3, 12),
            status: TutoringSessionStatus.completed,
          ),
          _session(
            id: 'b',
            classId: 'c2',
            at: DateTime(2026, 11, 4, 12),
            status: TutoringSessionStatus.completed,
          ),
        ],
      ),
      kind: StatsCenterPeriodKind.month,
    );
    final ids = bundle.current.institutions.map((row) => row.id).toSet();
    expect(ids, {unassignedInstitutionId, 'inst-default'});
    expect(
      bundle.current.institutions
          .firstWhere((row) => row.id == unassignedInstitutionId)
          .name,
      unassignedInstitutionName,
    );
    expect(bundle.current.studentCount, 2);
  });

  test('session institution overrides the class institution', () {
    final bundle = service.build(
      source: _source(
        now: now,
        sessionInstitutionIds: const {'s1': 'inst-b'},
        sessions: [
          _session(
            id: 's1',
            at: DateTime(2026, 11, 3, 12),
            status: TutoringSessionStatus.completed,
          ),
        ],
      ),
      kind: StatsCenterPeriodKind.month,
    );
    expect(bundle.current.institutions.single.id, 'inst-b');
  });

  test('conversion rate is null when nobody trialed', () {
    final bundle = service.build(
      source: _source(
        now: now,
        sessions: [
          _session(
            id: 's1',
            at: DateTime(2026, 11, 3, 12),
            status: TutoringSessionStatus.completed,
          ),
        ],
      ),
      kind: StatsCenterPeriodKind.month,
    );
    expect(bundle.current.conversion.trialPeople, 0);
    expect(bundle.current.conversion.rate, isNull);
  });

  test('conversion rate uses distinct trial people', () {
    final bundle = service.build(
      source: _source(
        now: now,
        classes: [
          _class(id: 'pool', name: '试听课·高一', institutionId: 'inst-a'),
          _class(id: 'c-new', name: '小周', institutionId: 'inst-a'),
        ],
        sessions: [
          _session(
            id: 't1',
            classId: 'pool',
            at: DateTime(2026, 11, 2, 12),
            status: TutoringSessionStatus.completed,
            lessonType: LessonType.trial,
            notes: '小王',
          ),
          _session(
            id: 't2',
            classId: 'pool',
            at: DateTime(2026, 11, 3, 12),
            status: TutoringSessionStatus.completed,
            lessonType: LessonType.trial,
            notes: appendTrialConversionMarker('小周', 'c-new'),
          ),
        ],
      ),
      kind: StatsCenterPeriodKind.month,
    );
    expect(bundle.current.conversion.trialPeople, 2);
    expect(bundle.current.conversion.convertedPeople, 1);
    expect(bundle.current.conversion.rate, 0.5);
  });

  test('no-show keeps the session but not the hours', () {
    final bundle = service.build(
      source: _source(
        now: now,
        sessions: [
          _session(
            id: 's1',
            at: DateTime(2026, 11, 3, 18),
            status: TutoringSessionStatus.completed,
            minutes: 60,
            snapshot: '{"attendance":"no_show"}',
          ),
        ],
      ),
      kind: StatsCenterPeriodKind.month,
    );
    expect(bundle.current.sessionsCount, 1);
    expect(bundle.current.countedHours, 0);
    expect(bundle.current.durationMinutes, 0);
    expect(bundle.current.time.busiestLabel, isNull);
  });

  test('trial minutes count as half a lesson hour', () {
    final bundle = service.build(
      source: _source(
        now: now,
        sessions: [
          _session(
            id: 't1',
            at: DateTime(2026, 11, 3, 12),
            status: TutoringSessionStatus.completed,
            minutes: 60,
            lessonType: LessonType.trial,
            notes: '小王',
          ),
        ],
      ),
      kind: StatsCenterPeriodKind.month,
    );
    expect(bundle.current.countedHours, 0.5);
    expect(bundle.current.durationMinutes, 60);
  });

  test('rules-priced future lessons are not replaced with zero', () {
    final bundle = service.build(
      source: _source(
        now: now,
        rulesClassIds: const {'c1'},
        sessions: [
          _session(
            id: 'later',
            at: DateTime(2026, 12, 3, 12),
            status: TutoringSessionStatus.scheduled,
            minutes: 60,
          ),
        ],
      ),
      kind: StatsCenterPeriodKind.month,
    );
    expect(bundle.forecast.sessions, 1);
    expect(bundle.forecast.estimatedSalary, isNull);
    expect(bundle.forecast.unpricedSessions, 1);
    expect(bundle.forecast.countedHours, 1);
  });

  test('the same student is counted once', () {
    final bundle = service.build(
      source: _source(
        now: now,
        sessions: [
          _session(
            id: 'a',
            at: DateTime(2026, 11, 2, 12),
            status: TutoringSessionStatus.completed,
          ),
          _session(
            id: 'b',
            at: DateTime(2026, 11, 9, 12),
            status: TutoringSessionStatus.completed,
          ),
        ],
      ),
      kind: StatsCenterPeriodKind.month,
    );
    expect(bundle.current.sessionsCount, 2);
    expect(bundle.current.studentCount, 1);
  });

  test('a weekly template in the next month is a forecast until it is skipped',
      () {
    final schedule = TutoringSchedule(
      id: 'sch',
      classId: 'c1',
      dayOfWeek: 1,
      startTime: '18:00',
      endTime: '19:00',
      effectiveFrom: '2026-11-01',
      effectiveTo: null,
      recurrence: TutoringRecurrence.weekly,
    );
    final booked = service.build(
      source: _source(now: now, schedules: [schedule]),
      kind: StatsCenterPeriodKind.month,
    );
    expect(booked.forecast.sessions, greaterThan(0));
    final skipped = service.build(
      source: _source(
        now: now,
        schedules: [schedule],
        sessions: [
          for (var day = 1; day <= 31; day++)
            if (DateTime(2026, 12, day).weekday == DateTime.monday)
              _session(
                id: 'skip-$day',
                at: DateTime(2026, 12, day, 18),
                status: TutoringSessionStatus.cancelled,
                notes: '单次取消',
                occurrenceKey: buildOccurrenceKey(
                  'sch',
                  '2026-12-${day.toString().padLeft(2, '0')}',
                ),
                linkedScheduleId: 'sch',
              ),
        ],
      ),
      kind: StatsCenterPeriodKind.month,
    );
    expect(skipped.forecast.none, isTrue);
    expect(skipped.current.sessionsCount, 0);
  });

  testWidgets('dimension switch stays on the page and a metric opens detail',
      (tester) async {
    final bundle = service.build(
      source: _source(
        now: now,
        sessions: [
          _session(
            id: 'done',
            at: DateTime(2026, 11, 7, 12),
            status: TutoringSessionStatus.completed,
          ),
        ],
        records: const [
          SalaryRecord(
            id: 'r1',
            sessionId: 'done',
            calculatedAmount: 90,
            adjustedAmount: 90,
            isSettled: true,
          ),
        ],
      ),
      kind: StatsCenterPeriodKind.month,
    );
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.binding.setSurfaceSize(const Size(1200, 2200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    StatsDetailTarget? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatsDashboard(
            bundle: bundle,
            dimension: StatsCenterDimension.overview,
            period: StatsCenterPeriodKind.month,
            onDimension: (_) {},
            onPeriod: (_) {},
            onOpen: (target) => opened = target,
            onExport: () {},
            footer: const SizedBox.shrink(),
            scrollController: scroll,
          ),
        ),
      ),
    );
    await tester.tap(find.text('机构统计'));
    await tester.pump();
    expect(opened, isNull);
    expect(find.text('机构统计'), findsOneWidget);
    await tester.tap(find.text('实际金额').first);
    await tester.pump();
    expect(opened?.kind, StatsDetailKind.metric);
    expect(opened?.series, StatsCenterSeries.income);
    expect(find.byType(StatsTrendChart), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

StatsCenterSource _source({
  required DateTime now,
  List<TutoringClass>? classes,
  List<TutoringSession>? sessions,
  List<SalaryRecord>? records,
  List<TutoringSchedule>? schedules,
  Map<String, String> sessionInstitutionIds = const {},
  Set<String> rulesClassIds = const {},
}) {
  return StatsCenterSource(
    classes: classes ?? [_class()],
    institutions: [
      _institution('inst-a', '机构甲'),
      _institution('inst-b', '机构乙'),
      _institution('inst-default', '文小星'),
    ],
    sessions: sessions ?? const [],
    records: records ?? const [],
    schedules: schedules ?? const [],
    sessionInstitutionIds: sessionInstitutionIds,
    now: now,
    rulesClassIds: rulesClassIds,
  );
}

TutoringClass _class({
  String id = 'c1',
  String name = '小明',
  String? institutionId = 'inst-a',
}) {
  return TutoringClass(
    id: id,
    name: name,
    subject: '数学',
    gradeLevel: 'senior_1',
    customHourlyRate: null,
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

SalaryInstitution _institution(String id, String name) {
  return SalaryInstitution(
    id: id,
    name: name,
    teacherName: '',
    isDefault: id == 'inst-default',
    gradeRates: const [
      InstitutionGradeRate(
        gradeLevel: 'senior_1',
        gradeLabel: '高一',
        hourlyRate: 90,
        trialRate: 30,
        conversionRewardHours: 0,
        sortOrder: 1,
      ),
    ],
  );
}

TutoringSession _session({
  required String id,
  required DateTime at,
  required TutoringSessionStatus status,
  String classId = 'c1',
  int minutes = 60,
  LessonType lessonType = LessonType.regular,
  String notes = '',
  String? snapshot,
  String? occurrenceKey,
  String? linkedScheduleId,
}) {
  return TutoringSession(
    id: id,
    classId: classId,
    scheduledAt: at.toUtc().toIso8601String(),
    actualStart: status == TutoringSessionStatus.completed
        ? at.toUtc().toIso8601String()
        : null,
    actualEnd: null,
    status: status,
    durationMinutes: minutes,
    lessonType: lessonType,
    occurrenceKey: occurrenceKey,
    notes: notes,
    linkedScheduleId: linkedScheduleId,
    completionSnapshot: snapshot,
  );
}
