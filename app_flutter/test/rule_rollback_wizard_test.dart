import 'dart:convert';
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
import 'package:teacher_time_manager/domain/salary_framework/rule_rollback.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/services/record_sync_store.dart';
import 'package:teacher_time_manager/domain/services/session_salary_sync.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';
import 'package:teacher_time_manager/modules/settings/ui/rule_migration_wizard.dart';
import 'package:teacher_time_manager/modules/settings/ui/rule_rollback_wizard.dart';

import 'support/official_rule_fixture.dart';

/// 服务器替身：保存切换时上传的加密快照，回退时取回（换设备同样走这条路）。
class _FakeApi extends RuleMigrationApi {
  _FakeApi() : super(CloudClient('http://127.0.0.1:9'));
  final calls = <String>[];
  final reports = <Map<String, dynamic>>[];
  final backups = <String, Map<String, dynamic>>{};
  Map<String, dynamic>? committed;

  @override
  Future<Map<String, dynamic>?> status() async {
    calls.add('status');
    return {'supported': true, 'rollback': true, 'stateVersion': 1};
  }

  @override
  Future<Map<String, dynamic>> begin(
      {required String idempotencyKey, required int stateVersion, required String device, String kind = 'switch'}) async {
    calls.add('begin:$kind');
    return {
      'operation': {'operationId': 'mig-rollback-widget-0001', 'status': 'prepared', 'kind': kind},
      'stateVersion': stateVersion
    };
  }

  @override
  Future<Map<String, dynamic>> uploadBackup({required String operationId, required String keyId, required Uint8List sealed}) async {
    backups[operationId] = {'keyId': keyId, 'data': base64Encode(sealed)};
    return {'id': 'b', 'keyId': keyId};
  }

  @override
  Future<Map<String, dynamic>> downloadBackup(String operationId) async {
    calls.add('download');
    return {'operationId': operationId, ...backups[operationId]!};
  }

  @override
  Future<Map<String, dynamic>> commit(Map<String, dynamic> body) async {
    calls.add('commit');
    committed = body;
    return {
      'generation': body['generation'],
      'operationId': body['operationId'],
      'revision': 3,
      'records': [for (final r in body['records'] as List) {...(r as Map), 'version': (r['baseVersion'] as int) + 1}],
      'rollback': {'partial': true},
    };
  }

  @override
  Future<Map<String, dynamic>> report(Map<String, dynamic> report) async {
    calls.add('report');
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
    temp = Directory.systemTemp.createTempSync('ttm-rollback-wizard-');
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
    for (final utc in ['2026-10-20T02:00:00.000Z', '2026-11-02T02:00:00.000Z', '2026-11-03T02:00:00.000Z']) {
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

  Future<void> tapAndWait(WidgetTester tester, String text) async {
    await tester.runAsync(() async {
      await tester.tap(find.text(text).last);
      for (var i = 0; i < 40; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        await tester.pump();
      }
    });
    await tester.pump();
  }

  testWidgets('rollback wizard: select, server snapshot, D18 keep → partial rollback is never called a full rollback', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = _FakeApi();
    final keys = <String, List<String>>{}, columns = <String, List<String>>{};
    for (final t in {...rollbackTables, 'salary_ledger_entries'}) {
      final info = db.select('PRAGMA table_info("$t")');
      keys[t] = [for (final c in info.where((c) => (c['pk'] as int) > 0).toList()..sort((x, y) => (x['pk'] as int).compareTo(y['pk'] as int))) c['name'] as String];
      columns[t] = [for (final c in info) c['name'] as String];
    }
    final sync = RecordSyncStore(db)..install(keys, serverColumns: columns);
    db.execute("UPDATE sync_meta SET generation = 'g1'");
    db.execute('DELETE FROM sync_journal');

    // 切换（快照加密上传到替身服务器），再模拟服务器账本：11-03 那节已结算。
    await tester.runAsync(() async {
      const op = 'mig-switch-widget-00001';
      final copy = RuleMigrationService.createCopy(db, temp.path);
      final service = RuleMigrationService(
          real: db, copy: copy.db, pristine: copy.pristine, now: () => now, ensureOfficial: (id, v) async => cache.load(id, v)!.content);
      final key = MigrationSnapshotCipher.newKey();
      await api.uploadBackup(
          operationId: op, keyId: MigrationSnapshotCipher.keyId(key), sealed: MigrationSnapshotCipher.seal(key, service.buildSnapshot(operationId: op)));
      final plans = service.analyze();
      final students = service.attributionCandidates(plans);
      for (final s in students) {
        s.confirmed = true;
      }
      await service.applyToCopy(plans: plans, students: students, operationId: op, extraDetails: {
        'snapshot': {'keyId': MigrationSnapshotCipher.keyId(key), 'key': base64Encode(key)}
      });
      sync.accept({'generation': 'g1', 'operationId': op, 'records': [for (final r in service.commitRecords(sync)) {...r, 'version': 1}]});
      copy.db.dispose();
      copy.pristine.dispose();
    });
    final preview = RulesFramework(db, now: () => now).preview();
    for (final s in preview.sessions) {
      final settled = db.select('SELECT actual_start FROM tutoring_sessions WHERE id = ?', [s['sessionId']]).single['actual_start'] ==
          '2026-11-03T02:00:00.000Z';
      for (final l in (s['lines'] as List).cast<Map<String, Object?>>()) {
        db.execute(
            'INSERT INTO salary_ledger_entries (id, source_type, source_id, scope_id, period_key, line_id, amount_fen, revision_id, status, '
            "output_hash, confirmed_at, settled_at, created_at) VALUES (?, 'session', ?, ?, ?, ?, ?, ?, ?, ?, 't', ?, 't')",
            ['le:${s['sessionId']}:${l['lineId']}', s['sessionId'], s['institutionId'], s['periodKey'], l['lineId'], l['amountFen'], s['revisionId'],
              settled ? 'settled' : 'confirmed', s['outputHash'], settled ? 't' : null]);
      }
    }
    sync.atomic(() => db.execute('DELETE FROM sync_journal'));

    final host = RuleMigrationHost(
      db: db,
      dataDir: temp.path,
      api: api,
      store: () => sync,
      need: const RuleMigrationNeed(supported: true, needed: false, reason: '账号已完成迁移', rollbackAvailable: true),
      canWrite: () => true,
      syncNow: () async {},
      backupLocal: () async => p.join(temp.path, 'recovery', 'x'),
      applyReceipt: (receipt) async =>
          sync.accept({'generation': receipt['generation'], 'operationId': receipt['operationId'], 'records': receipt['records']}),
      ensureOfficial: (id, v) async => cache.load(id, v)!.content,
      now: () => now,
    );
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: RuleRollbackWizard(host: host))));
    expect(find.text('选择要回退到旧算法的机构'), findsOneWidget);
    final next = find.widgetWithText(FilledButton, '下一步：备份并在副本上回退');
    expect(tester.widget<FilledButton>(next).onPressed, isNull, reason: '没有选择机构不能继续');
    await tapAndWait(tester, '文小星');
    await tapAndWait(tester, '下一步：备份并在副本上回退');
    expect(api.calls, containsAllInOrder(['status', 'begin:rollback', 'download']));
    expect(find.text('切换后已结算、已锁定的新框架金额（D18）'), findsOneWidget);
    expect(find.textContaining('新框架 ¥90.00 → 旧算法 ¥90.00'), findsOneWidget);
    await tapAndWait(tester, '全部保持原账');
    await tapAndWait(tester, '下一步：核对旧算法重算结果');
    expect(find.textContaining('旧代码重算结果与迁移备份全部一致'), findsOneWidget);
    await tapAndWait(tester, '下一步：确认');
    expect(find.text('确认部分回退'), findsWidgets);
    expect(find.textContaining('这是部分回退，不是完全回退'), findsOneWidget);
    await tapAndWait(tester, '确认部分回退');
    expect(api.calls, contains('commit'));
    expect((api.committed!['rollback'] as Map)['decisions'], [
      {'kind': 'session', 'sourceId': isA<String>(), 'choice': 'keep'}
    ]);
    expect(api.reports.single['result'], 'partial_rollback');
    expect(find.textContaining('这不是完全回退'), findsOneWidget);
    expect(db.select("SELECT calc_mode FROM salary_institutions WHERE id = 'inst-default'").single['calc_mode'], 'legacy');
    expect(db.select("SELECT status FROM rule_migration_state WHERE scope_type = 'institution'").single['status'], 'partial_rollback');
    expect(RuleMigrationLocalStore(temp.path).pendingCommit, isNull);
  });
}
