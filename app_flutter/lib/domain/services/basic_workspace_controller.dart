import 'package:sqlite3/sqlite3.dart';
import '../../app/workspace_access.dart';
import '../../core/result/app_exception.dart';
import '../../data/repositories/agenda_repository.dart';
import '../models/tutoring.dart';
import 'basic_salary.dart';
import 'basic_salary_operations.dart';
import 'basic_salary_write_policy.dart';
import 'agenda_conflict.dart';
import 'date_utils.dart';
import 'occurrence_key.dart';
import 'time_slot_utils.dart';

/// Public UI adapter over the shared repository and fixed-hourly operations.
/// Advanced institutions remain stored, but are never repriced here.
class BasicWorkspaceController {
  BasicWorkspaceController(Database db, {required this.access})
      : repo =
            AgendaRepository(db, salaryWritePolicy: BasicSalaryWritePolicy(db));
  final WorkspaceAccess access;
  final AgendaRepository repo;
  late final salary = BasicSalaryOperations(repo);
  String get now => DateTime.now().toUtc().toIso8601String();

  bool supports(TutoringClass student) {
    final rows = repo.db.select(
        "SELECT calc_mode,salary_rule_kind FROM salary_institutions WHERE id=?",
        [student.institutionId]);
    return rows.isEmpty ||
        (rows.first['calc_mode'] != 'rules' &&
            (rows.first['salary_rule_kind'] == null ||
                rows.first['salary_rule_kind'] == 'grade_hourly'));
  }

  TutoringClass saveStudent(
      {String? id,
      required String name,
      required String subject,
      required double hourlyRate}) {
    access.assertCanWrite();
    if (name.trim().isEmpty) throw const AppException('请填写学生或班级名称');
    if (!hasCustomHourlyRate(hourlyRate))
      throw const AppException(invalidCustomHourlyRateMessage);
    if (repo
        .listClasses()
        .any((s) => s.id != id && s.name.trim() == name.trim()))
      throw const AppException('名称已存在');
    final old = id == null ? null : repo.classById(id);
    if (old != null && !supports(old))
      throw const AppException('高级机构资料在基础版中只读');
    return repo.upsertClass(
        id: id,
        name: name.trim(),
        subject: subject.trim(),
        gradeLevel: old?.gradeLevel ?? '',
        studentCount: old == null ? 1 : repo.db.select('SELECT student_count FROM tutoring_classes WHERE id=?', [old.id]).single['student_count'] as int,
      customHourlyRate: hourlyRate,
        institutionId: old?.institutionId,
        defaultDurationMinutes: old?.defaultDurationMinutes ?? 60,
        defaultLocation: old?.defaultLocation ?? '',
        province: old?.province ?? '',
        city: old?.city ?? '',
        textbookVersionPreset: old?.textbookVersionPreset ?? '',
        textbookVersionCustom: old?.textbookVersionCustom ?? '',
        academicPerformance: old?.academicPerformance ?? '',
        schoolProgress: old?.schoolProgress ?? '',
        isActive: old?.isActive ?? true,
        nowIso: now);
  }

  TutoringClass _student(String id) {
    final student = repo.classById(id);
    if (student == null) throw const AppException('学生不存在');
    if (!supports(student)) throw const AppException('高级机构资料在基础版中只读');
    requireLessonStudentReady(student);
    return student;
  }

  TutoringSchedule schedule(
      {required String classId,
      required String date,
      required String start,
      required String end,
      required TutoringRecurrence recurrence,
      String? until}) {
    access.assertCanWrite();
    _student(classId);
    final from = requireValidDateOnly(date);
    final first = DateTime.parse(from);
    final begin = requireValidHhmm(start), finish = requireValidHhmm(end);
    if (diffMinutesHhmm(begin, finish) <= 0)
      throw const AppException('结束时间须晚于开始时间');
    final through = until == null || until.trim().isEmpty
        ? null
        : requireValidDateOnly(until);
    if (through != null && through.compareTo(from) < 0)
      throw const AppException('结束日期须不早于开始日期');
    final conflict = checkProposedScheduleAgainstAgenda(
        effectiveFrom: from,
        dayOfWeek: first.weekday,
        startTime: begin,
        endTime: finish,
        recurrence: recurrence,
        effectiveTo: through,
        semester: repo.activeSemester(),
        schoolEntries: repo.listAllEntries(),
        tutoringSchedules: repo.listSchedules(),
        sessions: repo.listSessions(),
        customTasks: repo.listCustomTasks(),
        tutoringClasses: repo.listClasses());
    if (conflict.hasHardConflict)
      throw AppException(conflict.message ?? '与已有课程冲突');
    return repo.upsertSchedule(
        classId: classId,
        dayOfWeek: first.weekday,
        startTime: begin,
        endTime: finish,
        effectiveFrom: from,
        effectiveTo: through,
        recurrence: recurrence,
        nowIso: now);
  }

  TutoringSession complete(
      {required String classId,
      required DateTime at,
      required int minutes,
      String? scheduleId,
      String notes = ''}) {
    access.assertCanWrite();
    final student = _student(classId);
    if (minutes <= 0 || minutes > 1440)
      throw const AppException('课时分钟数应在1到1440之间');
    final date = toLocalDateString(at);
    final key =
        scheduleId == null ? null : buildOccurrenceKey(scheduleId, date);
    final instant = at.toUtc().toIso8601String();
    if (repo.listSessions().any((s) =>
        s.status == TutoringSessionStatus.completed &&
        (key != null
            ? s.occurrenceKey == key
            : s.classId == classId &&
                DateTime.parse(s.scheduledAt).isAtSameMomentAs(at)))) {
      throw const AppException('该课次已经记课');
    }
    return salary.runConsistent(now, () {
      final lesson = repo.upsertSession(
          classId: classId,
          scheduledAt: instant,
          actualStart: instant,
          actualEnd:
              at.add(Duration(minutes: minutes)).toUtc().toIso8601String(),
          status: TutoringSessionStatus.completed,
          lessonType: LessonType.regular,
          durationMinutes: minutes,
          occurrenceKey: key,
          linkedScheduleId: scheduleId,
          notes: notes,
          nowIso: now);
      salary.syncSession(session: lesson, tutoringClass: student, nowIso: now);
      return lesson;
    });
  }

  void deleteSchedule(String id) {
    access.assertCanWrite();
    final schedule=repo.listSchedules().where((s)=>s.id==id).firstOrNull;
    if(schedule==null) throw const AppException('排课不存在');
    _student(schedule.classId);
    if(repo.db.select('SELECT 1 FROM tutoring_sessions WHERE linked_schedule_id=? LIMIT 1',[id]).isNotEmpty) {
      throw const AppException('此模板已有记课历史，为保留历史关联不能删除');
    }
    repo.deleteSchedule(id);
  }
}
