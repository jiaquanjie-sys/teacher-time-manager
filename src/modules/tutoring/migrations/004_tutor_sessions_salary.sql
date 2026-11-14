CREATE TABLE IF NOT EXISTS tutoring_sessions (
  id TEXT PRIMARY KEY,
  class_id TEXT NOT NULL REFERENCES tutoring_classes(id),
  scheduled_at TEXT NOT NULL,
  actual_start TEXT,
  actual_end TEXT,
  status TEXT NOT NULL DEFAULT 'scheduled',
  duration_minutes INTEGER,
  notes TEXT NOT NULL DEFAULT '',
  linked_schedule_id TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS salary_rules (
  id TEXT PRIMARY KEY,
  class_id TEXT NOT NULL DEFAULT '',
  type TEXT NOT NULL,
  unit_price REAL NOT NULL DEFAULT 0,
  tiers_json TEXT NOT NULL DEFAULT '[]',
  monthly_fixed REAL NOT NULL DEFAULT 0,
  monthly_session_threshold INTEGER NOT NULL DEFAULT 0,
  currency TEXT NOT NULL DEFAULT 'CNY',
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS salary_records (
  id TEXT PRIMARY KEY,
  session_id TEXT NOT NULL UNIQUE REFERENCES tutoring_sessions(id),
  calculated_amount REAL NOT NULL,
  adjusted_amount REAL,
  adjustment_reason TEXT,
  is_settled INTEGER NOT NULL DEFAULT 0,
  settled_at TEXT,
  created_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_tutoring_sessions_class_id
  ON tutoring_sessions (class_id);

CREATE INDEX IF NOT EXISTS idx_tutoring_sessions_scheduled_at
  ON tutoring_sessions (scheduled_at);

CREATE INDEX IF NOT EXISTS idx_salary_rules_class_id
  ON salary_rules (class_id);

CREATE INDEX IF NOT EXISTS idx_salary_records_session_id
  ON salary_records (session_id);
