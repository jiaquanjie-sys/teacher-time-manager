import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/salary_framework/official_rule_cache.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_migration.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_migration_api.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/services/cloud_membership.dart';
import 'package:teacher_time_manager/domain/services/record_sync_store.dart';
import 'package:teacher_time_manager/domain/services/session_salary_sync.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';
import 'package:teacher_time_manager/modules/settings/ui/app_update_panel.dart';
import 'package:teacher_time_manager/modules/settings/ui/rule_migration_wizard.dart';

import 'support/official_rule_fixture.dart';

/// 服务器替身：记录调用，按协议应答。
class _FakeApi extends RuleMigrationApi {
  _FakeApi() : super(CloudClient('http://127.0.0.1:9'));
  final calls = <String>[];
  final reports = <Map<String, dynamic>>[];
  Map<String, dynamic>? committed;
  bool failReport = false;

  @override
  Future<Map<String, dynamic>?> status() async {
    calls.add('status');
    return {'supported': true, 'stateVersion': 0};
  }

  @override
  Future<Map<String, dynamic>> begin(
      {required String idempotencyKey, required int stateVersion, required String device, String kind = 'switch'}) async {
    calls.add('begin');
    return {
      'operation': {'operationId': 'mig-widget-000000000001', 'status': 'prepared'},
      'stateVersion': 0
    };
  }

  @override
  Future<Map<String, dynamic>> uploadBackup(
      {required String operationId, required String keyId, required Uint8List sealed}) async {
    calls.add('backup');
    return {'id': 'b', 'keyId': keyId};
  }

  @override
  Future<Map<String, dynamic>> commit(Map<String, dynamic> body) async {
    calls.add('commit');
    committed = body;
    return {
      'generation': body['generation'],
      'operationId': body['operationId'],
      'revision': 2,
      'records': [for (final r in body['records'] as List) {...(r as Map), 'version': 1}],
    };
  }

  @override
  Future<Map<String, dynamic>> report(Map<String, dynamic> report) async {
    calls.add('report');
    if (failReport) throw CloudFailure('无法连接云端，请检查网络后重试');
    reports.add(report);
    return {'id': report['id'], 'duplicate': false};
  }

  @override
  Future<void> abandon(String operationId) async => calls.add('abandon');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Database db;
  late Directory temp;
  late OfficialRulePackCache cache;
  final now = DateTime.utc(2026, 11, 6, 4);

  setUp(() async {
    db = sqlite3.openInMemory();
    const MigrationRunner().run(db, await FilesystemMigrationSource(findRepoRoot()!).loadAll());
    temp = Directory.systemTemp.createTempSync('ttm-migration-wizard-');
    final signer = TestRuleSigner();
    cache = OfficialRulePackCache(Directory(p.join(temp.path, 'rule-packs', 'official')), trustedKeys: [signer.trusted]);
    for (final id in ['official.wenxiaoxing-parttime', 'official.grade-hourly', 'official.grade-hourly-overtime', 'official.ruixue']) {
      cache.store(officialRelease(signer, officialPackText(id), institution: 'generic'));
    }
    officialRuleCache = cache;
    rulesFrameworkProbe = () => true;
    final repo = AgendaRepository(db);
    final tutoring = TutoringService(repo, clock: FixedAppClock(now));
    final a = tutoring.upsertStudent(name: '学生甲', subject: '数学', gradeLevel: 'senior_1', institutionId: 'inst-default');
    for (final utc in ['2026-10-20T02:00:00.000Z', '2026-11-02T02:00:00.000Z']) {
      final s = withSalaryConsistency(
          repo,
          now.toIso8601String(),
          () => repo.upsertSession(
              classId: a.id,
              scheduledAt: utc,
              actualStart: utc,
              status: TutoringSessionStatus.completed,
              durationMinutes: 60,
              lessonType: LessonType.regular,
              completionSnapshot: '{"gradeLevel":"senior_1"}',
              nowIso: now.toIso8601String()));
      syncSessionSalaryRecord(repo: repo, session: s, tutoringClass: a, nowIso: now.toIso8601String());
    }
  });
  tearDown(() {
    officialRuleCache = null;
    rulesFrameworkProbe = null;
    db.dispose();
    try {
      temp.deleteSync(recursive: true);
    } catch (_) {}
  });

  RecordSyncStore store() {
    final keys = <String, List<String>>{}, columns = <String, List<String>>{};
    for (final t in migrationTables) {
      final info = db.select('PRAGMA table_info("$t")');
      keys[t] = [for (final c in info.where((c) => (c['pk'] as int) > 0).toList()..sort((x, y) => (x['pk'] as int).compareTo(y['pk'] as int))) c['name'] as String];
      columns[t] = [for (final c in info) c['name'] as String];
    }
    final s = RecordSyncStore(db)..install(keys, serverColumns: columns);
    db.execute("UPDATE sync_meta SET generation = 'g1'");
    db.execute('DELETE FROM sync_journal');
    return s;
  }

  Future<void> tapAndWait(WidgetTester tester, String text) async {
    await tester.runAsync(() async {
      await tester.tap(find.text(text));
      for (var i = 0; i < 40; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        await tester.pump();
      }
    });
    await tester.pump();
  }

  testWidgets('walks through backup, institutions, attribution, compare and switch; report upload', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = _FakeApi();
    final sync = store();
    var applied = false;
    final host = RuleMigrationHost(
      db: db,
      dataDir: temp.path,
      api: api,
      store: () => sync,
      need: const RuleMigrationNeed(supported: true, needed: true, reason: '账号尚未切换到规则包框架'),
      canWrite: () => true,
      syncNow: () async {},
      backupLocal: () async => p.join(temp.path, 'recovery', 'x'),
      applyReceipt: (receipt) async {
        sync.accept({'generation': receipt['generation'], 'operationId': receipt['operationId'], 'records': receipt['records']});
        applied = true;
      },
      ensureOfficial: (id, v) async => cache.load(id, v)!.content,
      now: () => now,
    );
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: RuleMigrationWizard(host: host))));
    expect(find.text('把计薪切换到规则包框架'), findsOneWidget);

    await tapAndWait(tester, '开始迁移');
    expect(api.calls, containsAllInOrder(['status', 'begin', 'backup']));
    expect(find.text('逐个机构选择去向'), findsOneWidget);
    expect(find.textContaining('文小星（兼职） 1.0.0'), findsOneWidget);

    await tapAndWait(tester, '下一步：生效日期');
    expect(find.textContaining('2026-11-01 起按规则包计算'), findsWidgets);
    await tapAndWait(tester, '下一步：课次归属');
    expect(find.text('补齐历史课次的所属机构（D39）'), findsOneWidget);
    final next = find.widgetWithText(FilledButton, '下一步：业务标记');
    expect(tester.widget<FilledButton>(next).onPressed, isNull, reason: '逐个学生确认前不能继续');
    await tapAndWait(tester, '全部按当前机构');
    expect(tester.widget<FilledButton>(next).onPressed, isNotNull);
    await tapAndWait(tester, '下一步：业务标记');
    await tapAndWait(tester, '在副本上试算并对比');
    expect(find.textContaining('新旧结果一致'), findsOneWidget);
    await tapAndWait(tester, '下一步：切换或回退');
    expect(find.text('确认切换'), findsOneWidget);
    expect(find.textContaining('"choice": "switch"'), findsOneWidget, reason: '上传前展示摘要');

    await tapAndWait(tester, '切换到新框架');
    expect(api.calls, contains('commit'));
    expect(applied, isTrue);
    expect(db.select("SELECT calc_mode FROM salary_institutions WHERE id = 'inst-default'").single['calc_mode'], 'rules');
    expect(api.reports.single['result'], 'consistent');
    expect(api.reports.single.containsKey('details'), isFalse, reason: '一致时只传成功摘要');
    expect(find.textContaining('已切换到规则包框架'), findsOneWidget);
    expect(RuleMigrationLocalStore(temp.path).pendingCommit, isNull);
  });

  testWidgets('read-only membership can compare but not switch; a failed report stays queued', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = _FakeApi()..failReport = true;
    final sync = store();
    final host = RuleMigrationHost(
      db: db,
      dataDir: temp.path,
      api: api,
      store: () => sync,
      need: const RuleMigrationNeed(supported: true, needed: true, reason: '账号尚未切换到规则包框架'),
      canWrite: () => false,
      syncNow: () async {},
      backupLocal: () async => 'x',
      applyReceipt: (_) async {},
      ensureOfficial: (id, v) async => cache.load(id, v)!.content,
      now: () => now,
    );
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: RuleMigrationWizard(host: host))));
    expect(find.textContaining('不能完成切换'), findsOneWidget);
    await tapAndWait(tester, '开始迁移');
    expect(api.calls, isNot(contains('begin')), reason: '只读账号不在服务器开始迁移操作');
    await tapAndWait(tester, '下一步：生效日期');
    await tapAndWait(tester, '下一步：课次归属');
    await tapAndWait(tester, '全部按当前机构');
    await tapAndWait(tester, '下一步：业务标记');
    await tapAndWait(tester, '在副本上试算并对比');
    await tapAndWait(tester, '下一步：切换或回退');
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, '切换到新框架')).onPressed, isNull);
    await tapAndWait(tester, '暂不切换');
    expect(RuleMigrationLocalStore(temp.path).pendingReports(), hasLength(1), reason: '上传失败时保存在本机，下次联网重试');
    expect(db.select("SELECT calc_mode FROM salary_institutions WHERE id = 'inst-default'").single['calc_mode'], 'legacy');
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
