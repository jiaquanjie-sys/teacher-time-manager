import 'package:sqlite3/sqlite3.dart';

import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/write_access.dart';
import 'package:teacher_time_manager/data/db/sqlite_row.dart';
import 'package:teacher_time_manager/domain/models/semester.dart';
import 'package:teacher_time_manager/domain/models/user_preferences.dart';

class UserSettingsRepository {
  UserSettingsRepository(this.db);

  final Database db;

  List<Semester> listSemesters() {
    final rows = db.select(
      'SELECT id, name, start_date, end_date, total_teaching_weeks, week1_start_date, is_active '
      'FROM semesters ORDER BY start_date DESC, name ASC',
    );
    return [for (final row in rows) _semesterFrom(row)];
  }

  Semester? activeSemester() {
    final rows = db.select(
      'SELECT id, name, start_date, end_date, total_teaching_weeks, week1_start_date, is_active '
      'FROM semesters WHERE is_active = 1 LIMIT 1',
    );
    if (rows.isEmpty) return null;
    return _semesterFrom(rows.first);
  }

  Semester? semesterById(String id) {
    final rows = db.select(
      'SELECT id, name, start_date, end_date, total_teaching_weeks, week1_start_date, is_active '
      'FROM semesters WHERE id = ?',
      [id],
    );
    if (rows.isEmpty) return null;
    return _semesterFrom(rows.first);
  }

  Semester upsertSemester({
    String? id,
    required String name,
    required String startDate,
    required String endDate,
    required int totalTeachingWeeks,
    required String week1StartDate,
    bool? isActive,
  }) {
    final resolvedId =
        (id != null && id.trim().isNotEmpty) ? id.trim() : newSemesterId();
    final existing = semesterById(resolvedId);
    final resolvedActive = isActive ?? existing?.isActive ?? false;

    if (existing != null) {
      db.execute(
        'UPDATE semesters SET name = ?, start_date = ?, end_date = ?, '
        'total_teaching_weeks = ?, week1_start_date = ?, is_active = ? WHERE id = ?',
        [
          name,
          startDate,
          endDate,
          totalTeachingWeeks,
          week1StartDate,
          resolvedActive ? 1 : 0,
          resolvedId,
        ],
      );
    } else {
      db.execute(
        'INSERT INTO semesters '
        '(id, name, start_date, end_date, total_teaching_weeks, week1_start_date, is_active) '
        'VALUES (?, ?, ?, ?, ?, ?, ?)',
        [
          resolvedId,
          name,
          startDate,
          endDate,
          totalTeachingWeeks,
          week1StartDate,
          resolvedActive ? 1 : 0,
        ],
      );
    }

    if (resolvedActive) {
      _activateExclusive(resolvedId);
    }

    return semesterById(resolvedId)!;
  }

  /// U-001：同一时刻仅一个 `is_active = 1`。
  Semester setActiveSemester(String id) {
    final trimmed = id.trim();
    if (semesterById(trimmed) == null) {
      throw AppException('学期不存在: $trimmed');
    }
    db.execute('BEGIN');
    try {
      _activateExclusive(trimmed);
      db.execute('COMMIT');
    } catch (error) {
      try {
        db.execute('ROLLBACK');
      } catch (_) {}
      rethrow;
    }
    return semesterById(trimmed)!;
  }

  void _activateExclusive(String id) {
    db.execute('UPDATE semesters SET is_active = 0');
    db.execute('UPDATE semesters SET is_active = 1 WHERE id = ?', [id]);
  }

  UserPreferences ensureDefaultPreferences() {
    assertDatabaseWritable(db);
    db.execute(
        "INSERT OR IGNORE INTO user_preferences (id) VALUES ('default')");
    return getPreferences();
  }

  UserPreferences getPreferences() {
    ensureDefaultRow();
    final rows = db.select(
      "SELECT id, wake_time, sleep_time, lunch_start, lunch_end, work_days, "
      'default_reminder_minutes, enable_notifications, enable_auto_scheduling, timezone, '
      "COALESCE(clock_source, 'local') AS clock_source, "
      'COALESCE(network_clock_offset_ms, 0) AS network_clock_offset_ms, '
      'network_clock_synced_at, '
      "COALESCE(school_period_timetable_json, '') AS school_period_timetable_json, "
      "COALESCE(appearance_style, 'default') AS appearance_style, "
      "COALESCE(appearance_skin_json, '') AS appearance_skin_json, "
      "COALESCE(llm_settings_json, '') AS llm_settings_json, "
      "COALESCE(show_trial_star, 1) AS show_trial_star, "
      "COALESCE(show_lesson_prep, 1) AS show_lesson_prep, "
      "COALESCE(show_holiday_sticker, 1) AS show_holiday_sticker, "
      "COALESCE(agenda_grid_start_hour, 8) AS agenda_grid_start_hour, "
      "COALESCE(agenda_grid_end_hour, 24) AS agenda_grid_end_hour "
      "FROM user_preferences WHERE id = 'default'",
    );
    if (rows.isEmpty) {
      return const UserPreferences(
        id: 'default',
        wakeTime: '06:30',
        sleepTime: '23:00',
        lunchStart: '12:00',
        lunchEnd: '13:00',
        workDays: '1,2,3,4,5',
        defaultReminderMinutes: 30,
        enableNotifications: true,
        enableAutoScheduling: false,
        timezone: 'Asia/Shanghai',
        clockSource: clockSourceLocal,
        networkClockOffsetMs: 0,
      );
    }
    return _preferencesFrom(rows.first);
  }

  void ensureDefaultRow() {
    if (_isReadOnly()) {
      return;
    }
    if (db
        .select("SELECT 1 FROM user_preferences WHERE id = 'default'")
        .isNotEmpty) {
      return;
    }
    db.execute(
        "INSERT OR IGNORE INTO user_preferences (id) VALUES ('default')");
  }

  UserPreferences updatePreferences(UpdatePreferencesInput input) {
    assertDatabaseWritable(db);
    final current = getPreferences();
    final wakeTime = input.wakeTime ?? current.wakeTime;
    final sleepTime = input.sleepTime ?? current.sleepTime;
    final lunchStart = input.lunchStart ?? current.lunchStart;
    final lunchEnd = input.lunchEnd ?? current.lunchEnd;
    final workDays = input.workDays ?? current.workDays;
    final defaultReminderMinutes =
        input.defaultReminderMinutes ?? current.defaultReminderMinutes;
    final enableNotifications =
        input.enableNotifications ?? current.enableNotifications;
    final enableAutoScheduling =
        input.enableAutoScheduling ?? current.enableAutoScheduling;
    final timezone = input.timezone ?? current.timezone;
    final clockSource = input.clockSource ?? current.clockSource;
    final networkClockOffsetMs =
        input.networkClockOffsetMs ?? current.networkClockOffsetMs;
    final networkClockSyncedAt = input.clearNetworkClockSyncedAt
        ? null
        : (input.networkClockSyncedAt ?? current.networkClockSyncedAt);
    final schoolPeriodTimetableJson =
        input.schoolPeriodTimetableJson ?? current.schoolPeriodTimetableJson;
    final appearanceStyle = input.appearanceStyle ?? current.appearanceStyle;
    final appearanceSkinJson =
        input.appearanceSkinJson ?? current.appearanceSkinJson;
    final llmSettingsJson = input.llmSettingsJson ?? current.llmSettingsJson;
    final showTrialStar = input.showTrialStar ?? current.showTrialStar;
    final showLessonPrep = input.showLessonPrep ?? current.showLessonPrep;
    final showHolidaySticker =
        input.showHolidaySticker ?? current.showHolidaySticker;
    final agendaGridStartHour =
        input.agendaGridStartHour ?? current.agendaGridStartHour;
    final agendaGridEndHour =
        input.agendaGridEndHour ?? current.agendaGridEndHour;

    db.execute(
      "UPDATE user_preferences SET wake_time = ?, sleep_time = ?, lunch_start = ?, "
      'lunch_end = ?, work_days = ?, default_reminder_minutes = ?, '
      'enable_notifications = ?, enable_auto_scheduling = ?, timezone = ?, '
      'clock_source = ?, network_clock_offset_ms = ?, network_clock_synced_at = ?, '
      "school_period_timetable_json = ?, appearance_style = ?, appearance_skin_json = ?, "
      "llm_settings_json = ?, show_trial_star = ?, show_lesson_prep = ?, "
      "show_holiday_sticker = ?, "
      "agenda_grid_start_hour = ?, agenda_grid_end_hour = ? "
      "WHERE id = 'default'",
      [
        wakeTime,
        sleepTime,
        lunchStart,
        lunchEnd,
        workDays,
        defaultReminderMinutes,
        enableNotifications ? 1 : 0,
        enableAutoScheduling ? 1 : 0,
        timezone,
        clockSource,
        networkClockOffsetMs,
        networkClockSyncedAt,
        schoolPeriodTimetableJson,
        appearanceStyle,
        appearanceSkinJson,
        llmSettingsJson,
        showTrialStar ? 1 : 0,
        showLessonPrep ? 1 : 0,
        showHolidaySticker ? 1 : 0,
        agendaGridStartHour,
        agendaGridEndHour,
      ],
    );
    return getPreferences();
  }

  String getHomeToolbarOrderRaw() {
    ensureDefaultRow();
    final rows = db.select(
      "SELECT COALESCE(home_toolbar_order, '') AS home_toolbar_order "
      "FROM user_preferences WHERE id = 'default'",
    );
    if (rows.isEmpty) return '';
    return rows.first.str('home_toolbar_order');
  }

  void setHomeToolbarOrderRaw(String order) {
    assertDatabaseWritable(db);
    ensureDefaultRow();
    db.execute(
      "UPDATE user_preferences SET home_toolbar_order = ? WHERE id = 'default'",
      [order],
    );
  }

  bool isHomeSidebarCollapsed() {
    ensureDefaultRow();
    final rows = db.select(
      "SELECT COALESCE(home_sidebar_collapsed, 0) AS home_sidebar_collapsed "
      "FROM user_preferences WHERE id = 'default'",
    );
    if (rows.isEmpty) return false;
    return rows.first.flag('home_sidebar_collapsed');
  }

  void setHomeSidebarCollapsed(bool collapsed) {
    assertDatabaseWritable(db);
    ensureDefaultRow();
    db.execute(
      "UPDATE user_preferences SET home_sidebar_collapsed = ? WHERE id = 'default'",
      [collapsed ? 1 : 0],
    );
  }

  bool _isReadOnly() {
    final rows = db.select('PRAGMA query_only');
    if (rows.isEmpty) return false;
    final value = rows.first['query_only'] ?? rows.first.values.first;
    return value == 1 || value == '1';
  }

  Semester _semesterFrom(Row row) {
    return Semester(
      id: row.str('id'),
      name: row.str('name'),
      startDate: row.str('start_date'),
      endDate: row.str('end_date'),
      totalTeachingWeeks: row.integer('total_teaching_weeks'),
      week1StartDate: row.str('week1_start_date'),
      isActive: row.flag('is_active'),
    );
  }

  UserPreferences _preferencesFrom(Row row) {
    return UserPreferences(
      id: row.str('id'),
      wakeTime: row.str('wake_time'),
      sleepTime: row.str('sleep_time'),
      lunchStart: row.str('lunch_start'),
      lunchEnd: row.str('lunch_end'),
      workDays: row.str('work_days'),
      defaultReminderMinutes: row.integer('default_reminder_minutes'),
      enableNotifications: row.flag('enable_notifications'),
      enableAutoScheduling: row.flag('enable_auto_scheduling'),
      timezone: row.str('timezone'),
      clockSource: row.str('clock_source'),
      networkClockOffsetMs: row.integer('network_clock_offset_ms'),
      networkClockSyncedAt: row.strOrNull('network_clock_synced_at'),
      schoolPeriodTimetableJson: row.str('school_period_timetable_json'),
      appearanceStyle: row.str('appearance_style'),
      appearanceSkinJson: row.str('appearance_skin_json'),
      llmSettingsJson: row.str('llm_settings_json'),
      showTrialStar: row.flag('show_trial_star'),
      showLessonPrep: row.flag('show_lesson_prep'),
      showHolidaySticker: row.flag('show_holiday_sticker'),
      agendaGridStartHour:
          row.integer('agenda_grid_start_hour', defaultAgendaGridStartHour),
      agendaGridEndHour:
          row.integer('agenda_grid_end_hour', defaultAgendaGridEndHour),
    );
  }
}

String newSemesterId() => 'sem-${DateTime.now().millisecondsSinceEpoch}';
