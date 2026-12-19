import 'package:teacher_time_manager/official/salary/official_salary_operations.dart';
import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/models/custom_task.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';
import 'package:teacher_time_manager/domain/services/custom_task_service.dart';
import 'package:teacher_time_manager/domain/services/home_dashboard_service.dart';
import 'package:teacher_time_manager/domain/services/institution_salary.dart';
import 'package:teacher_time_manager/domain/services/tutoring_dashboard_metrics.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';
import 'package:teacher_time_manager/domain/services/tutoring_stats_period.dart';
import 'package:teacher_time_manager/domain/services/week_agenda_layout.dart';
import 'package:teacher_time_manager/modules/home/ui/date_key_hit.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Database db;
  late AgendaRepository repo;
  late TutoringService students;
  late CustomTaskService tasks;
  late String package;
  const pkg = 'fixture.ledger.cumulative';

  setUpAll(() async => applyWorkaroundToOpenSqlite3OnOldAndroidVersions());

  setUp(() async {
    final root = findRepoRoot()!;
    package = File(p.join(root.path, 'server', 'test', 'fixtures', 'salary-ledger',
            'cumulative.ttmrule'))
        .readAsStringSync();
    db = sqlite3.openInMemory();
    const MigrationRunner().run(db, await FilesystemMigrationSource(root).loadAll());
    repo = AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db));
    students = TutoringService(repo, salary: OfficialSalaryOperations(repo), clock: FixedAppClock(DateTime.utc(2026, 3, 10)));
    tasks = CustomTaskService(repo, clock: FixedAppClock(DateTime(2026, 3, 10, 9)));
    rulesFrameworkProbe = null;
  });

  tearDown(() {
    rulesFrameworkProbe = null;
    db.dispose();
  });

  String hashOf(String text) =>
      (localSalaryEngine({'op': 'canonical', 'package': text})['result'] as Map)['contentHash']
          as String;

  void rulesInstitution({String id = 'inst-r', String revisionId = 'r1', bool visible = true}) {
    const t = '2026-03-01T00:00:00.000Z';
    db.execute(
      "INSERT OR IGNORE INTO user_rule_packages VALUES(?, '1.0.0', ?, 'authored', NULL, ?, 0, ?, ?)",
      [pkg, hashOf(package), package, t, t],
    );
    db.execute(
      "INSERT INTO salary_institutions(id, name, created_at, updated_at, calc_mode, user_visible) "
      "VALUES(?, '规则机构', ?, ?, 'rules', ?)",
      [id, t, t, visible ? 1 : 0],
    );
    db.execute(
      "INSERT INTO salary_institution_grade_rates(institution_id, grade_level, hourly_rate, grade_label) "
      "VALUES(?, 'senior_1', 0, '高一')",
      [id],
    );
    db.execute(
      "INSERT INTO institution_rule_revisions VALUES(?, ?, ?, '1.0.0', 'user', ?, '{}', '', ?)",
      [revisionId, id, pkg, hashOf(package), t],
    );
    for (final stage in ['session', 'obligation', 'period']) {
      db.execute(
        "INSERT INTO institution_rule_effective_events(id, institution_id, stage, revision_id, effective_from, created_at) "
        "VALUES(?, ?, ?, ?, '2026-03-01', ?)",
        ['e-$id-$stage', id, stage, revisionId, t],
      );
    }
  }

  test('未安装探测时，不能绕过规则机构约束，自定义时薪可以不选机构', () {
    expect(
      () => students.upsertStudent(name: '旧路径', gradeLevel: 'senior_1'),
      throwsA(isA<AppException>()),
    );
    final custom = students.upsertStudent(
      name: '自定义',
      gradeLevel: 'senior_1',
      customHourlyRate: 120,
    );
    expect(custom.institutionId, isNull);
  });

  test('没有可用规则机构时禁止新增，指定旧机构也不回退', () {
    rulesFrameworkProbe = () => true;
    expect(
      () => students.upsertStudent(name: '甲', gradeLevel: 'senior_1'),
      throwsA(isA<AppException>().having(
        (error) => error.message,
        'message',
        newStudentNeedsRulesInstitutionMessage,
      )),
    );
    expect(
      () => students.upsertStudent(
        name: '乙',
        gradeLevel: 'senior_1',
        institutionId: defaultInstitutionId,
      ),
      throwsA(isA<AppException>().having(
        (error) => error.message,
        'message',
        newStudentNeedsRulesInstitutionMessage,
      )),
    );
    expect(repo.listClasses().where((item) => item.name == '甲' || item.name == '乙'), isEmpty);
  });

  test('规则框架无法确认时明确提示，不回退旧机构', () {
    rulesFrameworkProbe = () => false;
    rulesInstitution();
    expect(
      () => students.upsertStudent(name: '丙', gradeLevel: 'senior_1', institutionId: 'inst-r'),
      throwsA(isA<AppException>().having(
        (error) => error.message,
        'message',
        rulesInstitutionUnconfirmedMessage,
      )),
    );
    expect(repo.listClasses().where((item) => item.name == '丙'), isEmpty);
  });

  test('有效规则机构可以挂新学生，自定义单价仍按自定义计价并保留机构', () {
    rulesFrameworkProbe = () => true;
    rulesInstitution();
    final gradeStudent = students.upsertStudent(name: '按规则', gradeLevel: 'senior_1');
    expect(gradeStudent.institutionId, 'inst-r');
    final custom = students.upsertStudent(
      name: '自定义',
      gradeLevel: 'senior_1',
      institutionId: 'inst-r',
      customHourlyRate: 180,
    );
    expect(custom.institutionId, 'inst-r');
    expect(custom.customHourlyRate, 180);
    expect(
      studentSidebarInstitutionKey(
        institutionId: custom.institutionId,
        customHourlyRate: custom.customHourlyRate,
      ),
      'inst-r',
    );
    expect(
      () => students.upsertStudent(
        name: '旧机构',
        gradeLevel: 'senior_1',
        institutionId: defaultInstitutionId,
      ),
      throwsA(isA<AppException>().having(
        (error) => error.message,
        'message',
        newStudentLegacyInstitutionMessage,
      )),
    );
  });

  test('多家规则机构时未指定必须选择，已有学生更新不改绑', () {
    rulesFrameworkProbe = () => true;
    rulesInstitution();
    rulesInstitution(id: 'inst-r2', revisionId: 'r2');
    expect(
      () => students.upsertStudent(name: '未选', gradeLevel: 'senior_1'),
      throwsA(isA<AppException>().having(
        (error) => error.message,
        'message',
        newStudentChooseRulesInstitutionMessage,
      )),
    );
    final legacy = repo.upsertClass(
      name: '历史学生',
      subject: '',
      gradeLevel: 'senior_1',
      institutionId: defaultInstitutionId,
      nowIso: '2026-03-01T00:00:00.000Z',
    );
    rulesFrameworkProbe = () => true;
    final updated = students.upsertStudent(
      id: legacy.id,
      name: '历史学生',
      gradeLevel: 'senior_1',
      subject: '数学',
    );
    expect(updated.institutionId, defaultInstitutionId);
  });

  test('机构学生改成自定义时薪后仍保留机构，未传机构也不改绑', () {
    rulesFrameworkProbe = () => true;
    rulesInstitution();
    final student = students.upsertStudent(
      name: '机构生',
      gradeLevel: 'senior_1',
      institutionId: 'inst-r',
    );
    final kept = students.upsertStudent(
      id: student.id,
      name: '机构生',
      gradeLevel: 'senior_1',
      institutionId: 'inst-r',
      customHourlyRate: 160,
    );
    expect(kept.institutionId, 'inst-r');
    expect(kept.customHourlyRate, 160);
    final omitted = students.upsertStudent(
      id: student.id,
      name: '机构生',
      gradeLevel: 'senior_1',
      customHourlyRate: 160,
    );
    expect(omitted.institutionId, 'inst-r');
    expect(
      studentSidebarInstitutionKey(
        institutionId: omitted.institutionId,
        customHourlyRate: omitted.customHourlyRate,
      ),
      'inst-r',
    );
  });

  test('自定义时薪学生可以明确改成不选机构，无机构自定义仍归入自定义单价', () {
    rulesFrameworkProbe = () => true;
    rulesInstitution();
    final student = students.upsertStudent(
      name: '可脱离',
      gradeLevel: 'senior_1',
      institutionId: 'inst-r',
      customHourlyRate: 120,
    );
    final unassigned = students.upsertStudent(
      id: student.id,
      name: '可脱离',
      gradeLevel: 'senior_1',
      institutionId: '',
      customHourlyRate: 120,
    );
    expect(unassigned.institutionId, isNull);
    expect(unassigned.customHourlyRate, 120);
    expect(
      studentSidebarInstitutionKey(
        institutionId: unassigned.institutionId,
        customHourlyRate: unassigned.customHourlyRate,
      ),
      customInstitutionKey,
    );
  });

  test('历史引用和新增学生不会把已隐藏的旧机构重新显示', () {
    db.execute("UPDATE salary_institutions SET user_visible = 0 WHERE id = ?", [defaultInstitutionId]);
    repo.upsertClass(
      name: '历史学生',
      subject: '',
      gradeLevel: 'senior_1',
      institutionId: defaultInstitutionId,
      nowIso: '2026-03-01T00:00:00.000Z',
    );
    expect(
      db.select('SELECT user_visible FROM salary_institutions WHERE id = ?', [defaultInstitutionId]).first['user_visible'],
      0,
    );
    rulesInstitution(id: 'inst-hidden', revisionId: 'rh', visible: false);
    repo.upsertClass(
      name: '规则学生',
      subject: '',
      gradeLevel: 'senior_1',
      institutionId: 'inst-hidden',
      nowIso: '2026-03-01T00:00:00.000Z',
    );
    expect(
      db.select('SELECT user_visible FROM salary_institutions WHERE id = ?', ['inst-hidden']).first['user_visible'],
      1,
    );
    expect(
      db.select('SELECT user_visible FROM salary_institutions WHERE id = ?', [defaultInstitutionId]).first['user_visible'],
      0,
    );
  });

  test('任务薪资只按计划日期计入已完成金额，修改和删除会更新月份', () {
    expect(
      () => tasks.upsert(
        typeLabel: '事务',
        title: '负数',
        scheduledAt: combineLocalDateAndTime('2026-03-10', '09:00'),
        durationMinutes: 30,
        salaryAmount: -1,
      ),
      throwsA(isA<AppException>()),
    );
    final empty = tasks.upsert(
      typeLabel: '事务',
      title: '无薪',
      scheduledAt: combineLocalDateAndTime('2026-03-10', '09:00'),
      durationMinutes: 30,
      salaryAmount: 0,
    );
    expect(empty.salaryAmount, isNull);
    expect(empty.payableSalary, 0);

    final done = tasks.upsert(
      typeLabel: '事务',
      title: '已完成',
      scheduledAt: combineLocalDateAndTime('2026-03-10', '10:00'),
      durationMinutes: 90,
      status: CustomTaskStatus.done,
      salaryAmount: 80,
    );
    final planned = tasks.upsert(
      typeLabel: '事务',
      title: '未完成',
      scheduledAt: combineLocalDateAndTime('2026-03-12', '10:00'),
      durationMinutes: 60,
      salaryAmount: 50,
    );
    var march = students.loadMonthSummary('2026-03');
    expect(march.earnedSalary, 80);
    expect(march.projectedSalary, 130);
    expect(march.taskSalaries.map((item) => item.title), containsAll(['已完成', '未完成']));
    expect(students.loadMonthSummary('2026-04').earnedSalary, 0);

    tasks.upsert(
      id: done.id,
      typeLabel: done.typeLabel,
      title: done.title,
      scheduledAt: combineLocalDateAndTime('2026-04-02', '10:00'),
      durationMinutes: done.durationMinutes,
      status: CustomTaskStatus.done,
      salaryAmount: 80,
    );
    expect(students.loadMonthSummary('2026-03').earnedSalary, 0);
    expect(students.loadMonthSummary('2026-04').earnedSalary, 80);

    tasks.upsert(
      id: done.id,
      typeLabel: done.typeLabel,
      title: done.title,
      scheduledAt: combineLocalDateAndTime('2026-03-10', '10:00'),
      durationMinutes: done.durationMinutes,
      status: CustomTaskStatus.done,
      salaryAmount: 100,
    );
    tasks.delete(planned.id);
    march = students.loadMonthSummary('2026-03');
    expect(march.earnedSalary, 100);
    expect(march.projectedSalary, 100);
    expect(march.taskSalaries, hasLength(1));

    final pair = tasks.createOnDates(
      typeLabel: '事务',
      title: '重复',
      dates: const ['2026-03-11', '2026-03-18'],
      startTime: '08:00',
      durationMinutes: 20,
      salaryAmount: 30,
    );
    for (final item in pair) {
      tasks.upsert(
        id: item.id,
        typeLabel: item.typeLabel,
        title: item.title,
        scheduledAt: item.scheduledAt,
        durationMinutes: item.durationMinutes,
        status: CustomTaskStatus.done,
        salaryAmount: item.salaryAmount,
      );
    }
    expect(students.loadMonthSummary('2026-03').earnedSalary, 160);

    final metrics = buildTutoringDashboardMetrics(
      repo: repo,
      period: const TutoringStatsPeriod(scope: TutoringStatsScope.month, value: '2026-03'),
    );
    expect(metrics.earnedSalary, 160);
    expect(metrics.projectedSalary, 160);
    expect(metrics.earnedHours, 0);
    expect(
      metrics.earnedSalaryBreakdown.any((row) => row.label == '任务薪资' && row.formal.salary == 160),
      isTrue,
    );

    final month = HomeDashboardService(repo, salary: OfficialSalaryOperations(repo), clock: FixedAppClock(DateTime(2026, 3, 10))).loadMonth(yearMonth: '2026-03');
    final blocks = [for (final day in month.days) ...day.blocks];
    expect(blocks.where((block) => block.id == 'custom:${done.id}'), hasLength(1));
    expect(blockSalaryLabel(blocks.firstWhere((block) => block.id == 'custom:${done.id}')), '¥100.00');
    expect(
      blockSalaryLabel(AgendaBlock(
        id: 'custom:zero',
        title: '无',
        start: '2026-03-10T01:00:00.000Z',
        end: '2026-03-10T02:00:00.000Z',
        category: AgendaCategory.custom,
        meta: const AgendaBlockMeta(salaryAmount: 0),
      )),
      isNull,
    );
  });

  test('日期按键区域首尾和相邻边界互不重叠', () {
    expect(contiguousKeyIndex(0, 70, 7), 0);
    expect(contiguousKeyIndex(9.99, 70, 7), 0);
    expect(contiguousKeyIndex(10, 70, 7), 1);
    expect(contiguousKeyIndex(69.99, 70, 7), 6);
    expect(contiguousKeyIndex(70, 70, 7), -1);
    expect(contiguousKeyIndex(-0.1, 70, 7), -1);
    expect(contiguousKeyIndex(40, 140, 7), 2);
  });
}
