import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/basic_salary_operations.dart';
import 'package:teacher_time_manager/domain/services/basic_salary_write_policy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_time_manager/domain/services/basic_salary.dart';

void main() {
  test('ordinary fixed hourly pay preserves cents and duration', () {
    expect(calculateBasicSessionSalary(hourlyRate: 100, durationMinutes: 90), 150);
    expect(calculateBasicSessionSalary(hourlyRate: 0, durationMinutes: 90), 0);
    expect(calculateBasicSessionSalary(hourlyRate: 100, durationMinutes: 1), 1.67);
  });
  test('invalid fixed hourly values never fall back to another price', () {
    for (final value in [-1.0, double.nan, double.infinity]) {
      expect(() => calculateBasicSessionSalary(hourlyRate: value, durationMinutes: 90), throwsA(anything));
    }
    for (final raw in ['', 'abc', '-1', 'NaN', 'Infinity']) {
      expect(parseCustomHourlyRateText(raw).error, isNotNull);
    }
    expect(parseCustomHourlyRateText('0').value, 0);
  });
  test('basic operations save 150 and preserve completed history against repricing', () async {
    final db = sqlite3.openInMemory();
    addTearDown(db.dispose);
    const MigrationRunner().run(db, await FilesystemMigrationSource(findRepoRoot()!).loadAll());
    final repo = AgendaRepository(db, salaryWritePolicy: BasicSalaryWritePolicy(db));
    const stamp = '2026-11-10T04:00:00.000Z';
    final student = repo.upsertClass(id: 's', name: '合成', subject: '', gradeLevel: 'senior_1', customHourlyRate: 100, nowIso: stamp);
    final salary = BasicSalaryOperations(repo);
    salary.runConsistent(stamp, () {
      final session = repo.upsertSession(id: 'l', classId: student.id, scheduledAt: stamp,
        lessonType: LessonType.regular, status: TutoringSessionStatus.completed,
        durationMinutes: 90, notes: '', nowIso: stamp);
      salary.syncSession(session: session, tutoringClass: student, nowIso: stamp);
    });
    expect(salary.loadMonthSummary('2026-11').earnedSalary, 150);
    expect(repo.listSalaryRecords().single.isSettled, isTrue);
    expect(() => salary.syncSession(session: repo.sessionById('l')!, tutoringClass: student, nowIso: stamp), throwsA(anything));
    expect(repo.listSalaryRecords().single.calculatedAmount, 150);
  });}
