import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_time_manager/domain/services/sync_policy.dart';

void main() {
  const open = SyncContext(
    replaceAccepted: true,
    entitled: true,
    offline: false,
    updateReadOnly: false,
    canWrite: true,
    holdReadOnly: false,
    hasConflicts: false,
    uploadPaused: false,
  );

  test('evaluateSync sends only when every admission gate is open', () {
    expect(evaluateSync(open).mayPush, isTrue);
    expect(evaluateSync(open).admission, SyncAdmission.send);
  });

  test('evaluateSync keeps a paused upload on pullOnly', () {
    final decision = evaluateSync(open.copyWith(uploadPaused: true));
    expect(decision.mayPush, isFalse);
    expect(decision.admission, SyncAdmission.pullOnly);
    expect(decision.reason, 'paused');
  });

  test('evaluateSync recomputes after conflicts appear', () {
    expect(evaluateSync(open).mayPush, isTrue);
    final afterPull = evaluateSync(open.copyWith(hasConflicts: true));
    expect(afterPull.mayPush, isFalse);
    expect(afterPull.admission, SyncAdmission.needsUser);
  });

  test('evaluateSync still sends independent work when another group conflicts',
      () {
    final decision = evaluateSync(
        open.copyWith(hasConflicts: true, hasUploadableWork: true));
    expect(decision.mayPush, isTrue);
    expect(decision.admission, SyncAdmission.send);
  });
}
