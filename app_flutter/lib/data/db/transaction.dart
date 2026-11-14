import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/data/db/write_access.dart';

int _savepointId = 0;

/// Savepoints also work when a caller already owns a transaction.
T inTransaction<T>(Database db, T Function() action) {
  assertDatabaseWritable(db);
  final name = 'ttm_${_savepointId++}';
  db.execute('SAVEPOINT $name');
  try {
    final result = action();
    db.execute('RELEASE SAVEPOINT $name');
    return result;
  } catch (_) {
    db.execute('ROLLBACK TO SAVEPOINT $name');
    db.execute('RELEASE SAVEPOINT $name');
    rethrow;
  }
}
