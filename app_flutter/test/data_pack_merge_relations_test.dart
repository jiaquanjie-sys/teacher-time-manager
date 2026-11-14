import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/domain/services/data_pack_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Database db;
  late Directory temp;
  setUp(() async {
    db = sqlite3.openInMemory();
    const MigrationRunner()
        .run(db, await FilesystemMigrationSource(findRepoRoot()!).loadAll());
    temp = await Directory.systemTemp.createTemp('ttm-merge-relations-');
    db.execute(
        "INSERT INTO tutoring_classes(id,name,created_at,updated_at) VALUES('class','测试','0','0')");
    db.execute(
        "INSERT INTO tutoring_sessions(id,class_id,scheduled_at,status,occurrence_key,notes,created_at,updated_at) VALUES('cloud','class','2026-10-13T00:00:00Z','completed','occurrence','cloud','0','0')");
  });
  tearDown(() {
    db.dispose();
    temp.deleteSync(recursive: true);
  });
  Map<String, dynamic> incoming() => {
        'format': 'teacher-time-manager-datapack',
        'version': 2,
        'tables': {
          'tutoring_sessions': [
            {
              'id': 'local',
              'class_id': 'class',
              'scheduled_at': '2026-10-13T00:00:00Z',
              'status': 'completed',
              'occurrence_key': 'occurrence',
              'notes': 'local',
              'created_at': '0',
              'updated_at': '0'
            }
          ],
          'salary_records': [
            {
              'id': 'pay-local',
              'session_id': 'local',
              'calculated_amount': 200,
              'created_at': '0'
            }
          ],
          'lesson_feedback_records': [
            {
              'id': 'feedback-local',
              'session_id': 'local',
              'generated_text': 'local feedback',
              'created_at': '0',
              'updated_at': '0'
            }
          ],
        },
        'files': {}
      };
  void import(Map<String, dynamic> pack, String mode) {
    final file = File('${temp.path}/pack.json')
      ..writeAsStringSync(jsonEncode(pack));
    DataPackService(db)
        .importFromPath(file.path, mode: mode, cleanOrphans: false);
  }

  void seedDependants() {
    db.execute(
        "INSERT INTO salary_records(id,session_id,calculated_amount,created_at) VALUES('pay-cloud','cloud',100,'0')");
    db.execute(
        "INSERT INTO lesson_feedback_records(id,session_id,generated_text,created_at,updated_at) VALUES('feedback-cloud','cloud','cloud feedback','0','0')");
  }

  for (final mode in ['merge-keep', 'merge']) {
    test(
        '$mode retains session identity and remaps salary/feedback without duplicates',
        () {
      seedDependants();
      final pack = incoming();
      final before = jsonEncode(pack);
      import(pack, mode);
      expect(db.select('PRAGMA foreign_key_check'), isEmpty);
      expect(db.select('SELECT id,notes FROM tutoring_sessions').single['id'],
          'cloud');
      expect(
          db.select('SELECT id,notes FROM tutoring_sessions').single['notes'],
          mode == 'merge-keep' ? 'cloud' : 'local');
      final salary = db.select('SELECT * FROM salary_records').single;
      expect(salary['id'], 'pay-cloud');
      expect(salary['session_id'], 'cloud');
      expect(salary['calculated_amount'], mode == 'merge-keep' ? 100 : 200);
      final feedback =
          db.select('SELECT * FROM lesson_feedback_records').single;
      expect(feedback['id'], 'feedback-cloud');
      expect(feedback['session_id'], 'cloud');
      expect(feedback['generated_text'],
          mode == 'merge-keep' ? 'cloud feedback' : 'local feedback');
      expect(jsonEncode(pack), before);
      import(pack, mode);
      expect(db.select('SELECT id FROM salary_records'), hasLength(1));
    });
    test('$mode imports missing dependants attached to destination session',
        () {
      import(incoming(), mode);
      expect(db.select('PRAGMA foreign_key_check'), isEmpty);
      expect(
          db
              .select('SELECT session_id FROM salary_records')
              .single['session_id'],
          'cloud');
      expect(
          db
              .select('SELECT session_id FROM lesson_feedback_records')
              .single['session_id'],
          'cloud');
    });
  }
  test('unknown parent reports table, field and missing ID and rolls back', () {
    final pack = incoming();
    pack['tables'] = {
      'salary_records': [
        {
          'id': 'bad',
          'session_id': 'missing-session',
          'calculated_amount': 100,
          'created_at': '0'
        }
      ]
    };
    expect(
        () => import(pack, 'merge-keep'),
        throwsA(predicate((e) =>
            e.toString().contains('salary_records.session_id') &&
            e.toString().contains('tutoring_sessions.id') &&
            e.toString().contains('missing-session'))));
    expect(db.select('SELECT id FROM salary_records'), isEmpty);
    expect(db.select('SELECT id FROM tutoring_sessions').single['id'], 'cloud');
  });
  test('ambiguous completed occurrence with different student rolls back', () {
    final pack = incoming();
    (pack['tables']['tutoring_sessions'][0] as Map)['class_id'] = 'other-class';
    expect(() => import(pack, 'merge-keep'),
        throwsA(predicate((e) => e.toString().contains('学生关联'))));
    expect(db.select('SELECT id FROM tutoring_sessions').single['id'], 'cloud');
    expect(db.select('SELECT id FROM salary_records'), isEmpty);
  });
  test('duplicate occurrences in replace pack cannot silently remove a lesson',
      () {
    seedDependants();
    final pack = incoming();
    (pack['tables']['tutoring_sessions'] as List).add(
        Map<String, String>.from(pack['tables']['tutoring_sessions'][0] as Map)
          ..['id'] = 'duplicate');
    expect(() => import(pack, 'replace'), throwsA(anything));
    expect(db.select('SELECT id FROM tutoring_sessions').single['id'], 'cloud');
    expect(
        db.select('SELECT session_id FROM salary_records').single['session_id'],
        'cloud');
  });
  test(
      'secondary keys for reminders and school overrides retain destination identities',
      () {
    db.execute(
        "INSERT INTO notification_jobs(id,event_type,fire_at,payload,created_at) VALUES('job-cloud','test','0','{\"sourceEntityId\":\"lesson\"}','0')");
    db.execute(
        "INSERT INTO school_agenda_overrides(id,source_key,target_start,duration_minutes,payload_json,updated_at) VALUES('override-cloud','key','0',60,'{}','0')");
    final pack = incoming();
    pack['tables'] = {
      'notification_jobs': [
        {
          'id': 'job-local',
          'event_type': 'test',
          'fire_at': '0',
          'payload': '{"sourceEntityId":"lesson"}',
          'created_at': '0'
        }
      ],
      'school_agenda_overrides': [
        {
          'id': 'override-local',
          'source_key': 'key',
          'target_start': '1',
          'duration_minutes': 60,
          'payload_json': '{}',
          'updated_at': '0'
        }
      ],
    };
    import(pack, 'merge-keep');
    expect(db.select('SELECT id FROM notification_jobs').single['id'],
        'job-cloud');
    expect(db.select('SELECT id FROM school_agenda_overrides').single['id'],
        'override-cloud');
    import(pack, 'merge');
    expect(
        db
            .select('SELECT target_start FROM school_agenda_overrides')
            .single['target_start'],
        '1');
    expect(db.select('PRAGMA foreign_key_check'), isEmpty);
  });
}
