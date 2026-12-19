import 'package:teacher_time_manager/official/salary/official_salary_operations.dart';
import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/services/legacy_institution_exit.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';

/// 旧的“把旧机构原地切到规则包 / 再回退”经营路径已退役。
/// 这里改为验证：历史资料保留、不能再往旧机构新增学生或记课、退出前必须预览。
void main() {
  late Database db;
  late AgendaRepository repo;

  setUp(() async {
    db = sqlite3.openInMemory();
    const MigrationRunner().run(db, await FilesystemMigrationSource(findRepoRoot()!).loadAll());
    repo = AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db));
    rulesFrameworkProbe = () => true;
  });
  tearDown(() {
    rulesFrameworkProbe = null;
    db.dispose();
  });

  test('historical legacy students and amounts stay; new daily use is blocked', () {
    final student = repo.upsertClass(
      name: '学生甲',
      subject: '数学',
      gradeLevel: 'senior_1',
      institutionId: 'inst-default',
      nowIso: '2026-10-20T00:00:00.000Z',
    );
    final session = repo.upsertSession(
      classId: student.id,
      scheduledAt: '2026-10-20T02:00:00.000Z',
      actualStart: '2026-10-20T02:00:00.000Z',
      actualEnd: '2026-10-20T03:00:00.000Z',
      status: TutoringSessionStatus.completed,
      durationMinutes: 60,
      lessonType: LessonType.regular,
      institutionId: 'inst-default',
      nowIso: '2026-10-20T02:00:00.000Z',
    );
    repo.upsertUnsettledSalaryRecord(
      sessionId: session.id,
      calculatedAmount: 90,
      nowIso: '2026-10-20T02:00:00.000Z',
    );
    expect(repo.listClasses().where((item) => item.id == student.id), hasLength(1));
    expect(repo.listSalaryRecords().single.calculatedAmount, 90);
    expect(repo.listSalaryRecords().single.isSettled, isFalse);

    final tutoring = TutoringService(repo, salary: OfficialSalaryOperations(repo));
    expect(
      () => tutoring.upsertStudent(
        name: '新学生',
        gradeLevel: 'senior_1',
        institutionId: 'inst-default',
      ),
      throwsA(isA<AppException>()),
    );
    expect(
      () => tutoring.recordSession(
        classId: student.id,
        scheduledAt: '2026-11-02T02:00:00.000Z',
        actualStart: '2026-11-02T02:00:00.000Z',
        actualEnd: '2026-11-02T03:00:00.000Z',
        status: TutoringSessionStatus.completed,
        durationMinutes: 60,
      ),
      throwsA(isA<AppException>()),
    );
    expect(repo.listSalaryRecords().single.calculatedAmount, 90);
    expect(repo.listSalaryRecords().single.isSettled, isFalse);
  });

  test('legacy exit requires an explicit target and does not settle history', () {
    repo.upsertClass(
      name: '学生甲',
      subject: '数学',
      gradeLevel: 'senior_1',
      institutionId: 'inst-default',
      nowIso: '2026-10-20T00:00:00.000Z',
    );
    final preview = LegacyInstitutionExitService(db).preview(
      sourceInstitutionId: 'inst-default',
    );
    expect(preview.blockers, contains('请选择目标规则机构'));
    expect(preview.canDelete, isFalse);
    expect(
      db.select("SELECT calc_mode FROM salary_institutions WHERE id = 'inst-ruixue'").single['calc_mode'],
      isNot(equals('rules')),
    );
  });
}
