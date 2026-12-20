import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/domain/services/sync_progress_guard.dart';

void main() {
  late Database db;
  late SyncProgressGuard guard;

  setUp(() {
    db = sqlite3.openInMemory();
    guard = SyncProgressGuard(db)..install();
  });
  tearDown(() => db.dispose());

  test('alternating fingerprints still exhaust the batch retry budget', () {
    for (var i = 0; i < SyncProgressGuard.batchRetryLimit; i++) {
      guard.noteAttempt(
        fingerprint: i.isEven ? 'aaa' : 'bbb',
        progressed: false,
        generation: 'g1',
      );
    }
    expect(guard.paused, isTrue);
    expect(guard.reason, 'no_progress');
  });

  test('progress resets the budget and unrelated resume does not clear pause',
      () {
    for (var i = 0; i < SyncProgressGuard.consecutiveLimit; i++) {
      guard.noteAttempt(
        fingerprint: 'same',
        progressed: false,
        generation: 'g1',
      );
    }
    expect(guard.paused, isTrue);
    guard.resumeIfProgress(fingerprint: 'same', userResolved: false);
    expect(guard.paused, isTrue);
    guard.resumeIfProgress(
        fingerprint: 'changed', userResolved: false, relevant: false);
    expect(guard.paused, isTrue);
    guard.resumeIfProgress(
        fingerprint: 'changed', userResolved: false, relevant: true);
    expect(guard.paused, isFalse);
  });

  test('reason_change_resets_the_reason_budget', () {
    for (var i = 0; i < SyncProgressGuard.consecutiveLimit; i++) {
      guard.noteAttempt(
        fingerprint: 'group',
        progressed: false,
        generation: 'g1',
        reason: 'rejected_field_group',
      );
    }
    expect(guard.paused, isTrue);
    guard.resumeIfProgress(
        fingerprint: 'group', userResolved: true, relevant: true);
    for (var i = 0; i < SyncProgressGuard.consecutiveLimit - 1; i++) {
      guard.noteAttempt(
        fingerprint: 'tie',
        progressed: false,
        generation: 'g1',
        reason: 'rejected_field_tie',
      );
    }
    expect(guard.paused, isFalse);
    expect(guard.state['consecutive'], SyncProgressGuard.consecutiveLimit - 1);
  });
}
