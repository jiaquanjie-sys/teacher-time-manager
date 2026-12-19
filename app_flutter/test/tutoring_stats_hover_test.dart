import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/modules/home/ui/tutoring_stats_card.dart';

void main() {
  testWidgets(
      'statistics hover survives the safe corridor and closes after leaving',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = sqlite3.openInMemory();
    addTearDown(db.dispose);
    final scripts = await tester
        .runAsync(() => FilesystemMigrationSource(findRepoRoot()!).loadAll());
    const MigrationRunner().run(db, scripts!);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Align(
      alignment: Alignment.topRight,
      child: SizedBox(
          width: 300,
          child: TutoringStatsCard(
              repo: AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db)),
              clock: FixedAppClock(DateTime(2026, 11, 14)))),
    ))));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(600, 700));
    final cell = tester.getRect(find.text('已上总额'));
    await mouse.moveTo(cell.center);
    await tester.pump();
    expect(find.text('已上总额明细'), findsOneWidget);
    // The panel ends at x=900: pause halfway across the eight-pixel gap.
    await mouse.moveTo(Offset(904, cell.center.dy));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('已上总额明细'), findsOneWidget);
    await mouse.moveTo(tester.getCenter(find.text('已上总额明细')));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('已上总额明细'), findsOneWidget);
    await mouse.moveTo(const Offset(600, 700));
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('已上总额明细'), findsNothing);
    await mouse.removePointer();
    await tester.pumpWidget(const SizedBox());
  });
}
