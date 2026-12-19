import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/modules/home/ui/agenda_interaction.dart';
import 'package:teacher_time_manager/modules/home/ui/home_agenda_controls.dart';
import 'package:teacher_time_manager/modules/home/ui/schedule_dates_picker.dart';
import 'package:teacher_time_manager/modules/home/ui/tutoring_stats_card.dart';
import 'package:teacher_time_manager/modules/home/ui/week_agenda_panel.dart';

void main() {
  Future<void> surface(
    WidgetTester tester, {
    required List<AgendaBlock> blocks,
    required Future<void> Function(AgendaBlock, DateTime) move,
  }) async {
    tester.view.physicalSize = const Size(1100, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });
    const weekStart = '2026-08-10';
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: WeekAgendaPanel(
          agenda: WeekAgenda(
            weekIndex: 1,
            teachingWeek: 1,
            weekStart: weekStart,
            weekEnd: '2026-08-16',
            rangeLabel: '',
            gridStartHour: 8,
            gridEndHour: 16,
            alignmentWarning: null,
            days: [
              for (var i = 0; i < 7; i++)
                WeekAgendaDay(
                  date: DateTime(2026, 8, 10 + i).toIso8601String().substring(0, 10),
                  label: '日期$i',
                  dayOfWeek: i + 1,
                  expectedDayOfWeek: i + 1,
                  weekdayMismatch: false,
                  blocks: blocks
                      .where((block) =>
                          DateTime.parse(block.start).toLocal().day == 10 + i)
                      .toList(),
                ),
            ],
          ),
          showSalary: false,
          studentFilterClassId: '',
          studentOptions: const [],
          showLessonPrep: false,
          clock: FixedAppClock(DateTime(2026, 8, 10, 8)),
          onMoveBlock: move,
          onBlockAction: (_, __) async {},
          onBatchAction: (_, __) async {},
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  AgendaBlock block(String id, AgendaCategory category, int hour) => AgendaBlock(
        id: id,
        title: id,
        start: DateTime(2026, 8, 10, hour).toUtc().toIso8601String(),
        end: DateTime(2026, 8, 10, hour + 1).toUtc().toIso8601String(),
        category: category,
        meta: AgendaBlockMeta(
          completionStatus: 'pending',
          lessonType: 'regular',
          classId: 'c',
          sessionId: id,
          customTaskId: id,
          courseId: id,
          toggleable: true,
          orphanSession: true,
        ),
      );

  testWidgets('ctrl click does not swallow the next plain course tap', (tester) async {
    await surface(
      tester,
      blocks: [block('lesson', AgendaCategory.tutoring, 10)],
      move: (_, __) async {},
    );
    final course = find.byKey(const ValueKey('agenda-block-lesson'));
    Future<void> tapCourse() async {
      final rect = tester.getRect(course);
      await tester.tapAt(rect.bottomCenter - const Offset(0, 6));
    }

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tapCourse();
    await tester.pump();
    expect(find.text('记课完成'), findsNothing);
    expect(find.textContaining('已选 1'), findsWidgets);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tapCourse();
    await tester.pumpAndSettle();
    expect(find.text('记课完成'), findsOneWidget);
  });

  testWidgets('stale framework alt does not block a plain course tap', (tester) async {
    debugAgendaPointerModifiersOverride = () => (control: false, alt: false);
    addTearDown(() => debugAgendaPointerModifiersOverride = null);
    await surface(
      tester,
      blocks: [block('lesson', AgendaCategory.tutoring, 10)],
      move: (_, __) async {},
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    addTearDown(() async {
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    });
    final rect = tester.getRect(find.byKey(const ValueKey('agenda-block-lesson')));
    await tester.tapAt(rect.bottomCenter - const Offset(0, 6));
    await tester.pumpAndSettle();
    expect(find.text('记课完成'), findsOneWidget);
  });

  testWidgets('live control still selects a tutoring course instead of opening it',
      (tester) async {
    debugAgendaPointerModifiersOverride = () => (control: true, alt: false);
    addTearDown(() => debugAgendaPointerModifiersOverride = null);
    await surface(
      tester,
      blocks: [block('lesson', AgendaCategory.tutoring, 10)],
      move: (_, __) async {},
    );
    final rect = tester.getRect(find.byKey(const ValueKey('agenda-block-lesson')));
    await tester.tapAt(rect.bottomCenter - const Offset(0, 6));
    await tester.pump();
    expect(find.text('记课完成'), findsNothing);
    expect(find.textContaining('已选 1'), findsWidgets);
  });

  test('windows async key state ignores the stale low bit', () {
    expect(windowsAsyncKeyIsDown(0x8000), isTrue);
    expect(windowsAsyncKeyIsDown(-32768), isTrue);
    expect(windowsAsyncKeyIsDown(1), isFalse);
    expect(windowsAsyncKeyIsDown(0), isFalse);
  });

  testWidgets('focus loss cancels drag without moving and keeps selection', (tester) async {
    var moves = 0;
    final blocks = [
      block('lesson', AgendaCategory.tutoring, 10),
      block('school', AgendaCategory.school, 11),
    ];
    await surface(tester, blocks: blocks, move: (_, __) async {
      moves++;
    });
    final course = find.byKey(const ValueKey('agenda-block-lesson'));
    final rect = tester.getRect(course);
    final gesture = await tester.startGesture(
      rect.topLeft + const Offset(20, 12),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const ValueKey('agenda-drag-preview')), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(find.byKey(const ValueKey('agenda-drag-preview')), findsNothing);

    await gesture.up();
    await tester.pumpAndSettle();
    expect(moves, 0);
    expect(find.byKey(const ValueKey('agenda-drag-preview')), findsNothing);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.tapAt(tester.getRect(course).bottomCenter - const Offset(0, 6));
    await tester.pumpAndSettle();
    expect(moves, 0);
    expect(find.text('记课完成'), findsOneWidget);
  });

  testWidgets('focus loss keeps a finished selection and clipboard', (tester) async {
    await surface(
      tester,
      blocks: [
        block('lesson', AgendaCategory.tutoring, 10),
        block('school', AgendaCategory.school, 11),
      ],
      move: (_, __) async {},
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(find.text('已选 2 个 · 已复制 2 个'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(find.text('已选 2 个 · 已复制 2 个'), findsOneWidget);

    final rect = tester.getRect(find.byKey(const ValueKey('agenda-block-lesson')));
    await tester.tapAt(rect.bottomCenter - const Offset(0, 6));
    await tester.pumpAndSettle();
    expect(find.text('记课完成'), findsOneWidget);
  });

  testWidgets('pointer cancel during drag does not move the course', (tester) async {
    var moves = 0;
    await surface(
      tester,
      blocks: [block('lesson', AgendaCategory.tutoring, 10)],
      move: (_, __) async {
        moves++;
      },
    );
    final rect = tester.getRect(find.byKey(const ValueKey('agenda-block-lesson')));
    final gesture = await tester.startGesture(
      rect.center,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const ValueKey('agenda-drag-preview')), findsOneWidget);
    await gesture.cancel();
    await tester.pump();
    expect(find.byKey(const ValueKey('agenda-drag-preview')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('agenda-block-lesson')));
    await tester.pumpAndSettle();
    expect(moves, 0);
    expect(find.text('记课完成'), findsOneWidget);
  });

  testWidgets('statistics hover does not swallow the next course tap', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = sqlite3.openInMemory();
    addTearDown(db.dispose);
    final scripts = await tester.runAsync(
      () => FilesystemMigrationSource(findRepoRoot()!).loadAll(),
    );
    const MigrationRunner().run(db, scripts!);
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Stack(
          children: [
            Align(
              alignment: Alignment.bottomLeft,
              child: TextButton(
                onPressed: () => taps++,
                child: const Text('打开课程'),
              ),
            ),
            Align(
              alignment: Alignment.topRight,
              child: SizedBox(
                width: 300,
                child: TutoringStatsCard(
                  repo: AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db)),
                  clock: FixedAppClock(DateTime(2026, 11, 14)),
                ),
              ),
            ),
          ],
        ),
      ),
    ));
    await tester.pump();
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(20, 860));
    await mouse.moveTo(tester.getCenter(find.text('已上总额')));
    await tester.pump();
    expect(find.text('已上总额明细'), findsOneWidget);
    await mouse.moveTo(tester.getCenter(find.text('打开课程')));
    await tester.pump();
    expect(find.text('已上总额明细'), findsOneWidget);
    await tester.tap(find.text('打开课程'));
    await tester.pump();
    expect(taps, 1);
    expect(find.text('已上总额明细'), findsNothing);
    await mouse.removePointer();
  });

  testWidgets('time menu closes when the window is interrupted', (tester) async {
    addTearDown(() {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            AppTimeField(label: '开始', value: '10:30', onChanged: (_) {}),
            TextButton(
              onPressed: () => taps++,
              child: const Text('打开课程'),
            ),
          ],
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.arrow_drop_down).first);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.arrow_drop_up), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(find.byIcon(Icons.arrow_drop_up), findsNothing);
    await tester.tap(find.text('打开课程'));
    await tester.pump();
    expect(taps, 1);
  });

  testWidgets('student filter closes when the window is interrupted', (tester) async {
    addTearDown(() {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            StudentFilterChip(
              students: const [(id: 'a', name: '甲同学', subject: '数学')],
              value: '',
              onChanged: (_) {},
            ),
            TextButton(
              onPressed: () => taps++,
              child: const Text('打开课程'),
            ),
          ],
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部学生'));
    await tester.pumpAndSettle();
    expect(find.text('甲同学'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(find.text('甲同学'), findsNothing);
    await tester.tap(find.text('打开课程'));
    await tester.pump();
    expect(taps, 1);
  });

  testWidgets('interrupted date drag does not write the range', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });
    var changes = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ScheduleDatesPicker(
          value: const [],
          onChanged: (_) => changes++,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final day = tester.getRect(find.text('15'));
    final gesture = await tester.startGesture(day.center);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    await gesture.up();
    await tester.pump();
    expect(changes, 0);

    final again = await tester.startGesture(day.center);
    await tester.pump();
    await again.cancel();
    await tester.pump();
    expect(changes, 0);
  });
}
