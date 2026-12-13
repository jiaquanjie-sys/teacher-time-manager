import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/period_timetable.dart';
import 'package:teacher_time_manager/mobile/mobile_calendar.dart';
import 'package:teacher_time_manager/mobile/mobile_event.dart';
import 'package:teacher_time_manager/mobile/mobile_widget.dart';

void main() {
  final monday = DateTime(2026, 11, 16);
  final week = CalendarQuery(
      rangeStart: monday,
      rangeEnd: DateTime(2026, 11, 22),
      startMinute: 8 * 60,
      endMinute: 22 * 60,
      filter: CourseFilter.all,
      scope: PayScope.week);

  MobileEvent course({
    required String id,
    required MobileKind kind,
    required DateTime start,
    required DateTime end,
    String title = '课程',
    String className = '机电 2401 班',
    String location = '博学楼 A302',
    int? payFen,
    PayTrust trust = PayTrust.lesson,
    String sourceId = '',
    bool settled = false,
  }) =>
      MobileEvent(
          id: id,
          title: title,
          start: start,
          end: end,
          category: kind == MobileKind.school
              ? '学校课程'
              : kind == MobileKind.tutoring
                  ? '课外辅导'
                  : '备课',
          kindName: kind.name,
          location: location,
          className: className,
          shortTitle: title,
          sourceId: sourceId,
          payFen: trust == PayTrust.lesson ? payFen : null,
          payTrustName: trust.name,
          settled: settled);

  test('week board keeps seven columns and a weekend tutoring lesson', () {
    final events = [
      course(
          id: 'school:1',
          kind: MobileKind.school,
          title: '高等数学',
          start: DateTime(2026, 11, 16, 8),
          end: DateTime(2026, 11, 16, 9, 40),
          payFen: 80000),
      course(
          id: 'tutoring:sat',
          kind: MobileKind.tutoring,
          title: '数学辅导',
          className: '高二提高班',
          location: '启航校区 203',
          start: DateTime(2026, 11, 21, 10),
          end: DateTime(2026, 11, 21, 11, 40),
          payFen: 114000),
    ];
    final board = buildWeekBoard(events: events, weekMonday: monday, query: week);
    expect(board.days, hasLength(7));
    expect(board.days.first.date, monday);
    expect(board.days.last.date.weekday, DateTime.sunday);
    expect(board.days[5].weekend, isTrue);
    expect(board.days[5].blocks.single.event.title, '数学辅导');
    expect(board.days[6].blocks, isEmpty);
    expect(board.days[6].inRange, isTrue);
  });

  test('filters use the stable kind and ignore the title', () {
    final personal = course(
        id: 'custom:prep',
        kind: MobileKind.other,
        title: '辅导课备课',
        start: DateTime(2026, 11, 17, 15),
        end: DateTime(2026, 11, 17, 16),
        trust: PayTrust.none);
    final school = course(
        id: 'school:math',
        kind: MobileKind.school,
        title: '应用数学',
        start: DateTime(2026, 11, 17, 10),
        end: DateTime(2026, 11, 17, 11, 40),
        payFen: 16000);
    final tutor = course(
        id: 'tutoring:one',
        kind: MobileKind.tutoring,
        title: '一对一',
        className: '陈同学',
        start: DateTime(2026, 11, 17, 15),
        end: DateTime(2026, 11, 17, 16, 40),
        payFen: 30000);
    final events = [personal, school, tutor];
    final schoolQuery = CalendarQuery(
        rangeStart: week.rangeStart,
        rangeEnd: week.rangeEnd,
        startMinute: week.startMinute,
        endMinute: week.endMinute,
        filter: CourseFilter.school,
        scope: PayScope.week);
    final tutorQuery = CalendarQuery(
        rangeStart: week.rangeStart,
        rangeEnd: week.rangeEnd,
        startMinute: week.startMinute,
        endMinute: week.endMinute,
        filter: CourseFilter.tutoring,
        scope: PayScope.week);
    expect(
        buildWeekBoard(events: events, weekMonday: monday, query: schoolQuery)
            .days[1]
            .blocks
            .map((block) => block.event.id),
        ['school:math']);
    expect(
        buildWeekBoard(events: events, weekMonday: monday, query: tutorQuery)
            .days[1]
            .blocks
            .map((block) => block.event.id),
        ['tutoring:one']);
    expect(rollup(events, schoolQuery).courseCount, 1);
    expect(rollup(events, tutorQuery).knownFen, 30000);
    expect(rollup(events, week).courseCount, 2);
  });

  test('places a lesson by its real clock time inside the visible window', () {
    final event = course(
        id: 'school:time',
        kind: MobileKind.school,
        start: DateTime(2026, 11, 16, 10),
        end: DateTime(2026, 11, 16, 11, 40),
        payFen: 80000);
    final block = buildWeekBoard(events: [event], weekMonday: monday, query: week)
        .days
        .first
        .blocks
        .single;
    expect(block.top, closeTo(120 / 840, 0.0001));
    expect(block.height, closeTo(100 / 840, 0.0001));
  });

  test('overlapping lessons share lanes and a third becomes overflow', () {
    MobileEvent at(String id, int hour) => course(
        id: id,
        kind: MobileKind.school,
        start: DateTime(2026, 11, 16, hour),
        end: DateTime(2026, 11, 16, hour + 1),
        payFen: 100);
    final column = buildWeekBoard(
            events: [at('a', 10), at('b', 10), at('c', 10)],
            weekMonday: monday,
            query: week)
        .days
        .first;
    expect(column.blocks, hasLength(2));
    expect(column.blocks.map((block) => block.lane), [0, 1]);
    expect(column.overflow, 1);
  });

  test('an overnight lesson is sliced by day and paid once', () {
    final event = course(
        id: 'tutoring:night',
        kind: MobileKind.tutoring,
        sourceId: 'occurrence:night',
        start: DateTime(2026, 11, 22, 23),
        end: DateTime(2026, 11, 23, 1),
        payFen: 50000);
    final full = CalendarQuery(
        rangeStart: monday,
        rangeEnd: DateTime(2026, 11, 23),
        startMinute: 0,
        endMinute: 24 * 60,
        filter: CourseFilter.all,
        scope: PayScope.custom);
    final board = buildWeekBoard(events: [event], weekMonday: monday, query: full);
    expect(board.days[6].blocks.single.continuation, isFalse);
    final nextWeek = buildWeekBoard(
        events: [event],
        weekMonday: DateTime(2026, 11, 23),
        query: CalendarQuery(
            rangeStart: DateTime(2026, 11, 23),
            rangeEnd: DateTime(2026, 11, 29),
            startMinute: 0,
            endMinute: 24 * 60,
            filter: CourseFilter.all,
            scope: PayScope.week));
    expect(nextWeek.days.first.blocks.single.continuation, isTrue);
    expect(rollup([event, event], full).courseCount, 1);
    expect(rollup([event, event], full).knownFen, 50000);
    final mondayOnly = CalendarQuery(
        rangeStart: DateTime(2026, 11, 23),
        rangeEnd: DateTime(2026, 11, 23),
        startMinute: 0,
        endMinute: 24 * 60,
        filter: CourseFilter.all,
        scope: PayScope.day);
    expect(rollup([event], mondayOnly).courseCount, 0);
  });

  test('old cache without pay fields stays unpaid instead of zero', () {
    final cached = MobileEvent.fromJson({
      'id': 'tutoring:legacy:1',
      'title': '标题里写着学校课',
      'start': '2026-11-16T02:00:00.000Z',
      'end': '2026-11-16T03:00:00.000Z',
      'category': '课外辅导',
    });
    expect(cached.kind, MobileKind.tutoring);
    expect(cached.payFen, isNull);
    expect(cached.payTrust, PayTrust.missing);
    final personal = MobileEvent.fromJson({
      'id': 'custom:1:1',
      'title': '辅导课',
      'start': '2026-11-16T02:00:00.000Z',
      'end': '2026-11-16T03:00:00.000Z',
      'category': '备课',
    });
    expect(personal.kind, MobileKind.other);
    expect(personal.payTrust, PayTrust.none);
  });

  test('school and tutoring fixtures sum without treating unknown as zero', () {
    final school = course(
        id: 'school:sum',
        kind: MobileKind.school,
        start: DateTime(2026, 11, 16, 8),
        end: DateTime(2026, 11, 16, 9, 40),
        payFen: 80000);
    final tutor = course(
        id: 'tutoring:sum',
        kind: MobileKind.tutoring,
        start: DateTime(2026, 11, 21, 10),
        end: DateTime(2026, 11, 21, 11, 40),
        payFen: 114000);
    final all = rollup([school, tutor], week);
    expect(all.knownFen, 194000);
    expect(all.amountText(hide: false), '¥1,940');
    expect(all.schoolCount, 1);
    expect(all.tutoringCount, 1);
    final unknown = course(
        id: 'school:unknown',
        kind: MobileKind.school,
        start: DateTime(2026, 11, 17, 8),
        end: DateTime(2026, 11, 17, 9),
        trust: PayTrust.missing);
    final partial = rollup([tutor, unknown], week);
    expect(partial.amountText(hide: false), '已核算 ¥1,140 · 1 次待核算');
    expect(partial.amountText(hide: true), '已隐藏');
    expect(partial.amountText(hide: true), isNot(contains('1,140')));
    final none = rollup(const [], week);
    expect(none.amountText(hide: false), '¥0');
    final pendingOnly = rollup([unknown], week);
    expect(pendingOnly.amountText(hide: false), '待核算');
    expect(pendingOnly.amountText(hide: false), isNot(contains('¥0')));
  });

  test('a clipped hour still pays the whole lesson once', () {
    final event = course(
        id: 'school:clip',
        kind: MobileKind.school,
        start: DateTime(2026, 11, 16, 10),
        end: DateTime(2026, 11, 16, 12),
        payFen: 80000);
    final afternoon = CalendarQuery(
        rangeStart: monday,
        rangeEnd: DateTime(2026, 11, 22),
        startMinute: 11 * 60,
        endMinute: 18 * 60,
        filter: CourseFilter.school,
        scope: PayScope.week);
    final pay = rollup([event], afternoon);
    expect(pay.knownFen, 80000);
    expect(pay.partialWindow, isTrue);
    expect(pay.courseCount, 1);
    final hidden = CalendarQuery(
        rangeStart: monday,
        rangeEnd: DateTime(2026, 11, 22),
        startMinute: 13 * 60,
        endMinute: 18 * 60,
        filter: CourseFilter.all,
        scope: PayScope.week);
    expect(rollup([event], hidden).courseCount, 0);
  });

  test('switching the range changes the same lessons and the headline', () {
    final mondayLesson = course(
        id: 'school:mon',
        kind: MobileKind.school,
        start: DateTime(2026, 11, 16, 8),
        end: DateTime(2026, 11, 16, 9),
        payFen: 80000);
    final saturday = course(
        id: 'tutoring:sat',
        kind: MobileKind.tutoring,
        start: DateTime(2026, 11, 21, 10),
        end: DateTime(2026, 11, 21, 11),
        payFen: 114000);
    final day = CalendarQuery(
        rangeStart: DateTime(2026, 11, 16),
        rangeEnd: DateTime(2026, 11, 16),
        startMinute: 8 * 60,
        endMinute: 22 * 60,
        filter: CourseFilter.all,
        scope: PayScope.day);
    expect(rollup([mondayLesson, saturday], day).knownFen, 80000);
    expect(rollup([mondayLesson, saturday], day).headline, '当日预计课酬');
    expect(rollup([mondayLesson, saturday], week).knownFen, 194000);
    final outside = CalendarQuery(
        rangeStart: DateTime(2026, 11, 17),
        rangeEnd: DateTime(2026, 11, 19),
        startMinute: 0,
        endMinute: 24 * 60,
        filter: CourseFilter.all,
        scope: PayScope.custom);
    final board = buildWeekBoard(
        events: [mondayLesson], weekMonday: monday, query: outside);
    expect(board.days, hasLength(7));
    expect(board.days.first.inRange, isFalse);
    expect(board.days.first.blocks, isNotEmpty);
    expect(rollup([mondayLesson], outside).courseCount, 0);
  });

  test('period rules stay out of the lesson total', () {
    final event = course(
        id: 'tutoring:ladder',
        kind: MobileKind.tutoring,
        start: DateTime(2026, 11, 16, 10),
        end: DateTime(2026, 11, 16, 11),
        trust: PayTrust.period);
    final pay = rollup([event], week);
    expect(pay.knownFen, isNull);
    expect(pay.pendingCount, 1);
    expect(pay.periodAdjustment, isTrue);
    expect(pay.amountText(hide: false), '待核算');
  });

  test('an uncached range is not reported as an empty paid week', () {
    expect(
        rangeIsKnown(week, const CacheSpan(), const []),
        isFalse);
    expect(
        rangeIsKnown(
            week,
            CacheSpan(start: monday, end: DateTime(2026, 11, 22), synced: true),
            const []),
        isTrue);
    expect(emptyCopy(CourseFilter.tutoring, day: false), '本周没有辅导课');
  });

  test('school blocks do not invent pay or a period, and class is kept', () {
    final block = AgendaBlock(
        id: 'school:1',
        title: '高等数学（不要从标题猜班）',
        start: DateTime(2026, 11, 16, 8).toUtc().toIso8601String(),
        end: DateTime(2026, 11, 16, 9, 40).toUtc().toIso8601String(),
        category: AgendaCategory.school,
        meta: const AgendaBlockMeta(
            className: '机电 2401 班', location: '博学楼 A302'));
    final event = MobileEvent.fromBlock(block);
    expect(event.kind, MobileKind.school);
    expect(event.className, '机电 2401 班');
    expect(event.payFen, isNull);
    expect(event.payTrust, PayTrust.missing);
    expect(event.periodLabel, isEmpty);
    expect(
        exactPeriodLabel('08:00', '09:40', const [
          PeriodSlot(period: 1, startTime: '08:00', endTime: '08:45'),
          PeriodSlot(period: 2, startTime: '08:55', endTime: '09:40'),
        ]),
        isNull);
    expect(
        exactPeriodLabel('08:00', '09:40', const [
          PeriodSlot(period: 1, startTime: '08:00', endTime: '08:50'),
          PeriodSlot(period: 2, startTime: '08:50', endTime: '09:40'),
        ]),
        '1-2');
  });

  test('a usable fulltime ladder is not copied onto one lesson', () {
    final event = MobileEvent(
        id: 'tutoring:session:1',
        title: '高二提高班（启航）',
        start: DateTime(2026, 11, 21, 10),
        end: DateTime(2026, 11, 21, 11),
        category: '课外辅导',
        kindName: 'tutoring',
        institutionId: 'inst',
        payFen: 80000,
        payTrustName: 'lesson');
    final institution = SalaryInstitution(
        id: 'inst',
        name: '启航',
        teacherName: '',
        isDefault: false,
        gradeRates: const [],
        complexSalaryRule: const ComplexSalaryRule(
            enabled: true,
            taskHours: 20,
            baseTiers: [
              ComplexSalaryBaseTier(ratioMin: 0, ratioMax: 1, baseSalary: 3000)
            ]));
    final stripped = applyInstitutionPay(event, institution);
    expect(stripped.payFen, isNull);
    expect(stripped.payTrust, PayTrust.period);
    final rules = SalaryInstitution(
        id: 'inst',
        name: '启航',
        teacherName: '',
        isDefault: false,
        gradeRates: const [],
        calcMode: 'rules',
        complexSalaryRule: institution.complexSalaryRule);
    expect(applyInstitutionPay(event, rules).payFen, 80000);
  });

  test('two widget configs stay independent and pay stays hidden by default', () {
    final now = DateTime(2026, 11, 18, 9);
    final events = [
      course(
          id: 'school:mon',
          kind: MobileKind.school,
          title: '高等数学',
          className: '机电 2401 班',
          start: DateTime(2026, 11, 16, 8),
          end: DateTime(2026, 11, 16, 9, 40),
          payFen: 80000),
      course(
          id: 'tutoring:wed',
          kind: MobileKind.tutoring,
          title: '一对一',
          className: '陈同学',
          location: '启航校区 201',
          start: DateTime(2026, 11, 18, 15),
          end: DateTime(2026, 11, 18, 16),
          payFen: 66000),
      course(
          id: 'tutoring:sat',
          kind: MobileKind.tutoring,
          title: '数学辅导',
          className: '高二提高班',
          start: DateTime(2026, 11, 21, 10),
          end: DateTime(2026, 11, 21, 11),
          payFen: 48000),
    ];
    final day = WidgetConfig(id: 7, mode: 'day', showPay: false);
    final weekConfig = WidgetConfig(
        id: 8, mode: 'week', filter: 'tutoring', showPay: true);
    final saved = WidgetConfig.upsert(WidgetConfig.upsert(const [], day), weekConfig);
    expect(saved.map((item) => item.id), [7, 8]);
    expect(WidgetConfig.upsert(saved, day.copyWith(filter: 'school')).singleWhere((item) => item.id == 8).filter,
        'tutoring');
    final document = agendaWidgetDocument(
        signedIn: true,
        synced: '2026-11-18T01:00:00.000Z',
        coverageStart: '2026-11-16',
        coverageEnd: '2026-12-31',
        events: events,
        configs: saved,
        now: now);
    final widgets = document['widgets'] as Map;
    final dayView = widgets['7'] as Map;
    final weekView = widgets['8'] as Map;
    expect(dayView['pay'], isNull);
    expect((dayView['rows'] as List).single['text'], contains('一对一'));
    expect((dayView['rows'] as List).single['text'], isNot(contains('660')));
    expect((weekView['days'] as List), hasLength(7));
    expect(weekView['pay'], '¥1,140');
    expect(weekView.toString(), isNot(contains('高等数学')));
    final signedOut = agendaWidgetDocument(
        signedIn: false,
        synced: '',
        coverageStart: '2026-11-16',
        coverageEnd: '2026-12-31',
        events: events,
        configs: saved,
        now: now);
    final encoded = signedOut.toString();
    expect(signedOut['signedIn'], isFalse);
    expect(signedOut['events'], isEmpty);
    expect(encoded, isNot(contains('陈同学')));
    expect(encoded, isNot(contains('1,140')));
    expect(encoded, isNot(contains('高等数学')));
  });

  test('duplicate synced lessons are paid once', () {
    final first = course(
        id: 'tutoring:a',
        kind: MobileKind.tutoring,
        sourceId: 'same-lesson',
        start: DateTime(2026, 11, 16, 10),
        end: DateTime(2026, 11, 16, 11),
        payFen: 10000);
    final second = course(
        id: 'tutoring:b',
        kind: MobileKind.tutoring,
        sourceId: 'same-lesson',
        start: DateTime(2026, 11, 16, 10),
        end: DateTime(2026, 11, 16, 11),
        payFen: 10000);
    expect(rollup([first, second], week).courseCount, 1);
    expect(rollup([first, second], week).knownFen, 10000);
    final conflict = course(
        id: 'tutoring:c',
        kind: MobileKind.tutoring,
        sourceId: 'same-lesson',
        start: DateTime(2026, 11, 16, 10),
        end: DateTime(2026, 11, 16, 11),
        payFen: 20000);
    expect(rollup([first, conflict], week).knownFen, isNull);
    expect(rollup([first, conflict], week).pendingCount, 1);
  });
}
