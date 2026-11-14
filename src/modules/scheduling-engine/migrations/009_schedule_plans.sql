CREATE TABLE IF NOT EXISTS schedule_plans (
  id TEXT PRIMARY KEY,
  scope TEXT NOT NULL,
  start_date TEXT NOT NULL,
  end_date TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'draft',
  blocks_json TEXT NOT NULL DEFAULT '[]',
  unscheduled_json TEXT NOT NULL DEFAULT '[]',
  options_json TEXT NOT NULL DEFAULT '{}',
  generated_at TEXT NOT NULL,
  applied_at TEXT,
  version INTEGER NOT NULL DEFAULT 1
);

CREATE INDEX IF NOT EXISTS idx_schedule_plans_status
  ON schedule_plans (status);

CREATE INDEX IF NOT EXISTS idx_schedule_plans_date_range
  ON schedule_plans (start_date, end_date);
