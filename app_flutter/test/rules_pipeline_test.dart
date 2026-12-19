import 'package:teacher_time_manager/official/salary/official_salary_operations.dart';
import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'package:teacher_time_manager/domain/services/home_dashboard_service.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_settlement.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';
import 'package:teacher_time_manager/domain/services/session_salary_sync.dart';
import 'package:teacher_time_manager/domain/services/student_hour_bonus.dart';
import 'package:teacher_time_manager/domain/services/tutoring_commands.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';

/// 规则模式（calc_mode = 'rules'）机构的客户端链路：计价键、预览与确认状态、编辑拦截、
/// 任何课型的鸽子课、结构化转化与按创建时计价、生效日期对齐、旧服务器兼容。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Database db;
  late AgendaRepository repo;
  late TutoringService service;
  late TutoringCommands commands;
  late RulesFramework rules;
  late String package;
  final clock = FixedAppClock(DateTime.utc(2026, 11, 20, 4));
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
    service = TutoringService(repo, salary: OfficialSalaryOperations(repo), clock: clock);
    commands = TutoringCommands(repo, salary: OfficialSalaryOperations(repo), clock: clock);
    rules = RulesFramework(db);
    rulesFrameworkProbe = () => true;
  });
  tearDown(() {
    rulesFrameworkProbe = null;
    db.dispose();
  });

  String hashOf(String text) =>
      (localSalaryEngine({'op': 'canonical', 'package': text})['result'] as Map)['contentHash']
          as String;

  void rulesInstitution(
      {bool withPackage = true, bool withEvents = true, String id = 'inst-r'}) {
    const t = '2026-11-01T00:00:00.000Z';
    if (withPackage) {
      db.execute(
          "INSERT INTO user_rule_packages VALUES(?, '1.0.0', ?, 'authored', NULL, ?, 0, ?, ?)",
          [pkg, hashOf(package), package, t, t]);
    }
    db.execute(
        "INSERT INTO salary_institutions(id, name, created_at, updated_at, calc_mode) VALUES(?, '规则机构', ?, ?, 'rules')",
        [id, t, t]);
    db.execute(
        "INSERT INTO salary_institution_grade_rates(institution_id, grade_level, hourly_rate, grade_label) VALUES(?, 'senior_1', 0, '高一')",
        [id]);
    db.execute(
        "INSERT INTO institution_rule_revisions VALUES('r1', ?, ?, '1.0.0', 'user', ?, '{}', '', ?)",
        [id, pkg, hashOf(package), t]);
    for (final stage in withEvents ? ['session', 'obligation', 'period'] : const <String>[]) {
      db.execute(
          "INSERT INTO institution_rule_effective_events(id, institution_id, stage, revision_id, effective_from, created_at) VALUES(?, ?, ?, 'r1', '2026-11-01', ?)",
          ['e-$stage', id, stage, t]);
    }
  }

  TutoringClass student(String name, {String institutionId = 'inst-r'}) =>
      service.upsertStudent(
          name: name, subject: '数学', gradeLevel: 'senior_1', institutionId: institutionId);

  // 经过旧算法的一致性包装写入，同时覆盖旧算法对规则模式课次的跳过。
  TutoringSession lesson(String classId, String utc, int minutes, {String? id}) =>
      withSalaryConsistency(
          repo,
          clock.now().toIso8601String(),
          () => repo.upsertSession(
              id: id,
              classId: classId,
              scheduledAt: utc,
              actualStart: utc,
              status: TutoringSessionStatus.completed,
              durationMinutes: minutes,
              lessonType: LessonType.regular,
              completionSnapshot: '{"gradeLevel":"senior_1"}',
              nowIso: clock.now().toIso8601String()));
  test('待上课周视图和月视图显示规则预计金额，不记收入', () {
    rulesInstitution();
    final c = student('待上学生');
    final pending = repo.upsertSession(
        classId: c.id, scheduledAt: '2026-11-20T04:00:00.000Z',
        status: TutoringSessionStatus.scheduled, durationMinutes: 120,
        lessonType: LessonType.regular, nowIso: clock.now().toIso8601String());
    final before = db.select('SELECT total_changes() AS n').first['n'];
    final home = HomeDashboardService(repo, salary: OfficialSalaryOperations(repo), clock: clock);
    final week = home.loadWeek(anchor: clock.now());
    final month = home.loadMonth(yearMonth: '2026-11');
    final weekly = week.days.expand((d) => d.blocks).firstWhere((b) => b.meta?.sessionId == pending.id);
    final monthly = month.days.expand((d) => d.blocks).firstWhere((b) => b.meta?.sessionId == pending.id);
    expect(weekly.meta!.salaryAmount, 180);
    expect(monthly.meta!.salaryAmount, 180);
    expect(db.select('SELECT total_changes() AS n').first['n'], before);
    expect(rules.sessionSalaries().containsKey(pending.id), isFalse);
  });
  void maintenance(void Function() action) {
    db.execute('UPDATE salary_write_guard SET maintenance = 1');
    try {
      action();
    } finally {
      db.execute('UPDATE salary_write_guard SET maintenance = 0');
    }
  }

  Map<String, Object?> row(String id) => Map.of(db.select(
      'SELECT institution_id, pricing_order_key, occurrence_timezone, occurrence_local_date, occurrence_local_time FROM tutoring_sessions WHERE id=?',
      [id]).single);

  void confirm(String sessionId, {String status = 'confirmed'}) {
    final s = rules.preview().sessions.firstWhere((x) => x['sessionId'] == sessionId);
    for (final l in (s['lines'] as List).cast<Map<String, Object?>>()) {
      db.execute(
          "INSERT INTO salary_ledger_entries(id, source_type, source_id, scope_id, period_key, line_id, amount_fen, revision_id, status, "
          "output_hash, server_revision, confirmed_at, settled_at, created_at) VALUES(?, 'session', ?, ?, ?, ?, ?, ?, ?, ?, 7, ?, ?, ?)",
          [
            'le:$sessionId:${l['lineId']}', sessionId, s['institutionId'], s['periodKey'], l['lineId'],
            l['amountFen'], s['revisionId'], status, s['outputHash'], 't',
            status == 'settled' ? 't' : null, 't',
          ]);
    }
  }

  test('a rules-mode lesson freezes institution, timezone, local date and a total pricing key', () {
    rulesInstitution();
    final s = student('甲');
    final a = lesson(s.id, '2026-11-30T17:30:00.000Z', 60);
    final b = lesson(s.id, '2026-11-30T17:30:00.000Z', 60);
    expect(row(a.id), {
      'institution_id': 'inst-r',
      'pricing_order_key': '2026-11-30T17:30:00.000Z|000000|${a.id}',
      'occurrence_timezone': 'Asia/Shanghai',
      'occurrence_local_date': '2026-12-01',
      'occurrence_local_time': '01:30',
    });
    expect(row(b.id)['pricing_order_key'], '2026-11-30T17:30:00.000Z|000001|${b.id}');
    // 改时间产生新键；账号以后改时区不改变已冻结的课次时区。
    db.execute("UPDATE user_preferences SET timezone = 'UTC'");
    lesson(s.id, '2026-11-29T17:30:00.000Z', 60, id: a.id);
    expect(row(a.id)['pricing_order_key'], '2026-11-29T17:30:00.000Z|000000|${a.id}');
    expect([
      row(a.id)['occurrence_timezone'],
      row(a.id)['occurrence_local_date'],
      row(a.id)['occurrence_local_time']
    ], ['Asia/Shanghai', '2026-11-30', '01:30']);
    // 时间不变的再次写入（例如改备注）不改写已冻结的本地时间。
    db.execute("UPDATE tutoring_sessions SET occurrence_local_time = '02:00' WHERE id = ?", [a.id]);
    lesson(s.id, '2026-11-29T17:30:00.000Z', 60, id: a.id);
    expect(row(a.id)['occurrence_local_time'], '02:00');
    // 旧算法机构的课次不写这些列。
    final legacy = repo.upsertClass(
        name: '乙',
        subject: '数学',
        gradeLevel: 'senior_1',
        institutionId: 'inst-default',
        nowIso: clock.now().toIso8601String());
    final c = lesson(legacy.id, '2026-11-02T02:00:00.000Z', 60);
    expect(row(c.id).values.every((v) => v == null), isTrue);
  });

  test('preview is provisional until the server ledger confirms it; settled entries are never rewritten', () {
    rulesInstitution();
    final s = student('甲');
    final a = lesson(s.id, '2026-11-02T02:00:00.000Z', 1170);
    final b = lesson(s.id, '2026-11-03T02:00:00.000Z', 60);
    final c = lesson(s.id, '2026-11-03T02:00:00.000Z', 60);
    var salaries = rules.sessionSalaries();
    expect([for (final id in [a.id, b.id, c.id]) salaries[id]!.previewFen], [175500, 9750, 10500]);
    expect(salaries[a.id]!.label, '待同步确认');
    // 旧算法不再为规则模式课次写薪资记录。
    expect(repo.listSalaryRecords(), isEmpty);
    expect(service.loadMonthSummary('2026-11').earnedSalary, 1755 + 97.5 + 105 + 115 + 3);

    confirm(a.id);
    salaries = rules.sessionSalaries();
    expect([salaries[a.id]!.status, salaries[a.id]!.confirmedFen], ['confirmed', 175500]);
    db.execute("UPDATE salary_ledger_entries SET status = 'settled', settled_at = 't' WHERE source_id = ?", [a.id]);
    expect(rules.sessionSalaries()[a.id]!.label, '已结算');
    expect(() => db.execute('UPDATE salary_ledger_entries SET amount_fen = 1 WHERE source_id = ?', [a.id]),
        throwsA(isA<SqliteException>()));
    // 纠正源数据：账本不变，显示为需确认调整，金额仍按已结算记录显示。
    lesson(s.id, '2026-11-02T02:00:00.000Z', 1200, id: a.id);
    salaries = rules.sessionSalaries();
    expect([salaries[a.id]!.status, salaries[a.id]!.displayFen, salaries[a.id]!.previewFen],
        ['adjustment', 175500, 180000]);
    expect(() => service.settleSalary('rules:${a.id}'), throwsA(isA<AppException>()));
  });

  test('completed lessons keep their frozen grade; server suggestions show as pending adjustments', () {
    rulesInstitution();
    final s = student('甲');
    final a = service.recordSession(
        classId: s.id,
        scheduledAt: '2026-11-02T02:00:00.000Z',
        actualStart: '2026-11-02T02:00:00.000Z',
        status: TutoringSessionStatus.completed,
        durationMinutes: 60);
    expect(jsonDecode(a.completionSnapshot!)['gradeLevel'], 'senior_1');
    expect(rules.sessionSalaries()[a.id]!.previewFen, 9000);
    // 学生升到高二：已完成的课仍按完成时的高一价格计（不会因升年级被重新计价）。
    service.upsertStudent(
        id: s.id, name: '甲', subject: '数学', gradeLevel: 'senior_2', institutionId: 'inst-r');
    expect(rules.sessionSalaries()[a.id]!.previewFen, 9000);
    final b = lesson(s.id, '2026-11-03T02:00:00.000Z', 60);
    db.execute("UPDATE tutoring_sessions SET completion_snapshot = '{}' WHERE id = ?", [b.id]);
    expect(rules.sessionSalaries()[b.id]!.previewFen, 10000);
    // 另一台设备迟到的修改由服务器形成调整建议，同步到本机后显示「需确认调整」。
    confirm(a.id);
    expect(rules.sessionSalaries()[a.id]!.status, 'confirmed');
    db.execute(
        "INSERT INTO salary_adjustment_suggestions(id, source_type, source_id, scope_id, period_key, line_id, entry_id, current_fen, expected_fen, reason, status, created_at, updated_at) "
        "VALUES('sg1', 'session', ?, 'inst-r', '2026-11', 'regular', ?, 9000, 10000, '期间已锁定后源数据已变化', 'open', 't', 't')",
        [a.id, 'le:${a.id}:regular']);
    expect(rules.sessionSalaries()[a.id]!.label, '需确认调整');
    expect(rules.openSuggestions().single['expected_fen'], 10000);
  });

  test('missing or unverifiable rule content blocks editing but keeps confirmed amounts visible', () {
    rulesInstitution(withPackage: false);
    expect(() => student('新学生'),throwsA(isA<AppException>()));
    // 已有学生在规则缓存丢失后仍可查看；新增学生不能绕过缺价校验。
    final s = repo.upsertClass(name:'甲',subject:'数学',gradeLevel:'senior_1',
        institutionId:'inst-r',nowIso:clock.now().toIso8601String());
    expect(() => lesson(s.id, '2026-11-02T02:00:00.000Z', 60),
        throwsA(isA<AppException>().having((e) => e.message, 'message', contains('规则版本未下载或校验失败'))));
    db.execute(
        "INSERT INTO user_rule_packages VALUES(?, '1.0.0', ?, 'authored', NULL, ?, 0, 't', 't')",
        [pkg, hashOf(package), package.replaceFirst('"trialFlat", "label": "试听课单价", "type": "money", "default": 30', '"trialFlat", "label": "试听课单价", "type": "money", "default": 31')]);
    expect(() => lesson(s.id, '2026-11-02T02:00:00.000Z', 60), throwsA(isA<AppException>()));
    // 生效日前（冻结范围）的课不受影响。
    final before = lesson(s.id, '2026-10-20T02:00:00.000Z', 60);
    expect(rules.sessionSalaries()[before.id]!.status, 'frozen');
    // 联网补齐（同步写入）正确内容后恢复编辑。
    maintenance(() => db.execute('UPDATE user_rule_packages SET content = ?', [package]));
    final a = lesson(s.id, '2026-11-02T02:00:00.000Z', 60);
    confirm(a.id);
    // 换设备后缓存损坏：只显示已确认金额，不能编辑。
    maintenance(() => db.execute('UPDATE user_rule_packages SET content = ?', ['{}']));
    expect(() => lesson(s.id, '2026-11-02T02:00:00.000Z', 90, id: a.id), throwsA(isA<AppException>()));
    final shown = rules.sessionSalaries()[a.id]!;
    expect([shown.status, shown.displayFen], ['blocked', 9000]);
  }, skip: false);

  test('any lesson type may be a no-show under rules; legacy institutions cannot start new trials', () {
    expect(
        () => service.recordTrialSession(
            studentName: '旧试听',
            gradeLevel: 'senior_1',
            scheduledAt: '2026-11-04T02:00:00.000Z',
            institutionId: 'inst-default'),
        throwsA(isA<AppException>()));
    rulesInstitution();
    final trial = service.recordTrialSession(
        studentName: '新试听', gradeLevel: 'senior_1', scheduledAt: '2026-11-04T02:00:00.000Z', institutionId: 'inst-r');
    final done = commands.markTrialCompleted(trial.id, noShow: true);
    expect(jsonDecode(done.completionSnapshot!)['attendance'], 'no_show');
    // 规则包按本课型正常金额（试听一口价 30）× 50%。
    expect(rules.sessionSalaries()[trial.id]!.previewFen, 1500);
    final s = student('甲');
    final regular = service.recordSession(
        classId: s.id,
        scheduledAt: '2026-11-05T02:00:00.000Z',
        actualStart: '2026-11-05T02:00:00.000Z',
        status: TutoringSessionStatus.completed,
        durationMinutes: 60,
        noShow: true);
    expect(rules.sessionSalaries()[regular.id]!.previewFen, 4500);
  });

  test('a rules-mode conversion is a structured obligation priced with the conversion-time snapshot', () {
    rulesInstitution();
    final trial = service.recordTrialSession(
        studentName: '新签', gradeLevel: 'senior_1', scheduledAt: '2026-11-03T02:00:00.000Z', institutionId: 'inst-r');
    commands.markTrialCompleted(trial.id);
    final converted = service.convertTrialToStudent(
        trialSessionId: trial.id, studentName: '新签', gradeLevel: 'senior_1', institutionId: 'inst-r');
    final notes = repo.sessionById(trial.id)!.notes;
    expect(notes, contains('转化→${converted.id}'));
    expect(notes, isNot(contains('奖励待')));
    expect((jsonDecode(repo.sessionById(trial.id)!.completionSnapshot!)['conversion'] as Map)['toClassId'], converted.id);
    // 读取首页看板与旧补发流程都不为规则模式学生写奖励课。
    withSalaryConsistency(repo, clock.now().toIso8601String(), () {});
    // 转化发生在 11-20（当前时间），之后的第一节正式课兑现。
    final next = lesson(converted.id, '2026-11-25T02:00:00.000Z', 60);
    expect(repo.listSessions(classId: converted.id).map((x) => x.id), [next.id]);
    final redemption = rules.preview().redemptions.single;
    expect([redemption['sessionId'], redemption['totalFen'], redemption['revisionId']], [next.id, 18000, 'r1']);
    expect(service.loadMonthSummary('2026-11').earnedSalary, 30 + 90 + 180 + 1);
    service.cancelTrialConversion(trial.id);
    expect(rules.preview().redemptions, isEmpty);
    // 选择「不发奖励」的转化不交给规则包：没有权益，也没有兑现。
    final quiet = service.recordTrialSession(
        studentName: '扩科', gradeLevel: 'senior_1', scheduledAt: '2026-11-04T02:00:00.000Z', institutionId: 'inst-r');
    commands.markTrialCompleted(quiet.id);
    final noReward = service.convertTrialToStudent(
        trialSessionId: quiet.id, studentName: '扩科', gradeLevel: 'senior_1', institutionId: 'inst-r',
        grantConversionReward: false);
    lesson(noReward.id, '2026-11-26T02:00:00.000Z', 60);
    expect(rules.preview().obligations, isEmpty);
    expect(rules.preview().redemptions, isEmpty);
  });

  test('reward follows the first formal lesson after the trial, not the conversion click', () {
    rulesInstitution();
    final trial = service.recordTrialSession(
        studentName: '新签', gradeLevel: 'senior_1', scheduledAt: '2026-11-03T02:00:00.000Z', institutionId: 'inst-r');
    commands.markTrialCompleted(trial.id);
    final converted = service.convertTrialToStudent(
        trialSessionId: trial.id, studentName: '新签', gradeLevel: 'senior_1', institutionId: 'inst-r');
    // 试听是 11-03，转化按钮在 11-20。11-01 在试听之前不算；11-10 已经上完，就是第一节正式课。
    lesson(converted.id, '2026-11-01T02:00:00.000Z', 60);
    final first = lesson(converted.id, '2026-11-10T02:00:00.000Z', 60);
    lesson(converted.id, '2026-11-25T02:00:00.000Z', 60);
    final redemption = rules.preview().redemptions.single;
    expect(redemption['sessionId'], first.id);

    final expand = service.recordTrialSession(
        studentName: '扩科', gradeLevel: 'senior_1', scheduledAt: '2026-11-04T02:00:00.000Z',
        institutionId: 'inst-r', trialKind: trialKindExpand);
    commands.markTrialCompleted(expand.id);
    final expanded = service.convertTrialToStudent(
        trialSessionId: expand.id, studentName: '扩科', gradeLevel: 'senior_1', institutionId: 'inst-r');
    lesson(expanded.id, '2026-11-12T02:00:00.000Z', 60);
    expect(rules.preview().redemptions.where((r) => r['sessionId'] != first.id), isEmpty);
  });

  test('a “today” parameter change switches lessons today and the fixed period at the next boundary', () {
    rulesInstitution(withEvents: false);
    final first = rules.applyRuleRevision(
        institutionId: 'inst-r', packageId: pkg, version: '1.0.0', packageSource: 'user',
        contentHash: hashOf(package), params: {}, choice: RuleEffectiveChoice.monthStart,
        now: DateTime.utc(2026, 11, 3, 4));
    final second = rules.applyRuleRevision(
        institutionId: 'inst-r', packageId: pkg, version: '1.0.0', packageSource: 'user',
        contentHash: hashOf(package),
        params: {'grades': {'senior_1': {'hourly': 120, 'rewardHours': 2}}},
        choice: RuleEffectiveChoice.today, now: DateTime.utc(2026, 11, 10, 4));
    final events = [
      for (final r in db.select(
          'SELECT stage, revision_id, effective_from, supersedes_event_id FROM institution_rule_effective_events ORDER BY created_at, stage'))
        [r['stage'], r['revision_id'] == second ? 'new' : r['revision_id'] == first ? 'first' : 'r1', r['effective_from'], r['supersedes_event_id'] != null]
    ];
    expect(events, containsAll([
      ['session', 'first', '2026-11-01', false],
      ['period', 'first', '2026-11-01', false],
      ['session', 'new', '2026-11-10', false],
      ['obligation', 'new', '2026-11-10', false],
      ['period', 'new', '2026-12-01', false],
    ]));
    final s = student('甲');
    final early = lesson(s.id, '2026-11-05T02:00:00.000Z', 60);
    final late = lesson(s.id, '2026-11-12T02:00:00.000Z', 60);
    final december = lesson(s.id, '2026-12-02T02:00:00.000Z', 60);
    final preview = rules.preview();
    Map<String, Object?> session(String id) => preview.sessions.firstWhere((x) => x['sessionId'] == id);
    expect([session(early.id)['totalFen'], session(late.id)['totalFen']], [9000, 12000]);
    expect([for (final p in preview.periods) [p['periodKey'], p['revisionId']]],
        unorderedEquals([['2026-11', first], ['2026-12', second]]));
    expect(session(december.id)['revisionId'], second);
    expect(() => rules.applyRuleRevision(
        institutionId: 'inst-r', packageId: pkg, version: '1.0.0', packageSource: 'user',
        contentHash: hashOf(package), params: {}, choice: RuleEffectiveChoice.requiredMonth,
        now: DateTime.utc(2026, 11, 10)), throwsA(isA<AppException>()));
  });

  test('against an old server the pipeline stays provisional and settlement reports the missing endpoint', () async {
    rulesInstitution();
    final s = student('甲');
    final a = lesson(s.id, '2026-11-02T02:00:00.000Z', 60);
    expect(rules.sessionSalaries()[a.id]!.status, 'provisional');
    expect(db.select('SELECT COUNT(*) AS n FROM salary_ledger_entries').single['n'], 0);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response
        ..statusCode = 404
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'message': '接口不存在'}));
      await request.response.close();
    });
    final client = CloudClient('http://127.0.0.1:${server.port}');
    await HttpOverrides.runWithHttpOverrides(
        () => expectLater(RulesSettlementClient(client).settleSession(a.id),
            throwsA(isA<AppException>().having((e) => e.message, 'message', contains('尚未支持')))),
        _RealHttpOverrides());
  });
}

class _RealHttpOverrides extends HttpOverrides {}


