import 'package:teacher_time_manager/official/salary/official_salary_operations.dart';
import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/stats_center.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';
import 'package:teacher_time_manager/domain/services/record_sync_store.dart';
import 'package:teacher_time_manager/domain/services/stats_center_period.dart';
import 'package:teacher_time_manager/domain/services/stats_center_service.dart';
import 'package:teacher_time_manager/domain/services/sync_schema_view.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';
import 'package:teacher_time_manager/domain/services/week_agenda_aggregator.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Database db;
  late AgendaRepository repo;
  late TutoringService tutoring;

  setUp(() async {
    final root = findRepoRoot()!;
    db = sqlite3.openInMemory();
    const MigrationRunner().run(db, await FilesystemMigrationSource(root).loadAll());
    repo = AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db));
    tutoring = TutoringService(repo, salary: OfficialSalaryOperations(repo), clock: FixedAppClock(DateTime.utc(2026, 3, 2, 2)));
    rulesFrameworkProbe = null;
    legacyCompatibilityEnded = null;
  });

  tearDown(() {
    rulesFrameworkProbe = null;
    legacyCompatibilityEnded = null;
    db.dispose();
  });

  test('空白、非数字、负数和非有限值不能当成自定义时薪', () {
    for (final raw in ['', '  ', 'abc', '-1', '-0.01', 'NaN', 'Infinity', '-Infinity']) {
      expect(parseCustomHourlyRateText(raw).error, invalidCustomHourlyRateMessage, reason: raw);
      expect(parseCustomHourlyRateText(raw).value, isNull, reason: raw);
    }
    expect(parseCustomHourlyRateText('0').value, 0);
    expect(parseCustomHourlyRateText('12.50').value, 12.5);
    expect(parseCustomHourlyRateText(' 8 ').value, 8);

    for (final rate in [-1.0, double.nan, double.infinity, double.negativeInfinity]) {
      expect(
        () => tutoring.upsertStudent(
          name: '坏时薪$rate',
          gradeLevel: 'senior_1',
          customHourlyRate: rate,
        ),
        throwsA(isA<AppException>().having(
          (error) => error.message,
          'message',
          invalidCustomHourlyRateMessage,
        )),
      );
    }
    expect(repo.listClasses(), isEmpty);
  });

  test('老版无机构自定义学生可以排课、记课、取消后重记，预估和统计一致', () {
    rulesFrameworkProbe = () => true;
    final legacy = repo.upsertClass(
      name: '老议价',
      subject: '数学',
      gradeLevel: 'senior_1',
      customHourlyRate: 12.5,
      institutionId: null,
      nowIso: '2026-01-01T00:00:00.000Z',
    );
    final zero = repo.upsertClass(
      name: '零时薪',
      subject: '英语',
      gradeLevel: 'senior_2',
      customHourlyRate: 0,
      institutionId: null,
      nowIso: '2026-01-01T00:00:00.000Z',
    );
    final bare = repo.upsertClass(
      name: '没时薪',
      subject: '物理',
      gradeLevel: 'senior_1',
      institutionId: null,
      nowIso: '2026-01-01T00:00:00.000Z',
    );

    expect(
      () => tutoring.upsertSchedule(
        classId: bare.id,
        startTime: '09:00',
        endTime: '10:00',
        effectiveFrom: '2026-03-02',
        recurrence: TutoringRecurrence.once,
        skipSchoolCheck: true,
      ),
      throwsA(isA<AppException>().having(
        (error) => error.message,
        'message',
        unassignedStudentScheduleMessage,
      )),
    );
    expect(
      () => tutoring.recordSession(
        classId: bare.id,
        scheduledAt: '2026-03-02T02:00:00.000Z',
        actualStart: '2026-03-02T02:00:00.000Z',
        actualEnd: '2026-03-02T03:00:00.000Z',
        status: TutoringSessionStatus.completed,
        durationMinutes: 60,
      ),
      throwsA(isA<AppException>().having(
        (error) => error.message,
        'message',
        unassignedStudentScheduleMessage,
      )),
    );

    final schedule = tutoring.upsertSchedule(
      classId: legacy.id,
      startTime: '10:00',
      endTime: '11:30',
      effectiveFrom: '2026-03-02',
      effectiveTo: '2026-03-02',
      recurrence: TutoringRecurrence.once,
      skipSchoolCheck: true,
    );
    final start = DateTime(2026, 3, 2, 10);
    final end = DateTime(2026, 3, 2, 11, 30);
    final startIso = start.toUtc().toIso8601String();
    final endIso = end.toUtc().toIso8601String();
    final estimate = _projectedAmount(
      student: legacy,
      schedule: schedule,
      startIso: startIso,
      endIso: endIso,
    );
    expect(estimate, 18.75);

    final completed = tutoring.commands.markOccurrenceCompleted(
      scheduleId: schedule.id,
      occurrenceDate: '2026-03-02',
      startIso: startIso,
      endIso: endIso,
    );
    final firstPay = repo.listSalaryRecords().singleWhere((item) => item.sessionId == completed.id);
    expect(firstPay.calculatedAmount, estimate);
    expect(repo.listSessions().where((item) => item.classId == legacy.id), hasLength(1));

    final again = tutoring.commands.markOccurrenceCompleted(
      scheduleId: schedule.id,
      occurrenceDate: '2026-03-02',
      startIso: startIso,
      endIso: endIso,
    );
    expect(again.id, completed.id);
    expect(repo.listSalaryRecords().where((item) => item.sessionId == completed.id), hasLength(1));

    tutoring.commands.cancelOccurrenceCompleted(
      scheduleId: schedule.id,
      occurrenceDate: '2026-03-02',
      sessionId: completed.id,
    );
    expect(repo.listSalaryRecords().where((item) => item.sessionId == completed.id), isEmpty);
    expect(repo.sessionById(completed.id)!.status, isNot(TutoringSessionStatus.completed));

    final redone = tutoring.commands.markOccurrenceCompleted(
      scheduleId: schedule.id,
      occurrenceDate: '2026-03-02',
      startIso: startIso,
      endIso: endIso,
    );
    expect(redone.id, completed.id);
    expect(repo.listSessions().where((item) => item.classId == legacy.id), hasLength(1));
    final redonePay = repo.listSalaryRecords().singleWhere((item) => item.sessionId == completed.id);
    expect(redonePay.calculatedAmount, 18.75);
    expect(redonePay.id, isNotEmpty);

    final zeroSession = tutoring.recordSession(
      classId: zero.id,
      scheduledAt: '2026-03-03T02:00:00.000Z',
      actualStart: '2026-03-03T02:00:00.000Z',
      actualEnd: '2026-03-03T03:00:00.000Z',
      status: TutoringSessionStatus.completed,
      durationMinutes: 60,
    );
    expect(
      repo.listSalaryRecords().singleWhere((item) => item.sessionId == zeroSession.id).calculatedAmount,
      0,
    );

    final stats = const StatsCenterService().build(
      kind: StatsCenterPeriodKind.month,
      source: StatsCenterSource(
        classes: repo.listClasses(),
        institutions: repo.listSalaryInstitutions(),
        sessions: repo.listSessions(),
        records: repo.listSalaryRecords(),
        schedules: repo.listSchedules(),
        sessionInstitutionIds: const {},
        now: DateTime(2026, 3, 15, 12),
      ),
    );
    final unassigned = stats.current.institutions.singleWhere(
      (item) => item.id == unassignedInstitutionId,
    );
    expect(unassigned.name, unassignedInstitutionName);
    expect(unassigned.sessions, 2);
    expect(unassigned.adjusted, 18.75);

    final kept = repo.classById(legacy.id)!;
    expect(kept.institutionId, isNull);
    expect(kept.customHourlyRate, 12.5);
    final edited = tutoring.upsertStudent(
      id: legacy.id,
      name: legacy.name,
      gradeLevel: legacy.gradeLevel,
      customHourlyRate: 12.5,
    );
    expect(edited.institutionId, isNull);
    expect(edited.customHourlyRate, 12.5);
  });

  test('零机构账号可以新增自定义学生并记课，已归属机构的学生和已结算金额不变', () {
    final assigned = repo.upsertClass(
      name: '机构生',
      subject: '数学',
      gradeLevel: 'senior_1',
      institutionId: 'inst-default',
      nowIso: '2026-03-01T00:00:00.000Z',
    );
    final customAssigned = repo.upsertClass(
      name: '机构自定义',
      subject: '数学',
      gradeLevel: 'senior_1',
      institutionId: 'inst-default',
      customHourlyRate: 200,
      nowIso: '2026-03-01T00:00:00.000Z',
    );
    final assignedSession = repo.upsertSession(
      classId: assigned.id,
      scheduledAt: '2026-03-04T01:00:00.000Z',
      actualStart: '2026-03-04T01:00:00.000Z',
      actualEnd: '2026-03-04T02:00:00.000Z',
      status: TutoringSessionStatus.completed,
      durationMinutes: 60,
      lessonType: LessonType.regular,
      institutionId: 'inst-default',
      nowIso: '2026-03-04T02:00:00.000Z',
    );
    repo.upsertUnsettledSalaryRecord(
      sessionId: assignedSession.id,
      calculatedAmount: 90,
      nowIso: '2026-03-04T02:00:00.000Z',
    );
    repo.settleSalaryRecord(
      repo.listSalaryRecords().singleWhere((item) => item.sessionId == assignedSession.id).id,
      nowIso: '2026-03-04T02:00:00.000Z',
    );
    final customAssignedSession = repo.upsertSession(
      classId: customAssigned.id,
      scheduledAt: '2026-03-04T03:00:00.000Z',
      actualStart: '2026-03-04T03:00:00.000Z',
      actualEnd: '2026-03-04T04:00:00.000Z',
      status: TutoringSessionStatus.completed,
      durationMinutes: 60,
      lessonType: LessonType.regular,
      institutionId: 'inst-default',
      nowIso: '2026-03-04T04:00:00.000Z',
    );
    repo.upsertUnsettledSalaryRecord(
      sessionId: customAssignedSession.id,
      calculatedAmount: 200,
      nowIso: '2026-03-04T04:00:00.000Z',
    );
    repo.settleSalaryRecord(
      repo.listSalaryRecords().singleWhere((item) => item.sessionId == customAssignedSession.id).id,
      nowIso: '2026-03-04T04:00:00.000Z',
    );
    final assignedPay = repo.listSalaryRecords().singleWhere((item) => item.sessionId == assignedSession.id);
    final customAssignedPay =
        repo.listSalaryRecords().singleWhere((item) => item.sessionId == customAssignedSession.id);
    expect(assignedPay.calculatedAmount, 90);
    expect(assignedPay.isSettled, isTrue);
    expect(customAssignedPay.calculatedAmount, 200);
    expect(repo.classById(assigned.id)!.institutionId, 'inst-default');

    rulesFrameworkProbe = () => true;
    expect(
      () => tutoring.upsertStudent(name: '无价新学生', gradeLevel: 'senior_1'),
      throwsA(isA<AppException>().having(
        (error) => error.message,
        'message',
        newStudentNeedsRulesInstitutionMessage,
      )),
    );
    final created = tutoring.upsertStudent(
      name: '新自定义',
      gradeLevel: 'junior_high',
      customHourlyRate: 8.5,
    );
    expect(created.institutionId, isNull);
    expect(created.customHourlyRate, 8.5);
    expect(repo.listSalaryInstitutions().where((item) => item.name == '私课'), isEmpty);

    legacyCompatibilityEnded = () => true;
    final createdSession = tutoring.recordSession(
      classId: created.id,
      scheduledAt: '2026-03-05T02:00:00.000Z',
      actualStart: '2026-03-05T02:00:00.000Z',
      actualEnd: '2026-03-05T03:30:00.000Z',
      status: TutoringSessionStatus.completed,
      durationMinutes: 90,
    );
    expect(
      repo.listSalaryRecords().singleWhere((item) => item.sessionId == createdSession.id).calculatedAmount,
      12.75,
    );
    expect(
      () => tutoring.recordSession(
        classId: assigned.id,
        scheduledAt: '2026-03-06T01:00:00.000Z',
        actualStart: '2026-03-06T01:00:00.000Z',
        actualEnd: '2026-03-06T02:00:00.000Z',
        status: TutoringSessionStatus.completed,
        durationMinutes: 60,
      ),
      throwsA(isA<AppException>().having(
        (error) => error.message,
        'message',
        contains('旧机构已停止日常记课和排课'),
      )),
    );

    final assignedAfter = repo.listSalaryRecords().singleWhere((item) => item.sessionId == assignedSession.id);
    final customAfter =
        repo.listSalaryRecords().singleWhere((item) => item.sessionId == customAssignedSession.id);
    expect(assignedAfter.calculatedAmount, assignedPay.calculatedAmount);
    expect(assignedAfter.adjustedAmount, assignedPay.adjustedAmount);
    expect(assignedAfter.isSettled, isTrue);
    expect(customAfter.calculatedAmount, 200);
    expect(repo.classById(assigned.id)!.institutionId, 'inst-default');
    expect(repo.classById(created.id)!.institutionId, isNull);
  });

  test('重启和同步载荷保留空机构与自定义时薪', () async {
    final root = findRepoRoot()!;
    final directory = await Directory.systemTemp.createTemp('ttm-custom-rate-');
    final path = '${directory.path}${Platform.pathSeparator}data.db';
    final fileDb = sqlite3.open(path);
    const MigrationRunner().run(fileDb, await FilesystemMigrationSource(root).loadAll());
    final fileRepo = AgendaRepository(fileDb, salaryWritePolicy: OfficialSalaryWritePolicy(fileDb));
    final fileTutoring = TutoringService(fileRepo, salary: OfficialSalaryOperations(fileRepo), clock: FixedAppClock(DateTime.utc(2026, 3, 2)));
    rulesFrameworkProbe = () => true;
    final student = fileTutoring.upsertStudent(
      name: '保留时薪',
      gradeLevel: 'senior_1',
      customHourlyRate: 66.6,
    );
    expect(student.institutionId, isNull);
    fileDb.dispose();

    final reopened = sqlite3.open(path);
    final stored = reopened.select(
      'SELECT institution_id, custom_hourly_rate FROM tutoring_classes WHERE id = ?',
      [student.id],
    ).single;
    expect(stored['institution_id'], isNull);
    expect(stored['custom_hourly_rate'], 66.6);

    final columns = [
      for (final row in reopened.select('PRAGMA table_info(tutoring_classes)'))
        row['name'] as String,
    ];
    final sync = RecordSyncStore(reopened)
      ..install(
        {'tutoring_classes': ['id']},
        serverColumns: {'tutoring_classes': columns},
      );
    final payload = sync.localRow('tutoring_classes', jsonEncode([student.id]));
    expect(payload, isNotNull);
    expect(payload!.containsKey('institution_id'), isTrue);
    expect(payload['institution_id'], isNull);
    expect(payload['custom_hourly_rate'], 66.6);

    final trimmed = SyncSchemaView(null).trimPack({
      'tables': {
        'tutoring_classes': [
          {
            'id': student.id,
            'name': '保留时薪',
            'institution_id': null,
            'custom_hourly_rate': 66.6,
          },
        ],
      },
    });
    final packed = (trimmed['tables'] as Map)['tutoring_classes'] as List;
    expect((packed.single as Map)['institution_id'], isNull);
    expect((packed.single as Map)['custom_hourly_rate'], 66.6);

    reopened.dispose();
    await directory.delete(recursive: true);
  });
}

double? _projectedAmount({
  required TutoringClass student,
  required TutoringSchedule schedule,
  required String startIso,
  required String endIso,
}) {
  final agenda = buildWeekAgenda(
    snapshot: WeekAgendaSnapshot(
      semester: null,
      schoolEntries: const [],
      tutoringBlocks: [
        TimeBlock(
          id: '${schedule.id}:2026-03-02',
          sourceEntityId: schedule.id,
          start: startIso,
          end: endIso,
        ),
      ],
      classes: [student],
      schedules: [schedule],
      weekSessions: const [],
      allSessions: const [],
      salaryRecords: const [],
      institutions: const [],
      customTasks: const [],
    ),
    anchor: DateTime(2026, 3, 2),
  );
  final block = agenda.days.expand((day) => day.blocks).singleWhere(
        (item) => item.meta?.scheduleId == schedule.id,
      );
  return block.meta?.salaryAmount;
}
