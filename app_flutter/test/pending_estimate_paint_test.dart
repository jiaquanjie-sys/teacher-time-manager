import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';
import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/salary_framework/client_payroll.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_compute_coordinator.dart';
import 'package:teacher_time_manager/domain/services/agenda_day_stats.dart';
import 'package:teacher_time_manager/domain/services/pending_rules_salary.dart';
import 'package:teacher_time_manager/domain/services/week_agenda_layout.dart';

import 'pending_estimate_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => applyWorkaroundToOpenSqlite3OnOldAndroidVersions());

  test('estimate paint does not overwrite completed locked amounts', () async {
    final env = await openPendingEstimateEnv();
    addTearDown(env.dispose);
    final done = env.seedPending(name: '已上锁定');
    final pending = env.seedPending(
      name: '待上',
      scheduledAt: '2026-11-21T04:00:00.000Z',
    );
    env.complete(done);
    env.db.execute(
      'UPDATE salary_records SET calculated_amount = 999, is_settled = 1 WHERE session_id = ?',
      [done.id],
    );
    ClientPayroll.bind(env.db);
    await SalaryComputeCoordinator.of(env.db).ensureBaseline(env.db);
    final week =
        env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
    final blocks = [
      for (final day in week.days) [...day.blocks],
    ];
    AgendaBlock? completedBefore;
    for (final day in blocks) {
      for (final block in day) {
        if (block.meta?.sessionId == done.id) completedBefore = block;
      }
    }
    expect(completedBefore, isNotNull);
    final earnedBefore = completedBefore!.meta?.salaryAmount;
    final input = classifySalaryEstimateInput(env.db, blocks);
    final result = await SalaryComputeCoordinator.of(env.db).estimatePending(
      env.db,
      input,
      SalaryEstimateViewToken(
        workspaceKey: 'paint',
        viewKey: 'week:${week.weekStart}',
        viewSerial: 1,
      ),
    );
    paintSalaryEstimateResult(blocks, result);
    AgendaBlock? completedAfter;
    AgendaBlock? pendingAfter;
    for (final day in blocks) {
      for (final block in day) {
        if (block.meta?.sessionId == done.id) completedAfter = block;
        if (block.meta?.sessionId == pending.id) pendingAfter = block;
      }
    }
    expect(completedAfter!.meta?.salaryAmount, earnedBefore);
    expect(completedAfter.meta?.completionStatus, 'completed');
    expect(pendingAfter!.meta?.completionStatus, 'pending');
    expect(result.items.containsKey(done.id), isFalse);
    expect(pendingAfter.meta?.salaryAmount, 180);
  });

  test('paint skips a lesson that became completed during estimate', () {
    final blocks = [
      [
        const AgendaBlock(
          id: 'b1',
          title: '刚记上',
          start: '2026-11-20T04:00:00.000Z',
          end: '2026-11-20T06:00:00.000Z',
          category: AgendaCategory.tutoring,
          meta: AgendaBlockMeta(
            sessionId: 's1',
            completionStatus: 'completed',
            salaryAmount: 88,
            salaryDisplay: 'latest',
          ),
        ),
      ],
    ];
    paintSalaryEstimateResult(
      blocks,
      SalaryEstimateResult(
        identity: const SalaryEstimateRequestIdentity(
          inputIdentity: 'x',
          requestId: 'r',
          attemptGeneration: 1,
          workspaceKey: 'paint',
          viewKey: 'week',
          viewSerial: 1,
          expectedIds: ['s1'],
          asOfDate: '2026-11-20',
          timezone: 'Asia/Shanghai',
        ),
        expectedIds: const ['s1'],
        items: const {
          's1': SalaryEstimateItem(
            sessionId: 's1',
            state: SalaryEstimateItemState.latest,
            amountFen: 18000,
          ),
        },
        outcome: SalaryEstimateOutcome.complete,
      ),
    );
    expect(blocks.first.first.meta?.salaryAmount, 88);
  });

  test('status labels win over empty amounts', () {
    AgendaBlock pending(String display, {double? amount}) => AgendaBlock(
          id: display,
          title: display,
          start: '2026-11-20T04:00:00.000Z',
          end: '2026-11-20T06:00:00.000Z',
          category: AgendaCategory.tutoring,
          meta: AgendaBlockMeta(
            completionStatus: 'pending',
            salaryDisplay: display,
            salaryAmount: amount,
          ),
        );
    expect(blockSalaryLabel(pending('blocked')), '资料不完整');
    expect(blockSalaryLabel(pending('frozen')), '规则未生效/已停用');
    expect(blockSalaryLabel(pending('error')), '预估失败');
    expect(blockSalaryLabel(pending('timeout')), '预估超时');
    expect(blockSalaryLabel(pending('computing')), '计算中');
    expect(blockSalaryLabel(pending('latest', amount: 0)), '¥0.00');
  });

  test('fen money keeps cents and negatives; unknown is not zero', () {
    expect(formatMoney(0.01), '0.01');
    expect(formatMoney(112.55), '112.55');
    expect(formatMoney(-10.25), '-10.25');
    expect(formatMoney(0), '0');
    const blocks = [
      AgendaBlock(
        id: 'a',
        title: '分',
        start: '2026-11-20T01:00:00.000Z',
        end: '2026-11-20T02:00:00.000Z',
        category: AgendaCategory.tutoring,
        meta: AgendaBlockMeta(
          completionStatus: 'pending',
          salaryAmount: 0.01,
        ),
      ),
      AgendaBlock(
        id: 'b',
        title: '分位',
        start: '2026-11-20T03:00:00.000Z',
        end: '2026-11-20T04:00:00.000Z',
        category: AgendaCategory.tutoring,
        meta: AgendaBlockMeta(
          completionStatus: 'pending',
          salaryAmount: 112.55,
        ),
      ),
      AgendaBlock(
        id: 'c',
        title: '负',
        start: '2026-11-20T05:00:00.000Z',
        end: '2026-11-20T06:00:00.000Z',
        category: AgendaCategory.tutoring,
        meta: AgendaBlockMeta(
          completionStatus: 'pending',
          salaryAmount: -10.25,
        ),
      ),
      AgendaBlock(
        id: 'd',
        title: '未知',
        start: '2026-11-20T07:00:00.000Z',
        end: '2026-11-20T08:00:00.000Z',
        category: AgendaCategory.tutoring,
        meta: AgendaBlockMeta(
          completionStatus: 'pending',
        ),
      ),
    ];
    final summary = summarizeTutoringDayBlocks(blocks);
    expect((summary.projectedSalary * 100).round(), 10231);
    expect(summary.unknownSalaryCount, 1);
    final lines = formatTutoringDayStatsLines(blocks);
    expect(lines!.money, contains('102.31'));
    expect(lines.money, contains('待核算1'));
  });
}
