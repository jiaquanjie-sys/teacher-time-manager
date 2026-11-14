import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/domain/services/agenda_shortcuts.dart';
import 'package:teacher_time_manager/modules/settings/ui/agenda_shortcuts_panel.dart';

void main() {
  testWidgets(
      'settings lists shortcuts, records a new combination and rejects duplicates',
      (tester) async {
    final db = sqlite3.openInMemory();
    const MigrationRunner().run(
        db,
        (await tester.runAsync(
            () => FilesystemMigrationSource(findRepoRoot()!).loadAll()))!);
    final repo = UserSettingsRepository(db);
    repo.ensureDefaultRow();
    var changes = 0;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: AgendaShortcutsPanel(
                    repo: repo, onChanged: () => changes++)))));
    expect(find.text('全选当前周全部任务'), findsOneWidget);
    await tester.tap(find.text('Ctrl+C'));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(find.text('Ctrl+Shift+C'), findsOneWidget);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(AgendaShortcuts.load(repo).bindings['copy'], 'Ctrl+Shift+C');
    expect(changes, 1);
    await tester.tap(find.text('Ctrl+Shift+C'));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.textContaining('快捷键重复'), findsOneWidget);
    expect(AgendaShortcuts.load(repo).bindings['copy'], 'Ctrl+Shift+C');
    await tester.pumpWidget(const SizedBox());
    db.dispose();
  });
}
