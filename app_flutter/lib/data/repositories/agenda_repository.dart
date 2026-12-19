import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/data/db/write_access.dart';
import 'package:teacher_time_manager/data/db/transaction.dart';
import 'package:teacher_time_manager/domain/services/builtin_institutions.dart';

import 'package:teacher_time_manager/core/ids/id_generator.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/sqlite_row.dart';
import 'package:teacher_time_manager/domain/models/custom_task.dart';
import 'package:teacher_time_manager/domain/models/school_schedule.dart';
import 'package:teacher_time_manager/domain/models/semester.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/services/institution_salary.dart';
import 'package:teacher_time_manager/domain/services/institution_salary_rule_kind.dart';
import 'package:teacher_time_manager/domain/services/lesson_duration_presets.dart';
import 'package:teacher_time_manager/domain/services/occurrence_helpers.dart';
import 'package:teacher_time_manager/domain/services/schedule_occurrences.dart';
import 'package:teacher_time_manager/domain/services/student_hour_bonus.dart';
import 'package:teacher_time_manager/domain/services/trial_helpers.dart';

class AgendaRepository {
  AgendaRepository(this.db);

  final Database db;

  Semester? activeSemester() {
    final rows = db.select(
      'SELECT id, name, start_date, end_date, total_teaching_weeks, week1_start_date, is_active '
      'FROM semesters WHERE is_active = 1 LIMIT 1',
    );
    if (rows.isEmpty) return null;
    return _semesterFrom(rows.first);
  }

  List<TutoringClass> listClasses() {
    final rows = db.select(
      'SELECT id, name, subject, grade_level, custom_hourly_rate, institution_id, '
      'default_duration_minutes, default_location, province, city, '
      'textbook_version_preset, textbook_version_custom, academic_performance, '
      'school_progress, is_active, block_fill_color, block_accent_color '
      'FROM tutoring_classes ORDER BY name ASC',
    );
    return [for (final row in rows) _classFrom(row)];
  }

  TutoringClass? classById(String id) {
    final rows = db.select(
      'SELECT id, name, subject, grade_level, custom_hourly_rate, institution_id, '
      'default_duration_minutes, default_location, province, city, '
      'textbook_version_preset, textbook_version_custom, academic_performance, '
      'school_progress, is_active, block_fill_color, block_accent_color '
      'FROM tutoring_classes WHERE id = ?',
      [id],
    );
    if (rows.isEmpty) return null;
    return _classFrom(rows.first);
  }

  List<TutoringSchedule> listSchedules({String? classId}) {
    final rows = classId == null
        ? db.select(
            'SELECT id, class_id, day_of_week, start_time, end_time, effective_from, '
            'effective_to, recurrence FROM tutoring_schedules',
          )
        : db.select(
            'SELECT id, class_id, day_of_week, start_time, end_time, effective_from, '
            'effective_to, recurrence FROM tutoring_schedules WHERE class_id = ?',
            [classId],
          );
    final dates = <String, List<String>>{};
    for (final row in db.select(
      'SELECT schedule_id, occurrence_date FROM tutoring_schedule_dates '
      'ORDER BY schedule_id ASC, occurrence_date ASC',
    )) {
      dates
          .putIfAbsent(row.str('schedule_id'), () => [])
          .add(row.str('occurrence_date'));
    }
    return [
      for (final row in rows)
        TutoringSchedule(
          id: row.str('id'),
          classId: row.str('class_id'),
          dayOfWeek: row.integer('day_of_week'),
          startTime: row.str('start_time'),
          endTime: row.str('end_time'),
          effectiveFrom: row.str('effective_from'),
          effectiveTo: row.strOrNull('effective_to'),
          recurrence: parseRecurrence(row.str('recurrence')),
          selectedDates: dates[row.str('id')] ?? const [],
        ),
    ];
  }

  List<TutoringSchedule> loadActiveSchedules() {
    final activeIds = {
      for (final item in listClasses().where((item) => item.isActive)) item.id,
    };
    return listSchedules()
        .where((item) => activeIds.contains(item.classId))
        .toList();
  }

  List<TutoringSession> listSessions({
    String? classId,
    String? fromIso,
    String? toIso,
    String? occurrenceKey,
    String? linkedScheduleId,
    Iterable<String>? linkedScheduleIds,
    String? lessonType,
  }) {
    final sql = StringBuffer(
      'SELECT id, class_id, scheduled_at, actual_start, actual_end, status, '
      'duration_minutes, lesson_type, occurrence_key, notes, linked_schedule_id, '
      'completion_snapshot, trial_kind FROM tutoring_sessions WHERE 1=1',
    );
    final binds = <Object?>[];
    if (classId != null && classId.trim().isNotEmpty) {
      sql.write(' AND class_id = ?');
      binds.add(classId);
    }
    if (fromIso != null && fromIso.trim().isNotEmpty) {
      sql.write(' AND COALESCE(actual_start, scheduled_at) >= ?');
      binds.add(fromIso);
    }
    if (toIso != null && toIso.trim().isNotEmpty) {
      sql.write(' AND COALESCE(actual_start, scheduled_at) <= ?');
      binds.add(toIso);
    }
    if (occurrenceKey != null && occurrenceKey.trim().isNotEmpty) {
      sql.write(' AND occurrence_key = ?');
      binds.add(occurrenceKey);
    }
    if (linkedScheduleId != null && linkedScheduleId.trim().isNotEmpty) {
      sql.write(' AND linked_schedule_id = ?');
      binds.add(linkedScheduleId);
    }
    final scheduleIds = [
      for (final id in linkedScheduleIds ?? const <String>[])
        if (id.trim().isNotEmpty) id,
    ];
    if (scheduleIds.isNotEmpty) {
      sql.write(
        ' AND linked_schedule_id IN (${List.filled(scheduleIds.length, '?').join(',')})',
      );
      binds.addAll(scheduleIds);
    }
    if (lessonType != null && lessonType.trim().isNotEmpty) {
      sql.write(' AND lesson_type = ?');
      binds.add(lessonType);
    }
    sql.write(' ORDER BY scheduled_at ASC');
    final rows = db.select(sql.toString(), binds);
    return [for (final row in rows) _sessionFrom(row)];
  }

  List<TutoringSession> listSessionsForAgendaRange({
    required String fromIso,
    required String toIso,
    Iterable<String> scheduleIds = const [],
  }) {
    final ids = [
      for (final id in scheduleIds)
        if (id.trim().isNotEmpty) id,
    ];
    final sql = StringBuffer(
      'SELECT id, class_id, scheduled_at, actual_start, actual_end, status, '
      'duration_minutes, lesson_type, occurrence_key, notes, linked_schedule_id, '
      'completion_snapshot, trial_kind FROM tutoring_sessions WHERE '
      '((scheduled_at >= ? AND scheduled_at <= ?) OR '
      '(actual_start IS NOT NULL AND actual_start >= ? AND actual_start <= ?)',
    );
    final binds = <Object?>[fromIso, toIso, fromIso, toIso];
    if (ids.isNotEmpty) {
      sql.write(
        ' OR (linked_schedule_id IN (${List.filled(ids.length, '?').join(',')}) '
        "AND status IN ('cancelled', 'rescheduled'))",
      );
      binds.addAll(ids);
    }
    sql.write(') ORDER BY scheduled_at ASC');
    final rows = db.select(sql.toString(), binds);
    return [for (final row in rows) _sessionFrom(row)];
  }

  List<TutoringSession> listLegacyPayrollSessions() {
    try {
      final rows = db.select(
        'SELECT s.id, s.class_id, s.scheduled_at, s.actual_start, s.actual_end, s.status, '
        's.duration_minutes, s.lesson_type, s.occurrence_key, s.notes, s.linked_schedule_id, '
        's.completion_snapshot, s.trial_kind FROM tutoring_sessions s '
        'LEFT JOIN tutoring_classes c ON c.id = s.class_id '
        'LEFT JOIN salary_institutions i ON i.id = COALESCE(NULLIF(s.institution_id, \'\'), c.institution_id) '
        "WHERE i.id IS NULL OR IFNULL(i.calc_mode, '') != 'rules' "
        'ORDER BY s.scheduled_at ASC',
      );
      return [for (final row in rows) _sessionFrom(row)];
    } on SqliteException {
      return listSessions();
    }
  }

  TutoringSession? sessionById(String id) {
    final rows = db.select(
      'SELECT id, class_id, scheduled_at, actual_start, actual_end, status, '
      'duration_minutes, lesson_type, occurrence_key, notes, linked_schedule_id, '
      'completion_snapshot, trial_kind FROM tutoring_sessions WHERE id = ?',
      [id],
    );
    if (rows.isEmpty) return null;
    return _sessionFrom(rows.first);
  }

  String _institutionCodeSql() {
    final columns = {
      for (final row in db.select('PRAGMA table_info(salary_institutions)'))
        row['name'] as String
    };
    final code = columns.contains('public_code')
        ? "COALESCE(public_code, '') AS public_code"
        : "'' AS public_code";
    final deletion = columns.contains('deletion_state')
        ? "COALESCE(deletion_state, '') AS deletion_state"
        : "'' AS deletion_state";
    return '$code, $deletion';
  }

  /// [visibleOnly] 供选择机构的界面使用：不列出未被引用、已隐藏的内置种子机构（D25）。
  /// 计薪路径仍读取全部机构。
  List<SalaryInstitution> listSalaryInstitutions({bool visibleOnly = false}) {
    final institutions = db.select(
      'SELECT id, name, teacher_name, is_default, overtime_bonus_enabled, '
      'overtime_bonus_per_hour, overtime_bonus_scope, monthly_hour_quota, '
      'complex_salary_rule_json, '
      "COALESCE(lesson_duration_presets, '') AS lesson_duration_presets, "
      "COALESCE(student_hour_bonus_rule_json, '') AS student_hour_bonus_rule_json, "
      "COALESCE(salary_rule_kind, 'grade_hourly') AS salary_rule_kind, "
      "COALESCE(calc_mode, 'legacy') AS calc_mode, "
      '${_institutionCodeSql()} '
      'FROM salary_institutions'
      '${visibleOnly ? ' WHERE user_visible = 1' : ''}',
    );
    final rates = db.select(
      'SELECT institution_id, grade_level, grade_label, hourly_rate, trial_rate, '
      'conversion_reward_hours, sort_order, billing_grade_level '
      'FROM salary_institution_grade_rates',
    );
    final byId = <String, List<InstitutionGradeRate>>{};
    for (final row in rates) {
      byId.putIfAbsent(row.str('institution_id'), () => []).add(
            InstitutionGradeRate(
              gradeLevel: row.str('grade_level'),
              gradeLabel: row.str('grade_label'),
              hourlyRate: row.real('hourly_rate'),
              trialRate: row.realOrNull('trial_rate') ?? 0,
              conversionRewardHours: row.real('conversion_reward_hours'),
              sortOrder: row.integer('sort_order'),
              billingGradeLevel: row.strOrNull('billing_grade_level') ?? '',
            ),
          );
    }
    return [
      for (final row in institutions)
        SalaryInstitution(
          id: row.str('id'),
          name: row.str('deletion_state') == 'completed'
              ? '已删除机构'
              : (builtinInstitutionNames[row.str('id')] ?? row.str('name')),
          teacherName: row.str('teacher_name'),
          isDefault: row.flag('is_default'),
          salaryRuleKind: row.strOrNull('salary_rule_kind') ?? 'grade_hourly',
          overtimeBonusEnabled: row.flag('overtime_bonus_enabled'),
          overtimeBonusPerHour: row.realOrNull('overtime_bonus_per_hour') ?? 0,
          overtimeBonusScope:
              row.strOrNull('overtime_bonus_scope') ?? 'excess_only',
          monthlyHourQuota: row.realOrNull('monthly_hour_quota'),
          complexSalaryRule: parseComplexSalaryRule(
            row.strOrNull('complex_salary_rule_json'),
          ),
          studentHourBonusRule: parseStudentHourBonusRule(
            row.strOrNull('student_hour_bonus_rule_json'),
          ),
          lessonDurationPresets: parseLessonDurationPresets(
            row.strOrNull('lesson_duration_presets'),
          ),
          gradeRates: byId[row.str('id')] ?? const [],
          calcMode: row.str('calc_mode'),
          publicCode: row.str('public_code'),
          deletionState: row.str('deletion_state'),
        ),
    ];
  }

  /// 课次上保留的机构。没有该列或为空时不返回，统计不得改写成当前班级机构。
  Map<String, String> listSessionInstitutionIds() {
    final columns = db.select('PRAGMA table_info(tutoring_sessions)');
    final hasColumn = columns.any((row) => row.str('name') == 'institution_id');
    if (!hasColumn) return const {};
    final rows = db.select(
      'SELECT id, institution_id FROM tutoring_sessions '
      "WHERE institution_id IS NOT NULL AND TRIM(institution_id) != ''",
    );
    return {
      for (final row in rows) row.str('id'): row.str('institution_id'),
    };
  }

  List<SalaryRecord> listSalaryRecords() {
    final rows = db.select(
      'SELECT id, session_id, calculated_amount, adjusted_amount, is_settled '
      'FROM salary_records',
    );
    return [
      for (final row in rows)
        SalaryRecord(
          id: row.str('id'),
          sessionId: row.str('session_id'),
          calculatedAmount: row.real('calculated_amount'),
          adjustedAmount: row.realOrNull('adjusted_amount'),
          isSettled: row.flag('is_settled'),
        ),
    ];
  }

  List<TimeBlock> getTutoringBlocks(
      {required DateTime start, required DateTime end}) {
    final schedules = loadActiveSchedules();
    final scheduleIds = [for (final schedule in schedules) schedule.id];
    final fromIso = start.toUtc().toIso8601String();
    final toIso = end.toUtc().toIso8601String();
    final allSessions = listSessionsForAgendaRange(
      fromIso: fromIso,
      toIso: toIso,
      scheduleIds: scheduleIds,
    );
    final visible = expandSchedulesInRange(
      schedules,
      start: start,
      end: end,
    ).where(
      (occurrence) =>
          !isOccurrenceSkipped(
            allSessions,
            occurrence.occurrenceKey,
            occurrence.schedule.id,
            occurrence.dateOnly,
          ) &&
          !isOccurrenceRelocated(
            allSessions,
            occurrence.schedule.id,
            occurrence.dateOnly,
          ),
    );
    return [
      for (final occurrence in visible)
        TimeBlock(
          id: occurrence.occurrenceKey,
          sourceEntityId: occurrence.schedule.id,
          start: occurrence.start.toUtc().toIso8601String(),
          end: occurrence.end.toUtc().toIso8601String(),
        ),
    ];
  }

  List<ScheduleEntryWithCourse> listEntries(int teachingWeek) {
    final rows = db.select(
      'SELECT e.id, e.teaching_week, e.course_id, e.day_of_week, e.start_time, e.end_time, '
      'e.is_cancelled, e.notes, e.created_at, e.updated_at, '
      'c.name, c.class_name, c.location, c.color, c.duration_minutes, '
      'c.block_fill_color, c.block_accent_color '
      'FROM schedule_entries e INNER JOIN courses c ON c.id = e.course_id '
      'WHERE e.teaching_week = ? ORDER BY e.day_of_week ASC, e.start_time ASC',
      [teachingWeek],
    );
    return [for (final row in rows) _entryWithCourseFrom(row)];
  }

  List<ScheduleEntryWithCourse> listAllEntries({int? maxTeachingWeek}) {
    final sql = StringBuffer(
      'SELECT e.id, e.teaching_week, e.course_id, e.day_of_week, e.start_time, e.end_time, '
      'e.is_cancelled, e.notes, e.created_at, e.updated_at, '
      'c.name, c.class_name, c.location, c.color, c.duration_minutes, '
      'c.block_fill_color, c.block_accent_color '
      'FROM schedule_entries e INNER JOIN courses c ON c.id = e.course_id WHERE 1=1',
    );
    final binds = <Object?>[];
    if (maxTeachingWeek != null) {
      sql.write(' AND e.teaching_week >= 1 AND e.teaching_week <= ?');
      binds.add(maxTeachingWeek);
    }
    sql.write(
        ' ORDER BY e.teaching_week ASC, e.day_of_week ASC, e.start_time ASC');
    final rows = db.select(sql.toString(), binds);
    return [for (final row in rows) _entryWithCourseFrom(row)];
  }

  List<Course> listCourses() {
    final rows = db.select(
      'SELECT id, name, class_name, location, duration_minutes, color, created_at, updated_at, '
      'block_fill_color, block_accent_color '
      'FROM courses ORDER BY name ASC, class_name ASC',
    );
    return [for (final row in rows) _courseFrom(row)];
  }

  Course? courseById(String id) {
    final rows = db.select(
      'SELECT id, name, class_name, location, duration_minutes, color, created_at, updated_at, '
      'block_fill_color, block_accent_color '
      'FROM courses WHERE id = ?',
      [id],
    );
    if (rows.isEmpty) return null;
    return _courseFrom(rows.first);
  }

  Course upsertCourse({
    String? id,
    required String name,
    String className = '',
    String location = '',
    int durationMinutes = 45,
    String color = '#3b82f6',
    required String nowIso,
  }) {
    final courseId =
        (id != null && id.trim().isNotEmpty) ? id.trim() : newUuid();
    final existing = courseById(courseId);
    if (existing != null) {
      db.execute(
        'UPDATE courses SET name = ?, class_name = ?, location = ?, duration_minutes = ?, '
        'color = ?, updated_at = ? WHERE id = ?',
        [name, className, location, durationMinutes, color, nowIso, courseId],
      );
    } else {
      db.execute(
        'INSERT INTO courses '
        '(id, name, class_name, location, duration_minutes, color, created_at, updated_at) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
        [
          courseId,
          name,
          className,
          location,
          durationMinutes,
          color,
          nowIso,
          nowIso,
        ],
      );
    }
    return courseById(courseId)!;
  }

  int countEntriesForCourse(String courseId) {
    final rows = db.select(
      'SELECT COUNT(*) AS cnt FROM schedule_entries WHERE course_id = ?',
      [courseId],
    );
    return rows.isEmpty ? 0 : rows.first.integer('cnt');
  }

  void deleteCourse(String id) {
    final courseId = id.trim();
    if (courseId.isEmpty) {
      throw const AppException('课程 id 不能为空');
    }
    final refs = countEntriesForCourse(courseId);
    if (refs > 0) {
      throw AppException('无法删除课程：仍有 $refs 条课表条目引用该课程');
    }
    final exists =
        db.select('SELECT 1 AS ok FROM courses WHERE id = ?', [courseId]);
    if (exists.isEmpty) {
      throw AppException('课程不存在: $courseId');
    }
    inTransaction(db, () {
      _clearSchoolCourseOverrides(courseId);
      db.execute('DELETE FROM courses WHERE id = ?', [courseId]);
    });
  }

  /// 删除课程前先清引用（UI 确认后的级联删除，对照旧 Vue）。
  void deleteCourseCascade(String id) {
    final courseId = id.trim();
    if (courseId.isEmpty) {
      throw const AppException('课程 id 不能为空');
    }
    final exists =
        db.select('SELECT 1 AS ok FROM courses WHERE id = ?', [courseId]);
    if (exists.isEmpty) {
      throw AppException('课程不存在: $courseId');
    }
    inTransaction(db, () {
      _clearSchoolCourseOverrides(courseId);
      db.execute(
          'DELETE FROM schedule_entries WHERE course_id = ?', [courseId]);
      db.execute('DELETE FROM courses WHERE id = ?', [courseId]);
    });
  }

  void _clearSchoolCourseOverrides(String courseId) {
    db.execute(
        "DELETE FROM school_agenda_overrides WHERE json_valid(payload_json) AND json_extract(payload_json, '\$.courseId')=?",
        [courseId]);
  }

  void _clearSchoolEntryOverrides(String entryId) {
    db.execute(
        'DELETE FROM school_agenda_overrides WHERE substr(source_key,1,instr(source_key,\'|\')-1)=?',
        ['school:$entryId']);
  }

  ScheduleEntry? entryById(String id) {
    final rows = db.select(
      'SELECT id, teaching_week, course_id, day_of_week, start_time, end_time, '
      'is_cancelled, notes, created_at, updated_at FROM schedule_entries WHERE id = ?',
      [id],
    );
    if (rows.isEmpty) return null;
    return _entryFrom(rows.first);
  }

  ScheduleEntry upsertScheduleEntry({
    String? id,
    required int teachingWeek,
    required String courseId,
    required int dayOfWeek,
    required String startTime,
    required String endTime,
    bool isCancelled = false,
    String notes = '',
    required String nowIso,
  }) {
    final entryId =
        (id != null && id.trim().isNotEmpty) ? id.trim() : newUuid();
    final existing = entryById(entryId);
    final cancelledFlag = isCancelled ? 1 : 0;
    if (existing != null) {
      inTransaction(db, () {
        if (existing.teachingWeek != teachingWeek ||
            existing.courseId != courseId ||
            existing.dayOfWeek != dayOfWeek ||
            existing.startTime != startTime ||
            existing.endTime != endTime ||
            isCancelled) _clearSchoolEntryOverrides(entryId);
        db.execute(
          'UPDATE schedule_entries SET teaching_week = ?, course_id = ?, day_of_week = ?, '
          'start_time = ?, end_time = ?, is_cancelled = ?, notes = ?, updated_at = ? WHERE id = ?',
          [
            teachingWeek,
            courseId,
            dayOfWeek,
            startTime,
            endTime,
            cancelledFlag,
            notes,
            nowIso,
            entryId,
          ],
        );
      });
    } else {
      db.execute(
        'INSERT INTO schedule_entries '
        '(id, teaching_week, course_id, day_of_week, start_time, end_time, '
        'is_cancelled, notes, created_at, updated_at) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          entryId,
          teachingWeek,
          courseId,
          dayOfWeek,
          startTime,
          endTime,
          cancelledFlag,
          notes,
          nowIso,
          nowIso,
        ],
      );
    }
    return entryById(entryId)!;
  }

  void deleteScheduleEntry(String id) {
    final entryId = id.trim();
    if (entryId.isEmpty) {
      throw const AppException('课表条目 id 不能为空');
    }
    final exists = db
        .select('SELECT 1 AS ok FROM schedule_entries WHERE id = ?', [entryId]);
    if (exists.isEmpty) {
      throw AppException('课表条目不存在: $entryId');
    }
    inTransaction(db, () {
      _clearSchoolEntryOverrides(entryId);
      db.execute('DELETE FROM schedule_entries WHERE id = ?', [entryId]);
    });
  }

  ScheduleEntry setEntryCancelled({
    required String id,
    required bool isCancelled,
    required String nowIso,
  }) {
    final entryId = id.trim();
    if (entryId.isEmpty) {
      throw const AppException('课表条目 id 不能为空');
    }
    final exists = db
        .select('SELECT 1 AS ok FROM schedule_entries WHERE id = ?', [entryId]);
    if (exists.isEmpty) {
      throw AppException('课表条目不存在: $entryId');
    }
    inTransaction(db, () {
      if (isCancelled) _clearSchoolEntryOverrides(entryId);
      db.execute(
        'UPDATE schedule_entries SET is_cancelled = ?, updated_at = ? WHERE id = ?',
        [isCancelled ? 1 : 0, nowIso, entryId],
      );
    });
    return entryById(entryId)!;
  }

  Map<String, int> countEntriesByCourse({required int totalTeachingWeeks}) {
    final rows = db.select(
      'SELECT course_id, COUNT(*) AS cnt FROM schedule_entries '
      'WHERE teaching_week >= 1 AND teaching_week <= ? GROUP BY course_id',
      [totalTeachingWeeks],
    );
    return {
      for (final row in rows) row.str('course_id'): row.integer('cnt'),
    };
  }

  CustomTask? customTaskById(String id) {
    final rows = db.select(
      'SELECT id, type_label, title, color, scheduled_at, duration_minutes, status, notes, '
      'salary_amount FROM custom_tasks WHERE id = ?',
      [id],
    );
    if (rows.isEmpty) return null;
    return _customTaskFrom(rows.first);
  }

  List<String> listCustomTaskTypeLabels() {
    final managed = listCommonTaskTypes();
    if (managed.isNotEmpty) {
      return [for (final item in managed) item.label];
    }
    final rows = db.select(
      "SELECT DISTINCT type_label FROM custom_tasks "
      "WHERE trim(type_label) != '' ORDER BY type_label ASC",
    );
    return [for (final row in rows) row.str('type_label')];
  }

  List<CommonTaskType> listCommonTaskTypes() {
    final rows = db.select(
      'SELECT id, label, sort_order FROM common_task_types '
      'ORDER BY sort_order ASC, label ASC',
    );
    return [
      for (final row in rows)
        CommonTaskType(
          id: row.str('id'),
          label: row.str('label'),
          sortOrder: row.integer('sort_order'),
        ),
    ];
  }

  CommonTaskType upsertCommonTaskType({
    String? id,
    required String label,
    required String nowIso,
  }) {
    final text = label.trim();
    if (text.isEmpty) {
      throw const AppException('类型不能为空');
    }
    final existing = db.select(
      'SELECT id, label, sort_order FROM common_task_types WHERE label = ? COLLATE NOCASE',
      [text],
    );
    if (existing.isNotEmpty) {
      return CommonTaskType(
        id: existing.first.str('id'),
        label: existing.first.str('label'),
        sortOrder: existing.first.integer('sort_order'),
      );
    }
    final typeId = (id != null && id.trim().isNotEmpty) ? id.trim() : newUuid();
    final orderRows = db.select(
      'SELECT COALESCE(MAX(sort_order), -1) AS m FROM common_task_types',
    );
    final sortOrder = (orderRows.first['m'] as int? ?? -1) + 1;
    db.execute(
      'INSERT INTO common_task_types (id, label, sort_order, created_at, updated_at) '
      'VALUES (?, ?, ?, ?, ?)',
      [typeId, text, sortOrder, nowIso, nowIso],
    );
    return CommonTaskType(id: typeId, label: text, sortOrder: sortOrder);
  }

  void deleteCommonTaskType(String id) {
    assertDatabaseWritable(db);
    db.execute('DELETE FROM common_task_types WHERE id = ?', [id.trim()]);
  }

  List<CommonTaskColor> listCommonTaskColors() {
    final rows = db.select(
      'SELECT id, color, sort_order FROM common_task_colors '
      'ORDER BY sort_order ASC, color ASC',
    );
    return [
      for (final row in rows)
        CommonTaskColor(
          id: row.str('id'),
          color: row.str('color'),
          sortOrder: row.integer('sort_order'),
        ),
    ];
  }

  CommonTaskColor upsertCommonTaskColor({
    String? id,
    required String color,
    required String nowIso,
  }) {
    final hex = color.trim().startsWith('#') ? color.trim() : '#${color.trim()}';
    if (!RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(hex)) {
      throw const AppException('颜色格式须为 #RRGGBB');
    }
    final existing = db.select(
      'SELECT id, color, sort_order FROM common_task_colors WHERE lower(color) = lower(?)',
      [hex],
    );
    if (existing.isNotEmpty) {
      return CommonTaskColor(
        id: existing.first.str('id'),
        color: existing.first.str('color'),
        sortOrder: existing.first.integer('sort_order'),
      );
    }
    final colorId = (id != null && id.trim().isNotEmpty) ? id.trim() : newUuid();
    final orderRows = db.select(
      'SELECT COALESCE(MAX(sort_order), -1) AS m FROM common_task_colors',
    );
    final sortOrder = (orderRows.first['m'] as int? ?? -1) + 1;
    db.execute(
      'INSERT INTO common_task_colors (id, color, sort_order, created_at, updated_at) '
      'VALUES (?, ?, ?, ?, ?)',
      [colorId, hex.toLowerCase(), sortOrder, nowIso, nowIso],
    );
    return CommonTaskColor(
      id: colorId,
      color: hex.toLowerCase(),
      sortOrder: sortOrder,
    );
  }

  void deleteCommonTaskColor(String id) {
    db.execute('DELETE FROM common_task_colors WHERE id = ?', [id.trim()]);
  }

  List<CommonTaskTemplate> listCommonTaskTemplates() {
    final rows = db.select(
      'SELECT id, type_label, title, color, duration_minutes, sort_order '
      'FROM common_task_templates ORDER BY sort_order ASC, title ASC',
    );
    return [
      for (final row in rows)
        CommonTaskTemplate(
          id: row.str('id'),
          typeLabel: row.str('type_label'),
          title: row.str('title'),
          color: row.str('color'),
          durationMinutes: row.integer('duration_minutes'),
          sortOrder: row.integer('sort_order'),
        ),
    ];
  }

  CommonTaskTemplate? commonTaskTemplateById(String id) {
    final rows = db.select(
      'SELECT id, type_label, title, color, duration_minutes, sort_order '
      'FROM common_task_templates WHERE id = ?',
      [id.trim()],
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    return CommonTaskTemplate(
      id: row.str('id'),
      typeLabel: row.str('type_label'),
      title: row.str('title'),
      color: row.str('color'),
      durationMinutes: row.integer('duration_minutes'),
      sortOrder: row.integer('sort_order'),
    );
  }

  CommonTaskTemplate upsertCommonTaskTemplate({
    String? id,
    required String typeLabel,
    required String title,
    required String color,
    required int durationMinutes,
    required String nowIso,
  }) {
    final text = title.trim();
    if (text.isEmpty) {
      throw const AppException('请填写任务内容');
    }
    if (durationMinutes <= 0) {
      throw const AppException('时长须大于 0 分钟');
    }
    final templateId =
        (id != null && id.trim().isNotEmpty) ? id.trim() : newUuid();
    final existing = commonTaskTemplateById(templateId);
    final hex = color.trim().isEmpty ? '#22c55e' : color.trim();
    if (existing != null) {
      db.execute(
        'UPDATE common_task_templates SET type_label = ?, title = ?, color = ?, '
        'duration_minutes = ?, updated_at = ? WHERE id = ?',
        [typeLabel.trim(), text, hex, durationMinutes, nowIso, templateId],
      );
    } else {
      final orderRows = db.select(
        'SELECT COALESCE(MAX(sort_order), -1) AS m FROM common_task_templates',
      );
      final sortOrder = (orderRows.first['m'] as int? ?? -1) + 1;
      db.execute(
        'INSERT INTO common_task_templates '
        '(id, type_label, title, color, duration_minutes, sort_order, created_at, updated_at) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
        [
          templateId,
          typeLabel.trim(),
          text,
          hex,
          durationMinutes,
          sortOrder,
          nowIso,
          nowIso,
        ],
      );
    }
    return commonTaskTemplateById(templateId)!;
  }

  void deleteCommonTaskTemplate(String id) {
    db.execute('DELETE FROM common_task_templates WHERE id = ?', [id.trim()]);
  }

  CustomTask upsertCustomTask({
    String? id,
    required String typeLabel,
    required String title,
    required String color,
    required String scheduledAt,
    required int durationMinutes,
    required CustomTaskStatus status,
    required String notes,
    double? salaryAmount,
    required String nowIso,
  }) {
    final taskId = (id != null && id.trim().isNotEmpty) ? id.trim() : newUuid();
    final existing = customTaskById(taskId);
    final statusSql = customTaskStatusToSql(status);
    final storedSalary =
        salaryAmount != null && salaryAmount > 0 ? salaryAmount : null;
    if (existing != null) {
      db.execute(
        'UPDATE custom_tasks SET type_label = ?, title = ?, color = ?, scheduled_at = ?, '
        'duration_minutes = ?, status = ?, notes = ?, salary_amount = ?, updated_at = ? WHERE id = ?',
        [
          typeLabel,
          title,
          color,
          scheduledAt,
          durationMinutes,
          statusSql,
          notes,
          storedSalary,
          nowIso,
          taskId,
        ],
      );
    } else {
      db.execute(
        'INSERT INTO custom_tasks '
        '(id, type_label, title, color, scheduled_at, duration_minutes, status, notes, salary_amount, created_at, updated_at) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          taskId,
          typeLabel,
          title,
          color,
          scheduledAt,
          durationMinutes,
          statusSql,
          notes,
          storedSalary,
          nowIso,
          nowIso,
        ],
      );
    }
    return customTaskById(taskId)!;
  }

  void deleteCustomTask(String id) {
    assertDatabaseWritable(db);
    final taskId = id.trim();
    if (taskId.isEmpty) {
      throw const AppException('任务 id 不能为空');
    }
    final deleted = db.select(
      'SELECT 1 AS ok FROM custom_tasks WHERE id = ?',
      [taskId],
    );
    if (deleted.isEmpty) {
      throw AppException('任务不存在: $taskId');
    }
    db.execute('DELETE FROM custom_tasks WHERE id = ?', [taskId]);
  }

  List<CustomTask> listCustomTasks({String? fromIso, String? toIso}) {
    final sql = StringBuffer(
      'SELECT id, type_label, title, color, scheduled_at, duration_minutes, status, notes, salary_amount '
      'FROM custom_tasks WHERE 1=1',
    );
    final binds = <Object?>[];
    if (fromIso != null) {
      sql.write(' AND scheduled_at >= ?');
      binds.add(fromIso);
    }
    if (toIso != null) {
      sql.write(' AND scheduled_at <= ?');
      binds.add(toIso);
    }
    sql.write(' ORDER BY scheduled_at ASC');
    final rows = db.select(sql.toString(), binds);
    return [for (final row in rows) _customTaskFrom(row)];
  }

  CustomTask _customTaskFrom(Row row) {
    return CustomTask(
      id: row.str('id'),
      typeLabel: row.str('type_label'),
      title: row.str('title'),
      color: row.str('color'),
      scheduledAt: row.str('scheduled_at'),
      durationMinutes: row.integer('duration_minutes', 60),
      status: parseCustomTaskStatus(row.str('status')),
      notes: row.str('notes'),
      salaryAmount: row.realOrNull('salary_amount'),
    );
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

  Course _courseFrom(Row row) {
    return Course(
      id: row.str('id'),
      name: row.str('name'),
      className: row.str('class_name'),
      location: row.str('location'),
      durationMinutes: row.integer('duration_minutes', 45),
      color: row.str('color').isEmpty ? '#3b82f6' : row.str('color'),
      createdAt: row.str('created_at'),
      updatedAt: row.str('updated_at'),
      blockFillColor: row.strOrNull('block_fill_color'),
      blockAccentColor: row.strOrNull('block_accent_color'),
    );
  }

  ScheduleEntry _entryFrom(Row row) {
    return ScheduleEntry(
      id: row.str('id'),
      teachingWeek: row.integer('teaching_week'),
      courseId: row.str('course_id'),
      dayOfWeek: row.integer('day_of_week'),
      startTime: row.str('start_time'),
      endTime: row.str('end_time'),
      isCancelled: row.flag('is_cancelled'),
      notes: row.str('notes'),
      createdAt: row.str('created_at'),
      updatedAt: row.str('updated_at'),
    );
  }

  ScheduleEntryWithCourse _entryWithCourseFrom(Row row) {
    return ScheduleEntryWithCourse(
      id: row.str('id'),
      teachingWeek: row.integer('teaching_week'),
      courseId: row.str('course_id'),
      dayOfWeek: row.integer('day_of_week'),
      startTime: row.str('start_time'),
      endTime: row.str('end_time'),
      isCancelled: row.flag('is_cancelled'),
      notes: row.str('notes'),
      createdAt: row.str('created_at'),
      updatedAt: row.str('updated_at'),
      courseName: row.str('name'),
      className: row.str('class_name'),
      location: row.str('location'),
      color: row.str('color').isEmpty ? '#3b82f6' : row.str('color'),
      durationMinutes: row.integer('duration_minutes', 45),
      blockFillColor: row.strOrNull('block_fill_color'),
      blockAccentColor: row.strOrNull('block_accent_color'),
    );
  }

  TutoringClass _classFrom(Row row) {
    return TutoringClass(
      id: row.str('id'),
      name: row.str('name'),
      subject: row.str('subject'),
      gradeLevel: row.str('grade_level'),
      customHourlyRate: row.realOrNull('custom_hourly_rate'),
      institutionId: row.strOrNull('institution_id'),
      defaultDurationMinutes: row.integer('default_duration_minutes', 60),
      defaultLocation: row.str('default_location'),
      province: row.str('province'),
      city: row.str('city'),
      textbookVersionPreset: row.str('textbook_version_preset'),
      textbookVersionCustom: row.str('textbook_version_custom'),
      academicPerformance: row.str('academic_performance'),
      schoolProgress: row.str('school_progress'),
      isActive: row.flag('is_active'),
      blockFillColor: row.strOrNull('block_fill_color'),
      blockAccentColor: row.strOrNull('block_accent_color'),
    );
  }

  TutoringSession _sessionFrom(Row row) {
    return TutoringSession(
      id: row.str('id'),
      classId: row.str('class_id'),
      scheduledAt: row.str('scheduled_at'),
      actualStart: row.strOrNull('actual_start'),
      actualEnd: row.strOrNull('actual_end'),
      status: parseSessionStatus(row.str('status')),
      durationMinutes: row['duration_minutes'] == null
          ? null
          : row.integer('duration_minutes'),
      lessonType: parseLessonType(row.str('lesson_type')),
      occurrenceKey: row.strOrNull('occurrence_key'),
      notes: row.str('notes'),
      linkedScheduleId: row.strOrNull('linked_schedule_id'),
      completionSnapshot: row.strOrNull('completion_snapshot'),
      trialKind: row.strOrNull('trial_kind'),
    );
  }

  TutoringSession upsertSession({
    String? id,
    required String classId,
    required String scheduledAt,
    String? actualStart,
    String? actualEnd,
    required TutoringSessionStatus status,
    int? durationMinutes,
    required LessonType lessonType,
    String? occurrenceKey,
    String notes = '',
    String? linkedScheduleId,
    String? completionSnapshot,
    String? trialKind,
    String? institutionId,
    required String nowIso,
  }) {
    assertDatabaseWritable(db);
    final sessionId =
        (id == null || id.trim().isEmpty) ? _newLocalId() : id.trim();
    final existing = sessionById(sessionId);
    if ((status == TutoringSessionStatus.completed ||
            existing?.status == TutoringSessionStatus.completed) &&
        legacyCompatibilityEnded?.call() == true) {
      assertLegacyRecordingOpen(db, classId: classId, sessionId: existing?.id);
    }
    final rules = _rulesFramework();
    if (rules != null &&
        (status == TutoringSessionStatus.completed ||
            existing?.status == TutoringSessionStatus.completed)) {
      rules
          .assertEditable(classId: classId, sessionId: existing?.id, utcTimes: [
        if (existing?.status == TutoringSessionStatus.completed)
          existing!.actualStart ?? existing.scheduledAt,
        if (status == TutoringSessionStatus.completed)
          actualStart ?? scheduledAt,
      ]);
    }
    final snapshot = status == TutoringSessionStatus.completed
        ? (existing?.completionSnapshot ?? completionSnapshot)
        : null;
    final resolvedTrialKind = lessonType == LessonType.trial
        ? (trialKind ?? existing?.trialKind)
        : null;
    if (classId.trim().isEmpty) {
      var institution = institutionId?.trim() ?? '';
      if (institution.isEmpty && existing != null) {
        final stored = db.select(
            'SELECT institution_id FROM tutoring_sessions WHERE id = ?',
            [sessionId]);
        institution = stored.isEmpty
            ? ''
            : (stored.first['institution_id'] as String? ?? '');
      }
      if (lessonType != LessonType.trial || institution.isEmpty) {
        throw const AppException('试听必须选择机构');
      }
      if (existing == null) {
        db.execute(
          'INSERT INTO tutoring_sessions ('
          'id, class_id, scheduled_at, actual_start, actual_end, status, duration_minutes, '
          'notes, linked_schedule_id, created_at, updated_at, lesson_type, occurrence_key, '
          'completion_snapshot, trial_kind, institution_id) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
          [
            sessionId,
            null,
            scheduledAt,
            actualStart,
            actualEnd,
            sessionStatusToSql(status),
            durationMinutes,
            notes,
            linkedScheduleId,
            nowIso,
            nowIso,
            lessonTypeToSql(lessonType),
            occurrenceKey,
            snapshot,
            resolvedTrialKind,
            institution,
          ],
        );
      } else {
        db.execute(
          'UPDATE tutoring_sessions SET class_id = NULL, scheduled_at = ?, actual_start = ?, '
          'actual_end = ?, status = ?, duration_minutes = ?, notes = ?, linked_schedule_id = ?, '
          'updated_at = ?, lesson_type = ?, occurrence_key = ?, completion_snapshot = ?, '
          'trial_kind = ?, institution_id = ? WHERE id = ?',
          [
            scheduledAt,
            actualStart,
            actualEnd,
            sessionStatusToSql(status),
            durationMinutes,
            notes,
            linkedScheduleId,
            nowIso,
            lessonTypeToSql(lessonType),
            occurrenceKey,
            snapshot,
            resolvedTrialKind,
            institution,
            sessionId,
          ],
        );
      }
      rules?.stampSession(sessionId);
      return sessionById(sessionId)!;
    }
    if (existing == null) {
      db.execute(
        'INSERT INTO tutoring_sessions ('
        'id, class_id, scheduled_at, actual_start, actual_end, status, duration_minutes, '
        'notes, linked_schedule_id, created_at, updated_at, lesson_type, occurrence_key, '
        'completion_snapshot, trial_kind) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
        [
          sessionId,
          classId,
          scheduledAt,
          actualStart,
          actualEnd,
          sessionStatusToSql(status),
          durationMinutes,
          notes,
          linkedScheduleId,
          nowIso,
          nowIso,
          lessonTypeToSql(lessonType),
          occurrenceKey,
          snapshot,
          resolvedTrialKind,
        ],
      );
    } else {
      db.execute(
        'UPDATE tutoring_sessions SET class_id = ?, scheduled_at = ?, actual_start = ?, '
        'actual_end = ?, status = ?, duration_minutes = ?, notes = ?, linked_schedule_id = ?, '
        'updated_at = ?, lesson_type = ?, occurrence_key = ?, completion_snapshot = ?, '
        'trial_kind = ? WHERE id = ?',
        [
          classId,
          scheduledAt,
          actualStart,
          actualEnd,
          sessionStatusToSql(status),
          durationMinutes,
          notes,
          linkedScheduleId,
          nowIso,
          lessonTypeToSql(lessonType),
          occurrenceKey,
          snapshot,
          resolvedTrialKind,
          sessionId,
        ],
      );
    }
    rules?.stampSession(sessionId);
    return sessionById(sessionId)!;
  }

  /// 有规则模式机构时才需要规则框架的写入检查；旧算法机构的写入路径不变。
  RulesFramework? _rulesFramework() {
    try {
      return db
              .select(
                  "SELECT 1 FROM salary_institutions WHERE calc_mode = 'rules' LIMIT 1")
              .isEmpty
          ? null
          : RulesFramework(db);
    } on SqliteException {
      return null;
    }
  }

  /// 该生在 [beforeIso] 之前已完成的正式课时（小时），不含试听与转化奖励。
  double sumCompletedRegularHoursBefore({
    required String classId,
    required String beforeIso,
    String? excludeSessionId,
  }) {
    final sessions = listSessions(classId: classId);
    var minutes = 0;
    for (final session in sessions) {
      if (excludeSessionId != null && session.id == excludeSessionId) continue;
      if (session.isNoShow || session.status != TutoringSessionStatus.completed)
        continue;
      if (session.lessonType != LessonType.regular) continue;
      if (isConversionRewardSession(
        lessonType: lessonTypeToSql(session.lessonType),
        notes: session.notes,
      )) {
        continue;
      }
      final anchor = session.actualStart ?? session.scheduledAt;
      final anchorTime = DateTime.tryParse(anchor);
      final beforeTime = DateTime.tryParse(beforeIso);
      if (anchorTime == null ||
          beforeTime == null ||
          !anchorTime.isBefore(beforeTime)) {
        continue;
      }
      minutes += session.durationMinutes ?? 0;
    }
    return minutes / 60.0;
  }

  bool isLegacyFrozenSalaryRecord(String sessionId) {
    final columns = {
      for (final row in db.select('PRAGMA table_info(salary_records)'))
        row['name'] as String
    };
    if (!columns.contains('legacy_frozen')) return false;
    final rows = db.select(
      'SELECT legacy_frozen FROM salary_records WHERE session_id = ?',
      [sessionId],
    );
    if (rows.isEmpty) return false;
    return rows.first.flag('legacy_frozen');
  }

  bool isManualSalaryRecord(String sessionId) {
    final columns = {
      for (final row in db.select('PRAGMA table_info(salary_records)'))
        row['name'] as String
    };
    if (!columns.contains('amount_source')) return false;
    final rows = db.select(
      'SELECT amount_source FROM salary_records WHERE session_id = ?',
      [sessionId],
    );
    if (rows.isEmpty) return false;
    return rows.first['amount_source'] == 'manual';
  }

  void deleteSalaryRecordForSession(String sessionId) {
    assertDatabaseWritable(db);
    final rows = db.select(
      'SELECT id, calculated_amount, adjusted_amount FROM salary_records WHERE session_id = ?',
      [sessionId],
    );
    final hasReversals = db
        .select(
            "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'salary_reversals'")
        .isNotEmpty;
    if (hasReversals) {
      for (final row in rows) {
        final amount = row['adjusted_amount'] ?? row['calculated_amount'] ?? 0;
        db.execute(
          'INSERT OR IGNORE INTO salary_reversals(id, session_id, salary_record_id, amount, reason, created_at) '
          'VALUES (?,?,?,?,?,?)',
          [
            _newLocalId(),
            sessionId,
            row['id'],
            amount,
            '撤销记课',
            DateTime.now().toUtc().toIso8601String(),
          ],
        );
      }
    }
    db.execute('DELETE FROM salary_records WHERE session_id = ?', [sessionId]);
  }

  void upsertUnsettledSalaryRecord({
    required String sessionId,
    required double calculatedAmount,
    required String nowIso,
  }) {
    assertDatabaseWritable(db);
    final existing = db.select(
      'SELECT id, is_settled, calculated_amount, adjusted_amount FROM salary_records WHERE session_id = ?',
      [sessionId],
    );
    if (existing.isEmpty) {
      db.execute(
        'INSERT INTO salary_records (id, session_id, calculated_amount, adjusted_amount, '
        'adjustment_reason, is_settled, settled_at, created_at) '
        'VALUES (?, ?, ?, NULL, NULL, 0, NULL, ?)',
        [_newLocalId(), sessionId, calculatedAmount, nowIso],
      );
      return;
    }
    if (existing.first.flag('is_settled')) return;
    if (isLegacyFrozenSalaryRecord(sessionId)) return;
    final columns = {
      for (final row in db.select('PRAGMA table_info(salary_records)'))
        row['name'] as String
    };
    if (columns.contains('amount_source')) {
      final source = db.select(
          'SELECT amount_source FROM salary_records WHERE session_id = ?',
          [sessionId]);
      if (source.isNotEmpty && source.first['amount_source'] == 'manual') {
        return;
      }
    }
    final previous = existing.first['adjusted_amount'] ?? existing.first['calculated_amount'];
    if (previous is num && previous.toDouble() != calculatedAmount) {
      _noteAmountAdjustment(
        sessionId: sessionId,
        previous: previous.toDouble(),
        next: calculatedAmount,
        nowIso: nowIso,
      );
    }
    db.execute(
      'UPDATE salary_records SET calculated_amount = ? WHERE session_id = ? AND is_settled = 0',
      [calculatedAmount, sessionId],
    );
  }

  /// 普通课记课成功后，把刚写入的已知金额标为已结算。金额本身不在这里重算。
  void markCompletedSalarySettled({
    required String sessionId,
    required String nowIso,
  }) {
    assertDatabaseWritable(db);
    db.execute(
      'UPDATE salary_records SET is_settled = 1, settled_at = ? '
      'WHERE session_id = ? AND is_settled = 0',
      [nowIso, sessionId],
    );
  }

  void _noteAmountAdjustment({
    required String sessionId,
    required double previous,
    required double next,
    required String nowIso,
  }) {
    final ready = db
        .select(
            "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'salary_amount_adjustments'")
        .isNotEmpty;
    if (!ready) return;
    db.execute(
      'INSERT INTO salary_amount_adjustments(id, session_id, previous_amount, next_amount, delta_amount, reason, created_at) '
      'VALUES (?,?,?,?,?,?,?)',
      [
        _newLocalId(),
        sessionId,
        previous,
        next,
        next - previous,
        '更正后按仍有效的规则重算差额',
        nowIso,
      ],
    );
  }

  /// 用户指定的金额。之后的规则重算不能盖掉它，除非再次调用本方法。
  void setManualSalaryAmount({
    required String sessionId,
    required double amount,
    required String nowIso,
  }) {
    assertDatabaseWritable(db);
    final columns = {
      for (final row in db.select('PRAGMA table_info(salary_records)'))
        row['name'] as String
    };
    if (!columns.contains('amount_source')) {
      throw const AppException('当前资料还不能保存手动金额');
    }
    final existing = db.select(
      'SELECT id, is_settled FROM salary_records WHERE session_id = ?',
      [sessionId],
    );
    if (existing.isNotEmpty && existing.first.flag('is_settled')) {
      throw const AppException('该课时薪资已结算，不能改金额');
    }
    if (existing.isEmpty) {
      db.execute(
        'INSERT INTO salary_records (id, session_id, calculated_amount, adjusted_amount, '
        'adjustment_reason, is_settled, settled_at, created_at, amount_source) '
        'VALUES (?, ?, ?, ?, ?, 0, NULL, ?, ?)',
        [_newLocalId(), sessionId, amount, amount, '手动指定', nowIso, 'manual'],
      );
      return;
    }
    db.execute(
      'UPDATE salary_records SET adjusted_amount = ?, adjustment_reason = ?, amount_source = ? '
      'WHERE session_id = ? AND is_settled = 0',
      [amount, '手动指定', 'manual', sessionId],
    );
  }

  void updateCustomTaskStatus({
    required String id,
    required CustomTaskStatus status,
    required String nowIso,
  }) {
    db.execute(
      'UPDATE custom_tasks SET status = ?, updated_at = ? WHERE id = ?',
      [customTaskStatusToSql(status), nowIso, id],
    );
  }

  void replaceScheduleDates(String scheduleId, List<String> dates) {
    db.execute('DELETE FROM tutoring_schedule_dates WHERE schedule_id = ?',
        [scheduleId]);
    for (final date in dates) {
      db.execute(
        'INSERT INTO tutoring_schedule_dates (schedule_id, occurrence_date) VALUES (?, ?)',
        [scheduleId, date],
      );
    }
  }

  void updateScheduleTimes({
    required String id,
    required int dayOfWeek,
    required String startTime,
    required String endTime,
    required String effectiveFrom,
    required String? effectiveTo,
    required TutoringRecurrence recurrence,
    required String nowIso,
  }) {
    db.execute(
      'UPDATE tutoring_schedules SET day_of_week = ?, start_time = ?, end_time = ?, '
      'effective_from = ?, effective_to = ?, recurrence = ?, updated_at = ? WHERE id = ?',
      [
        dayOfWeek,
        startTime,
        endTime,
        effectiveFrom,
        effectiveTo,
        recurrenceToSql(recurrence),
        nowIso,
        id,
      ],
    );
  }

  TutoringClass upsertClass({
    String? id,
    required String name,
    required String subject,
    required String gradeLevel,
    double? customHourlyRate,
    String? institutionId,
    int defaultDurationMinutes = 60,
    String defaultLocation = '',
    String province = '',
    String city = '',
    String textbookVersionPreset = '',
    String textbookVersionCustom = '',
    String academicPerformance = '',
    String schoolProgress = '',
    bool isActive = true,
    int studentCount = 1,
    required String nowIso,
  }) {
    assertDatabaseWritable(db);
    final classId =
        (id == null || id.trim().isEmpty) ? _newLocalId() : id.trim();
    final existing = classById(classId);
    if (existing == null) {
      db.execute(
        'INSERT INTO tutoring_classes ('
        'id, name, subject, student_count, grade_level, custom_hourly_rate, institution_id, '
        'default_duration_minutes, default_location, province, city, '
        'textbook_version_preset, textbook_version_custom, academic_performance, '
        'school_progress, is_active, created_at, updated_at) '
        'VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
        [
          classId,
          name,
          subject,
          studentCount,
          gradeLevel,
          customHourlyRate,
          institutionId,
          defaultDurationMinutes,
          defaultLocation,
          province,
          city,
          textbookVersionPreset,
          textbookVersionCustom,
          academicPerformance,
          schoolProgress,
          isActive ? 1 : 0,
          nowIso,
          nowIso,
        ],
      );
    } else {
      db.execute(
        'UPDATE tutoring_classes SET name = ?, subject = ?, student_count = ?, '
        'grade_level = ?, custom_hourly_rate = ?, institution_id = ?, '
        'default_duration_minutes = ?, default_location = ?, province = ?, city = ?, '
        'textbook_version_preset = ?, textbook_version_custom = ?, '
        'academic_performance = ?, school_progress = ?, is_active = ?, updated_at = ? '
        'WHERE id = ?',
        [
          name,
          subject,
          studentCount,
          gradeLevel,
          customHourlyRate,
          institutionId,
          defaultDurationMinutes,
          defaultLocation,
          province,
          city,
          textbookVersionPreset,
          textbookVersionCustom,
          academicPerformance,
          schoolProgress,
          isActive ? 1 : 0,
          nowIso,
          classId,
        ],
      );
    }
    return classById(classId)!;
  }

  void updateClassBlockColors({
    required String classId,
    String? fillColor,
    String? accentColor,
    required String nowIso,
    bool rememberPrevious = true,
  }) {
    if (rememberPrevious) {
      db.execute(
        'UPDATE tutoring_classes SET prev_block_fill_color = block_fill_color, '
        'prev_block_accent_color = block_accent_color WHERE id = ?',
        [classId],
      );
    }
    db.execute(
      'UPDATE tutoring_classes SET block_fill_color = ?, block_accent_color = ?, '
      'updated_at = ? WHERE id = ?',
      [fillColor, accentColor, nowIso, classId],
    );
  }

  ({String? fill, String? accent}) tutoringPrevBlockColors(String classId) {
    try {
      final rows = db.select(
        'SELECT prev_block_fill_color, prev_block_accent_color '
        'FROM tutoring_classes WHERE id = ?',
        [classId],
      );
      if (rows.isEmpty) return (fill: null, accent: null);
      return (
        fill: rows.first.strOrNull('prev_block_fill_color'),
        accent: rows.first.strOrNull('prev_block_accent_color'),
      );
    } catch (_) {
      return (fill: null, accent: null);
    }
  }

  ({String? fill, String? accent}) completedBlockColors() {
    try {
      final rows = db.select(
        'SELECT completed_block_fill_color, completed_block_accent_color '
        "FROM user_preferences WHERE id = 'default'",
      );
      if (rows.isEmpty) return (fill: null, accent: null);
      return (
        fill: rows.first.strOrNull('completed_block_fill_color'),
        accent: rows.first.strOrNull('completed_block_accent_color'),
      );
    } catch (_) {
      return (fill: null, accent: null);
    }
  }

  ({String? fill, String? accent}) customCompletedBlockColors() {
    final rows = db.select(
        "SELECT custom_completed_fill_color, custom_completed_accent_color FROM user_preferences WHERE id = 'default'");
    if (rows.isEmpty) return (fill: null, accent: null);
    return (
      fill: rows.first.strOrNull('custom_completed_fill_color'),
      accent: rows.first.strOrNull('custom_completed_accent_color')
    );
  }

  void updateCustomCompletedBlockColors(
      {String? fillColor, String? accentColor}) {
    assertDatabaseWritable(db);
    db.execute(
        "INSERT OR IGNORE INTO user_preferences (id) VALUES ('default')");
    db.execute(
        "UPDATE user_preferences SET custom_completed_fill_color = ?, custom_completed_accent_color = ? WHERE id = 'default'",
        [fillColor, accentColor]);
  }

  void updateCompletedBlockColors({
    String? fillColor,
    String? accentColor,
  }) {
    assertDatabaseWritable(db);
    db.execute(
        "INSERT OR IGNORE INTO user_preferences (id) VALUES ('default')");
    db.execute(
      'UPDATE user_preferences SET completed_block_fill_color = ?, '
      "completed_block_accent_color = ? WHERE id = 'default'",
      [fillColor, accentColor],
    );
  }

  /// 未记课自定义底色与记课完成色相同的学生（不含走默认色的）。
  List<TutoringClass> classesWithCustomFill(String fillHex) {
    final target = fillHex.trim().toUpperCase();
    return [
      for (final item in listClasses())
        if (item.blockFillColor != null &&
            item.blockFillColor!.trim().isNotEmpty &&
            item.blockFillColor!.trim().toUpperCase() == target)
          item,
    ];
  }

  int resetConflictingPendingStudentColors({
    required String completedFillHex,
    required String nowIso,
  }) {
    var count = 0;
    for (final item in listClasses()) {
      final stored = item.blockFillColor?.trim() ?? '';
      if (stored.isEmpty) continue;
      final target = completedFillHex.trim().toUpperCase();
      final current = stored.toUpperCase();
      if (current != target && '#$current' != target && current != '#$target') {
        continue;
      }
      updateClassBlockColors(
        classId: item.id,
        fillColor: null,
        accentColor: null,
        nowIso: nowIso,
        rememberPrevious: false,
      );
      count += 1;
    }
    return count;
  }

  void updateCourseBlockColors({
    required String courseId,
    String? fillColor,
    String? accentColor,
    required String nowIso,
    bool rememberPrevious = true,
  }) {
    final existing = courseById(courseId);
    if (rememberPrevious) {
      db.execute(
        'UPDATE courses SET prev_block_fill_color = block_fill_color, '
        'prev_block_accent_color = block_accent_color WHERE id = ?',
        [courseId],
      );
    }
    db.execute(
      'UPDATE courses SET block_fill_color = ?, block_accent_color = ?, '
      'color = ?, updated_at = ? WHERE id = ?',
      [
        fillColor,
        accentColor,
        accentColor ?? existing?.color ?? '#3b82f6',
        nowIso,
        courseId,
      ],
    );
  }

  ({String? fill, String? accent}) coursePrevBlockColors(String courseId) {
    try {
      final rows = db.select(
        'SELECT prev_block_fill_color, prev_block_accent_color FROM courses WHERE id = ?',
        [courseId],
      );
      if (rows.isEmpty) return (fill: null, accent: null);
      return (
        fill: rows.first.strOrNull('prev_block_fill_color'),
        accent: rows.first.strOrNull('prev_block_accent_color'),
      );
    } catch (_) {
      return (fill: null, accent: null);
    }
  }

  String? customTaskPrevColor(String taskId) {
    try {
      final rows = db.select(
        'SELECT prev_color FROM custom_tasks WHERE id = ?',
        [taskId],
      );
      if (rows.isEmpty) return null;
      return rows.first.strOrNull('prev_color');
    } catch (_) {
      return null;
    }
  }

  void updateCustomTaskColor({
    required String id,
    required String color,
    required String nowIso,
    bool rememberPrevious = true,
  }) {
    if (rememberPrevious) {
      db.execute(
        'UPDATE custom_tasks SET prev_color = color WHERE id = ?',
        [id],
      );
    }
    db.execute(
      'UPDATE custom_tasks SET color = ?, updated_at = ? WHERE id = ?',
      [color, nowIso, id],
    );
  }

  /// 删除学生：保留已记课完成的课时与薪资；清除排课与未完成课时；
  /// 若仍有已完成课时则软停用班级（课表上继续显示），否则硬删。
  void deleteClass(String id) {
    assertDatabaseWritable(db);
    final classId = id.trim();
    if (classId.isEmpty) {
      throw const AppException('班级 id 不能为空');
    }
    if (classById(classId) == null) {
      throw AppException('班级不存在: $classId');
    }

    db.execute('BEGIN');
    try {
      db.execute(
          "DELETE FROM lesson_feedback_records WHERE session_id IN (SELECT id FROM tutoring_sessions WHERE class_id=? AND status!='completed')",
          [classId]);
      // 未完成课时的未结算薪资一并清掉
      db.execute(
        'DELETE FROM salary_records WHERE session_id IN ('
        'SELECT id FROM tutoring_sessions WHERE class_id = ? AND status != ?)'
        ' AND is_settled = 0',
        [classId, sessionStatusToSql(TutoringSessionStatus.completed)],
      );
      // 删除未完成课时（已完成的保留在课表）
      db.execute(
        'DELETE FROM tutoring_sessions WHERE class_id = ? AND status != ?',
        [classId, sessionStatusToSql(TutoringSessionStatus.completed)],
      );
      // Completed lessons and their pay stay. Their schedule link cannot keep
      // pointing at a schedule this transaction deletes, or cloud sync rejects
      // the whole change.
      db.execute(
        'UPDATE tutoring_sessions SET linked_schedule_id=NULL '
        'WHERE linked_schedule_id IN ('
        'SELECT id FROM tutoring_schedules WHERE class_id=?)',
        [classId],
      );
      db.execute(
        'DELETE FROM tutoring_schedule_dates WHERE schedule_id IN ('
        'SELECT id FROM tutoring_schedules WHERE class_id = ?)',
        [classId],
      );
      db.execute(
          'DELETE FROM tutoring_schedules WHERE class_id = ?', [classId]);
      db.execute('DELETE FROM salary_rules WHERE class_id = ?', [classId]);

      final remaining = db.select(
        'SELECT COUNT(*) AS c FROM tutoring_sessions WHERE class_id = ? AND status = ?',
        [classId, sessionStatusToSql(TutoringSessionStatus.completed)],
      );
      final remainingCount =
          remaining.isEmpty ? 0 : remaining.first.integer('c');

      if (remainingCount > 0) {
        final name = classById(classId)!.name;
        final released = releaseInactiveClassName(name, classId);
        final nowIso = DateTime.now().toUtc().toIso8601String();
        db.execute(
          'UPDATE tutoring_classes SET name = ?, is_active = 0, updated_at = ? WHERE id = ?',
          [released, nowIso, classId],
        );
      } else {
        db.execute('DELETE FROM tutoring_classes WHERE id = ?', [classId]);
      }
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  /// 彻底删除课时记录（用于「学生已删除」后取消记课）。
  void deleteSessionPermanently(String sessionId) {
    inTransaction(db, () {
      final id = sessionId.trim();
      if (id.isEmpty) {
        throw const AppException('课时 id 不能为空');
      }
      final session = sessionById(id);
      if (session != null &&
          session.status == TutoringSessionStatus.completed) {
        if (legacyCompatibilityEnded?.call() == true) {
          assertLegacyRecordingOpen(db, classId: session.classId, sessionId: id);
        }
        _rulesFramework()?.assertEditable(
            classId: session.classId,
            sessionId: id,
            utcTimes: [session.actualStart ?? session.scheduledAt]);
      }
      deleteSalaryRecordForSession(id);
      db.execute(
          'DELETE FROM lesson_feedback_records WHERE session_id = ?', [id]);
      db.execute('DELETE FROM tutoring_sessions WHERE id = ?', [id]);
    });
  }

  TutoringSchedule upsertSchedule({
    String? id,
    required String classId,
    required int dayOfWeek,
    required String startTime,
    required String endTime,
    required String effectiveFrom,
    String? effectiveTo,
    required TutoringRecurrence recurrence,
    List<String> selectedDates = const [],
    required String nowIso,
  }) {
    return inTransaction(db, () {
      final scheduleId =
          (id == null || id.trim().isEmpty) ? _newLocalId() : id.trim();
      final existing = listSchedules().where((item) => item.id == scheduleId);
      if (existing.isEmpty) {
        db.execute(
          'INSERT INTO tutoring_schedules ('
          'id, class_id, day_of_week, start_time, end_time, effective_from, '
          'effective_to, recurrence, created_at, updated_at) '
          'VALUES (?,?,?,?,?,?,?,?,?,?)',
          [
            scheduleId,
            classId,
            dayOfWeek,
            startTime,
            endTime,
            effectiveFrom,
            effectiveTo,
            recurrenceToSql(recurrence),
            nowIso,
            nowIso,
          ],
        );
      } else {
        db.execute(
          'UPDATE tutoring_schedules SET class_id = ?, day_of_week = ?, start_time = ?, '
          'end_time = ?, effective_from = ?, effective_to = ?, recurrence = ?, updated_at = ? '
          'WHERE id = ?',
          [
            classId,
            dayOfWeek,
            startTime,
            endTime,
            effectiveFrom,
            effectiveTo,
            recurrenceToSql(recurrence),
            nowIso,
            scheduleId,
          ],
        );
      }
      if (recurrence == TutoringRecurrence.dates) {
        replaceScheduleDates(scheduleId, selectedDates);
      } else {
        db.execute('DELETE FROM tutoring_schedule_dates WHERE schedule_id = ?',
            [scheduleId]);
      }
      return listSchedules().firstWhere((item) => item.id == scheduleId);
    });
  }

  void deleteSchedule(String id) {
    inTransaction(db, () {
      final scheduleId = id.trim();
      final exists = db.select(
        'SELECT 1 AS ok FROM tutoring_schedules WHERE id = ?',
        [scheduleId],
      );
      if (exists.isEmpty) {
        throw AppException('排课不存在: $scheduleId');
      }
      db.execute('DELETE FROM tutoring_schedule_dates WHERE schedule_id = ?',
          [scheduleId]);
      db.execute(
          'UPDATE tutoring_sessions SET linked_schedule_id=NULL WHERE linked_schedule_id=?',
          [scheduleId]);
      db.execute('DELETE FROM tutoring_schedules WHERE id = ?', [scheduleId]);
    });
  }

  SalaryInstitution upsertSalaryInstitution({
    String? id,
    required String name,
    String teacherName = '',
    String salaryRuleKind = 'grade_hourly',
    bool overtimeBonusEnabled = false,
    double overtimeBonusPerHour = 0,
    String overtimeBonusScope = 'excess_only',
    double? monthlyHourQuota,
    ComplexSalaryRule? complexSalaryRule,
    StudentHourBonusRule? studentHourBonusRule,
    List<int> lessonDurationPresets = const [],
    required List<InstitutionGradeRate> gradeRates,
    required String nowIso,
  }) {
    return inTransaction(db, () {
      final institutionId =
          (id == null || id.trim().isEmpty) ? _newLocalId() : id.trim();
      final institutionName = builtinInstitutionNames[institutionId] ?? name;
      if (institutionId == defaultInstitutionId) {
        final rows = db.select(
          'SELECT is_default FROM salary_institutions WHERE id = ?',
          [institutionId],
        );
        if (rows.isEmpty || !rows.first.flag('is_default')) {
          throw const AppException('不能覆盖系统默认机构');
        }
      }
      final presetsEncoded = encodeLessonDurationPresets(lessonDurationPresets);
      final bonusEncoded = encodeStudentHourBonusRule(studentHourBonusRule);
      final kind = parseInstitutionSalaryRuleKind(salaryRuleKind).storageValue;
      final exists = db.select(
        'SELECT 1 AS ok FROM salary_institutions WHERE id = ?',
        [institutionId],
      );
      if (exists.isEmpty) {
        db.execute(
          'INSERT INTO salary_institutions ('
          'id, name, teacher_name, is_default, overtime_bonus_enabled, '
          'overtime_bonus_per_hour, overtime_bonus_scope, monthly_hour_quota, '
          'complex_salary_rule_json, lesson_duration_presets, '
          'student_hour_bonus_rule_json, salary_rule_kind, created_at, updated_at) '
          'VALUES (?,?,?,0,?,?,?,?,?,?,?,?,?,?)',
          [
            institutionId,
            institutionName,
            teacherName,
            overtimeBonusEnabled ? 1 : 0,
            overtimeBonusPerHour,
            overtimeBonusScope,
            monthlyHourQuota,
            encodeComplexSalaryRule(complexSalaryRule),
            presetsEncoded,
            bonusEncoded,
            kind,
            nowIso,
            nowIso,
          ],
        );
      } else {
        db.execute(
          'UPDATE salary_institutions SET name = ?, teacher_name = ?, '
          'overtime_bonus_enabled = ?, overtime_bonus_per_hour = ?, '
          'overtime_bonus_scope = ?, monthly_hour_quota = ?, complex_salary_rule_json = ?, '
          'lesson_duration_presets = ?, student_hour_bonus_rule_json = ?, '
          'salary_rule_kind = ?, updated_at = ? WHERE id = ?',
          [
            institutionName,
            teacherName,
            overtimeBonusEnabled ? 1 : 0,
            overtimeBonusPerHour,
            overtimeBonusScope,
            monthlyHourQuota,
            encodeComplexSalaryRule(complexSalaryRule),
            presetsEncoded,
            bonusEncoded,
            kind,
            nowIso,
            institutionId,
          ],
        );
      }
      db.execute(
        'DELETE FROM salary_institution_grade_rates WHERE institution_id = ?',
        [institutionId],
      );
      for (var i = 0; i < gradeRates.length; i++) {
        final rate = gradeRates[i];
        final sortOrder = rate.sortOrder > 0 ? rate.sortOrder : i + 1;
        db.execute(
          'INSERT INTO salary_institution_grade_rates ('
          'institution_id, grade_level, grade_label, hourly_rate, trial_rate, '
          'conversion_reward_hours, sort_order, billing_grade_level) VALUES (?,?,?,?,?,?,?,?)',
          [
            institutionId,
            rate.gradeLevel,
            rate.gradeLabel,
            rate.hourlyRate,
            rate.trialRate,
            rate.conversionRewardHours,
            sortOrder,
            rate.billingGradeLevel,
          ],
        );
      }
      return listSalaryInstitutions()
          .firstWhere((item) => item.id == institutionId);
    });
  }

  void deleteSalaryInstitution(String id) {
    inTransaction(db, () {
      final trimmed = id.trim();
      final linked = db.select(
        "SELECT COUNT(*) AS c FROM tutoring_classes WHERE "
        "(institution_id = ? OR ((institution_id IS NULL OR institution_id = '') AND custom_hourly_rate IS NULL AND ? = 'inst-default')) "
        "AND (? = 0 OR is_active = 1)",
        [trimmed, trimmed, isBuiltinInstitution(trimmed) ? 1 : 0],
      );
      final count = linked.isEmpty ? 0 : linked.first.integer('c');
      if (count > 0) {
        throw AppException('仍有 $count 个班级关联此机构，请先改绑或删除');
      }
      final rulesMode = db.select(
              "SELECT 1 FROM salary_institutions WHERE id=? AND calc_mode='rules'",
              [trimmed])
          .isNotEmpty;
      if (isBuiltinInstitution(trimmed) || rulesMode) {
        // 内置种子和已绑定规则的机构仍被课次、修订引用。删除入口只归档，不破坏历史计价。
        db.execute(
            'UPDATE salary_institutions SET user_visible=0,is_default=0,updated_at=? WHERE id=?',
            [DateTime.now().toUtc().toIso8601String(), trimmed]);
        return;
      }
      if (db.select(
          'SELECT 1 FROM salary_institutions WHERE id=? AND is_default=1',
          [trimmed]).isNotEmpty) throw const AppException('不能删除默认机构');
      db.execute(
          'DELETE FROM salary_institution_grade_rates WHERE institution_id=?',
          [trimmed]);
      db.execute('DELETE FROM institution_staff_reviews WHERE institution_id=?',
          [trimmed]);
      db.execute(
        'DELETE FROM salary_institutions WHERE id = ? AND is_default = 0',
        [trimmed],
      );
    });
  }

  SalaryRecord settleSalaryRecord(String id, {required String nowIso}) {
    final recordId = id.trim();
    final before = db.select(
      'SELECT is_settled FROM salary_records WHERE id = ?',
      [recordId],
    );
    if (before.isEmpty) {
      throw AppException('薪资记录不存在: $recordId');
    }
    if (before.first.flag('is_settled')) {
      throw const AppException('该薪资记录已结算，不可重复操作（T-026）');
    }
    db.execute(
      'UPDATE salary_records SET is_settled = 1, settled_at = ? '
      'WHERE id = ? AND is_settled = 0',
      [nowIso, recordId],
    );
    return listSalaryRecords().firstWhere((item) => item.id == recordId);
  }

  void updateSessionNotes({
    required String id,
    required String notes,
    required String nowIso,
  }) {
    assertDatabaseWritable(db);
    db.execute(
      'UPDATE tutoring_sessions SET notes = ?, updated_at = ? WHERE id = ?',
      [notes, nowIso, id],
    );
  }

  Map<String, ({String kind, String? name})> listPublicHolidays(int year) {
    try {
      final rows = db.select(
        'SELECT date_key, kind, name FROM public_calendar_holidays WHERE year = ?',
        [year],
      );
      return {
        for (final row in rows)
          row.str('date_key'): (
            kind: row.str('kind'),
            name: row.strOrNull('name')
          ),
      };
    } catch (_) {
      return {};
    }
  }

  /// 备课完成键 → 是否已备课。
  Map<String, bool> listLessonPrepDone() {
    try {
      final rows = db.select(
        'SELECT prep_key, prep_done FROM lesson_prep',
      );
      return {
        for (final row in rows) row.str('prep_key'): row.flag('prep_done'),
      };
    } catch (_) {
      return {};
    }
  }

  bool isLessonPrepDone(String prepKey) {
    final key = prepKey.trim();
    if (key.isEmpty) return false;
    try {
      final rows = db.select(
        'SELECT prep_done FROM lesson_prep WHERE prep_key = ?',
        [key],
      );
      if (rows.isEmpty) return false;
      return rows.first.flag('prep_done');
    } catch (_) {
      return false;
    }
  }

  void setLessonPrepDone({
    required String prepKey,
    required bool done,
    required String nowIso,
  }) {
    assertDatabaseWritable(db);
    final key = prepKey.trim();
    if (key.isEmpty) return;
    db.execute(
      'INSERT INTO lesson_prep (prep_key, prep_done, updated_at) VALUES (?, ?, ?) '
      'ON CONFLICT(prep_key) DO UPDATE SET prep_done = excluded.prep_done, '
      'updated_at = excluded.updated_at',
      [key, done ? 1 : 0, nowIso],
    );
  }

  String _newLocalId() => newUuid();
}

const deletedNameMarker = '·已删除·';

String releaseInactiveClassName(String name, String id) {
  if (name.contains(deletedNameMarker)) return name;
  final prefix = id.length >= 8 ? id.substring(0, 8) : id;
  return '$name$deletedNameMarker$prefix';
}
