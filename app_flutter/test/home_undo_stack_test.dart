import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_time_manager/domain/services/home_undo_stack.dart';

void main() {
  test('HomeUndoStack undoes and redoes in order', () {
    final stack = HomeUndoStack(maxDepth: 3);
    final log = <String>[];

    stack.push(
      HomeUndoEntry(
        label: 'A',
        undo: () => log.add('undo-A'),
        redo: () => log.add('redo-A'),
      ),
    );
    stack.push(
      HomeUndoEntry(
        label: 'B',
        undo: () => log.add('undo-B'),
        redo: () => log.add('redo-B'),
      ),
    );

    expect(stack.canUndo, isTrue);
    expect(stack.undoLabel, 'B');
    stack.undo();
    expect(log, ['undo-B']);
    expect(stack.canRedo, isTrue);
    expect(stack.redoLabel, 'B');
    stack.redo();
    expect(log, ['undo-B', 'redo-B']);

    stack.push(
      HomeUndoEntry(
        label: 'C',
        undo: () => log.add('undo-C'),
        redo: () => log.add('redo-C'),
      ),
    );
    expect(stack.canRedo, isFalse);
  });
}
