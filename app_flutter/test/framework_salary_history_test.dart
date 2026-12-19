import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'package:teacher_time_manager/domain/services/basic_salary_write_policy.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/services/salary_history_reader.dart';

void main() {
  late Database db;
  setUp(() async {
    db = sqlite3.openInMemory();
    const MigrationRunner().run(db, await FilesystemMigrationSource(findRepoRoot()!).loadAll());
  });
  tearDown(() { db.dispose(); });
  test('fixed 8600 survives absent rules and changed rates without writes or calculation', () {
    db.execute("INSERT INTO salary_period_records(id,calculation_scope,scope_id,period_type,period_key,period_start,period_end,period_timezone,line_id,line_label,settlement,amount_fen,status,snapshot,locked_at,created_at,updated_at) VALUES('fixed','institution','missing-rules','calendar_month','2026-11','2026-11-01','2026-12-01','Asia/Shanghai','base','工资','lock_on_period_end',860000,'locked','{\"saved\":true}','2026-12-01','2026-12-01','2026-12-01')");
    db.execute('UPDATE salary_institution_grade_rates SET hourly_rate=999');
    final before = db.select('SELECT * FROM salary_period_records').map((r) => Map<String,Object?>.of(r)).toList();
    final changes = db.select('SELECT total_changes() n').single['n'];
    db.execute('PRAGMA query_only=ON');
    final summary = SalaryHistoryReader(AgendaRepository(db, salaryWritePolicy: BasicSalaryWritePolicy(db))).readMonth('2026-11');
    expect(summary.earnedSalary, 8600);
    expect(summary.storedDetails.single['snapshot'], '{"saved":true}');
    expect(summary.storedDetails.single['scope_id'], 'missing-rules');
    expect(summary.projectedSalary, 8600);
    expect(db.select('SELECT total_changes() n').single['n'], changes);
    expect(db.select('SELECT * FROM salary_period_records').map((r) => Map<String,Object?>.of(r)).toList(), before);
  });
  test('stored legacy adjustments and reversals remain visible without double counting', () {
    final repo = AgendaRepository(db, salaryWritePolicy: BasicSalaryWritePolicy(db));
    const stamp = '2026-11-10T04:00:00.000Z';
    repo.upsertClass(id: 'audit-student', name: 'Synthetic', subject: '', gradeLevel: 'senior_1', customHourlyRate: 100, nowIso: stamp);
    repo.upsertSession(id: 'audit-lesson', classId: 'audit-student', scheduledAt: stamp,
      lessonType: LessonType.regular, status: TutoringSessionStatus.completed, durationMinutes: 60, notes: '', nowIso: stamp);
    repo.upsertUnsettledSalaryRecord(sessionId: 'audit-lesson', calculatedAmount: 150, nowIso: stamp);
    db.execute("INSERT INTO salary_amount_adjustments VALUES('adjust','audit-lesson',100,150,50,'saved adjustment',?)", [stamp]);
    db.execute("INSERT INTO salary_reversals VALUES('reverse','audit-lesson','former-record',100,'saved reversal',?)", [stamp]);
    db.execute('PRAGMA query_only=ON');
    final result = SalaryHistoryReader(repo).readMonth('2026-11');
    expect(result.earnedSalary, 150);
    expect(result.storedDetails.singleWhere((row) => row['table']=='salary_amount_adjustments')['delta_amount'], 50);
    expect(result.storedDetails.singleWhere((row) => row['table']=='salary_reversals')['reason'], 'saved reversal');
  });
  test('partial period is reported instead of prorating stored wages', () {
    db.execute("INSERT INTO salary_period_records(id,calculation_scope,scope_id,period_type,period_key,period_start,period_end,period_timezone,line_id,settlement,amount_fen,status,locked_at,created_at,updated_at) VALUES('quarter','institution','missing','calendar_quarter','2026-Q4','2026-10-01','2027-01-01','Asia/Shanghai','base','lock_on_period_end',860000,'locked','2027-01-01','2027-01-01','2027-01-01')");
    final summary = SalaryHistoryReader(AgendaRepository(db, salaryWritePolicy: BasicSalaryWritePolicy(db))).readMonth('2026-11');
    expect(summary.earnedSalary, 0);
    expect(summary.coverageNotices, isNotEmpty);
  });
  test('reversal and replacement are counted once and override stale legacy amount', () {
    final repo = AgendaRepository(db, salaryWritePolicy: BasicSalaryWritePolicy(db));
    const stamp = '2026-11-10T04:00:00.000Z';
    repo.upsertClass(id: 'student', name: '合成学生', subject: '', gradeLevel: 'senior_1', customHourlyRate: 999, nowIso: stamp);
    repo.upsertSession(id: 'lesson', classId: 'student', scheduledAt: stamp,
      lessonType: LessonType.regular, status: TutoringSessionStatus.completed, durationMinutes: 90, notes: '', nowIso: stamp);
    repo.upsertUnsettledSalaryRecord(sessionId: 'lesson', calculatedAmount: 1498.5, nowIso: stamp);
    void entry(String id, int fen, {String kind = 'normal', String? reverses}) {
      db.execute('INSERT INTO salary_ledger_entries(id,source_type,source_id,scope_id,line_id,entry_kind,amount_fen,reverses_entry_id,reason,confirmed_at,created_at) VALUES(?,?,?,?,?,?,?,?,?,?,?)',
        [id, 'session', 'lesson', 'historical-institution', 'base', kind, fen, reverses, '合成调整', stamp, stamp]);
    }
    entry('old', 10000);
    entry('reverse', -10000, kind: 'reversal', reverses: 'old');
    entry('replacement', 860000, kind: 'adjustment');
    final changes = db.select('SELECT total_changes() n').single['n'];
    db.execute('PRAGMA query_only=ON');
    final result = SalaryHistoryReader(repo).readMonth('2026-11');
    expect(result.earnedSalary, 8600);
    expect(result.records.single.record.calculatedAmount, 8600);
    expect(result.records.single.session.id, 'lesson');
    expect(result.rulesStatus['lesson']!.confirmedFen, 860000);
    expect(db.select('SELECT total_changes() n').single['n'], changes);
  });  test('period ledger mirror is counted once; a reversal never restores old total', () {
    db.execute("INSERT INTO salary_period_records(id,calculation_scope,scope_id,period_type,period_key,period_start,period_end,period_timezone,line_id,settlement,amount_fen,status,locked_at,created_at,updated_at) VALUES('fixed','institution','a','calendar_month','2026-11','2026-11-01','2026-12-01','Asia/Shanghai','base','lock_on_period_end',860000,'locked','2026-12-01','','')");
    db.execute("INSERT INTO salary_ledger_entries(id,source_type,source_id,scope_id,period_key,line_id,amount_fen,confirmed_at,created_at) VALUES('period-old','period','fixed','a','2026-11','base',860000,'','')");
    final reader = SalaryHistoryReader(AgendaRepository(db, salaryWritePolicy: BasicSalaryWritePolicy(db)));
    expect(reader.readMonth('2026-11').earnedSalary, 8600);
    db.execute("INSERT INTO salary_ledger_entries(id,source_type,source_id,scope_id,period_key,line_id,entry_kind,amount_fen,reverses_entry_id,reason,confirmed_at,created_at) VALUES('period-reverse','period','fixed','a','2026-11','base','reversal',-860000,'period-old','合成冲销','','')");
    expect(reader.readMonth('2026-11').earnedSalary, 0);
    db.execute("INSERT INTO salary_ledger_entries(id,source_type,source_id,scope_id,period_key,line_id,entry_kind,amount_fen,reason,confirmed_at,created_at) VALUES('period-new','period','fixed','a','2026-11','base','adjustment',870000,'合成替代','','')");
    db.execute('PRAGMA query_only=ON');
    final changed = reader.readMonth('2026-11');
    expect(changed.earnedSalary, 8700);
    expect(changed.storedDetails.where((r) => r['table']=='salary_ledger_entries').length, 3);
    expect(changed.storedDetails.where((r) => r['id']=='period-new').single['reason'], '合成替代');
  });}
