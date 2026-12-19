import 'package:teacher_time_manager/official/salary/official_salary_operations.dart';
import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' hide Row;
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/institution_salary_panel.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/rules_institution_dialogs.dart';

/// 云端是否支持规则框架以服务器在 bootstrap 中声明的同步列为准（record-sync-columns.json）：
/// 旧服务器上规则机构入口禁用、新账号沿用旧算法流程（隐藏的内置种子可选），新服务器上按规则包流程。
void main() {
  late Database db;
  late Directory temp;
  late AgendaRepository repo;
  late TutoringService tutoring;

  setUp(() async {
    db = sqlite3.openInMemory();
    const MigrationRunner().run(db, await FilesystemMigrationSource(findRepoRoot()!).loadAll());
    temp = Directory.systemTemp.createTempSync('ttm-rules-support-');
    repo = AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db));
    tutoring = TutoringService(repo, salary: OfficialSalaryOperations(repo), clock: FixedAppClock(DateTime.utc(2026, 11, 20, 4)));
  });
  tearDown(() {
    rulesFrameworkProbe = null;
    db.dispose();
    temp.deleteSync(recursive: true);
  });

  File columnsFile([Map<String, Object?>? columns]) {
    final file = File(p.join(temp.path, 'record-sync-columns.json'));
    if (columns != null) file.writeAsStringSync(jsonEncode({'schema': 51, 'columns': columns}));
    return file;
  }

  const framework = {
    'salary_institutions': ['id', 'name', 'official_institution_id', 'calculation_group_id', 'calc_mode', 'user_visible'],
    'institution_rule_revisions': ['id', 'package_id'],
    'institution_rule_effective_events': ['id', 'stage'],
    'user_rule_packages': ['package_id', 'version'],
  };

  test('support is decided by the columns the server declared, never guessed', () {
    expect(rulesFrameworkDeclaredBy(columnsFile()), isFalse, reason: '旧服务器不声明列，文件不存在');
    expect(rulesFrameworkDeclaredBy(columnsFile({'salary_institutions': ['id', 'name']})), isFalse,
        reason: '结构 49 的视图没有 calc_mode');
    expect(rulesFrameworkDeclaredBy(columnsFile({...framework}..remove('institution_rule_revisions'))),
        isFalse);
    expect(rulesFrameworkDeclaredBy(columnsFile(framework)), isTrue);
    File(p.join(temp.path, 'record-sync-columns.json')).writeAsStringSync('{broken');
    expect(rulesFrameworkDeclaredBy(columnsFile()), isFalse);
  });

  test('old server: no onboarding, no legacy fallback, rules institutions cannot be created', () {
    final file = columnsFile();
    rulesFrameworkProbe = () => rulesFrameworkDeclaredBy(file);
    expect(RulesInstitutionService.frameworkSupported, isFalse);
    expect(RulesInstitutionService.needsOnboarding(db), isFalse);
    expect(RulesInstitutionService.pickableInstitutions(repo), isEmpty);
    final service = RulesInstitutionService(db);
    expect(() => service.importUserPackage('{}'),
        throwsA(isA<AppException>().having((e) => e.message, 'message', rulesUnsupportedReason)));

    expect(
      () => tutoring.upsertStudent(
          name: '甲', subject: '数学', gradeLevel: 'senior_1', institutionId: 'inst-default'),
      throwsA(isA<AppException>().having(
        (e) => e.message,
        'message',
        rulesInstitutionUnconfirmedMessage,
      )),
    );
    final custom = tutoring.upsertStudent(
      name: '自定义',
      subject: '数学',
      gradeLevel: 'senior_1',
      customHourlyRate: 100,
    );
    expect(custom.institutionId, isNull);
  });

  test('new server: hidden seeds are not offered and onboarding is required', () {
    final file = columnsFile(framework);
    rulesFrameworkProbe = () => rulesFrameworkDeclaredBy(file);
    expect(RulesInstitutionService.frameworkSupported, isTrue);
    expect(RulesInstitutionService.needsOnboarding(db), isTrue);
    expect(RulesInstitutionService.pickableInstitutions(repo), isEmpty);
  });

  Future<void> pump(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(1600, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: child))));
    await tester.pumpAndSettle();
  }

  TextButton button(WidgetTester tester, String label) => tester.widget<TextButton>(
      find.ancestor(of: find.text(label), matching: find.byWidgetPredicate((w) => w is TextButton)));

  testWidgets('old server greys out the rules entries with the reason and does not restore legacy create', (tester) async {
    rulesFrameworkProbe = () => false;
    await pump(tester,
        InstitutionSalaryPanel(service: tutoring, institutions: const [], onChanged: () {}));
    expect(button(tester, '加入官方机构').onPressed, isNull);
    expect(button(tester, '新建规则机构').onPressed, isNull);
    expect(button(tester, '规则包分享').onPressed, isNull);
    expect(button(tester, '投稿为官方').onPressed, isNull);
    expect(button(tester, '计薪组').onPressed, isNull);
    expect(button(tester, '用 AI 制作规则').onPressed, isNotNull,
        reason: '旧服务器上仍可先制作、检查并导出规则包，保存在对话框内按 D55 禁用');
    expect(find.textContaining(rulesUnsupportedReason), findsWidgets);
    expect(find.text('新建机构'), findsNothing);

    late BuildContext ctx;
    await pump(tester, Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    }));
    expect(await ensureRulesOnboarding(ctx, db), isTrue);
    await tester.pump();
    expect(find.text('先选择机构与计薪规则'), findsNothing);
  });

  testWidgets('new server enables the rules entries; new accounts only use the rules flow', (tester) async {
    rulesFrameworkProbe = () => true;
    await pump(tester,
        InstitutionSalaryPanel(service: tutoring, institutions: const [], onChanged: () {}));
    expect(button(tester, '加入官方机构').onPressed, isNotNull);
    expect(button(tester, '新建规则机构').onPressed, isNotNull);
    for (final label in ['用 AI 制作规则', '规则包分享', '投稿为官方', '计薪组', '学生归类']) {
      expect(button(tester, label).onPressed, isNotNull, reason: label);
    }
    expect(find.textContaining(rulesUnsupportedReason), findsNothing);
    expect(find.text('新建机构'), findsNothing);
  });
}
