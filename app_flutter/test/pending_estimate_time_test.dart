import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';
import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/salary_framework/client_payroll.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_compute_coordinator.dart';
import 'package:teacher_time_manager/domain/services/pending_rules_salary.dart';

import 'pending_estimate_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => applyWorkaroundToOpenSqlite3OnOldAndroidVersions());

  test('timezone or business date change invalidates estimate identity',
      () async {
    final env = await openPendingEstimateEnv();
    addTearDown(env.dispose);
    env.seedPending();
    ClientPayroll.bind(env.db);
    final coord = SalaryComputeCoordinator.of(env.db);
    final week =
        env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
    final input = classifySalaryEstimateInput(
      env.db,
      week.days.map((day) => day.blocks),
    );
    final first = await coord.estimatePending(
      env.db,
      input,
      SalaryEstimateViewToken(
        workspaceKey: 'time',
        viewKey: 'week:${week.weekStart}',
        viewSerial: 1,
      ),
    );
    env.db.execute(
      "INSERT OR REPLACE INTO user_preferences(id, timezone) VALUES('default', 'America/New_York')",
    );
    final second = await coord.estimatePending(
      env.db,
      input,
      SalaryEstimateViewToken(
        workspaceKey: 'time',
        viewKey: 'week:${week.weekStart}',
        viewSerial: 2,
      ),
    );
    expect(second.identity.timezone, 'America/New_York');
    expect(
      second.identity.asOfDate != first.identity.asOfDate ||
          second.identity.timezone != first.identity.timezone,
      isTrue,
    );
    expect(second.identity.inputIdentity, isNot(first.identity.inputIdentity));
  });

  test('injected clock crossing midnight changes estimate identity', () async {
    final env = await openPendingEstimateEnv();
    addTearDown(() {
      rulesFrameworkNow = DateTime.now;
      env.dispose();
    });
    var now = DateTime.utc(2026, 11, 20, 15, 30);
    rulesFrameworkNow = () => now;
    env.seedPending();
    ClientPayroll.bind(env.db);
    final coord = SalaryComputeCoordinator.of(env.db);
    final week =
        env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
    final input = classifySalaryEstimateInput(
      env.db,
      week.days.map((day) => day.blocks),
    );
    final first = await coord.estimatePending(
      env.db,
      input,
      SalaryEstimateViewToken(
        workspaceKey: 'time',
        viewKey: 'week:${week.weekStart}',
        viewSerial: 1,
      ),
    );
    expect(first.identity.asOfDate, '2026-11-20');
    now = DateTime.utc(2026, 11, 20, 16, 30);
    final second = await coord.estimatePending(
      env.db,
      input,
      SalaryEstimateViewToken(
        workspaceKey: 'time',
        viewKey: 'week:${week.weekStart}',
        viewSerial: 2,
      ),
    );
    expect(second.identity.asOfDate, '2026-11-21');
    expect(second.identity.inputIdentity, isNot(first.identity.inputIdentity));
  });

  test('recorded session institution wins over later class transfer', () async {
    final env = await openPendingEstimateEnv();
    addTearDown(env.dispose);
    env.addInstitution('inst-b', '机构B');
    final lesson = env.seedPending(name: '转机构');
    env.db.execute(
      "UPDATE tutoring_sessions SET institution_id = 'inst-r' WHERE id = ?",
      [lesson.id],
    );
    env.db.execute(
      "UPDATE tutoring_classes SET institution_id = 'inst-b' WHERE id = ?",
      [lesson.classId],
    );
    ClientPayroll.bind(env.db);
    final week =
        env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
    final input = classifySalaryEstimateInput(
      env.db,
      week.days.map((day) => day.blocks),
    );
    final overlay =
        input.computableOverlays.firstWhere((row) => row['id'] == lesson.id);
    expect(overlay['institution_id'], 'inst-r');
  });

  test('stopped rules produce a frozen or blocked terminal state', () async {
    final env = await openPendingEstimateEnv();
    addTearDown(env.dispose);
    final lesson = env.seedPending(name: '停用');
    env.stopInstitutionRules('inst-r');
    ClientPayroll.bind(env.db);
    final week =
        env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
    final input = classifySalaryEstimateInput(
      env.db,
      week.days.map((day) => day.blocks),
    );
    final result = await SalaryComputeCoordinator.of(env.db).estimatePending(
      env.db,
      input,
      const SalaryEstimateViewToken(
        workspaceKey: 'time',
        viewKey: 'week:stopped',
        viewSerial: 1,
      ),
    );
    expect(result.items[lesson.id], isNotNull);
    expect(
      result.items[lesson.id]!.state,
      anyOf(SalaryEstimateItemState.blocked, SalaryEstimateItemState.frozen),
    );
    expect(result.items[lesson.id]!.reasonCode, isNotEmpty);
    expect(result.items[lesson.id]!.amountFen, isNull);
  });

  test('trial without classId is excluded with a dedicated reason', () async {
    final env = await openPendingEstimateEnv();
    addTearDown(env.dispose);
    final blocks = [
      [
        const AgendaBlock(
          id: 'trial-1',
          title: '试听',
          start: '2026-11-20T04:00:00.000Z',
          end: '2026-11-20T05:00:00.000Z',
          category: AgendaCategory.tutoring,
          meta: AgendaBlockMeta(
            completionStatus: 'pending',
            lessonType: 'trial',
            durationMinutes: 60,
          ),
        ),
      ],
    ];
    final input = classifySalaryEstimateInput(env.db, blocks);
    expect(input.visiblePendingIds, ['agenda-projection:trial-1']);
    expect(input.excludedItems['agenda-projection:trial-1']?.reasonCode,
        'trial-missing-class');
    expect(input.expectedIds, isEmpty);
  });
}
