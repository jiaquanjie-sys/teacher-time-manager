import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_time_manager/domain/services/sync_request_budget.dart';

void main() {
  test('account budget blocks further requests until the window ends', () {
    var now = DateTime.utc(2026, 12, 20, 8);
    final budget = SyncRequestBudget(
      limit: 2,
      window: const Duration(minutes: 15),
      clock: () => now,
    );
    expect(budget.allow(), isTrue);
    budget.noteRequest();
    budget.noteRequest();
    expect(budget.allow(), isFalse);
    now = now.add(const Duration(minutes: 16));
    expect(budget.blocked, isFalse);
    expect(budget.allow(), isTrue);
  });

  test('retry after extends the shared cooldown', () {
    var now = DateTime.utc(2026, 12, 20, 8);
    final budget = SyncRequestBudget(clock: () => now);
    budget.noteRetryAfter(const Duration(seconds: 30));
    expect(budget.blocked, isTrue);
    now = now.add(const Duration(seconds: 31));
    expect(budget.blocked, isFalse);
  });
}
