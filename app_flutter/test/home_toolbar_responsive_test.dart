import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_time_manager/modules/home/ui/home_agenda_controls.dart';

void main() {
  testWidgets('toolbar chips fill the available width after resizing', (tester) async {
    for (final width in [1000.0, 1400.0, 800.0]) {
      tester.view.physicalSize = Size(width, 600);
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Align(
        alignment: Alignment.topLeft,
        child: HomeAgendaToolbar(slots: const [
          HomeToolbarSlot(id: 'stats', width: 220, child: Text('统计')),
          HomeToolbarSlot(id: 'period', width: 268, child: Text('教学周')),
        ]),
      ))));
      await tester.pumpAndSettle();
      final first = tester.getRect(find.byType(HomeToolbarSlot).first);
      final last = tester.getRect(find.byType(HomeToolbarSlot).last);
      expect(first.left, closeTo(8, 0.1));
      expect(last.right, closeTo(width - 8, 0.1));
      expect(tester.takeException(), isNull);
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}
