import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/app/workspace_access.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/basic_workspace_controller.dart';

class Access implements WorkspaceAccess {
  @override
  bool canWrite = true;
  @override
  String? get denialMessage => canWrite ? null : 'read only';
  @override
  void assertCanWrite() {
    if (!canWrite) throw StateError('read only');
  }
}

void main() {
  late Database db;
  late BasicWorkspaceController controller;
  late Access access;
  setUp(() async {
    db = sqlite3.openInMemory();
    const MigrationRunner()
        .run(db, await FilesystemMigrationSource(findRepoRoot()!).loadAll());
    access = Access();
    controller = BasicWorkspaceController(db, access: access);
  });
  tearDown(() => db.dispose());
  test('basic workflow saves 100 per hour times 90 minutes as 150', () {
    final student = controller.saveStudent(
        name: 'Synthetic', subject: 'Math', hourlyRate: 100);
    final schedule = controller.schedule(
        classId: student.id,
        date: '2026-12-20',
        start: '10:00',
        end: '11:30',
        recurrence: TutoringRecurrence.weekly);
    final lesson = controller.complete(
        classId: student.id,
        at: DateTime(2026, 12, 20, 10),
        minutes: 90,
        scheduleId: schedule.id);
    expect(controller.repo.listSalaryRecords().single.calculatedAmount, 150);
    expect(
        () => controller.complete(
            classId: student.id,
            at: DateTime(2026, 12, 20, 10),
            minutes: 90,
            scheduleId: schedule.id),
        throwsA(anything));
    expect(controller.repo.listSessions().single.id, lesson.id);
  });
  test('invalid price and read-only access do not create students', () {
    expect(
        () => controller.saveStudent(
            name: 'Invalid', subject: '', hourlyRate: double.nan),
        throwsA(anything));
    access.canWrite = false;
    expect(
        () => controller.saveStudent(
            name: 'Denied', subject: '', hourlyRate: 100),
        throwsA(anything));
    expect(controller.repo.listClasses(), isEmpty);
  });
  test('overlapping schedules are rejected', () {
    final student =
        controller.saveStudent(name: 'Synthetic', subject: '', hourlyRate: 0);
    controller.schedule(
        classId: student.id,
        date: '2026-12-20',
        start: '10:00',
        end: '11:30',
        recurrence: TutoringRecurrence.once);
    expect(
        () => controller.schedule(
            classId: student.id,
            date: '2026-12-20',
            start: '11:00',
            end: '12:00',
            recurrence: TutoringRecurrence.once),
        throwsA(anything));
  });
  test('editing a class preserves count and fixed sessions keep schedule links', () {
    final student=controller.saveStudent(name:'Group',subject:'',hourlyRate:100);
    db.execute('UPDATE tutoring_classes SET student_count=5 WHERE id=?',[student.id]);
    controller.saveStudent(id:student.id,name:'Group renamed',subject:'',hourlyRate:100);
    expect(db.select('SELECT student_count FROM tutoring_classes WHERE id=?',[student.id]).single['student_count'],5);
    final schedule=controller.schedule(classId:student.id,date:'2026-12-20',start:'10:00',end:'11:30',recurrence:TutoringRecurrence.once);
    final lesson=controller.complete(classId:student.id,at:DateTime(2026,12,20,10),minutes:90,scheduleId:schedule.id);
    expect(()=>controller.deleteSchedule(schedule.id),throwsA(anything));
    expect(db.select('SELECT linked_schedule_id FROM tutoring_sessions WHERE id=?',[lesson.id]).single['linked_schedule_id'],schedule.id);
  });
  test('unrelated historical period does not hide basic salary', () {
    final student=controller.saveStudent(name:'Simple',subject:'',hourlyRate:100);
    controller.complete(classId:student.id,at:DateTime(2026,12,20,10),minutes:90);
    db.execute("INSERT INTO salary_period_records(id,calculation_scope,scope_id,period_type,period_key,period_start,period_end,period_timezone,line_id,line_label,settlement,amount_fen,status,snapshot,locked_at,created_at,updated_at) VALUES('fixed','institution','unrelated','calendar_month','2026-12','2026-12-01','2027-01-01','Asia/Shanghai','base','salary','lock_on_period_end',860000,'locked','{}','2027-01-01','2027-01-01','2027-01-01')");
    expect(controller.salary.loadMonthSummary('2026-12').earnedSalary,8750);
  });

}
