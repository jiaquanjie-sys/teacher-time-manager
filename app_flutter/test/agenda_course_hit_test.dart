import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/modules/home/ui/week_agenda_panel.dart';

void main() {
  testWidgets(
      'whole colored course opens actions and scrollbar has separate gutter',
      (tester) async {
    final start = DateTime(2026, 8, 10, 10).toUtc().toIso8601String();
    final end = DateTime(2026, 8, 10, 11, 30).toUtc().toIso8601String();
    final block = AgendaBlock(
        id: 'lesson',
        title: '课程',
        start: start,
        end: end,
        category: AgendaCategory.tutoring,
        meta: const AgendaBlockMeta(
            lessonType: 'regular',
            completionStatus: 'pending',
            sessionId: 's',
            classId: 'c',
            orphanSession: true,
            toggleable: true));
    BlockAction? chosen;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: WeekAgendaPanel(
      agenda: WeekAgenda(
          weekIndex: 1,
          teachingWeek: 1,
          weekStart: '2026-08-10',
          weekEnd: '2026-08-16',
          rangeLabel: '',
          gridStartHour: 8,
          gridEndHour: 24,
          alignmentWarning: null,
          days: [
            WeekAgendaDay(
                date: '2026-08-10',
                label: '周一',
                dayOfWeek: 1,
                expectedDayOfWeek: 1,
                weekdayMismatch: false,
                blocks: [block])
          ]),
      showSalary: true,
      studentFilterClassId: '',
      studentOptions: const [],
      showLessonPrep: false,
      clock: FixedAppClock(DateTime(2026, 8, 10, 8)),
      onBlockAction: (_, action) async {
        chosen = action;
      },
      onBatchAction: (_, __) async {},
    ))));
    await tester.pumpAndSettle();
    final courseRect =
        tester.getRect(find.byKey(const ValueKey('agenda-block-lesson')));
    final scrollbarRect = tester.getRect(find.byType(Scrollbar));
    expect(scrollbarRect.right - courseRect.right, greaterThanOrEqualTo(14));
    // The empty lower right of the colored background must work, not just the text.
    await tester.tapAt(courseRect.bottomRight - const Offset(12, 12));
    await tester.pumpAndSettle();
    expect(find.text('记课完成'), findsOneWidget);
    expect(find.text('鸽子课'), findsOneWidget);
    await tester.tap(find.text('鸽子课'));
    await tester.pumpAndSettle();
    expect(chosen, BlockAction.noShow);
    expect(tester.takeException(), isNull);
  });
}
