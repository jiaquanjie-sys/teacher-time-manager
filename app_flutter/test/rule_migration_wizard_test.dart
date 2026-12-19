import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/services/cloud_membership.dart';
import 'package:teacher_time_manager/domain/services/legacy_institution_exit.dart';
import 'package:teacher_time_manager/modules/settings/ui/app_update_panel.dart';
import 'package:teacher_time_manager/modules/settings/ui/legacy_institution_exit_wizard.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Database db;
  late AgendaRepository repo;

  setUp(() async {
    db = sqlite3.openInMemory();
    const MigrationRunner().run(db, await FilesystemMigrationSource(findRepoRoot()!).loadAll());
    repo = AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db));
    rulesFrameworkProbe = () => true;
    repo.upsertClass(
      name: '学生甲',
      subject: '数学',
      gradeLevel: 'senior_1',
      institutionId: 'inst-default',
      nowIso: '2026-10-20T00:00:00.000Z',
    );
    repo.upsertSession(
      classId: repo.listClasses().single.id,
      scheduledAt: '2026-11-02T02:00:00.000Z',
      status: TutoringSessionStatus.scheduled,
      durationMinutes: 60,
      lessonType: LessonType.regular,
      institutionId: 'inst-default',
      nowIso: '2026-10-20T00:00:00.000Z',
    );
    db.execute(
      "INSERT INTO salary_institutions(id, name, created_at, updated_at, calc_mode, user_visible) "
      "VALUES('inst-rules', '目标规则机构', 't', 't', 'rules', 1)",
    );
    db.execute("UPDATE salary_institutions SET name = '历史旧机构' WHERE id = 'inst-default'");
  });
  tearDown(() {
    rulesFrameworkProbe = null;
    db.dispose();
  });

  testWidgets('legacy exit requires an explicit target and does not auto-match by name', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LegacyInstitutionExitWizard(
          db: db,
          dataDir: '.',
          writable: true,
        ),
      ),
    ));
    expect(find.text('旧机构退出'), findsOneWidget);
    expect(find.text('把计薪切换到规则包框架'), findsNothing);
    expect(find.text('切换到新框架'), findsNothing);

    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('历史旧机构').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('预览'));
    await tester.pump();
    expect(find.text('请选择目标规则机构'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, '备份并执行')).onPressed,
      isNull,
    );
    expect(
      db.select("SELECT calc_mode FROM salary_institutions WHERE id = 'inst-default'").single['calc_mode'],
      isNot('rules'),
    );
    expect(LegacyInstitutionExitService(db).preview(sourceInstitutionId: 'inst-default').canDelete, isFalse);
  });

  test('forced installs: version comparison and read-only while downloading', () {
    expect(compareAppVersions('0.2.36', '0.2.37'), lessThan(0));
    expect(compareAppVersions('0.10.0', '0.9.9'), greaterThan(0));
    expect(compareAppVersions('bad', '0.2.37'), 0);
    final membership = CloudMembership(CloudClient('http://127.0.0.1:9'))
      ..accept({'serverTime': DateTime.now().millisecondsSinceEpoch, 'expiresAt': DateTime.now().millisecondsSinceEpoch + 86400000, 'suspended': false});
    expect(membership.canWrite, isTrue);
    membership.setUpdateReadOnly(true);
    expect([membership.canWrite, membership.message], [false, '正在下载必须安装的更新，当前资料只读']);
    membership.setUpdateReadOnly(false);
    expect(membership.canWrite, isTrue);
    membership.dispose();
  });
}
