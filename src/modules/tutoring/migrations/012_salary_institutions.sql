-- M03：机构薪资体系（年级时薪、超课时奖励）

CREATE TABLE IF NOT EXISTS salary_institutions (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  teacher_name TEXT NOT NULL DEFAULT '',
  is_default INTEGER NOT NULL DEFAULT 0,
  overtime_bonus_enabled INTEGER NOT NULL DEFAULT 0,
  overtime_bonus_per_hour REAL NOT NULL DEFAULT 0,
  overtime_bonus_scope TEXT NOT NULL DEFAULT 'excess_only'
    CHECK (overtime_bonus_scope IN ('excess_only', 'all_hours')),
  monthly_hour_quota REAL,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS salary_institution_grade_rates (
  institution_id TEXT NOT NULL,
  grade_level TEXT NOT NULL,
  hourly_rate REAL NOT NULL,
  PRIMARY KEY (institution_id, grade_level),
  FOREIGN KEY (institution_id) REFERENCES salary_institutions(id) ON DELETE CASCADE
);

ALTER TABLE tutoring_classes ADD COLUMN institution_id TEXT
  REFERENCES salary_institutions(id);

-- 默认机构：承接原硬编码年级单价
INSERT OR IGNORE INTO salary_institutions (
  id, name, teacher_name, is_default,
  overtime_bonus_enabled, overtime_bonus_per_hour, overtime_bonus_scope,
  monthly_hour_quota, created_at, updated_at
) VALUES (
  'inst-default', '系统默认', '', 1,
  0, 0, 'excess_only',
  NULL, '0', '0'
);

INSERT OR IGNORE INTO salary_institution_grade_rates (institution_id, grade_level, hourly_rate) VALUES
  ('inst-default', 'junior_high', 80),
  ('inst-default', 'senior_1', 90),
  ('inst-default', 'senior_2', 95),
  ('inst-default', 'senior_3', 100);

UPDATE tutoring_classes
SET institution_id = 'inst-default'
WHERE institution_id IS NULL AND custom_hourly_rate IS NULL;
