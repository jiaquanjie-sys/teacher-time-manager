import 'package:teacher_time_manager/official/salary/official_salary_operations.dart';
import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' hide Row;
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/rules_institution_dialogs.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/salary_groups_dialog.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/student_reclassification_page.dart';

/// 任务 13 的界面：机构规则设置中的规则字段与迁移提示、计薪组入口（含旧服务器置灰原因）、学生归类页面。
void main() {
  late Database db;
  late Directory fixtures;
  final now = DateTime.utc(2026, 11, 20, 4);
  const t = '2026-11-01T00:00:00.000Z';

  String file(String name) => File(p.join(fixtures.path, '$name.ttmrule')).readAsStringSync();
  String hashOf(String text) =>
      (localSalaryEngine({'op': 'canonical', 'package': text})['result'] as Map)['contentHash'] as String;

  setUp(() async {
    final root = findRepoRoot()!;
    fixtures = Directory(p.join(root.path, 'server', 'test', 'fixtures', 'salary-ledger'));
    db = sqlite3.openInMemory();
    const MigrationRunner().run(db, await FilesystemMigrationSource(root).loadAll());
    rulesFrameworkProbe = () => true;
    for (final (id, name) in [('fixture.ledger.cumulative', 'cumulative'), ('fixture.ledger.fields', 'fields')]) {
      db.execute("INSERT INTO user_rule_packages VALUES(?, '1.0.0', ?, 'authored', NULL, ?, 0, ?, ?)",
          [id, hashOf(file(name)), file(name), t, t]);
    }
  });
  tearDown(() {
    rulesFrameworkProbe = null;
    db.dispose();
  });

  void institution(String id, String pkg, String name, {List<String> grades = const ['senior_1']}) {
    db.execute(
        "INSERT INTO salary_institutions(id, name, created_at, updated_at, calc_mode) VALUES(?, ?, ?, ?, 'rules')",
        [id, name, t, t]);
    for (final (i, g) in grades.indexed) {
      db.execute(
          'INSERT INTO salary_institution_grade_rates(institution_id, grade_level, hourly_rate, grade_label, sort_order) VALUES(?, ?, 0, ?, ?)',
          [id, g, g == 'senior_1' ? '高一' : '高二', i + 1]);
    }
    db.execute("INSERT INTO institution_rule_revisions VALUES(?, ?, ?, '1.0.0', 'user', ?, '{}', '', ?)",
        ['r-$id', id, pkg, hashOf(file(pkg.split('.').last)), t]);
    for (final stage in ['session', 'obligation', 'period']) {
      db.execute(
          "INSERT INTO institution_rule_effective_events(id, institution_id, stage, revision_id, effective_from, created_at) VALUES(?, ?, ?, ?, '2026-11-01', ?)",
          ['e-$id-$stage', id, stage, 'r-$id', t]);
    }
  }

  Future<void> pump(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(1600, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
    await tester.pumpAndSettle();
  }

  testWidgets('institution settings show rule fields and the pending field migration banner', (tester) async {
    institution('inst-f', 'fixture.ledger.fields', '私课');
    final scopedRepo = AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db));
    final s = TutoringService(scopedRepo, salary: OfficialSalaryOperations(scopedRepo), clock: FixedAppClock(now))
        .upsertStudent(name: '甲', subject: '数学', gradeLevel: 'senior_1', institutionId: 'inst-f');
    db.execute(
        "INSERT INTO custom_field_definitions VALUES('fixture.ledger.fields:allowance:1', 'fixture.ledger.fields', 'allowance', 1, 'student', 'text', '', '{}', 'retired', ?, ?)",
        [t, t]);
    db.execute("INSERT INTO custom_field_values VALUES('fixture.ledger.fields:allowance:1', 'student', ?, '\"高\"', ?)", [s.id, t]);
    await pump(tester, RulesInstitutionSettingsDialog(ui: RulesUi(db, null), institutionId: 'inst-f'));
    expect(find.text('规则字段（由规则包声明）'), findsOneWidget);
    expect(find.text('教师职级'), findsOneWidget);
    expect(find.text('1 项自定义字段需要迁移'), findsOneWidget);
    await tester.tap(find.text('逐项映射'));
    await tester.pumpAndSettle();
    expect(find.textContaining('不按同名字段自动沿用'), findsOneWidget);
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认勾选的映射'));
    await tester.pumpAndSettle();
    expect(find.text('已确认 1 项字段映射'), findsOneWidget);
    expect(find.textContaining('项自定义字段需要迁移'), findsNothing);
  });

  testWidgets('calculation groups are greyed out with the shared reason on an old server', (tester) async {
    rulesFrameworkProbe = () => false;
    await pump(tester, SalaryGroupsDialog(db: db));
    expect(find.text(rulesUnsupportedReason), findsOneWidget);
    expect(find.text('新建计薪组'), findsNothing);
  });

  testWidgets('calculation groups: cannot create a new group; existing groups stay manageable', (tester) async {
    institution('inst-1', 'fixture.ledger.cumulative', '文小星 · 一对一');
    db.execute(
        "INSERT INTO salary_calculation_groups(id, name, archived, created_at, updated_at) VALUES('g-exist', '已有组', 0, ?, ?)",
        [t, t]);
    await pump(tester, SalaryGroupsDialog(db: db));
    expect(find.byKey(const ValueKey('new-group-name')), findsNothing);
    expect(find.text('新建计薪组'), findsNothing);
    expect(find.text('不能再新建计薪组。已经存在的组仍按当前周期计算，之后的周期按机构分别计算。'), findsOneWidget);
    expect(find.text('已有组'), findsOneWidget);
    await tester.tap(find.text('管理'));
    await tester.pumpAndSettle();
    expect(find.text('计薪组 · 已有组'), findsOneWidget);
  });

  testWidgets('student reclassification requires a grade mapping, previews and moves', (tester) async {
    institution('inst-a', 'fixture.ledger.cumulative', '文小星 · 一对一', grades: ['senior_1', 'senior_2']);
    institution('inst-b', 'fixture.ledger.cumulative', '文小星 · 班课');
    final repo = AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db));
    final s = TutoringService(repo, salary: OfficialSalaryOperations(repo), clock: FixedAppClock(now))
        .upsertStudent(name: '戊', subject: '数学', gradeLevel: 'senior_2', institutionId: 'inst-a');
    repo.upsertSession(
        classId: s.id,
        scheduledAt: '2026-11-12T02:00:00.000Z',
        actualStart: '2026-11-12T02:00:00.000Z',
        status: TutoringSessionStatus.completed,
        durationMinutes: 60,
        lessonType: LessonType.regular,
        completionSnapshot: '{"gradeLevel":"senior_2"}',
        nowIso: now.toIso8601String());
    await pump(
        tester,
        StudentReclassificationPage(
            db: db, studentIds: {s.id}, sourceInstitutionId: 'inst-a', reason: '需要重新归类的学生', now: () => now));
    expect(find.text('需要重新归类的学生'), findsOneWidget);
    expect(find.text('已勾选 1 名学生'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('reclass-target')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('文小星 · 班课（规则）').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('目标机构没有以下年级'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('reclass-preview')));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.byKey(const ValueKey('reclass-apply'))).onPressed, isNull);
    await tester.tap(find.byKey(const ValueKey('reclass-grade-senior_2')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('高一').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('reclass-preview')));
    await tester.pumpAndSettle();
    expect(find.textContaining('（文小星 · 一对一 → 文小星 · 班课）'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('reclass-apply')));
    await tester.pumpAndSettle();
    expect(find.textContaining('已把 1 名学生移到「文小星 · 班课」'), findsOneWidget);
    expect(repo.classById(s.id)!.institutionId, 'inst-b');
    expect(repo.classById(s.id)!.gradeLevel, 'senior_1');
  });
}
