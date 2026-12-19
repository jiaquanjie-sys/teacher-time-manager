import 'package:teacher_time_manager/official/salary/official_salary_operations.dart';
import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/database_opener.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/data_pack.dart';
import 'package:teacher_time_manager/domain/models/llm_settings.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/data_pack_service.dart';
import 'package:teacher_time_manager/domain/services/openai_compatible_client.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';

class _RealHttpOverrides extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Database db;
  late Directory temp;
  setUp(() async {
    db = openSqliteDatabase(':memory:');
    const MigrationRunner()
        .run(db, await FilesystemMigrationSource(findRepoRoot()!).loadAll());
    temp = Directory.systemTemp.createTempSync('ttm-boundary-');
  });
  tearDown(() {
    db.dispose();
    temp.deleteSync(recursive: true);
  });

  TutoringSession complete(TutoringService service, String student, int day) {
    final start = DateTime.utc(2026, 9, day, 10);
    return service.recordSession(
        classId: student,
        scheduledAt: start.toIso8601String(),
        actualStart: start.toIso8601String(),
        actualEnd: start.add(const Duration(hours: 1)).toIso8601String(),
        status: TutoringSessionStatus.completed,
        durationMinutes: 60);
  }

  test('changing earlier lesson cannot alter settled downstream salary', () {
    final repo = AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db));
    final service = TutoringService(repo, salary: OfficialSalaryOperations(repo));
    final student = service.upsertStudent(
        name: 'Settled',
        gradeLevel: 'junior_high',
        customHourlyRate: 80);
    final first = complete(service, student.id, 1);
    for (var day = 2; day <= 21; day++) {
      complete(service, student.id, day);
    }
    final last = repo
        .listSessions(classId: student.id)
        .firstWhere((s) => s.scheduledAt.startsWith('2026-09-21'));
    final record =
        repo.listSalaryRecords().firstWhere((r) => r.sessionId == last.id);
    expect(record.isSettled, isTrue);
    expect(
        () => repo.settleSalaryRecord(record.id, nowIso: '2026-10-01T00:00:00Z'),
        throwsA(isA<AppException>().having(
            (e) => e.message, 'message', contains('T-026'))));
    expect(repo.listSalaryRecords().where((r) => r.sessionId == last.id),
        hasLength(1));
    service.commands.cancelOrphanCompleted(first.id);
    expect(repo.sessionById(first.id)!.status, TutoringSessionStatus.scheduled);
    expect(
        repo
            .listSalaryRecords()
            .firstWhere((r) => r.sessionId == last.id)
            .calculatedAmount,
        80);
    expect(
        repo.listSalaryRecords().where((r) => r.sessionId == first.id),
        isEmpty);
  });

  test('backfilled lesson updates bonus without adopting a later price change',
      () {
    final repo = AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db));
    final service = TutoringService(repo, salary: OfficialSalaryOperations(repo));
    final student = repo.upsertClass(
      name: 'Backfill',
      subject: '',
      gradeLevel: 'junior_high',
      institutionId: 'inst-ruixue',
      nowIso: '2026-09-01T00:00:00.000Z',
    );
    for (var day = 2; day <= 21; day++) {
      final start = DateTime.utc(2026, 9, day, 10);
      final session = repo.upsertSession(
        classId: student.id,
        scheduledAt: start.toIso8601String(),
        actualStart: start.toIso8601String(),
        actualEnd: start.add(const Duration(hours: 1)).toIso8601String(),
        status: TutoringSessionStatus.completed,
        durationMinutes: 60,
        lessonType: LessonType.regular,
        nowIso: start.toIso8601String(),
      );
      repo.upsertUnsettledSalaryRecord(
        sessionId: session.id,
        calculatedAmount: day >= 21 ? 95 : 80,
        nowIso: start.toIso8601String(),
      );
      db.execute(
          'UPDATE salary_records SET legacy_frozen = 1 WHERE session_id = ?',
          [session.id]);
    }
    final last = repo
        .listSessions(classId: student.id)
        .firstWhere((s) => s.scheduledAt.startsWith('2026-09-21'));
    db.execute(
        "UPDATE salary_institution_grade_rates SET hourly_rate=200 WHERE institution_id='inst-ruixue' AND grade_level='junior_high'");
    expect(
        repo
            .listSalaryRecords()
            .firstWhere((r) => r.sessionId == last.id)
            .calculatedAmount,
        95);
    expect(
        repo
            .listSalaryRecords()
            .firstWhere((r) => r.sessionId == last.id)
            .isSettled,
        isFalse);
  });

  test(
      'full data pack restores curriculum, wallpaper and prep to new directory',
      () {
    final source = Directory('${temp.path}/source')..createSync();
    final dest = Directory('${temp.path}/dest')..createSync();
    Directory('${source.path}/skins').createSync();
    File('${source.path}/skins/wallpaper_1.png').writeAsBytesSync([1, 2, 3, 4]);
    File('${source.path}/lesson-feedback-curriculum.json')
        .writeAsStringSync('{"customTopics":[{"id":"topic"}]}');
    db.execute("INSERT INTO lesson_prep VALUES ('lesson',1,'t0')");
    final path = '${temp.path}/full.ttmpack';
    DataPackService(db, dataDir: source.path)
        .exportToPath(path, const DataPackExportOptions());
    db.execute('DELETE FROM lesson_prep');
    DataPackService(db, dataDir: dest.path).importFromPath(path);
    expect(File('${dest.path}/skins/wallpaper_1.png').readAsBytesSync(),
        [1, 2, 3, 4]);
    expect(
        File('${dest.path}/lesson-feedback-curriculum.json').readAsStringSync(),
        contains('topic'));
    expect(db.select('SELECT * FROM lesson_prep'), hasLength(1));
    expect(db.select('PRAGMA foreign_keys').single.values.single, 1);
  });

  test('damaged attachment, path traversal and schema edits cannot change data',
      () {
    final path = '${temp.path}/invalid.ttmpack';
    final service = DataPackService(db, dataDir: temp.path);
    final original =
        db.select('SELECT COUNT(*) AS c FROM salary_institutions').single['c'];
    for (final files in [
      {
        'skins/wallpaper_1.png': {
          'base64': base64Encode([1]),
          'sha256': 'bad'
        }
      },
      {
        '../escape.png': {
          'base64': base64Encode([1]),
          'sha256': sha256.convert([1]).toString()
        }
      },
    ]) {
      File(path).writeAsStringSync(jsonEncode({
        'format': dataPackFormat,
        'version': 2,
        'tables': {'salary_institutions': []},
        'files': files
      }));
      expect(() => service.importFromPath(path), throwsA(isA<AppException>()));
    }
    File(path).writeAsStringSync(jsonEncode({
      'format': dataPackFormat,
      'version': 2,
      'tables': {'schema_version': []}
    }));
    expect(() => service.importFromPath(path), throwsA(isA<AppException>()));
    expect(
        db.select('SELECT COUNT(*) AS c FROM salary_institutions').single['c'],
        original);
  });

  test('orphan import rolls back deletes and restores foreign key mode', () {
    final path = '${temp.path}/orphan.ttmpack';
    File(path).writeAsStringSync(jsonEncode({
      'format': dataPackFormat,
      'version': 2,
      'tables': {
        'tutoring_sessions': [
          {
            'id': 'bad',
            'class_id': 'missing',
            'scheduled_at': '2026-10-01T00:00:00Z',
            'status': 'scheduled',
            'created_at': 't0',
            'updated_at': 't0'
          }
        ]
      }
    }));
    expect(() => DataPackService(db).importFromPath(path, cleanOrphans: false),
        throwsA(isA<AppException>()));
    expect(db.select('SELECT * FROM tutoring_sessions'), isEmpty);
    expect(db.select('PRAGMA foreign_keys').single.values.single, 1);
  });

  test('legacy hex-prefixed text is preserved even when valid hexadecimal', () {
    final path = '${temp.path}/legacy.ttmpack';
    File(path).writeAsStringSync(jsonEncode({
      'format': dataPackFormat,
      'version': 1,
      'tables': {
        'semesters': [
          {
            'id': 's',
            'name': 'hex:abcd',
            'start_date': '2026-09-01',
            'end_date': '2027-01-01',
            'total_teaching_weeks': 18,
            'week1_start_date': '2026-08-31',
            'is_active': 1
          }
        ]
      }
    }));
    DataPackService(db).importFromPath(path);
    expect(db.select('SELECT name FROM semesters').single['name'], 'hex:abcd');
  });

  test('failed attachment restore rolls back earlier file writes and database',
      () {
    final root = Directory('${temp.path}/restore')..createSync();
    Directory('${root.path}/skins').createSync();
    File('${root.path}/skins/wallpaper_1.png').writeAsBytesSync([9]);
    Directory('${root.path}/lesson-feedback-curriculum.json').createSync();
    db.execute("INSERT INTO lesson_prep VALUES ('old',1,'t0')");
    Map<String, String> attachment(List<int> bytes) => {
          'base64': base64Encode(bytes),
          'sha256': sha256.convert(bytes).toString()
        };
    final path = '${temp.path}/restore.ttmpack';
    File(path).writeAsStringSync(jsonEncode({
      'format': dataPackFormat,
      'version': 2,
      'tables': {'lesson_prep': []},
      'files': {
        'skins/wallpaper_1.png': attachment([1]),
        'lesson-feedback-curriculum.json': attachment(utf8.encode('{}'))
      }
    }));
    expect(() => DataPackService(db, dataDir: root.path).importFromPath(path),
        throwsA(isA<AppException>()));
    expect(File('${root.path}/skins/wallpaper_1.png').readAsBytesSync(), [9]);
    expect(db.select("SELECT * FROM lesson_prep WHERE prep_key='old'"),
        hasLength(1));
  });

  test('file-backed import takes a consistent database backup', () async {
    final target = openSqliteDatabase('${temp.path}/data.db');
    addTearDown(target.dispose);
    const MigrationRunner().run(
        target, await FilesystemMigrationSource(findRepoRoot()!).loadAll());
    target.execute("INSERT INTO lesson_prep VALUES ('before',1,'t0')");
    final path = '${temp.path}/empty.ttmpack';
    File(path).writeAsStringSync(jsonEncode({
      'format': dataPackFormat,
      'version': 2,
      'tables': {'lesson_prep': []}
    }));
    DataPackService(target).importFromPath(path);
    final backup = temp
        .listSync()
        .whereType<File>()
        .singleWhere((f) => f.path.contains('.bak-import-'));
    final saved = sqlite3.open(backup.path);
    try {
      expect(saved.select("SELECT * FROM lesson_prep WHERE prep_key='before'"),
          hasLength(1));
    } finally {
      saved.dispose();
    }
    expect(target.select('SELECT * FROM lesson_prep'), isEmpty);
  });

  test('AI response that never finishes has a bounded timeout', () async {
    var headersFlushed = false;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      await request.drain<void>();
      request.response.headers.contentType = ContentType.json;
      request.response.write('{');
      await request.response.flush();
      headersFlushed = true;
      // Intentionally leave the body open until the test shuts down the server.
    });
    final client = OpenAiCompatibleClient(
        timeout: const Duration(milliseconds: 300),
        clientFactory: () => HttpOverrides.runWithHttpOverrides(
            () => HttpClient()..findProxy = (_) => 'DIRECT',
            _RealHttpOverrides()));
    await expectLater(
        client.completeChat(
            settings: LlmSettings(
                baseUrl: 'http://127.0.0.1:${server.port}',
                model: 'test',
                apiKey: 'test'),
            messages: const [
              {'role': 'user', 'content': 'test'}
            ]),
        throwsA(isA<AppException>()
            .having((e) => e.message, 'message', contains('超时'))));
    expect(headersFlushed, isTrue);
  });
}
