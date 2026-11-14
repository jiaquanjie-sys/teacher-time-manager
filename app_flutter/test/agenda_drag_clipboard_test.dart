import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/services/agenda_shortcuts.dart';
import 'package:teacher_time_manager/modules/home/ui/week_agenda_panel.dart';

void main() {
  Future<void> keys(WidgetTester tester, LogicalKeyboardKey key,
      {bool shift = false, bool alt = false}) async {
    await tester.sendKeyDownEvent(
        alt ? LogicalKeyboardKey.altLeft : LogicalKeyboardKey.controlLeft);
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(key);
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(
        alt ? LogicalKeyboardKey.altLeft : LogicalKeyboardKey.controlLeft);
    await tester.pump();
  }

  Future<void> surface(WidgetTester tester,
      {required List<AgendaBlock> blocks,
      required Future<void> Function(AgendaBlock, DateTime) move,
      Future<void> Function(List<AgendaBlock>, DateTime)? paste,
      AgendaShortcuts? shortcuts,
      bool crossWeek = false,
      ValueChanged<int>? shifted}) async {
    tester.view.physicalSize = const Size(1100, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var weekStart = DateTime(2026, 8, 10);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: StatefulBuilder(
                builder: (context, update) => WeekAgendaPanel(
                      agenda: WeekAgenda(
                          weekIndex: 1,
                          teachingWeek: 1,
                          weekStart:
                              weekStart.toIso8601String().substring(0, 10),
                          weekEnd: weekStart
                              .add(const Duration(days: 7))
                              .toIso8601String()
                              .substring(0, 10),
                          rangeLabel: '',
                          gridStartHour: 8,
                          gridEndHour: 16,
                          alignmentWarning: null,
                          days: [
                            for (var i = 0; i < 7; i++)
                              WeekAgendaDay(
                                  date: weekStart
                                      .add(Duration(days: i))
                                      .toIso8601String()
                                      .substring(0, 10),
                                  label: '日期$i',
                                  dayOfWeek: i + 1,
                                  expectedDayOfWeek: i + 1,
                                  weekdayMismatch: false,
                                  blocks: blocks
                                      .where((b) =>
                                          DateTime.parse(b.start)
                                              .toLocal()
                                              .day ==
                                          weekStart.add(Duration(days: i)).day)
                                      .toList())
                          ]),
                      showSalary: false,
                      studentFilterClassId: '',
                      studentOptions: const [],
                      showLessonPrep: false,
                      clock: FixedAppClock(DateTime(2026, 8, 10, 8)),
                      shortcuts: shortcuts,
                      onMoveBlock: move,
                      onPasteBlocks: paste,
                      onBlockAction: (_, __) async {},
                      onBatchAction: (_, __) async {},
                      onShiftWeek: (delta) {
                        shifted?.call(delta);
                        if (crossWeek)
                          update(() => weekStart =
                              weekStart.add(Duration(days: 7 * delta)));
                      },
                    )))));
    await tester.pumpAndSettle();
  }

  AgendaBlock block(String id, AgendaCategory category, int hour,
          {bool completed = false}) =>
      AgendaBlock(
          id: id,
          title: id,
          start: DateTime(2026, 8, 10, hour).toUtc().toIso8601String(),
          end: DateTime(2026, 8, 10, hour + 1).toUtc().toIso8601String(),
          category: category,
          meta: AgendaBlockMeta(
              completionStatus: completed ? 'completed' : 'pending',
              lessonType: 'regular',
              classId: 'c',
              sessionId: id,
              customTaskId: id,
              courseId: id,
              toggleable: true,
              orphanSession: true));

  testWidgets(
      'long press drags whole colored card to another day and snaps to five minutes',
      (tester) async {
    DateTime? moved;
    await surface(tester,
        blocks: [block('lesson', AgendaCategory.tutoring, 10)],
        move: (_, time) async {
      moved = time;
    });
    final rect =
        tester.getRect(find.byKey(const ValueKey('agenda-block-lesson')));
    final gesture = await tester.startGesture(
        rect.topLeft + const Offset(20, 12),
        kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const ValueKey('agenda-drag-preview')), findsOneWidget);
    final x = tester.getCenter(find.text('日期1')).dx;
    await gesture.moveTo(Offset(x, rect.top + rect.height * 0.73));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(moved, isNotNull);
    expect(moved!.day, 11);
    expect(moved!.minute % 5, 0);
    expect(find.byKey(const ValueKey('agenda-drag-preview')), findsNothing);
  });
  testWidgets(
      'edge dwell changes week without losing drag and timers stop after dropping',
      (tester) async {
    final shifts = <int>[];
    DateTime? moved;
    await surface(tester, blocks: [block('school', AgendaCategory.school, 10)],
        move: (_, time) async {
      moved = time;
    }, crossWeek: true, shifted: shifts.add);
    final rect =
        tester.getRect(find.byKey(const ValueKey('agenda-block-school')));
    final gesture = await tester.startGesture(
        rect.topLeft + const Offset(20, 12),
        kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveTo(Offset(1110, rect.top + 12));
    await tester.pump(const Duration(milliseconds: 899));
    expect(shifts, isEmpty);
    await tester.pump(const Duration(milliseconds: 2));
    expect(shifts, [1]);
    await tester.pump();
    await gesture
        .moveTo(Offset(tester.getCenter(find.text('日期1')).dx, rect.top + 12));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(moved!.day, 18);
    await tester.pump(const Duration(seconds: 2));
    expect(shifts, [1]);
  });
  testWidgets(
      'all categories can be selected and copied, header chooses paste date, bindings can change',
      (tester) async {
    List<AgendaBlock>? copied;
    DateTime? target;
    final blocks = [
      block('school', AgendaCategory.school, 9),
      block('lesson', AgendaCategory.tutoring, 10),
      block('task', AgendaCategory.custom, 11)
    ];
    await surface(tester, blocks: blocks, move: (_, __) async {},
        paste: (items, at) async {
      copied = items;
      target = at;
    },
        shortcuts:
            AgendaShortcuts({'copy': 'Ctrl+Shift+C', 'paste': 'Ctrl+Shift+V'}));
    await keys(tester, LogicalKeyboardKey.keyA);
    expect(find.textContaining('已选 3 个'), findsOneWidget);
    await keys(tester, LogicalKeyboardKey.keyC, shift: true);
    await tester.tap(find.text('日期3'));
    await tester.pump();
    await keys(tester, LogicalKeyboardKey.keyV, shift: true);
    await tester.pumpAndSettle();
    expect(
        copied!.map((b) => b.category).toSet(), AgendaCategory.values.toSet());
    expect(target, DateTime(2026, 8, 13, 9));
    await keys(tester, LogicalKeyboardKey.keyA, shift: true);
    expect(find.textContaining('已选 1 个'), findsOneWidget);
    await keys(tester, LogicalKeyboardKey.keyA, alt: true);
    expect(find.textContaining('已选 2 个'), findsOneWidget);
  });
  testWidgets('text input keeps its own select all shortcut', (tester) async {
    await surface(tester,
        blocks: [block('task', AgendaCategory.custom, 10)],
        move: (_, __) async {});
    final panel = tester.widget<WeekAgendaPanel>(find.byType(WeekAgendaPanel));
    final controller = TextEditingController(text: 'search');
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Column(children: [
      TextField(controller: controller),
      Expanded(child: panel),
    ]))));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField));
    await keys(tester, LogicalKeyboardKey.keyA);
    expect(controller.selection,
        const TextSelection(baseOffset: 0, extentOffset: 6));
    expect(find.textContaining('已选 1 个'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });
  testWidgets('escape cancels dragging and completed lessons cannot move',
      (tester) async {
    var moves = 0;
    await surface(tester, blocks: [
      block('done', AgendaCategory.tutoring, 9, completed: true),
      block('task', AgendaCategory.custom, 10)
    ], move: (_, __) async {
      moves++;
    });
    var rect = tester.getRect(find.byKey(const ValueKey('agenda-block-done')));
    var gesture =
        await tester.startGesture(rect.center, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const ValueKey('agenda-drag-preview')), findsNothing);
    await gesture.up();
    await tester.pumpAndSettle();
    rect = tester.getRect(find.byKey(const ValueKey('agenda-block-task')));
    gesture =
        await tester.startGesture(rect.center, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const ValueKey('agenda-drag-preview')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(moves, 0);
    expect(find.byKey(const ValueKey('agenda-drag-preview')), findsNothing);
  });
}
