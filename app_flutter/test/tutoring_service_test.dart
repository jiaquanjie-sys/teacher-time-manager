import 'package:teacher_time_manager/official/salary/official_salary_operations.dart';
import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'package:teacher_time_manager/domain/services/conversion_reward_service.dart';
import 'package:teacher_time_manager/domain/services/trial_helpers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';

import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';
import 'package:teacher_time_manager/domain/services/institution_salary.dart';
import 'package:teacher_time_manager/domain/services/student_hour_bonus.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database db;
  late AgendaRepository repo;
  late TutoringService service;

  setUpAll(() async {
    await applyWorkaroundToOpenSqlite3OnOldAndroidVersions();
  });

  setUp(() async {
    final repoRoot = findRepoRoot();
    expect(repoRoot, isNotNull);
    final scripts = await FilesystemMigrationSource(repoRoot!).loadAll();
    db = sqlite3.openInMemory();
    const MigrationRunner().run(db, scripts);
    repo = AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db));
    service = TutoringService(repo, salary: OfficialSalaryOperations(repo));
  });

  tearDown(() => db.dispose());

  String seedLegacyInstitution(
    String name, {
    String grade = 'senior_1',
    String label = '高一',
    double hourly = 90,
    double trial = 30,
    double rewardHours = 1,
  }) {
    final id = 'legacy-${name.hashCode.abs()}';
    const t = '2026-01-01T00:00:00.000Z';
    db.execute(
      "INSERT INTO salary_institutions(id, name, created_at, updated_at, calc_mode, user_visible) VALUES(?, ?, ?, ?, 'legacy', 1)",
      [id, name, t, t],
    );
    db.execute(
      'INSERT INTO salary_institution_grade_rates(institution_id, grade_level, hourly_rate, trial_rate, conversion_reward_hours, grade_label, sort_order) VALUES(?, ?, ?, ?, ?, ?, 1)',
      [id, grade, hourly, trial, rewardHours, label],
    );
    return id;
  }

  for (final scenario in [
    'missing',
    'expand',
    'zero',
    'disabled',
    'existing'
  ]) {
    test('conversion reward recovery: $scenario is idempotent', () {
      expect(
        () => service.upsertInstitution(name: '补发测试', gradeRates: const []),
        throwsA(isA<AppException>()),
      );
      final institutionId = seedLegacyInstitution(
        '补发测试',
        hourly: 75,
        trial: 25,
        rewardHours: scenario == 'zero' ? 0 : 1.666666666,
        label: '初一',
      );
      final trial = repo.upsertSession(
          classId: '',
          scheduledAt: '2026-10-01T06:30:00Z',
          status: TutoringSessionStatus.completed,
          durationMinutes: 40,
          lessonType: LessonType.trial,
          notes: '测试学生',
          trialKind: scenario == 'expand' ? trialKindExpand : trialKindNewSign,
          institutionId: institutionId,
          nowIso: '2026-10-01T06:30:00Z');
      final student = repo.upsertClass(
          name: '测试学生',
          subject: '数学',
          gradeLevel: 'senior_1',
          institutionId: institutionId,
          nowIso: '2026-10-01T06:30:00Z');
      repo.updateSessionNotes(
          id: trial.id,
          notes: scenario == 'disabled'
              ? '测试学生｜转化→${student.id}｜奖励禁用'
              : scenario == 'expand'
                  ? '测试学生｜转化→${student.id}'
                  : '测试学生｜转化→${student.id}｜奖励待:1.67',
          nowIso: '2026-10-01T06:30:00Z');
      final lesson = repo.upsertSession(
          classId: student.id,
          scheduledAt: '2026-10-03T00:50:00Z',
          status: TutoringSessionStatus.completed,
          durationMinutes: 60,
          lessonType: LessonType.regular,
          notes: '',
          nowIso: '2026-10-03T01:50:00Z');
      repo.upsertUnsettledSalaryRecord(
          sessionId: lesson.id,
          calculatedAmount: 75,
          nowIso: '2026-10-03T01:50:00Z');
      if (scenario == 'existing') {
        db.execute(
          "INSERT INTO salary_rewards(id, institution_id, student_name, amount, hours, source_session_id, created_at, updated_at) VALUES(?, ?, '测试学生', 125, 1.67, ?, ?, ?)",
          ['rw-${trial.id}', institutionId, trial.id, '2026-10-03T01:50:00Z', '2026-10-03T01:50:00Z'],
        );
        repo.updateSessionNotes(
            id: trial.id,
            notes: '测试学生｜转化→${student.id}｜奖励已发',
            nowIso: '2026-10-03T01:50:00Z');
      }
      if (scenario == 'missing' || scenario == 'existing') {
        repo.updateSessionNotes(
            id: trial.id,
            notes: '测试学生｜转化→${student.id}',
            nowIso: '2026-10-14T00:00:00Z');
      }
      if (scenario == 'zero') {
        expect(
          () => service.upsertInstitution(
              id: institutionId,
              name: '补发测试',
              gradeRates: const []),
          throwsA(isA<AppException>()),
        );
      }
      for (var i = 0; i < 3; i++) {
        repairMissingConversionRewards(repo, '2026-10-14T00:00:00Z');
      }
      final rewardLessons = repo
          .listSessions(classId: student.id)
          .where((s) =>
              s.status == TutoringSessionStatus.completed &&
              isConversionRewardSession(lessonType: 'regular', notes: s.notes))
          .toList();
      expect(rewardLessons, isEmpty);
      final rewards = repo.db.select(
          'SELECT amount FROM salary_rewards WHERE source_session_id = ?',
          [trial.id]);
      expect(rewards, hasLength(scenario == 'existing' ? 1 : 0));
      if (scenario == 'missing') {
        expect(
            isTrialConversionRewardPending(
                repo.sessionById(trial.id)!.notes),
            isFalse);
      }
      if (rewards.isNotEmpty) {
        expect(rewards.single['amount'], 125);
      }
      expect(
          repo
              .listSalaryRecords()
              .singleWhere((r) => r.sessionId == lesson.id)
              .calculatedAmount,
          75);
    });
  }

  test('institution rates drive session salary for bound students', () {
    expect(
      () => service.upsertInstitution(name: '测试机构A', gradeRates: const []),
      throwsA(isA<AppException>()),
    );
    final institutionId = seedLegacyInstitution(
      '测试机构A',
      label: '高一（机构A）',
      hourly: 120,
      trial: 40,
    );
    db.execute(
      'INSERT INTO salary_institution_grade_rates(institution_id, grade_level, hourly_rate, trial_rate, conversion_reward_hours, grade_label, sort_order) VALUES(?, ?, ?, ?, ?, ?, 2)',
      [institutionId, 'junior_high', 100, 33.33, 0, '初中（机构A）'],
    );

    final student = repo.upsertClass(
      name: '张三',
      subject: '数学',
      gradeLevel: 'senior_1',
      institutionId: institutionId,
      nowIso: '2026-08-10T10:00:00.000Z',
    );

    final start = DateTime.utc(2026, 8, 10, 10);
    final end = start.add(const Duration(hours: 1));
    expect(
      () => service.recordSession(
        classId: student.id,
        scheduledAt: start.toIso8601String(),
        actualStart: start.toIso8601String(),
        actualEnd: end.toIso8601String(),
        status: TutoringSessionStatus.completed,
        durationMinutes: 60,
      ),
      throwsA(isA<AppException>()),
    );
    final session = repo.upsertSession(
      classId: student.id,
      scheduledAt: start.toIso8601String(),
      actualStart: start.toIso8601String(),
      actualEnd: end.toIso8601String(),
      status: TutoringSessionStatus.completed,
      durationMinutes: 60,
      lessonType: LessonType.regular,
      institutionId: institutionId,
      nowIso: start.toIso8601String(),
    );
    repo.upsertUnsettledSalaryRecord(
      sessionId: session.id,
      calculatedAmount: 120,
      nowIso: start.toIso8601String(),
    );

    final record = repo
        .listSalaryRecords()
        .singleWhere((item) => item.sessionId == session.id);
    expect(record.calculatedAmount, 120);

    expect(
      () => service.recordTrialSession(
        studentName: '李四',
        gradeLevel: 'senior_1',
        scheduledAt: DateTime.utc(2026, 8, 9, 9).toIso8601String(),
        institutionId: institutionId,
        gradeLabel: '高一（机构A）',
      ),
      throwsA(isA<AppException>()),
    );
    final trial = repo.upsertSession(
      classId: '',
      scheduledAt: DateTime.utc(2026, 8, 9, 9).toIso8601String(),
      status: TutoringSessionStatus.completed,
      durationMinutes: 40,
      lessonType: LessonType.trial,
      institutionId: institutionId,
      notes: '李四',
      nowIso: DateTime.utc(2026, 8, 9, 9).toIso8601String(),
    );
    repo.upsertUnsettledSalaryRecord(
      sessionId: trial.id,
      calculatedAmount: 40,
      nowIso: DateTime.utc(2026, 8, 9, 9).toIso8601String(),
    );
    final trialRecord = repo
        .listSalaryRecords()
        .singleWhere((item) => item.sessionId == trial.id);
    expect(trialRecord.calculatedAmount, 40);
    expect(
      resolveClassGradeLabel(
          'senior_1', institutionId, repo.listSalaryInstitutions()),
      '高一（机构A）',
    );
  });

  test('second institution keeps independent grade pricing', () {
    final a = seedLegacyInstitution('机构甲', grade: 'senior_2', label: '高二甲', hourly: 110, trial: 36.67, rewardHours: 0);
    final b = seedLegacyInstitution('机构乙', grade: 'senior_2', label: '高二乙', hourly: 130, trial: 43.33, rewardHours: 0);

    final studentA = repo.upsertClass(
      name: '甲生',
      subject: '数学',
      gradeLevel: 'senior_2',
      institutionId: a,
      nowIso: '2026-08-11T14:00:00.000Z',
    );
    final studentB = repo.upsertClass(
      name: '乙生',
      subject: '数学',
      gradeLevel: 'senior_2',
      institutionId: b,
      nowIso: '2026-08-11T14:00:00.000Z',
    );

    final start = DateTime.utc(2026, 8, 11, 14);
    final end = start.add(const Duration(minutes: 90));
    final sessionA = repo.upsertSession(
      classId: studentA.id,
      scheduledAt: start.toIso8601String(),
      actualStart: start.toIso8601String(),
      actualEnd: end.toIso8601String(),
      status: TutoringSessionStatus.completed,
      durationMinutes: 90,
      lessonType: LessonType.regular,
      institutionId: a,
      nowIso: start.toIso8601String(),
    );
    repo.upsertUnsettledSalaryRecord(
      sessionId: sessionA.id,
      calculatedAmount: roundMoney(110 * 1.5),
      nowIso: start.toIso8601String(),
    );
    final sessionB = repo.upsertSession(
      classId: studentB.id,
      scheduledAt: start.toIso8601String(),
      actualStart: start.toIso8601String(),
      actualEnd: end.toIso8601String(),
      status: TutoringSessionStatus.completed,
      durationMinutes: 90,
      lessonType: LessonType.regular,
      institutionId: b,
      nowIso: start.toIso8601String(),
    );
    repo.upsertUnsettledSalaryRecord(
      sessionId: sessionB.id,
      calculatedAmount: roundMoney(130 * 1.5),
      nowIso: start.toIso8601String(),
    );

    final amountA = repo
        .listSalaryRecords()
        .singleWhere((item) => item.sessionId == sessionA.id)
        .calculatedAmount;
    final amountB = repo
        .listSalaryRecords()
        .singleWhere((item) => item.sessionId == sessionB.id)
        .calculatedAmount;
    expect(amountA, roundMoney(110 * 1.5));
    expect(amountB, roundMoney(130 * 1.5));
  });

  test(
      'trial conversion marks notes and grants pending reward on first regular class',
      () {
    final institutionId = seedLegacyInstitution('转化机构');
    expect(
      () => service.recordTrialSession(
        studentName: '王五',
        gradeLevel: 'senior_1',
        scheduledAt: DateTime.utc(2026, 8, 1, 10).toIso8601String(),
        institutionId: institutionId,
        trialKind: trialKindNewSign,
      ),
      throwsA(isA<AppException>()),
    );
    final student = repo.upsertClass(
      name: '王五',
      subject: '数学',
      gradeLevel: 'senior_1',
      institutionId: institutionId,
      nowIso: '2026-08-01T10:00:00.000Z',
    );
    final trial = repo.upsertSession(
      classId: '',
      scheduledAt: DateTime.utc(2026, 8, 1, 10).toIso8601String(),
      status: TutoringSessionStatus.completed,
      durationMinutes: 40,
      lessonType: LessonType.trial,
      notes: '王五｜转化→${student.id}｜奖励待:1',
      trialKind: trialKindNewSign,
      institutionId: institutionId,
      nowIso: '2026-08-01T10:00:00.000Z',
    );
    final marked = repo.sessionById(trial.id)!;
    expect(marked.notes.contains('转化→${student.id}'), isTrue);
    expect(marked.notes.contains('奖励待:1'), isTrue);

    final start = DateTime.utc(2026, 8, 12, 10);
    repo.upsertSession(
      classId: student.id,
      scheduledAt: start.toIso8601String(),
      actualStart: start.toIso8601String(),
      actualEnd: start.add(const Duration(hours: 1)).toIso8601String(),
      status: TutoringSessionStatus.completed,
      durationMinutes: 60,
      lessonType: LessonType.regular,
      institutionId: institutionId,
      nowIso: start.toIso8601String(),
    );
    repairMissingConversionRewards(repo, start.toIso8601String());

    final rewardSessions = repo.listSessions(classId: student.id).where(
          (item) => item.notes.startsWith('试听转化奖励'),
        );
    expect(rewardSessions, isEmpty);
    expect(repo.db.select('SELECT amount FROM salary_rewards WHERE source_session_id = ?', [trial.id]), isEmpty);
    final after = repo.sessionById(trial.id)!;
    expect(after.notes.contains('奖励待:1'), isTrue);
    expect(after.notes.contains('奖励已发'), isFalse);
  });

  test('expand trial conversion skips conversion reward pending marker', () {
    final institutionId = seedLegacyInstitution('扩科机构');
    final student = repo.upsertClass(
      name: '扩科生',
      subject: '数学',
      gradeLevel: 'senior_1',
      institutionId: institutionId,
      nowIso: '2026-08-02T10:00:00.000Z',
    );
    final trial = repo.upsertSession(
      classId: '',
      scheduledAt: DateTime.utc(2026, 8, 2, 10).toIso8601String(),
      status: TutoringSessionStatus.completed,
      durationMinutes: 40,
      lessonType: LessonType.trial,
      notes: '扩科生｜转化→${student.id}',
      trialKind: trialKindExpand,
      institutionId: institutionId,
      nowIso: '2026-08-02T10:00:00.000Z',
    );
    final marked = repo.sessionById(trial.id)!;
    expect(marked.notes.contains('转化→${student.id}'), isTrue);
    expect(marked.notes.contains('奖励待:'), isFalse);
    final at = DateTime.utc(2026, 8, 2, 10).toIso8601String();
    repo.updateSessionNotes(
        id: trial.id,
        notes: appendTrialConversionMarker(trial.notes, student.id,
            pendingRewardHours: 1),
        nowIso: at);
    reconcileExpandConversionRewards(repo, at);
    reconcileExpandConversionRewards(repo, at);
    expect(isTrialConversionRewardPending(repo.sessionById(trial.id)!.notes),
        isTrue);
  });

  test('home occurrence completion grants one pending conversion reward', () {
    final institutionId = seedLegacyInstitution('首页转化机构');
    final student = repo.upsertClass(
      name: '首页学生',
      subject: '数学',
      gradeLevel: 'senior_1',
      institutionId: institutionId,
      nowIso: '2026-09-01T10:00:00.000Z',
    );
    final trial = repo.upsertSession(
      classId: '',
      scheduledAt: DateTime.utc(2026, 9, 1, 10).toIso8601String(),
      status: TutoringSessionStatus.completed,
      durationMinutes: 40,
      lessonType: LessonType.trial,
      notes: '首页学生｜转化→${student.id}｜奖励待:1',
      institutionId: institutionId,
      nowIso: '2026-09-01T10:00:00.000Z',
    );
    expect(
      () => service.upsertSchedule(
        classId: student.id,
        startTime: '10:00',
        endTime: '11:00',
        effectiveFrom: '2026-09-07',
        recurrence: TutoringRecurrence.weekly,
        skipSchoolCheck: true,
      ),
      throwsA(isA<AppException>()),
    );
    repairMissingConversionRewards(repo, '2026-09-07T10:00:00.000Z');

    final rewards = repo
        .listSessions(classId: student.id)
        .where((item) => item.notes.startsWith('试听转化奖励'))
        .toList();
    expect(rewards, isEmpty);
    expect(repo.db.select('SELECT amount FROM salary_rewards WHERE source_session_id = ?', [trial.id]), isEmpty);
    expect(repo.sessionById(trial.id)!.notes, contains('奖励待:1'));
  });

  test('month summary counts trial duration as half hours', () {
    repo.upsertSession(
      classId: '',
      scheduledAt: DateTime.utc(2026, 9, 5, 10).toIso8601String(),
      actualStart: DateTime.utc(2026, 9, 5, 10).toIso8601String(),
      status: TutoringSessionStatus.completed,
      durationMinutes: 40,
      lessonType: LessonType.trial,
      institutionId: 'inst-default',
      notes: '试听统计',
      nowIso: DateTime.utc(2026, 9, 5, 10).toIso8601String(),
    );

    final summary = service.loadMonthSummary('2026-09');
    expect(summary.completedHours, closeTo(0.33, 0.001));
  });

  test('delete class soft-deactivates when settled salary exists', () {
    final student = service.upsertStudent(
      name: '赵六',
      gradeLevel: 'junior_high',
      customHourlyRate: 80,
    );
    final start = DateTime.utc(2026, 8, 5, 9);
    final end = start.add(const Duration(hours: 1));
    final session = service.recordSession(
      classId: student.id,
      scheduledAt: start.toIso8601String(),
      actualStart: start.toIso8601String(),
      actualEnd: end.toIso8601String(),
      status: TutoringSessionStatus.completed,
      durationMinutes: 60,
    );
    final record = repo
        .listSalaryRecords()
        .singleWhere((item) => item.sessionId == session.id);
    expect(record.isSettled, isTrue);
    service.deleteStudent(student.id);

    final soft = repo.classById(student.id);
    expect(soft, isNotNull);
    expect(soft!.isActive, isFalse);
    expect(soft.name.contains('·已删除·'), isTrue);
    expect(repo.sessionById(session.id), isNotNull);
  });

  test('deleting a student clears schedule links and keeps completed pay', () {
    final student = service.upsertStudent(
        name: '关联学生',
        subject: '数学',
        gradeLevel: 'senior_1',
        customHourlyRate: 80);
    final schedule = service.upsertSchedule(
      classId: student.id,
      startTime: '09:00',
      endTime: '10:00',
      effectiveFrom: '2026-11-02',
      recurrence: TutoringRecurrence.once,
    );
    final completed = repo.upsertSession(
      classId: student.id,
      scheduledAt: '2026-11-02T01:00:00.000Z',
      status: TutoringSessionStatus.completed,
      durationMinutes: 60,
      lessonType: LessonType.regular,
      notes: '',
      linkedScheduleId: schedule.id,
      nowIso: '2026-11-02T02:00:00.000Z',
    );
    final upcoming = repo.upsertSession(
      classId: student.id,
      scheduledAt: '2026-11-09T01:00:00.000Z',
      status: TutoringSessionStatus.scheduled,
      durationMinutes: 60,
      lessonType: LessonType.regular,
      notes: '',
      linkedScheduleId: schedule.id,
      nowIso: '2026-11-02T02:00:00.000Z',
    );
    repo.upsertUnsettledSalaryRecord(
      sessionId: completed.id,
      calculatedAmount: 80,
      nowIso: '2026-11-02T02:00:00.000Z',
    );
    service.deleteStudent(student.id);
    final kept = repo.sessionById(completed.id);
    expect(kept, isNotNull);
    expect(kept!.linkedScheduleId, isNull);
    expect(kept.durationMinutes, 60);
    expect(repo.sessionById(upcoming.id), isNull);
    expect(repo.listSchedules().where((item) => item.classId == student.id), isEmpty);
    expect(
      (db.select(
        'SELECT calculated_amount FROM salary_records WHERE session_id=?',
        [completed.id],
      ).single['calculated_amount'] as num).toDouble(),
      80,
    );
    final row = repo.classById(student.id);
    expect(row, isNotNull);
    expect(row!.isActive, isFalse);
  });

  test('deleting a student keeps a completed lesson and its conversion reward', () {
    final student = service.upsertStudent(
      name: '保留奖励',
      gradeLevel: 'senior_1',
      customHourlyRate: 80,
    );
    final lesson = repo.upsertSession(
      classId: student.id,
      scheduledAt: '2026-11-03T11:30:00.000Z',
      status: TutoringSessionStatus.completed,
      durationMinutes: 60,
      lessonType: LessonType.regular,
      notes: '',
      nowIso: '2026-11-03T12:30:00.000Z',
    );
    final reward = repo.upsertSession(
      classId: student.id,
      scheduledAt: '2026-11-03T11:30:00.000Z',
      status: TutoringSessionStatus.completed,
      durationMinutes: 100,
      lessonType: LessonType.regular,
      notes: formatConversionRewardNote(1.67),
      nowIso: '2026-11-03T12:30:00.000Z',
    );
    repo.upsertUnsettledSalaryRecord(
      sessionId: lesson.id,
      calculatedAmount: 75,
      nowIso: '2026-11-03T12:30:00.000Z',
    );
    repo.upsertUnsettledSalaryRecord(
      sessionId: reward.id,
      calculatedAmount: 125,
      nowIso: '2026-11-03T12:30:00.000Z',
    );

    service.deleteStudent(student.id);

    expect(repo.sessionById(lesson.id), isNotNull);
    expect(repo.sessionById(reward.id), isNotNull);
    expect(
      repo.listSalaryRecords().where((item) => item.sessionId == reward.id),
      isNotEmpty,
    );
  });

  test('deleting a student drops an unsettled reward when no course remains', () {
    final student = service.upsertStudent(
      name: '只剩奖励',
      gradeLevel: 'senior_1',
      customHourlyRate: 80,
    );
    final reward = repo.upsertSession(
      classId: student.id,
      scheduledAt: '2026-11-03T11:30:00.000Z',
      status: TutoringSessionStatus.completed,
      durationMinutes: 100,
      lessonType: LessonType.regular,
      notes: formatConversionRewardNote(1.67),
      nowIso: '2026-11-03T12:30:00.000Z',
    );
    repo.upsertUnsettledSalaryRecord(
      sessionId: reward.id,
      calculatedAmount: 125,
      nowIso: '2026-11-03T12:30:00.000Z',
    );

    service.deleteStudent(student.id);

    expect(repo.sessionById(reward.id), isNull);
    expect(
      repo.listSalaryRecords().where((item) => item.sessionId == reward.id),
      isEmpty,
    );
    expect(repo.classById(student.id), isNull);
  });

  test('purging the last course of a deleted student drops the unsettled reward', () {
    final student = service.upsertStudent(
      name: '课删完',
      gradeLevel: 'senior_1',
      customHourlyRate: 80,
    );
    final first = repo.upsertSession(
      classId: student.id,
      scheduledAt: '2026-11-03T11:30:00.000Z',
      status: TutoringSessionStatus.completed,
      durationMinutes: 60,
      lessonType: LessonType.regular,
      notes: '',
      nowIso: '2026-11-03T12:30:00.000Z',
    );
    final second = repo.upsertSession(
      classId: student.id,
      scheduledAt: '2026-11-08T11:30:00.000Z',
      status: TutoringSessionStatus.completed,
      durationMinutes: 60,
      lessonType: LessonType.regular,
      notes: '',
      nowIso: '2026-11-08T12:30:00.000Z',
    );
    final reward = repo.upsertSession(
      classId: student.id,
      scheduledAt: '2026-11-03T11:30:00.000Z',
      status: TutoringSessionStatus.completed,
      durationMinutes: 100,
      lessonType: LessonType.regular,
      notes: formatConversionRewardNote(1.67),
      nowIso: '2026-11-03T12:30:00.000Z',
    );
    repo.upsertUnsettledSalaryRecord(
      sessionId: reward.id,
      calculatedAmount: 125,
      nowIso: '2026-11-03T12:30:00.000Z',
    );
    service.deleteStudent(student.id);
    expect(repo.sessionById(reward.id), isNotNull);

    service.commands.purgeCompletedLessonForDeletedStudent(first.id);
    expect(repo.sessionById(reward.id), isNotNull);
    expect(
      repo.listSalaryRecords().where((item) => item.sessionId == reward.id),
      isNotEmpty,
    );

    service.commands.purgeCompletedLessonForDeletedStudent(second.id);
    expect(repo.sessionById(second.id), isNull);
    expect(repo.sessionById(reward.id), isNull);
    expect(
      repo.listSalaryRecords().where((item) => item.sessionId == reward.id),
      isEmpty,
    );
  });

  test('a reward left behind after courses were deleted is removed on the next check', () {
    final student = service.upsertStudent(
      name: '漏网奖励',
      gradeLevel: 'senior_1',
      customHourlyRate: 80,
    );
    final lesson = repo.upsertSession(
      classId: student.id,
      scheduledAt: '2026-11-03T11:30:00.000Z',
      status: TutoringSessionStatus.completed,
      durationMinutes: 60,
      lessonType: LessonType.regular,
      notes: '',
      nowIso: '2026-11-03T12:30:00.000Z',
    );
    final reward = repo.upsertSession(
      classId: student.id,
      scheduledAt: '2026-11-03T11:30:00.000Z',
      status: TutoringSessionStatus.completed,
      durationMinutes: 100,
      lessonType: LessonType.regular,
      notes: formatConversionRewardNote(1.67),
      nowIso: '2026-11-03T12:30:00.000Z',
    );
    repo.upsertUnsettledSalaryRecord(
      sessionId: reward.id,
      calculatedAmount: 125,
      nowIso: '2026-11-03T12:30:00.000Z',
    );
    service.deleteStudent(student.id);
    repo.deleteSessionPermanently(lesson.id);
    expect(repo.sessionById(reward.id), isNotNull);

    dropUnsettledConversionRewardsWithoutCourses(repo);

    expect(repo.sessionById(reward.id), isNull);
    expect(
      repo.listSalaryRecords().where((item) => item.sessionId == reward.id),
      isEmpty,
    );
  });

  test('a settled conversion reward stays after the student and courses are gone', () {
    final student = service.upsertStudent(
      name: '已结算奖励',
      gradeLevel: 'senior_1',
      customHourlyRate: 80,
    );
    final reward = repo.upsertSession(
      classId: student.id,
      scheduledAt: '2026-11-03T11:30:00.000Z',
      status: TutoringSessionStatus.completed,
      durationMinutes: 100,
      lessonType: LessonType.regular,
      notes: formatConversionRewardNote(1.67),
      nowIso: '2026-11-03T12:30:00.000Z',
    );
    repo.upsertUnsettledSalaryRecord(
      sessionId: reward.id,
      calculatedAmount: 125,
      nowIso: '2026-11-03T12:30:00.000Z',
    );
    final record = repo
        .listSalaryRecords()
        .singleWhere((item) => item.sessionId == reward.id);
    service.settleSalary(record.id);

    service.deleteStudent(student.id);

    expect(repo.sessionById(reward.id)?.status, TutoringSessionStatus.completed);
    expect(
      repo.listSalaryRecords().singleWhere((item) => item.sessionId == reward.id).isSettled,
      isTrue,
    );
  });
}
