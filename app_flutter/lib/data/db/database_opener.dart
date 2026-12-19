import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

Database openSqliteDatabase(String dbPath) {
  final db = sqlite3.open(p.normalize(dbPath));
  db.execute('PRAGMA foreign_keys = ON');
  db.execute('PRAGMA busy_timeout = 8000');
  db.execute('PRAGMA journal_mode = WAL');
  return db;
}
