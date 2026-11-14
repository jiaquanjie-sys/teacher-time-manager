import 'package:sqlite3/sqlite3.dart';

import 'package:teacher_time_manager/data/db/sqlite_row.dart';
import 'package:teacher_time_manager/domain/models/study_fitness.dart';

class StatsSourceRepository {
  StatsSourceRepository(this.db);

  final Database db;

  List<StudyProject> listStudyProjects() {
    if (!_hasTable('study_projects')) return const [];
    final rows = db.select(
      'SELECT id, title, category, deadline, status FROM study_projects',
    );
    return [
      for (final row in rows)
        StudyProject(
          id: row.str('id'),
          title: row.str('title'),
          category: row.strOrNull('category') ?? 'other',
          deadline: row.strOrNull('deadline'),
          status: row.strOrNull('status') ?? 'active',
        ),
    ];
  }

  List<StudySession> listStudySessions({String? fromIso, String? toIso}) {
    if (!_hasTable('study_sessions')) return const [];
    final sql = StringBuffer(
      'SELECT id, project_id, scheduled_start, scheduled_end, duration_minutes, status '
      'FROM study_sessions WHERE 1=1',
    );
    final binds = <Object?>[];
    if (fromIso != null) {
      sql.write(
        ' AND (COALESCE(actual_start, scheduled_start, created_at) >= ?)',
      );
      binds.add(fromIso);
    }
    if (toIso != null) {
      sql.write(
        ' AND (COALESCE(actual_start, scheduled_start, created_at) < ?)',
      );
      binds.add(toIso);
    }
    final rows = db.select(sql.toString(), binds);
    return [
      for (final row in rows)
        StudySession(
          id: row.str('id'),
          projectId: row.str('project_id'),
          scheduledStart: row.strOrNull('scheduled_start'),
          scheduledEnd: row.strOrNull('scheduled_end'),
          durationMinutes: row.intOrNull('duration_minutes'),
          status: row.strOrNull('status') ?? 'planned',
        ),
    ];
  }

  List<FitnessGoal> listFitnessGoals() {
    if (!_hasTable('fitness_goals')) return const [];
    final rows = db.select(
      'SELECT id, activity_type, target_sessions_per_week, '
      'target_minutes_per_session, is_active FROM fitness_goals',
    );
    return [
      for (final row in rows)
        FitnessGoal(
          id: row.str('id'),
          activityType: row.str('activity_type'),
          targetSessionsPerWeek: row.integer('target_sessions_per_week', 3),
          targetMinutesPerSession: row.integer('target_minutes_per_session', 45),
          isActive: row.flag('is_active'),
        ),
    ];
  }

  List<FitnessPlan> listFitnessPlans() {
    if (!_hasTable('fitness_plans')) return const [];
    final rows = db.select(
      'SELECT id, goal_id, scheduled_at, duration_minutes, status FROM fitness_plans',
    );
    return [
      for (final row in rows)
        FitnessPlan(
          id: row.str('id'),
          goalId: row.str('goal_id'),
          scheduledAt: row.str('scheduled_at'),
          durationMinutes: row.integer('duration_minutes'),
          status: row.strOrNull('status') ?? 'planned',
        ),
    ];
  }

  List<FitnessLog> listFitnessLogs({String? fromIso, String? toIso}) {
    if (!_hasTable('fitness_logs')) return const [];
    final sql = StringBuffer(
      'SELECT id, plan_id, started_at, duration_minutes FROM fitness_logs WHERE 1=1',
    );
    final binds = <Object?>[];
    if (fromIso != null) {
      sql.write(' AND started_at >= ?');
      binds.add(fromIso);
    }
    if (toIso != null) {
      sql.write(' AND started_at < ?');
      binds.add(toIso);
    }
    final rows = db.select(sql.toString(), binds);
    return [
      for (final row in rows)
        FitnessLog(
          id: row.str('id'),
          planId: row.strOrNull('plan_id'),
          startedAt: row.str('started_at'),
          durationMinutes: row.integer('duration_minutes'),
        ),
    ];
  }

  bool _hasTable(String name) {
    final rows = db.select(
      "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
      [name],
    );
    return rows.isNotEmpty;
  }
}
