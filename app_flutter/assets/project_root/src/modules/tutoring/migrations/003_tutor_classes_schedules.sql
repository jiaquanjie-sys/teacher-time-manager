CREATE TABLE IF NOT EXISTS tutoring_classes (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  subject TEXT NOT NULL DEFAULT '',
  student_count INTEGER NOT NULL DEFAULT 0,
  default_duration_minutes INTEGER NOT NULL DEFAULT 60,
  default_location TEXT NOT NULL DEFAULT '',
  is_active INTEGER NOT NULL DEFAULT 1,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS tutoring_schedules (
  id TEXT PRIMARY KEY,
  class_id TEXT NOT NULL REFERENCES tutoring_classes(id),
  day_of_week INTEGER NOT NULL,
  start_time TEXT NOT NULL,
  end_time TEXT NOT NULL,
  effective_from TEXT NOT NULL,
  effective_to TEXT,
  recurrence TEXT NOT NULL DEFAULT 'weekly',
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_tutoring_schedules_class_id
  ON tutoring_schedules (class_id);

CREATE INDEX IF NOT EXISTS idx_tutoring_schedules_class_day
  ON tutoring_schedules (class_id, day_of_week);
