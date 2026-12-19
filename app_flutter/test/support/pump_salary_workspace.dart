import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_compute_coordinator.dart';

/// Widget fake time must advance retry timers while real time delivers isolate
/// results. Never await waitIdle alone: it may depend on a fake-time retry.
Future<void> settleSalaryWorkspace(WidgetTester tester, Database db) async {
  for (var attempt = 0; attempt < 250; attempt++) {
    await tester.pump(const Duration(milliseconds: 20));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    if (!(SalaryComputeCoordinator.peek(db)?.busy ?? false) &&
        find.byType(CircularProgressIndicator).evaluate().isEmpty) {
      await tester.pumpAndSettle();
      return;
    }
  }
  fail('Workspace did not settle after pumping real isolate and widget timers');
}
