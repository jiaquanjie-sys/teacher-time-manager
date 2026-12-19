import 'package:teacher_time_manager/domain/salary_framework/client_payroll.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';
import 'package:teacher_time_manager/domain/services/conversion_reward_service.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'package:teacher_time_manager/domain/services/session_salary_sync.dart';
import 'package:teacher_time_manager/domain/services/student_hour_bonus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/domain/services/basic_salary_write_policy.dart';

void main() {
  late Database db;
  setUp(() async {
    db = sqlite3.openInMemory();
    const MigrationRunner().run(db, await FilesystemMigrationSource(findRepoRoot()!).loadAll());
    db.execute("INSERT INTO salary_institutions(id,name,created_at,updated_at) VALUES('a','合成A','',''),('b','合成B','','')");
    db.execute("INSERT INTO tutoring_classes(id,name,subject,student_count,created_at,updated_at,institution_id) VALUES('ca','合成甲','',1,'','','a'),('cb','合成乙','',1,'','','b')");
    db.execute("INSERT INTO salary_period_records(id,calculation_scope,scope_id,period_type,period_key,period_start,period_end,period_timezone,line_id,settlement,amount_fen,status,locked_at,created_at,updated_at) VALUES('fixed','institution','a','calendar_month','2026-11','2026-11-01','2026-12-01','Asia/Shanghai','base','lock_on_period_end',860000,'locked','2026-12-01','','')");
  });
  tearDown(() => db.dispose());
  test('fixed institution A is protected while same-month B remains writable', () {
    final policy = BasicSalaryWritePolicy(db);
    expect(() => policy.beforeSessionWrite(classId: 'ca', utcTimes: ['2026-11-10T04:00:00Z'], touchesCompleted: true), throwsA(anything));
    policy.beforeSessionWrite(classId: 'cb', utcTimes: ['2026-11-10T04:00:00Z'], touchesCompleted: true);
    policy.beforeSessionWrite(classId: 'ca', utcTimes: ['2026-12-10T04:00:00Z'], touchesCompleted: true);
  });
  test('fixed classification remains a pure read under query_only', () {
    db.execute("INSERT INTO tutoring_sessions(id,class_id,scheduled_at,status,duration_minutes,notes,created_at,updated_at,institution_id) VALUES('locked-read','ca','2026-11-10T04:00:00Z','completed',60,'','','','a')");
    db.execute('PRAGMA query_only=ON');
    expect(FixedSalaryGuard(db).isFixedSession('locked-read'), isTrue);
    expect(FixedSalaryGuard(db).isFixedSession('missing'), isFalse);
  });
  test('read-only and unsupported advanced recording remain blocked', () {
    final policy = BasicSalaryWritePolicy(db);
    db.execute("UPDATE salary_institutions SET calc_mode='rules' WHERE id='b'");
    expect(() => policy.beforeSessionWrite(classId: 'cb', utcTimes: ['2026-11-10T04:00:00Z'], touchesCompleted: true), throwsA(anything));
    db.execute('PRAGMA query_only=ON');
    expect(() => policy.beforeSessionWrite(classId: 'cb', utcTimes: [], touchesCompleted: false), throwsA(anything));
  });
  test('official consistency leaves fixed salary snapshots unchanged', () {
    db.execute("UPDATE salary_institutions SET student_hour_bonus_rule_json=?,salary_rule_kind='student_hour_bonus' WHERE id='a'", [encodeStudentHourBonusRule(defaultRuixueStudentHourBonusRule())]);
    db.execute("INSERT INTO tutoring_sessions(id,class_id,scheduled_at,status,duration_minutes,notes,created_at,updated_at,lesson_type,institution_id) VALUES('fixed-lesson','ca','2026-11-10T04:00:00Z','completed',60,'','','','regular','a')");
    db.execute("INSERT INTO salary_records(id,session_id,calculated_amount,is_settled,created_at) VALUES('fixed-amount','fixed-lesson',100,0,'')");
    final before = db.select('SELECT * FROM tutoring_sessions WHERE id=?', ['fixed-lesson']).single;
    final stored = Map<String,Object?>.of(before);
    final repo = AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db));
    withSalaryConsistency(repo, '2026-12-01T00:00:00Z', () {});
    expect(Map<String,Object?>.of(db.select('SELECT * FROM tutoring_sessions WHERE id=?', ['fixed-lesson']).single), stored);
    expect(repo.listSalaryRecords().single.calculatedAmount, 100);
  });  test('global reward cleanup preserves notes in a fixed institution month', () {
    const notes = '转化→cb｜奖励待:2';
    db.execute("INSERT INTO tutoring_sessions(id,class_id,scheduled_at,status,duration_minutes,notes,created_at,updated_at,lesson_type,institution_id,trial_kind) VALUES('fixed-trial','ca','2026-11-10T04:00:00Z','completed',40,?,'','','trial','a','expand')", [notes]);
    final repo = AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db));
    reconcileExpandConversionRewards(repo, '2026-12-01T00:00:00Z');
    expect(repo.sessionById('fixed-trial')!.notes, notes);
  });  test('applying B leaves fixed A ledger and adjustment suggestions unchanged', () {
    db.execute('CREATE TABLE sync_meta(id INTEGER PRIMARY KEY,payroll_primary INTEGER)');
    db.execute('INSERT INTO sync_meta VALUES(1,1)');
    db.execute("INSERT INTO salary_ledger_entries(id,source_type,source_id,scope_id,period_key,line_id,amount_fen,confirmed_at,created_at) VALUES('a-old','session','la','a','2026-11','base',860000,'','')");
    db.execute("INSERT INTO salary_period_records(id,calculation_scope,scope_id,period_type,period_key,period_start,period_end,period_timezone,line_id,settlement,amount_fen,status,locked_at,created_at,updated_at) SELECT 'a-preview',calculation_scope,scope_id,period_type,period_key,period_start,period_end,period_timezone,line_id,settlement,amount_fen,'preview',locked_at,created_at,updated_at FROM salary_period_records WHERE id='fixed'");
    final state = SalaryState({
      'sessions': [
        for (final id in ['a', 'b']) {
          'sessionId': 'l$id', 'institutionId': id, 'periodKey': '2026-11',
          'revisionId': null, 'calculationHash': '', 'outputHash': 'changed',
          'lines': [{'lineId': 'base', 'kind': 'base', 'amountFen': id=='a' ? 99900 : 20000}],
        },
      ],
      'periods': <Map<String,Object?>>[], 'redemptions': <Map<String,Object?>>[],
      'obligations': <Map<String,Object?>>[], 'obligationEvents': <Map<String,Object?>>[],
      'blocked': <Map<String,Object?>>[], 'problems': <Map<String,Object?>>[],
      'frozen': <String>[], 'resultHash': 'synthetic',
    });
    ClientPayroll.applyComputed(db, state);
    expect(db.select("SELECT status, amount_fen FROM salary_period_records WHERE id='fixed'").single, {'status': 'locked', 'amount_fen': 860000});
    expect(db.select("SELECT amount_fen FROM salary_ledger_entries WHERE id='a-old'").single['amount_fen'], 860000);
    expect(db.select("SELECT amount_fen FROM salary_ledger_entries WHERE scope_id='b'").single['amount_fen'], 20000);
  });}
