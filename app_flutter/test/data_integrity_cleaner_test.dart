import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/domain/models/data_pack.dart';
import 'package:teacher_time_manager/domain/services/data_pack_service.dart';
import 'package:teacher_time_manager/domain/services/data_integrity_cleaner.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Database db;
  late Directory temporary;
  setUp(() async {
    db = sqlite3.openInMemory();
    const MigrationRunner()
        .run(db, await FilesystemMigrationSource(findRepoRoot()!).loadAll());
    temporary = await Directory.systemTemp.createTemp('ttm-integrity-test-');
  });
  tearDown(() {
    db.dispose();
    temporary.deleteSync(recursive: true);
  });
  String fixture() =>
      '${findRepoRoot()!.path}/server/test/fixtures/orphan-pack.json';
  test('client and server use the same logical relation contract', () {
    final contract = jsonDecode(
        File('${findRepoRoot()!.path}/server/src/data-pack-relations.json')
            .readAsStringSync());
    expect(contract['required'], DataIntegrityCleaner.requiredRelations);
    expect(contract['optional'], DataIntegrityCleaner.optionalRelations);
  });
  test(
      'all orphan chains converge, optional history survives and repeated cleanup is empty',
      () {
    final result = DataPackService(db).importFromPath(fixture());
    expect(result.cleanup['removed']['salary_institution_grade_rates'], 1);
    expect(result.cleanup['removed']['tutoring_schedule_dates'], 2);
    expect(db.select('PRAGMA foreign_key_check'), isEmpty);
    expect(DataIntegrityCleaner.hasIssues(db), false);
    expect(db.select('SELECT id FROM tutoring_classes').single['id'],
        'keep-class');
    expect(db.select('SELECT id FROM salary_records').single['id'], 'keep-pay');
    expect(
        db.select('SELECT plan_id FROM fitness_logs').single['plan_id'], null);
    expect(
        db
            .select('SELECT generated_text FROM lesson_feedback_records')
            .single['generated_text'],
        'Keep historical feedback');
    expect(
        db.select('SELECT id FROM salary_rules').single['id'], 'global-rule');
    expect(DataIntegrityCleaner.changed(DataIntegrityCleaner.clean(db)), false);
  });
  test(
      'export cleans only a consistent copy and keeps the original cache available until server acknowledgment',
      () {
    db.execute('PRAGMA foreign_keys=OFF');
    db.execute(
        "INSERT INTO salary_institution_grade_rates(institution_id,grade_level,hourly_rate) VALUES('missing','junior_high',90)");
    db.execute('PRAGMA foreign_keys=ON');
    final path = '${temporary.path}/clean.ttmpack';
    final result =
        DataPackService(db).exportToPath(path, const DataPackExportOptions());
    expect(result.cleanup['removed']['salary_institution_grade_rates'], 1);
    expect(
        db.select(
            "SELECT 1 FROM salary_institution_grade_rates WHERE institution_id='missing'"),
        hasLength(1));
    final clean = sqlite3.openInMemory();
    addTearDown(clean.dispose);
    // The exported rows contain no unmatched institution IDs.
    final pack = jsonDecode(File(path).readAsStringSync());
    expect(
        (pack['tables']['salary_institution_grade_rates'] as List)
            .where((r) => r['institution_id'] == 'missing'),
        isEmpty);
  });
  test(
      'read-only accounts can export a purified copy while retaining their read-only state',
      () {
    db.execute('PRAGMA foreign_keys=OFF');
    db.execute(
        "INSERT INTO salary_institution_grade_rates(institution_id,grade_level,hourly_rate) VALUES('missing','junior_high',90)");
    db.execute('PRAGMA foreign_keys=ON');
    db.execute('PRAGMA query_only=ON');
    final result = DataPackService(db).exportToPath(
        '${temporary.path}/readonly.ttmpack', const DataPackExportOptions());
    expect(result.cleanup['removed']['salary_institution_grade_rates'], 1);
    expect(db.select('PRAGMA query_only').first.values.first, 1);
  });
  test(
      'task from another project is detached without deleting historical study time',
      () {
    db.execute(
        "INSERT INTO study_projects(id,title,estimated_total_minutes,created_at,updated_at) VALUES('p1','One',60,'0','0'),('p2','Two',60,'0','0')");
    db.execute(
        "INSERT INTO study_tasks(id,project_id,title,estimated_minutes,created_at,updated_at) VALUES('task','p2','Task',60,'0','0')");
    db.execute(
        "INSERT INTO study_sessions(id,project_id,task_id,duration_minutes,created_at,updated_at) VALUES('session','p1','task',60,'0','0')");
    final report = DataIntegrityCleaner.clean(db);
    expect(report['detached']['study_sessions'], 1);
    expect(
        db
            .select('SELECT duration_minutes,task_id FROM study_sessions')
            .single['duration_minutes'],
        60);
    expect(db.select('SELECT task_id FROM study_sessions').single['task_id'],
        null);
  });
  test(
      'institution deletion clears rates/reviews even when a legacy connection has foreign keys off',
      () {
    db.execute(
        "INSERT INTO salary_institutions(id,name,created_at,updated_at) VALUES('custom','Custom','0','0')");
    db.execute(
        "INSERT INTO salary_institution_grade_rates(institution_id,grade_level,hourly_rate) VALUES('custom','junior_high',90)");
    db.execute(
        "INSERT INTO institution_staff_reviews(id,institution_id,staff_name,role,rating,comment,created_at,updated_at) VALUES('review','custom','Test','consultant',5,'','0','0')");
    AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db)).deleteSalaryInstitution('custom');
    expect(
        db.select(
            "SELECT 1 FROM salary_institution_grade_rates WHERE institution_id='custom'"),
        isEmpty);
    expect(db.select('SELECT 1 FROM institution_staff_reviews'), isEmpty);
  });
  test('failed rate save rolls back the institution update and all old rates',
      () {
    db.execute(
        "INSERT INTO salary_institutions(id,name,created_at,updated_at) VALUES('custom','Old name','0','0')");
    db.execute(
        "INSERT INTO salary_institution_grade_rates(institution_id,grade_level,hourly_rate) VALUES('custom','junior_high',90)");
    db.execute(
        "CREATE TRIGGER reject_rate BEFORE INSERT ON salary_institution_grade_rates BEGIN SELECT RAISE(ABORT,'test failure');END");
    expect(
        () => AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db)).upsertSalaryInstitution(
                id: 'custom',
                name: 'New name',
                nowIso: '1',
                gradeRates: [
                  const InstitutionGradeRate(
                      gradeLevel: 'junior_high',
                      gradeLabel: 'Test',
                      hourlyRate: 100,
                      trialRate: 0,
                      conversionRewardHours: 0,
                      sortOrder: 1)
                ]),
        throwsA(anything));
    expect(
        db
            .select("SELECT name FROM salary_institutions WHERE id='custom'")
            .single['name'],
        'Old name');
    expect(
        db
            .select(
                "SELECT hourly_rate FROM salary_institution_grade_rates WHERE institution_id='custom'")
            .single['hourly_rate'],
        90);
  });
  test('permanent lesson deletion removes feedback atomically', () {
    db.execute(
        "INSERT INTO tutoring_classes(id,name,created_at,updated_at) VALUES('c','Test','0','0')");
    db.execute(
        "INSERT INTO tutoring_sessions(id,class_id,scheduled_at,status,created_at,updated_at) VALUES('s','c','0','scheduled','0','0')");
    db.execute(
        "INSERT INTO salary_records(id,session_id,calculated_amount,created_at) VALUES('p','s',90,'0')");
    db.execute(
        "INSERT INTO lesson_feedback_records(id,session_id,created_at,updated_at) VALUES('f','s','0','0')");
    AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db)).deleteSessionPermanently('s');
    expect(db.select('SELECT 1 FROM tutoring_sessions'), isEmpty);
    expect(db.select('SELECT 1 FROM salary_records'), isEmpty);
    expect(db.select('SELECT 1 FROM lesson_feedback_records'), isEmpty);
  });
}
