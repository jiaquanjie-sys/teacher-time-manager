import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/modules/home/ui/week_agenda_panel.dart';

void main() {
  testWidgets('bottom course calendar stays in view after expansion and resize',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var saves = 0;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
      builder: (context) => TextButton(
        onPressed: () => showAgendaBlockSheet(
          context: context,
          anchor: const Rect.fromLTWH(890, 640, 100, 50),
          block: const AgendaBlock(
            id: 'test',
            title: '底部课程',
            start: '2026-10-17T22:00:00',
            end: '2026-10-17T23:00:00',
            category: AgendaCategory.tutoring,
            meta: AgendaBlockMeta(sessionId: 'test', toggleable: true),
          ),
          onBlockAction: (_, __) {},
          onSaveBlockTime: (_, __, ___) async {
            saves++;
          },
        ),
        child: const Text('打开'),
      ),
    ))));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    final panel = find.byKey(const ValueKey('agenda-block-popover'));
    void checkBounds(Size size) {
      final rect = tester.getRect(panel);
      expect(rect.left, greaterThanOrEqualTo(8));
      expect(rect.top, greaterThanOrEqualTo(8));
      expect(rect.right, lessThanOrEqualTo(size.width - 8));
      expect(rect.bottom, lessThanOrEqualTo(size.height - 8));
      expect(tester.takeException(), isNull);
    }

    checkBounds(const Size(1000, 700));
    await tester.tap(find.byIcon(Icons.calendar_month));
    await tester.pumpAndSettle();
    expect(find.byType(CalendarDatePicker), findsOneWidget);
    checkBounds(const Size(1000, 700));
    tester.view.physicalSize = const Size(700, 430);
    await tester.pumpAndSettle();
    checkBounds(const Size(700, 430));
    final scroll = find
        .descendant(of: panel, matching: find.byType(SingleChildScrollView))
        .first;
    await tester.drag(scroll, const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(find.text('保存时间').hitTestable(), findsOneWidget);
    await tester.tap(find.text('保存时间'));
    await tester.pumpAndSettle();
    expect(saves, 1);
    expect(panel, findsNothing);
  });
}
