import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/services/trial_helpers.dart';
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
      expect(blockSalaryLabel(pending), isNull);
      expect(blockSalaryLabel(completed), '¥120.00');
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
      final hourBlock = agendaBlockTypography(blockHeight: hour, hourHeight: hour);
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
}
