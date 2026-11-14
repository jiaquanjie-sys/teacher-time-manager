import 'package:flutter/foundation.dart';

/// 首页操作撤销/恢复栈（进程内，重启清空）。
class HomeUndoEntry {
  const HomeUndoEntry({
    required this.label,
    required this.undo,
    required this.redo,
  });

  final String label;
  final VoidCallback undo;
  final VoidCallback redo;
}

class HomeUndoStack extends ChangeNotifier {
  HomeUndoStack({this.maxDepth = 30});

  final int maxDepth;
  final List<HomeUndoEntry> _undo = [];
  final List<HomeUndoEntry> _redo = [];

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  String? get undoLabel => _undo.isEmpty ? null : _undo.last.label;
  String? get redoLabel => _redo.isEmpty ? null : _redo.last.label;

  void push(HomeUndoEntry entry) {
    _undo.add(entry);
    while (_undo.length > maxDepth) {
      _undo.removeAt(0);
    }
    _redo.clear();
    notifyListeners();
  }

  void undo() {
    if (_undo.isEmpty) return;
    final entry = _undo.last;
    entry.undo();
    _undo.removeLast();
    _redo.add(entry);
    notifyListeners();
  }

  void redo() {
    if (_redo.isEmpty) return;
    final entry = _redo.last;
    entry.redo();
    _redo.removeLast();
    _undo.add(entry);
    notifyListeners();
  }

  void clear() {
    _undo.clear();
    _redo.clear();
    notifyListeners();
  }
}
