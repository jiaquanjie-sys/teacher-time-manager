import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/app/public_workspace.dart';
import 'package:teacher_time_manager/app/account_session.dart';
import 'package:teacher_time_manager/app/workspace_composition.dart';
import 'package:teacher_time_manager/core/platform/desktop_capability.dart';
import 'package:teacher_time_manager/data/db/bootstrap.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
void main() {
  testWidgets('public navigation and student form work with local synthetic database', (tester) async {
    tester.view.physicalSize=const Size(1400,900);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    final db=sqlite3.openInMemory();addTearDown(db.dispose);
    const MigrationRunner().run(db,(await tester.runAsync(() => FilesystemMigrationSource(findRepoRoot()!).loadAll()))!);
    final workspace=WorkspaceContext(bootstrap:BootstrapSuccess(dataDir:'synthetic',dbPath:':memory:',database:db,appliedCount:64,schemaVersionCount:64,licenseStorePath:'',curriculumStatePath:''),
      account:AccountSession(accountId:'synthetic',client:CloudClient('https://example.com'),logout:(){},hasVerifiedLogin:true),desktop:const UnsupportedDesktopCapability());
    await tester.pumpWidget(MaterialApp(home:PublicWorkspace(workspace:workspace)));
    await tester.pump();
    expect(find.text('把时间留给教学'),findsOneWidget);
    await tester.tap(find.text('辅导'));await tester.pump();
    await tester.tap(find.text('添加'));await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('field-名称')),'Synthetic student');
    await tester.tap(find.text('保存'));await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds:300));
    expect(find.text('Synthetic student'),findsOneWidget);
    expect(db.select('SELECT name FROM tutoring_classes').single['name'],'Synthetic student');
    await tester.pumpWidget(const SizedBox());await tester.pump();
    expect(tester.takeException(),isNull);
  });
}
