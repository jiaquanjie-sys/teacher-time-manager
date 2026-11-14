CREATE TABLE IF NOT EXISTS fitness_goals (
  id TEXT PRIMARY KEY,
  activity_type TEXT NOT NULL,
  target_sessions_per_week INTEGER NOT NULL DEFAULT 3,
  target_minutes_per_session INTEGER NOT NULL DEFAULT 45,
  preferred_days TEXT NOT NULL DEFAULT '1,2,3,4,5',
  preferred_time_start TEXT NOT NULL DEFAULT '06:30',
  preferred_time_end TEXT NOT NULL DEFAULT '08:00',
  scheduling_mode TEXT NOT NULL DEFAULT 'flexible',
  is_active INTEGER NOT NULL DEFAULT 1,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS fitness_plans (
  id TEXT PRIMARY KEY,
  goal_id TEXT NOT NULL REFERENCES fitness_goals(id),
  scheduled_at TEXT NOT NULL,
  duration_minutes INTEGER NOT NULL,
  source TEXT NOT NULL DEFAULT 'manual',
  is_locked INTEGER NOT NULL DEFAULT 0,
  status TEXT NOT NULL DEFAULT 'planned',
  notes TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_fitness_plans_goal_id
  ON fitness_plans (goal_id);

CREATE INDEX IF NOT EXISTS idx_fitness_plans_scheduled_at
  ON fitness_plans (scheduled_at);

CREATE TABLE IF NOT EXISTS fitness_logs (
  id TEXT PRIMARY KEY,
  plan_id TEXT,
  activity_type TEXT NOT NULL,
  started_at TEXT NOT NULL,
  ended_at TEXT NOT NULL,
  duration_minutes INTEGER NOT NULL,
  intensity TEXT NOT NULL DEFAULT 'medium',
  notes TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_fitness_logs_plan_id
  ON fitness_logs (plan_id);
