import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/data/db/write_access.dart';

import 'package:teacher_time_manager/data/db/sqlite_row.dart';
import 'package:teacher_time_manager/domain/models/holiday_calendar.dart';

class HolidayCalendarRepository {
  HolidayCalendarRepository(this.db);

  final Database db;

  String? checkedDate() {
    final rows = db.select(
      "SELECT holiday_calendar_checked_date FROM user_preferences "
      "WHERE id = 'default'",
    );
    if (rows.isEmpty) return null;
    return rows.first.strOrNull('holiday_calendar_checked_date');
  }

  String? syncedAt() {
    final rows = db.select(
      "SELECT holiday_calendar_synced_at FROM user_preferences "
      "WHERE id = 'default'",
    );
    if (rows.isEmpty) return null;
    return rows.first.strOrNull('holiday_calendar_synced_at');
  }

  int countYear(int year) {
    final rows = db.select(
      'SELECT COUNT(*) AS n FROM public_calendar_holidays WHERE year = ?',
      [year],
    );
    if (rows.isEmpty) return 0;
    return rows.first.integer('n');
  }

  void replaceYear(int year, List<HolidayCalendarDay> days, String fetchedAt) {
    assertDatabaseWritable(db);
    db.execute('SAVEPOINT holiday_year');
    try {
      db.execute('DELETE FROM public_calendar_holidays WHERE year = ?', [year]);
      for (final day in days) {
        db.execute(
          'INSERT INTO public_calendar_holidays '
          '(date_key, year, name, kind, source, fetched_at) '
          'VALUES (?, ?, ?, ?, ?, ?)',
          [day.dateKey, day.year, day.name, day.kind, 'timor.tech', fetchedAt],
        );
      }
      db.execute('RELEASE holiday_year');
    } catch (error) {
      try {
        db.execute('ROLLBACK TO holiday_year');
        db.execute('RELEASE holiday_year');
      } catch (_) {}
      rethrow;
    }
  }

  void markChecked({
    required String checkedDate,
    String? syncedAt,
  }) {
    assertDatabaseWritable(db);
    _ensureDefaultRow();
    if (syncedAt == null) {
      db.execute(
        "UPDATE user_preferences SET holiday_calendar_checked_date = ? "
        "WHERE id = 'default'",
        [checkedDate],
      );
      return;
    }
    db.execute(
      "UPDATE user_preferences SET holiday_calendar_checked_date = ?, "
      "holiday_calendar_synced_at = ? WHERE id = 'default'",
      [checkedDate, syncedAt],
    );
  }

  void _ensureDefaultRow() {
    assertDatabaseWritable(db);
    db.execute("INSERT OR IGNORE INTO user_preferences (id) VALUES ('default')");
  }

  void saveSync(Map<int,List<HolidayCalendarDay>> years,String checkedDate,String fetchedAt) {
    assertDatabaseWritable(db);
    db.execute('SAVEPOINT holiday_sync');
    try {
      for(final entry in years.entries) { replaceYear(entry.key,entry.value,fetchedAt); }
      markChecked(checkedDate:checkedDate,syncedAt:years.isEmpty?null:fetchedAt);
      db.execute('RELEASE holiday_sync');
    } catch (_) {
      db.execute('ROLLBACK TO holiday_sync');db.execute('RELEASE holiday_sync');rethrow;
    }
  }
}
