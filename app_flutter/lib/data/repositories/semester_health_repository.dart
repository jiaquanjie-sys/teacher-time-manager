import 'package:sqlite3/sqlite3.dart';

class SemesterHealth {
  const SemesterHealth({this.activeId, this.activeName});

  final String? activeId;
  final String? activeName;
}

class SemesterHealthRepository {
  SemesterHealthRepository(this.db);

  final Database db;

  SemesterHealth probe() {
    final rows = db.select(
      'SELECT id, name FROM semesters WHERE is_active = 1 LIMIT 1',
    );
    if (rows.isEmpty) return const SemesterHealth();
    return SemesterHealth(
      activeId: rows.first['id'] as String?,
      activeName: rows.first['name'] as String?,
    );
  }
}
