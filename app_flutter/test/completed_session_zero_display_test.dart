import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';
import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/salary_framework/client_payroll.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_compute_coordinator.dart';
import 'package:teacher_time_manager/domain/services/week_agenda_layout.dart';

import 'pending_estimate_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => applyWorkaroundToOpenSqlite3OnOldAndroidVersions());

  test('completed rules lesson without ledger does not display legacy zero',
      () async {
    final env = await openPendingEstimateEnv();
    addTearDown(env.dispose);
    ClientPayroll.bind(env.db);
    final done = env.seedPending(name: '记课后缺账');
    env.complete(done);
    expect(env.ledgerFen(done.id), 0);

    final week =
        env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
    AgendaBlock? block;
    for (final day in week.days) {
      for (final item in day.blocks) {
        if (item.meta?.sessionId == done.id) block = item;
      }
    }
    expect(block, isNotNull);
    expect(block!.meta?.salaryAmount, isNot(0));
    expect(blockSalaryLabel(block), isNot('¥0.00'));
    expect(blockSalaryLabel(block), '—');

    final month =
        env.home.loadMonth(yearMonth: '2026-11', computeSalary: false);
    AgendaBlock? monthBlock;
    for (final day in month.days) {
      for (final item in day.blocks) {
        if (item.meta?.sessionId == done.id) monthBlock = item;
      }
    }
    expect(monthBlock, isNotNull);
    expect(monthBlock!.meta?.salaryAmount, isNot(0));
    expect(blockSalaryLabel(monthBlock), isNot('¥0.00'));
  });

  test('non-primary preview publishes completed amount without writing ledger',
      () async {
    final env = await openPendingEstimateEnv();
    addTearDown(env.dispose);
    env.db.execute('UPDATE sync_meta SET payroll_primary=0 WHERE id=1');
    ClientPayroll.bind(env.db);
    final done = env.seedPending(name: '非主设备记课', durationMinutes: 120);
    env.complete(done, minutes: 120);
    await SalaryComputeCoordinator.of(env.db).ensureBaseline(env.db);
    expect(env.ledgerFen(done.id), 0);

    final week =
        env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
    AgendaBlock? block;
    for (final day in week.days) {
      for (final item in day.blocks) {
        if (item.meta?.sessionId == done.id) block = item;
      }
    }
    expect(block, isNotNull);
    expect(block!.meta?.salaryAmount, isNotNull);
    expect(block.meta!.salaryAmount, greaterThan(0));
    expect(blockSalaryLabel(block), isNot('¥0.00'));
    expect(blockSalaryLabel(block), isNot('—'));

    SalaryComputeCoordinator.of(env.db).published = null;
    final restarted =
        env.home.loadWeek(anchor: env.clock.now(), computeSalary: false);
    AgendaBlock? cached;
    for (final day in restarted.days) {
      for (final item in day.blocks) {
        if (item.meta?.sessionId == done.id) cached = item;
      }
    }
    expect(cached, isNotNull);
    expect(cached!.meta?.salaryAmount, greaterThan(0));
    expect(env.ledgerFen(done.id), 0);
    expect(
        env.db
            .select(
                "SELECT 1 FROM sqlite_master WHERE type='table' AND name='local_salary_preview'")
            .isNotEmpty,
        isTrue);
    expect(
        env.db
            .select(
                'SELECT amount_fen FROM local_salary_preview WHERE session_id=?',
                [done.id])
            .single['amount_fen'] as int,
        greaterThan(0));
  });
}
