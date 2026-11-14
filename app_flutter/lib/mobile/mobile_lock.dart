import 'dart:io';
import 'package:sqlite3/sqlite3.dart';

Future<T> withMobileLock<T>(Directory root, Future<T> Function() action) async {
  final db = sqlite3.open('${root.path}/coordination.sqlite');
  db.execute('PRAGMA busy_timeout=0');
  try {
    final deadline = DateTime.now().add(const Duration(minutes: 2));
    while (true) {
      try {
        db.execute('BEGIN IMMEDIATE');
        break;
      } on SqliteException catch (e) {
        if ((e.resultCode != 5 && e.resultCode != 6) ||
            DateTime.now().isAfter(deadline)) {
          rethrow;
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
    return await action();
  } finally {
    try {
      db.execute('ROLLBACK');
    } catch (_) {}
    db.dispose();
  }
}
