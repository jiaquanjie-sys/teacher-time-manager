-- Public institution codes, independent trial and reward records, and the
-- institution-deletion switch. Deletion and automatic cleanup stay off.

ALTER TABLE salary_institutions ADD COLUMN public_code TEXT;
ALTER TABLE salary_institutions ADD COLUMN deletion_state TEXT NOT NULL DEFAULT '';

CREATE UNIQUE INDEX IF NOT EXISTS idx_salary_institutions_public_code
  ON salary_institutions(public_code)
  WHERE public_code IS NOT NULL AND public_code != '';

CREATE TABLE IF NOT EXISTS trial_lessons (
  id TEXT PRIMARY KEY,
  student_name TEXT NOT NULL,
  grade_level TEXT NOT NULL,
  scheduled_at TEXT NOT NULL,
  institution_id TEXT,
  session_id TEXT,
  notes TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS salary_rewards (
  id TEXT PRIMARY KEY,
  institution_id TEXT,
  student_name TEXT NOT NULL,
  amount REAL NOT NULL,
  hours REAL NOT NULL,
  source_session_id TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS institution_deletion_control (
  id INTEGER PRIMARY KEY CHECK (id = 1),
  enabled INTEGER NOT NULL DEFAULT 0,
  auto_clean_enabled INTEGER NOT NULL DEFAULT 0,
  auto_clean_not_before TEXT NOT NULL DEFAULT '2027-01-01T00:00:00+08:00'
);

INSERT OR IGNORE INTO institution_deletion_control(id) VALUES (1);

CREATE TABLE IF NOT EXISTS institution_deletion_jobs (
  institution_id TEXT PRIMARY KEY,
  state TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
