-- 机构升年级计划：每年一条，记录日期与是否执行
CREATE TABLE IF NOT EXISTS institution_grade_promotions (
  id TEXT PRIMARY KEY,
  institution_id TEXT NOT NULL REFERENCES salary_institutions(id) ON DELETE CASCADE,
  academic_year INTEGER NOT NULL,
  promotion_date TEXT NOT NULL,
  enabled INTEGER NOT NULL DEFAULT 1,
  applied_at TEXT,
  affected_class_count INTEGER NOT NULL DEFAULT 0,
  notes TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  UNIQUE (institution_id, academic_year)
);

-- 班级年级历史：升年级后用于按 session 日期回溯计价档位
CREATE TABLE IF NOT EXISTS tutoring_class_grade_history (
  id TEXT PRIMARY KEY,
  class_id TEXT NOT NULL REFERENCES tutoring_classes(id) ON DELETE CASCADE,
  grade_level TEXT NOT NULL,
  effective_from TEXT NOT NULL,
  effective_to TEXT,
  source TEXT NOT NULL DEFAULT 'manual',
  created_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_class_grade_history_class
  ON tutoring_class_grade_history (class_id, effective_from);
