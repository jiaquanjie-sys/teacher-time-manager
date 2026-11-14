CREATE TABLE IF NOT EXISTS custom_tasks (
  id TEXT PRIMARY KEY,
  type_label TEXT NOT NULL DEFAULT '',
  title TEXT NOT NULL,
  color TEXT NOT NULL DEFAULT '#22c55e',
  scheduled_at TEXT NOT NULL,
  duration_minutes INTEGER NOT NULL DEFAULT 60,
  status TEXT NOT NULL DEFAULT 'planned',
  notes TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_custom_tasks_scheduled_at
  ON custom_tasks (scheduled_at);
