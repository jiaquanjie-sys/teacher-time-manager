import 'package:flutter/foundation.dart';
import 'package:sqlite3/sqlite3.dart';

/// Domain invalidation is separate from authentication and sync progress.
class WorkspaceChanges extends ChangeNotifier {
  static final _instances=Expando<WorkspaceChanges>();
  static WorkspaceChanges forDatabase(Database db)=>_instances[db]??=WorkspaceChanges();
  Set<String> tables={};
  int homeRequest=0;
  int activeEditors=0;
  bool? writable;
  void accessChanged(bool value) {
    if(writable==value) return;
    writable=value;tables={};notifyListeners();
  }
  void openHome() {homeRequest++; tables={}; notifyListeners();}
  void applied(Iterable<String> changed) {
    tables=changed.toSet();
    if(tables.isNotEmpty) notifyListeners();
  }
}
