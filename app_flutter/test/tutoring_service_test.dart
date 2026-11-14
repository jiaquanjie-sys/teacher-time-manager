import 'package:teacher_time_manager/domain/services/conversion_reward_service.dart';
import 'package:teacher_time_manager/domain/services/trial_helpers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';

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
    repo = AgendaRepository(db);
    service = TutoringService(repo);
  });

  tearDown(() => db.dispose());

  for (final scenario in [
    'missing',
    'expand',
    'zero',
    'disabled',
    'existing'
  ]) {
    test('conversion reward recovery: $scenario is idempotent', () {
      final institution = service.upsertInstitution(name: '补发测试', gradeRates: [
        InstitutionGradeRate(
            gradeLevel: 'senior_1',
            gradeLabel: '初一',
            hourlyRate: 75,
            trialRate: 25,
            conversionRewardHours: scenario == 'zero' ? 0 : 1.666666666,
            sortOrder: 1),
      ]);
      final trial = service.recordTrialSession(
          studentName: '测试学生',
          gradeLevel: 'senior_1',
          scheduledAt: '2026-10-01T06:30:00Z',
          institutionId: institution.id,
          trialKind: scenario == 'expand' ? trialKindExpand : trialKindNewSign);
      final student = service.convertTrialToStudent(
          trialSessionId: trial.id,
          studentName: '测试学生',
          gradeLevel: 'senior_1',
          institutionId: institution.id,
          grantConversionReward: scenario == 'disabled' ? false : null);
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
        service.tryGrantPendingConversionReward(student.id, lesson.scheduledAt);
      }
      if (scenario == 'missing' || scenario == 'existing') {
        repo.updateSessionNotes(
            id: trial.id,
            notes: '测试学生｜转化→${student.id}',
            nowIso: '2026-10-14T00:00:00Z');
      }
      if (scenario == 'expand') {
        service.updateTrialKind(
            sessionId: trial.id, trialKind: trialKindNewSign);
      }
      if (scenario == 'zero') {
        service.upsertInstitution(
            id: institution.id,
            name: institution.name,
            gradeRates: const [
              InstitutionGradeRate(
                  gradeLevel: 'senior_1',
                  gradeLabel: '初一',
                  hourlyRate: 75,
                  trialRate: 25,
                  conversionRewardHours: 1.666666666,
                  sortOrder: 1)
            ]);
      }
      for (var i = 0; i < 3; i++) {
        repairMissingConversionRewards(repo, '2026-10-14T00:00:00Z');
      }
      final rewards = repo
          .listSessions(classId: student.id)
          .where((s) =>
              s.status == TutoringSessionStatus.completed &&
              isConversionRewardSession(lessonType: 'regular', notes: s.notes))
          .toList();
      expect(rewards, hasLength(scenario == 'disabled' ? 0 : 1));
      if (rewards.isNotEmpty) {
        expect(DateTime.parse(rewards.single.scheduledAt),
            DateTime.parse(lesson.scheduledAt));
        expect(
            repo
                .listSalaryRecords()
                .singleWhere((r) => r.sessionId == rewards.single.id)
                .calculatedAmount,
            125);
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
    final institution = service.upsertInstitution(
      name: '测试机构A',
      gradeRates: const [
        InstitutionGradeRate(
          gradeLevel: 'senior_1',
          gradeLabel: '高一（机构A）',
          hourlyRate: 120,
          trialRate: 40,
          conversionRewardHours: 1,
          sortOrder: 1,
        ),
        InstitutionGradeRate(
          gradeLevel: 'junior_high',
          gradeLabel: '初中（机构A）',
          hourlyRate: 100,
          trialRate: 33.33,
          conversionRewardHours: 0,
          sortOrder: 2,
        ),
      ],
    );

    final student = service.upsertStudent(
      name: '张三',
      subject: '数学',
      gradeLevel: 'senior_1',
      institutionId: institution.id,
    );

    final start = DateTime.utc(2026, 8, 10, 10);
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
    expect(record.calculatedAmount, 120);

    final trial = service.recordTrialSession(
      studentName: '李四',
      gradeLevel: 'senior_1',
      scheduledAt: DateTime.utc(2026, 8, 9, 9).toIso8601String(),
      institutionId: institution.id,
      gradeLabel: '高一（机构A）',
    );
    service.commands.markTrialCompleted(trial.id);
    final trialRecord = repo
        .listSalaryRecords()
        .singleWhere((item) => item.sessionId == trial.id);
    expect(trialRecord.calculatedAmount, 40);
    expect(
      resolveClassGradeLabel(
          'senior_1', institution.id, repo.listSalaryInstitutions()),
      '高一（机构A）',
    );
  });

  test('second institution keeps independent grade pricing', () {
    final a = service.upsertInstitution(
      name: '机构甲',
      gradeRates: const [
        InstitutionGradeRate(
          gradeLevel: 'senior_2',
          gradeLabel: '高二甲',
          hourlyRate: 110,
          trialRate: 36.67,
          conversionRewardHours: 0,
          sortOrder: 1,
        ),
      ],
    );
    final b = service.upsertInstitution(
      name: '机构乙',
      gradeRates: const [
        InstitutionGradeRate(
          gradeLevel: 'senior_2',
          gradeLabel: '高二乙',
          hourlyRate: 130,
          trialRate: 43.33,
          conversionRewardHours: 0,
          sortOrder: 1,
        ),
      ],
    );

    final studentA = service.upsertStudent(
      name: '甲生',
      gradeLevel: 'senior_2',
      institutionId: a.id,
    );
    final studentB = service.upsertStudent(
      name: '乙生',
      gradeLevel: 'senior_2',
      institutionId: b.id,
    );

    final start = DateTime.utc(2026, 8, 11, 14);
    final end = start.add(const Duration(minutes: 90));
    final sessionA = service.recordSession(
      classId: studentA.id,
      scheduledAt: start.toIso8601String(),
      actualStart: start.toIso8601String(),
      actualEnd: end.toIso8601String(),
      status: TutoringSessionStatus.completed,
      durationMinutes: 90,
    );
    final sessionB = service.recordSession(
      classId: studentB.id,
      scheduledAt: start.toIso8601String(),
      actualStart: start.toIso8601String(),
      actualEnd: end.toIso8601String(),
      status: TutoringSessionStatus.completed,
      durationMinutes: 90,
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
    final institution = service.upsertInstitution(
      name: '转化机构',
      gradeRates: const [
        InstitutionGradeRate(
          gradeLevel: 'senior_1',
          gradeLabel: '高一',
          hourlyRate: 90,
          trialRate: 30,
          conversionRewardHours: 1,
          sortOrder: 1,
        ),
      ],
    );
    final trial = service.recordTrialSession(
      studentName: '王五',
      gradeLevel: 'senior_1',
      scheduledAt: DateTime.utc(2026, 8, 1, 10).toIso8601String(),
      institutionId: institution.id,
      trialKind: trialKindNewSign,
    );
    final student = service.convertTrialToStudent(
      trialSessionId: trial.id,
      studentName: '王五',
      gradeLevel: 'senior_1',
      institutionId: institution.id,
    );
    final marked = repo.sessionById(trial.id)!;
    expect(marked.notes.contains('转化→${student.id}'), isTrue);
    expect(marked.notes.contains('奖励待:1'), isTrue);

    final start = DateTime.utc(2026, 8, 12, 10);
    final end = start.add(const Duration(hours: 1));
    service.recordSession(
      classId: student.id,
      scheduledAt: start.toIso8601String(),
      actualStart: start.toIso8601String(),
      actualEnd: end.toIso8601String(),
      status: TutoringSessionStatus.completed,
      durationMinutes: 60,
    );

    final rewardSessions = repo.listSessions(classId: student.id).where(
          (item) => item.notes.startsWith('试听转化奖励'),
        );
    expect(rewardSessions.length, 1);
    final after = repo.sessionById(trial.id)!;
    expect(after.notes.contains('奖励已发'), isTrue);
  });

  test('expand trial conversion skips conversion reward pending marker', () {
    final institution = service.upsertInstitution(
      name: '扩科机构',
      gradeRates: const [
        InstitutionGradeRate(
          gradeLevel: 'senior_1',
          gradeLabel: '高一',
          hourlyRate: 90,
          trialRate: 30,
          conversionRewardHours: 1,
          sortOrder: 1,
        ),
      ],
    );
    final trial = service.recordTrialSession(
      studentName: '扩科生',
      gradeLevel: 'senior_1',
      scheduledAt: DateTime.utc(2026, 8, 2, 10).toIso8601String(),
      institutionId: institution.id,
      trialKind: trialKindExpand,
    );
    final student = service.convertTrialToStudent(
      trialSessionId: trial.id,
      studentName: '扩科生',
      gradeLevel: 'senior_1',
      institutionId: institution.id,
      grantConversionReward: true,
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
    final reward = repo.upsertSession(
        classId: student.id,
        scheduledAt: at,
        actualStart: at,
        actualEnd: DateTime.utc(2026, 8, 2, 11).toIso8601String(),
        status: TutoringSessionStatus.completed,
        durationMinutes: 60,
        lessonType: LessonType.regular,
        notes: formatConversionRewardNote(1),
        nowIso: at);
    repo.upsertUnsettledSalaryRecord(
        sessionId: reward.id, calculatedAmount: 90, nowIso: at);
    reconcileExpandConversionRewards(repo, at);
    reconcileExpandConversionRewards(repo, at);
    expect(isTrialConversionRewardPending(repo.sessionById(trial.id)!.notes),
        isFalse);
    expect(
        repo.sessionById(reward.id)!.status, TutoringSessionStatus.cancelled);
    expect(repo.listSalaryRecords().where((r) => r.sessionId == reward.id),
        isEmpty);
  });

  test('home occurrence completion grants one pending conversion reward', () {
    final institution = service.upsertInstitution(
      name: '首页转化机构',
      gradeRates: const [
        InstitutionGradeRate(
          gradeLevel: 'senior_1',
          gradeLabel: '高一',
          hourlyRate: 90,
          trialRate: 30,
          conversionRewardHours: 1,
          sortOrder: 1,
        ),
      ],
    );
    final trial = service.recordTrialSession(
      studentName: '首页学生',
      gradeLevel: 'senior_1',
      scheduledAt: DateTime.utc(2026, 9, 1, 10).toIso8601String(),
      institutionId: institution.id,
    );
    final student = service.convertTrialToStudent(
      trialSessionId: trial.id,
      studentName: '首页学生',
      gradeLevel: 'senior_1',
      institutionId: institution.id,
    );
    final schedule = service.upsertSchedule(
      classId: student.id,
      startTime: '10:00',
      endTime: '11:00',
      effectiveFrom: '2026-09-07',
      recurrence: TutoringRecurrence.weekly,
      skipSchoolCheck: true,
    );
    final start = DateTime.utc(2026, 9, 7, 10);
    service.commands.markOccurrenceCompleted(
      scheduleId: schedule.id,
      occurrenceDate: '2026-09-07',
      startIso: start.toIso8601String(),
      endIso: start.add(const Duration(hours: 1)).toIso8601String(),
    );

    final rewards = repo
        .listSessions(classId: student.id)
        .where((item) => item.notes.startsWith('试听转化奖励'))
        .toList();
    expect(rewards, hasLength(1));
    expect(repo.sessionById(trial.id)!.notes, contains('奖励已发'));
  });

  test('month summary counts trial duration as half hours', () {
    final trial = service.recordTrialSession(
      studentName: '试听统计',
      gradeLevel: 'senior_1',
      scheduledAt: DateTime.utc(2026, 9, 5, 10).toIso8601String(),
    );
    service.commands.markTrialCompleted(trial.id);

    final summary = service.loadMonthSummary('2026-09');
    expect(summary.completedHours, closeTo(0.33, 0.001));
  });

  test('delete class soft-deactivates when settled salary exists', () {
    final student = service.upsertStudent(
      name: '赵六',
      gradeLevel: 'junior_high',
      institutionId: defaultInstitutionId,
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
    service.settleSalary(record.id);
    service.deleteStudent(student.id);

    final soft = repo.classById(student.id);
    expect(soft, isNotNull);
    expect(soft!.isActive, isFalse);
    expect(soft.name.contains('·已删除·'), isTrue);
    expect(repo.sessionById(session.id), isNotNull);
  });
}
