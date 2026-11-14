import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/school_schedule.dart';
import 'package:teacher_time_manager/domain/models/semester.dart';
import 'package:teacher_time_manager/domain/services/schedule_conflict.dart';
import 'package:teacher_time_manager/domain/services/schedule_validation.dart';
import 'package:teacher_time_manager/domain/services/semester_calendar.dart';
import 'package:teacher_time_manager/domain/services/teaching_week.dart';
import 'package:teacher_time_manager/domain/services/time_slot_utils.dart';

import 'package:teacher_time_manager/domain/services/date_utils.dart';

class SchoolScheduleService {
  SchoolScheduleService(this.repo, {this.clock = const SystemAppClock()});

  final AgendaRepository repo;
  final AppClock clock;

  String get _nowIso => clock.now().toUtc().toIso8601String();

  Semester? get activeSemester => repo.activeSemester();

  int? currentTeachingWeek([DateTime? now]) {
    final semester = activeSemester;
    if (semester == null) return null;
    return computeTeachingWeek(now ?? clock.now(), semester);
  }

  List<Course> listCourses() => repo.listCourses();

  Map<String, int> courseEntryCounts() {
    final semester = activeSemester;
    if (semester == null) return {};
    return repo.countEntriesByCourse(
      totalTeachingWeeks: semester.totalTeachingWeeks,
    );
  }

  List<ScheduleEntryWithCourse> getScheduleForWeek(int teachingWeek) {
    return repo.listEntries(teachingWeek);
  }

  List<ScheduleEntryWithCourse> getScheduleForDate(DateTime date) {
    final semester = activeSemester;
    if (semester == null) return const [];
    final week = computeTeachingWeek(date, semester);
    if (week == null) return const [];
    final dayOfWeek = jsDateToDayOfWeek(date);
    return getScheduleForWeek(week)
        .where((entry) => entry.dayOfWeek == dayOfWeek)
        .toList();
  }

  List<ScheduleEntryWithCourse> loadActiveEntries() {
    final semester = activeSemester;
    if (semester == null) return const [];
    return repo
        .listAllEntries(maxTeachingWeek: semester.totalTeachingWeeks)
        .where((entry) => !entry.isCancelled)
        .toList();
  }

  Course upsertCourse({
    String? id,
    required String name,
    String className = '',
    String location = '',
    int durationMinutes = 45,
    String color = '#3b82f6',
  }) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const AppException('课程名称不能为空');
    }
    if (durationMinutes < 30 || durationMinutes > 180) {
      throw const AppException(
        'S-010: 课时长度须在 30～180 分钟之间',
        code: 'S-010',
      );
    }
    return repo.upsertCourse(
      id: id,
      name: trimmed,
      className: className.trim(),
      location: location.trim(),
      durationMinutes: durationMinutes,
      color: color.trim().isEmpty ? '#3b82f6' : color.trim(),
      nowIso: _nowIso,
    );
  }

  /// 若有引用则级联删除条目（需 UI 先确认）。
  void deleteCourse(String id, {bool cascade = false}) {
    if (cascade) {
      repo.deleteCourseCascade(id);
    } else {
      repo.deleteCourse(id);
    }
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
  }) {
    final semester = activeSemester;
    if (semester == null) {
      throw const AppException('S-002: 未设置当前学期，无法保存课表', code: 'S-002');
    }
    validateTeachingWeekRange(teachingWeek, semester.totalTeachingWeeks);
    validateDayOfWeek(dayOfWeek);
    final start = requireValidHhmm(startTime);
    final end = requireValidHhmm(endTime);
    validateEntryTimes(start, end);

    final course = repo.courseById(courseId.trim());
    if (course == null) {
      throw AppException('课程不存在: $courseId');
    }

    final weekEntries = repo.listEntries(teachingWeek);
    assertNoTimeOverlap(
      weekEntries,
      id: id,
      dayOfWeek: dayOfWeek,
      startTime: start,
      endTime: end,
      isCancelled: isCancelled,
    );

    return repo.upsertScheduleEntry(
      id: id,
      teachingWeek: teachingWeek,
      courseId: courseId.trim(),
      dayOfWeek: dayOfWeek,
      startTime: start,
      endTime: end,
      isCancelled: isCancelled,
      notes: notes.trim(),
      nowIso: _nowIso,
    );
  }

  void deleteScheduleEntry(String id) => repo.deleteScheduleEntry(id);

  ScheduleEntry setEntryCancelled(String id, bool cancelled) {
    if (!cancelled) {
      final existing = repo.entryById(id);
      if (existing == null) {
        throw AppException('S-004: 课表条目不存在: $id', code: 'S-004');
      }
      final weekEntries = repo.listEntries(existing.teachingWeek);
      assertNoTimeOverlap(
        weekEntries,
        id: existing.id,
        dayOfWeek: existing.dayOfWeek,
        startTime: existing.startTime,
        endTime: existing.endTime,
        isCancelled: false,
      );
    }
    return repo.setEntryCancelled(
      id: id,
      isCancelled: cancelled,
      nowIso: _nowIso,
    );
  }

  ConflictResult checkConflict(DateTime datetime, int durationMin) {
    final semester = activeSemester;
    if (semester == null) return ConflictResult.none;
    return checkSchoolConflictAgainstEntries(
      semester: semester,
      entries: loadActiveEntries(),
      datetime: datetime,
      durationMin: durationMin,
    );
  }

  NextClass? getNextClass([DateTime? from]) {
    final semester = activeSemester;
    if (semester == null) return null;
    return pickNextClass(
      semester,
      loadActiveEntries(),
      from ?? clock.now(),
    );
  }

  List<HardTimeBlock> getHardBlocks({
    required DateTime rangeStart,
    required DateTime rangeEnd,
  }) {
    final semester = activeSemester;
    if (semester == null) return const [];
    return hardBlocksInRange(
      semester: semester,
      entries: loadActiveEntries(),
      rangeStart: rangeStart,
      rangeEnd: rangeEnd,
    );
  }

  String? weekAlignmentWarning(int teachingWeek) {
    final semester = activeSemester;
    if (semester == null) return null;
    final week1Start = parseDateOnly(semester.week1StartDate);
    final weekStart = addCalendarDays(week1Start, (teachingWeek - 1) * 7);
    return buildWeekAlignmentWarning(semester, toLocalDateString(weekStart));
  }
}
