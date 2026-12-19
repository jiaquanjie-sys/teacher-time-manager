import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/services/week_agenda_aggregator.dart';

enum HomeVisibleView { week, month }

/// 一次展示刷新的身份。旧结果必须与这些字段全部一致才可以应用到界面。
class HomeRefreshRequest {
  const HomeRefreshRequest({
    required this.workspaceId,
    required this.dataVersion,
    required this.view,
    required this.serial,
    required this.rangeKey,
  });

  final String workspaceId;
  final int dataVersion;
  final HomeVisibleView view;
  final int serial;
  final String rangeKey;

  bool matches(HomeRefreshRequest other) =>
      workspaceId == other.workspaceId &&
      dataVersion == other.dataVersion &&
      view == other.view &&
      serial == other.serial &&
      rangeKey == other.rangeKey;
}

class HomeRefreshPlan {
  const HomeRefreshPlan({
    required this.buildWeek,
    required this.buildMonth,
    required this.refreshFocus,
    required this.refreshHolidays,
    required this.refreshPrep,
    required this.refreshSidebar,
  });

  final bool buildWeek;
  final bool buildMonth;
  final bool refreshFocus;
  final bool refreshHolidays;
  final bool refreshPrep;
  final bool refreshSidebar;
}

/// 初次加载和操作后刷新都只构建当前可见的周或月。
/// 侧栏、假日、备课标记只在对应依赖变化时刷新。
HomeRefreshPlan planHomeRefresh({
  required bool initial,
  required HomeVisibleView visible,
  bool sessionsChanged = false,
  bool tasksChanged = false,
  bool holidaysChanged = false,
  bool prepChanged = false,
  bool prefsChanged = false,
  bool rangeChanged = false,
}) {
  return HomeRefreshPlan(
    buildWeek: visible == HomeVisibleView.week,
    buildMonth: visible == HomeVisibleView.month,
    refreshFocus: initial || sessionsChanged || tasksChanged || rangeChanged,
    refreshHolidays: initial || holidaysChanged || rangeChanged,
    refreshPrep: initial || prepChanged,
    refreshSidebar: initial || sessionsChanged || tasksChanged || prefsChanged,
  );
}

/// 同一次展示刷新共用的基础数据。待上课预估不放在这里，周和月不能混用最终金额。
class HomeRefreshSnapshot {
  HomeRefreshSnapshot({
    required this.dataVersion,
    required this.classes,
    required this.schedules,
    required this.allSessions,
    required this.institutions,
    required this.salaryRecords,
    required this.trialLessons,
  });

  final int dataVersion;
  final List<TutoringClass> classes;
  final List<TutoringSchedule> schedules;
  final List<TutoringSession> allSessions;
  final List<SalaryInstitution> institutions;
  final List<SalaryRecord> salaryRecords;
  final List<TrialLessonDetail> trialLessons;

  static HomeRefreshSnapshot capture(
    AgendaRepository repo, {
    bool computeSalary = true,
    String? fromIso,
    String? toIso,
  }) {
    return HomeRefreshSnapshot(
      dataVersion: _homeDataVersion(repo),
      classes: repo.listClasses(),
      schedules: repo.listSchedules(),
      allSessions: listSessionsForHome(repo, fromIso: fromIso, toIso: toIso),
      institutions: repo.listSalaryInstitutions(),
      salaryRecords: RulesFramework.withRulesRecords(
        repo.db,
        repo.listSalaryRecords(),
        compute: computeSalary,
      ),
      trialLessons: _trialLessons(repo),
    );
  }
}

int _homeDataVersion(AgendaRepository repo) {
  try {
    final rows = repo.db.select('SELECT change_seq FROM salary_payroll_state WHERE id = 1');
    if (rows.isNotEmpty) return rows.first['change_seq'] as int? ?? 0;
  } catch (_) {}
  return repo.db.select('SELECT total_changes() AS n').first['n'] as int;
}

List<TutoringSession> listSessionsForHome(
  AgendaRepository repo, {
  String? fromIso,
  String? toIso,
}) {
  if (fromIso == null || toIso == null) {
    return repo.listSessions();
  }
  final ranged = repo.listSessionsForAgendaRange(
    fromIso: fromIso,
    toIso: toIso,
    scheduleIds: [for (final schedule in repo.listSchedules()) schedule.id],
  );
  final classIds = {for (final session in ranged) session.classId};
  if (classIds.isEmpty) return ranged;
  final rulesInstitutions = {
    for (final institution in repo.listSalaryInstitutions())
      if (institution.calcMode == 'rules') institution.id,
  };
  final classInstitution = {
    for (final item in repo.listClasses()) item.id: item.institutionId,
  };
  final history = <TutoringSession>[];
  for (final classId in classIds) {
    final institutionId = classInstitution[classId];
    if (institutionId != null && rulesInstitutions.contains(institutionId)) {
      continue;
    }
    history.addAll(repo.listSessions(classId: classId));
  }
  final byId = <String, TutoringSession>{
    for (final session in history) session.id: session,
    for (final session in ranged) session.id: session,
  };
  return byId.values.toList();
}

List<TutoringSession> sessionsInRange(
  List<TutoringSession> sessions,
  String fromIso,
  String toIso,
) {
  final matched = [
    for (final session in sessions)
      if (_within(session, fromIso, toIso)) session,
  ];
  matched.sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
  return matched;
}

bool _within(TutoringSession session, String fromIso, String toIso) {
  final at = session.actualStart ?? session.scheduledAt;
  return at.compareTo(fromIso) >= 0 && at.compareTo(toIso) <= 0;
}

List<TrialLessonDetail> _trialLessons(AgendaRepository repo) {
  final exists = repo.db.select(
    "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'trial_lessons'",
  );
  if (exists.isEmpty) return const [];
  return [
    for (final row in repo.db.select(
      'SELECT session_id, institution_id, grade_level FROM trial_lessons',
    ))
      if ((row['session_id'] as String?)?.isNotEmpty == true)
        TrialLessonDetail(
          sessionId: row['session_id'] as String,
          institutionId: row['institution_id'] as String?,
          gradeLevel: (row['grade_level'] as String?) ?? '',
        ),
  ];
}
