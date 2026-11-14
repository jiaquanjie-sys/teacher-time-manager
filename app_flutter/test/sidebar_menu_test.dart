import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_time_manager/app/animated_sidebar.dart';
import 'package:teacher_time_manager/app/routes.dart';

void main() {
  testWidgets(
      'grouped sidebar order and avatar settings preserve destination indexes',
      (tester) async {
    int? destination;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SizedBox(
                width: 72,
                child: AnimatedSidebar(
                    selectedIndex: 0,
                    onSelected: (value) => destination = value)))));
    await tester.pumpAndSettle();
    final order = [
      AppSection.home,
      AppSection.tutoring,
      AppSection.reviews,
      AppSection.stats,
      AppSection.schedule,
      AppSection.importTasks,
      AppSection.notifications
    ];
    double previous = -1;
    for (final section in order) {
      final y = tester.getTopLeft(find.byKey(ValueKey(section))).dy;
      expect(y, greaterThan(previous));
      previous = y;
    }
    expect(find.byType(Divider), findsNWidgets(2));
    final tutoring = find.byKey(const ValueKey(AppSection.tutoring));
    final home = find.byKey(const ValueKey(AppSection.home));
    final reviews = find.byKey(const ValueKey(AppSection.reviews));
    final oldAbove = tester.getCenter(tutoring).dy-tester.getCenter(home).dy;
    final oldBelow = tester.getCenter(reviews).dy-tester.getCenter(tutoring).dy;
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(500, 20));
    await mouse.moveTo(tester.getCenter(tutoring));
    await tester.pumpAndSettle();
    expect(tester.getCenter(tutoring).dy-tester.getCenter(home).dy, greaterThan(oldAbove));
    expect(tester.getCenter(reviews).dy-tester.getCenter(tutoring).dy, greaterThan(oldBelow));
    await mouse.moveTo(const Offset(500, 20)); await tester.pumpAndSettle();
    expect(tester.getCenter(tutoring).dy-tester.getCenter(home).dy, closeTo(oldAbove, .1));
    await mouse.removePointer();
    expect(find.byIcon(Icons.settings_outlined), findsNothing);
    await tester.tap(find.byTooltip('账号与设置'));
    await tester.pumpAndSettle();
    expect(find.text('账号与同步'), findsOneWidget);
    expect(find.text('关于与更新'), findsOneWidget);
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    expect(destination, AppSection.settings.index);
    await tester.pumpWidget(const SizedBox());
  });
}
