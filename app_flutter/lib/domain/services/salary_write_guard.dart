import 'package:sqlite3/sqlite3.dart';

/// Triggers reject edits to confirmed salary history unless
/// `salary_write_guard.maintenance` is set. Restores, orphan cleanup and
/// server-authoritative sync writes lift it only inside a savepoint, so a
/// failure or crash can never leave the guard lifted.
class SalaryWriteGuard {
  static bool _present(Database db) => db.select(
          "SELECT 1 FROM sqlite_master WHERE type='table' AND name='salary_write_guard'")
      .isNotEmpty;

  static T maintenance<T>(Database db, T Function() action) {
    if (!_present(db)) return action();
    final rows = db.select('SELECT maintenance FROM salary_write_guard WHERE id=1');
    final before = rows.isEmpty ? 0 : rows.first['maintenance'] as int;
    db.execute('SAVEPOINT salary_write_guard');
    try {
      db.execute(
          'INSERT INTO salary_write_guard(id,maintenance) VALUES(1,1) ON CONFLICT(id) DO UPDATE SET maintenance=1');
      final result = action();
      db.execute('UPDATE salary_write_guard SET maintenance=? WHERE id=1', [before]);
      db.execute('RELEASE salary_write_guard');
      return result;
    } catch (_) {
      db.execute('ROLLBACK TO salary_write_guard');
      db.execute('RELEASE salary_write_guard');
      rethrow;
    }
  }
}
