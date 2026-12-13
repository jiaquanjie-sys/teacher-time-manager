import 'package:teacher_time_manager/domain/services/conversion_reward_service.dart';
import 'package:teacher_time_manager/domain/services/pending_rules_salary.dart';
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/domain/services/agenda_edit_service.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/models/custom_task.dart';
import 'package:teacher_time_manager/domain/models/school_schedule.dart';
import 'package:teacher_time_manager/domain/models/semester.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/month_agenda_aggregator.dart';
import 'package:teacher_time_manager/domain/services/next_agenda_task.dart';
import 'package:teacher_time_manager/domain/services/week_agenda_aggregator.dart';
import 'package:teacher_time_manager/domain/models/user_preferences.dart';

class HomeDashboardService {
  HomeDashboardService(this.repo, {this.clock = const SystemAppClock()});

  final AgendaRepository repo;
  final AppClock clock;

  Semester? get activeSemester => repo.activeSemester();

  WeekAgenda loadWeek({
    int? teachingWeek,
    DateTime? anchor,
    int gridStartHour = defaultAgendaGridStartHour,
    int gridEndHour = defaultAgendaGridEndHour,
  }) {
    dropUnsettledConversionRewardsWithoutCourses(repo);
    final semester = repo.activeSemester();
    final usedAnchor = anchor ?? clock.now();

    final DateTime weekStart;
    final DateTime weekEnd;
    final int? weekIndex;
    final int? resolvedTeachingWeek;

    if (semester == null) {
      weekStart = startOfWeekMonday(usedAnchor);
      weekEnd = addCalendarDays(weekStart, 7);
      weekIndex = null;
      resolvedTeachingWeek = null;
    } else {
      weekIndex =
          teachingWeek ?? computeWeekIndexFromDate(usedAnchor, semester);
      resolvedTeachingWeek = resolveTeachingWeekFromIndex(
        weekIndex,
        semester.totalTeachingWeeks,
      );
      final week1Start = parseDateOnly(semester.week1StartDate);
      weekStart = addCalendarDays(week1Start, (weekIndex - 1) * 7);
      weekEnd = addCalendarDays(weekStart, 7);
    }

    final fromIso = weekStart.toUtc().toIso8601String();
    final toIso = weekEnd.toUtc().toIso8601String();
    final result = buildWeekAgenda(
      snapshot: WeekAgendaSnapshot(
        semester: semester,
        schoolEntries: resolvedTeachingWeek == null
            ? const []
            : repo.listEntries(resolvedTeachingWeek),
        tutoringBlocks: repo.getTutoringBlocks(start: weekStart, end: weekEnd),
        classes: repo.listClasses(),
        schedules: repo.listSchedules(),
        weekSessions: repo.listSessions(fromIso: fromIso, toIso: toIso),
        allSessions: repo.listSessions(),
        salaryRecords:
            RulesFramework.withRulesRecords(repo.db, repo.listSalaryRecords()),
        institutions: repo.listSalaryInstitutions(),
        customTasks: repo.listCustomTasks(fromIso: fromIso, toIso: toIso),
        customCompletedFill: repo.customCompletedBlockColors().fill,
        customCompletedAccent: repo.customCompletedBlockColors().accent,
      ),
      anchor: usedAnchor,
      teachingWeek: weekIndex,
      gridStartHour: gridStartHour,
      gridEndHour: gridEndHour,
    );
    applyPendingRulesSalary(
        RulesFramework(repo.db), result.days.map((d) => d.blocks));
    AgendaEditService(repo, clock: clock).applySchoolOverrides(result.days);
    return result;
  }

  MonthAgenda loadMonth({String? yearMonth}) {
    dropUnsettledConversionRewardsWithoutCourses(repo);
    final resolved =
        resolveYearMonth(yearMonth: yearMonth, anchor: clock.now());
    final parts = resolved.split('-').map(int.parse).toList();
    final monthStart = DateTime(parts[0], parts[1], 1);
    final monthEnd = DateTime(parts[0], parts[1] + 1, 1);
    final result = buildMonthAgenda(
      snapshot: MonthAgendaSnapshot(
        tutoringBlocks:
            repo.getTutoringBlocks(start: monthStart, end: monthEnd),
        classes: repo.listClasses(),
        schedules: repo.listSchedules(),
        sessions: repo.listSessions(
          fromIso: monthStart.toUtc().toIso8601String(),
          toIso: monthEnd.toUtc().toIso8601String(),
        ),
        allSessions: repo.listSessions(),
        institutions: repo.listSalaryInstitutions(),
        salaryRecords:
            RulesFramework.withRulesRecords(repo.db, repo.listSalaryRecords()),
        customTasks: repo.listCustomTasks(
          fromIso: monthStart.toUtc().toIso8601String(),
          toIso: monthEnd.toUtc().toIso8601String(),
        ),
      ),
      yearMonth: resolved,
      todayDateOnly: clock.todayDateOnly(),
    );
    applyPendingRulesSalary(
        RulesFramework(repo.db), result.days.map((d) => d.blocks));
    final edit = AgendaEditService(repo, clock: clock);
    for (final row in edit.activeSchoolOverrides()) {
      final block = edit.schoolBlock(row);
      final date = toLocalDateString(DateTime.parse(block.start));
      for (final day in result.days) {
        if (day.date == date) day.blocks.add(block);
      }
    }
    return result;
  }

  AgendaTaskFocus loadFocus() {
    final now = clock.now();
    final rangeStart = DateTime(now.year, now.month, now.day);
    final rangeEnd = rangeStart.add(const Duration(days: 14));
    final semester = repo.activeSemester();
    final byWeek = <int, List<ScheduleEntryWithCourse>>{};
    if (semester != null) {
      for (var week = 1; week <= semester.totalTeachingWeeks; week++) {
        byWeek[week] = repo.listEntries(week);
      }
    }
    return buildAgendaTaskFocus(
      snapshot: NextAgendaSnapshot(
        semester: semester,
        schoolEntriesByWeek: byWeek,
        schoolOverrides: [
          for (final row in AgendaEditService(repo).activeSchoolOverrides())
            AgendaEditService(repo).schoolBlock(row)
        ],
        hiddenSchoolKeys: {
          for (final row in AgendaEditService(repo).activeSchoolOverrides())
            if (row['source_key'] != null) row['source_key'] as String
        },
        tutoringBlocks:
            repo.getTutoringBlocks(start: rangeStart, end: rangeEnd),
        classes: repo.listClasses(),
        schedules: repo.listSchedules(),
        sessions: repo.listSessions(
          fromIso: rangeStart.toUtc().toIso8601String(),
          toIso: rangeEnd.toUtc().toIso8601String(),
        ),
        customTasks: repo.listCustomTasks(
          fromIso: rangeStart.toUtc().toIso8601String(),
          toIso: rangeEnd.toUtc().toIso8601String(),
        ),
      ),
      now: now,
    );
  }

  CustomTasksWeekSummary summarizeCustomTasks(WeekAgenda agenda) {
    final start = DateTime.tryParse(agenda.weekStart);
    final end = DateTime.tryParse(agenda.weekEnd);
    if (start == null || end == null) return CustomTasksWeekSummary.empty;
    final tasks = repo.listCustomTasks(
      fromIso: start.toUtc().toIso8601String(),
      toIso: end.toUtc().toIso8601String(),
    );
    var completedCount = 0;
    var plannedMinutes = 0;
    var completedMinutes = 0;
    for (final task in tasks) {
      if (task.status == CustomTaskStatus.skipped) continue;
      plannedMinutes += task.durationMinutes;
      if (task.status == CustomTaskStatus.done) {
        completedCount += 1;
        completedMinutes += task.durationMinutes;
      }
    }
    return CustomTasksWeekSummary(
      taskCount:
          tasks.where((item) => item.status != CustomTaskStatus.skipped).length,
      completedCount: completedCount,
      plannedMinutes: plannedMinutes,
      completedMinutes: completedMinutes,
    );
  }

  /// 今日自定义任务（本地日界，不含已跳过）。
  List<CustomTask> listTodayCustomTasks() {
    final start = parseDateOnly(clock.todayDateOnly());
    final end = start.add(const Duration(days: 1));
    return [
      for (final task in repo.listCustomTasks(
        fromIso: start.toUtc().toIso8601String(),
        toIso: end
            .subtract(const Duration(milliseconds: 1))
            .toUtc()
            .toIso8601String(),
      ))
        if (task.status != CustomTaskStatus.skipped) task,
    ];
  }
}
