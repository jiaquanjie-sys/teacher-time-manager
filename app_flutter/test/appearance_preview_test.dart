import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/app/appearance_scope.dart';
import 'package:teacher_time_manager/app/theme.dart';
import 'package:teacher_time_manager/domain/models/appearance.dart';
import 'package:teacher_time_manager/domain/services/appearance_controller.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/modules/settings/ui/appearance_panel.dart';
import 'package:teacher_time_manager/modules/settings/ui/home_appearance_preview.dart';

void main() {
  testWidgets(
      'opacity preview updates during drag without persisting each tick; all styles fit',
      (tester) async {
    final db = sqlite3.openInMemory();
    const MigrationRunner().run(
        db,
        (await tester.runAsync(
            () => FilesystemMigrationSource(findRepoRoot()!).loadAll()))!);
    final dir = Directory.systemTemp.createTempSync('appearance-preview-');
    final controller = AppearanceController(
        repo: UserSettingsRepository(db), dataDir: dir.path);
    controller.setSkin(const AppearanceSkin(coverAgenda: true));
    tester.view.physicalSize = const Size(1200, 1800);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(AnimatedBuilder(
        animation: controller,
        builder: (_, __) => MaterialApp(
            theme: buildAppTheme(controller.resolved),
            home: AppearanceScope(
                controller: controller,
                child: const Scaffold(
                    body: SingleChildScrollView(child: AppearancePanel()))))));
    await tester.pumpAndSettle();
    final before = db.select('SELECT total_changes() n').single['n'];
    tester.widget<Slider>(find.byType(Slider).first).onChanged!(.23);
    await tester.pump();
    expect(
        tester
            .widget<HomeAppearancePreview>(find.byType(HomeAppearancePreview))
            .appearance
            .skin
            .agendaOpacity,
        .23);
    expect(controller.skin.agendaOpacity, defaultSkinOpacity);
    expect(db.select('SELECT total_changes() n').single['n'], before);
    tester.widget<Slider>(find.byType(Slider).first).onChangeEnd!(.23);
    await tester.pumpAndSettle();
    expect(controller.skin.agendaOpacity, .23);
    final railColors = <Color?>{};
    for (final id in appearanceStyleIds) {
      controller.setStyle(id);
      await tester.pumpAndSettle();
      railColors.add(buildAppTheme(controller.resolved)
          .navigationRailTheme
          .backgroundColor);
      expect(tester.takeException(), isNull, reason: id);
    }
    expect(railColors.length, appearanceStyleIds.length);
    tester.view.physicalSize = const Size(360, 1800);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
    db.dispose();
    dir.deleteSync(recursive: true);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}
