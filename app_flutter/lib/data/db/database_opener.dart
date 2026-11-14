import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

Database openSqliteDatabase(String dbPath) {
  final db = sqlite3.open(p.normalize(dbPath));
  db.execute('PRAGMA foreign_keys = ON');
  return db;
}
