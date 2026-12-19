import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/services/trial_helpers.dart';
import 'package:teacher_time_manager/domain/services/pending_rules_salary.dart';
import 'package:teacher_time_manager/domain/services/week_agenda_layout.dart';

void main() {
  group('blockBadge', () {
    test('shows orphan pending and completed badges', () {
      final pending = AgendaBlock(
        id: 'a',
        category: AgendaCategory.tutoring,
        title: '张三',
        start: '2026-03-02T10:00:00.000Z',
        end: '2026-03-02T11:00:00.000Z',
        meta: const AgendaBlockMeta(
          completionStatus: 'pending',
          orphanSession: true,
        ),
      );
      final completed = AgendaBlock(
        id: 'b',
        category: AgendaCategory.tutoring,
        title: '张三',
        start: '2026-03-02T10:00:00.000Z',
        end: '2026-03-02T11:00:00.000Z',
        meta: const AgendaBlockMeta(
          completionStatus: 'completed',
          scheduleMissing: true,
          salaryAmount: 120,
        ),
      );
      expect(blockBadge(pending), '待上·游离');
      expect(blockBadge(completed), '已上·游离 ¥120.00');
      expect(blockSalaryLabel(pending), '待核算');
      expect(blockSalaryLabel(completed), '¥120.00');
    });

    test('a rules estimate that is not ready does not keep a legacy zero', () {
      final days = [
        [
          AgendaBlock(
            id: 'tutoring:lesson',
            category: AgendaCategory.tutoring,
            title: '待上学生',
            start: '2026-11-20T04:00:00.000Z',
            end: '2026-11-20T06:00:00.000Z',
            meta: const AgendaBlockMeta(
              completionStatus: 'pending',
              sessionId: 'lesson',
              salaryAmount: 0,
            ),
          ),
        ],
      ];
      hideUncomputedRuleEstimates(days, [
        {'id': 'lesson'},
      ]);
      expect(days.single.single.meta?.salaryAmount, isNull);
      expect(blockSalaryLabel(days.single.single), '待核算');
      paintPendingSalaryAmounts(days, const {});
      expect(blockSalaryLabel(days.single.single), '待核算');
    });
  });

  group('blockMatchesStudentFilter', () {
    test('hides school/custom and matches trial by student name', () {
      const school = AgendaBlock(
        id: 's',
        category: AgendaCategory.school,
        title: '语文',
        start: '2026-03-02T08:00:00.000Z',
        end: '2026-03-02T08:45:00.000Z',
      );
      const tutoring = AgendaBlock(
        id: 't',
        category: AgendaCategory.tutoring,
        title: '李四',
        start: '2026-03-02T10:00:00.000Z',
        end: '2026-03-02T11:00:00.000Z',
        meta: AgendaBlockMeta(classId: 'c1', className: '李四'),
      );
      const trial = AgendaBlock(
        id: 'tr',
        category: AgendaCategory.tutoring,
        title: '李四',
        start: '2026-03-02T12:00:00.000Z',
        end: '2026-03-02T13:00:00.000Z',
        meta: AgendaBlockMeta(
          classId: 'pool',
          className: '李四',
          lessonType: 'trial',
        ),
      );

      expect(
        blockMatchesStudentFilter(
          block: school,
          filterClassId: 'c1',
          selectedStudentName: '李四',
        ),
        isFalse,
      );
      expect(
        blockMatchesStudentFilter(
          block: tutoring,
          filterClassId: 'c1',
          selectedStudentName: '李四',
        ),
        isTrue,
      );
      expect(
        blockMatchesStudentFilter(
          block: trial,
          filterClassId: 'c1',
          selectedStudentName: '李四',
        ),
        isTrue,
      );
      expect(
        blockMatchesStudentFilter(
          block: trial,
          filterClassId: 'c1',
          selectedStudentName: '王五',
        ),
        isFalse,
      );
    });
  });

  test('isTrialPoolClass detects trial pool', () {
    expect(
      isTrialPoolClass(name: '试听课·高一', subject: '试听'),
      isTrue,
    );
    expect(
      isTrialPoolClass(name: '张三', subject: '数学'),
      isFalse,
    );
  });

  test('schoolPlaceLine shows room and teaching class for school blocks', () {
    const block = AgendaBlock(
      id: 's1',
      category: AgendaCategory.school,
      title: '机械产品数字化设计',
      start: '2026-03-02T06:30:00.000Z',
      end: '2026-03-02T07:50:00.000Z',
      meta: AgendaBlockMeta(location: '2S321', className: '0006'),
    );
    expect(schoolPlaceLine(block), '2S321 · 0006');
    expect(
      schoolPlaceLine(
        const AgendaBlock(
          id: 't',
          category: AgendaCategory.tutoring,
          title: '张三',
          start: '2026-03-02T10:00:00.000Z',
          end: '2026-03-02T11:00:00.000Z',
        ),
      ),
      isNull,
    );
  });

  group('agendaBlockTypography', () {
    test('full-hour block keeps default type; 40-minute block compacts', () {
      const hour = kAgendaDesignHourHeight;
      final hourBlock =
          agendaBlockTypography(blockHeight: hour, hourHeight: hour);
      final short40 = agendaBlockTypography(
        blockHeight: hour * (40 / 60),
        hourHeight: hour,
      );
      expect(hourBlock.compact, isFalse);
      expect(hourBlock.titleSize, 12);
      expect(hourBlock.paddingVertical, 4);
      expect(hourBlock.lineHeight, 1.15);
      expect(short40.compact, isTrue);
      expect(short40.titleSize, lessThan(hourBlock.titleSize));
      expect(short40.paddingVertical, lessThan(hourBlock.paddingVertical));
      expect(short40.lineHeight, lessThanOrEqualTo(hourBlock.lineHeight));
      expect(short40.showDetail, isTrue);
    });

    test('very short block may hide detail line', () {
      const hour = kAgendaDesignHourHeight;
      final tiny = agendaBlockTypography(
        blockHeight: hour * 0.3,
        hourHeight: hour,
      );
      expect(tiny.compact, isTrue);
      expect(tiny.showDetail, isFalse);
      expect(tiny.titleSize, lessThan(12));
    });
  });

  test('courses outside the day grid stay discoverable once each', () {
    String iso(int day, int hour, int minute) =>
        DateTime(2026, 12, day, hour, minute).toUtc().toIso8601String();
    AgendaBlock block(String id, String start, String end) => AgendaBlock(
          id: id,
          category: AgendaCategory.tutoring,
          title: id,
          start: start,
          end: end,
        );
    final early = block('early', iso(12, 6, 0), iso(12, 6, 40));
    final inside = block('inside', iso(12, 8, 0), iso(12, 8, 40));
    final late = block('late', iso(12, 23, 0), iso(12, 23, 40));
    final midnight = block('midnight', iso(12, 23, 50), iso(13, 0, 30));
    final day = WeekAgendaDay(
      date: '2026-12-12',
      label: '12日',
      dayOfWeek: 6,
      expectedDayOfWeek: 6,
      weekdayMismatch: false,
      blocks: [early, inside, late, midnight, early],
    );
    final outside = blocksOutsideDayGrid(day, 8, 24);
    expect(outside.map((item) => item.id).toList(), ['early']);
    final laid = layoutDayBlocks(day, 8, 24);
    expect(laid.map((item) => item.block.id).toList(),
        ['inside', 'late', 'midnight']);
    expect(blocksOutsideDayGrid(day, 8, 23).map((item) => item.id).toList(),
        ['early', 'late', 'midnight']);
    expect(
      outsideGridReason(
        startLocal: DateTime(2026, 12, 12, 23, 0),
        durationMinutes: 40,
        gridStartHour: 8,
        gridEndHour: 23,
      ),
      contains('范围外课程'),
    );
    expect(
      outsideGridReason(
        startLocal: DateTime(2026, 12, 12, 23, 50),
        durationMinutes: 40,
        gridStartHour: 8,
        gridEndHour: 24,
      ),
      isNull,
    );
  });
}
