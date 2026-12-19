-- 已升级到 065 的库也要执行：修正学生机构缓存去重，并准备旧机构退出所需的本机表。
-- 064/065 仍保留，保证老库能按原顺序升级。本迁移不改历史金额，也不自动转换真实账目。

DROP TRIGGER IF EXISTS payroll_class_au;
CREATE TRIGGER payroll_class_au AFTER UPDATE ON tutoring_classes
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(
    kind, entity_id, institution_id, student_id,
    before_institution_id, after_institution_id, before_student_id, after_student_id, created_at
  ) VALUES (
    'student', NEW.id, NEW.institution_id, NEW.id,
    OLD.institution_id, NEW.institution_id, OLD.id, NEW.id,
    strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
  );
  DELETE FROM salary_payroll_student_institutions WHERE student_id = NEW.id;
  INSERT INTO salary_payroll_student_institutions(student_id, institution_id)
  SELECT DISTINCT NEW.id, institution_id
  FROM (
    SELECT NEW.institution_id AS institution_id
    WHERE NEW.institution_id IS NOT NULL AND NEW.institution_id != ''
    UNION
    SELECT COALESCE(NULLIF(s.institution_id, ''), NEW.institution_id)
    FROM tutoring_sessions s
    WHERE s.class_id = NEW.id
      AND COALESCE(NULLIF(s.institution_id, ''), NEW.institution_id) IS NOT NULL
      AND COALESCE(NULLIF(s.institution_id, ''), NEW.institution_id) != ''
  );
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1, graph_key = NULL,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

ALTER TABLE salary_records ADD COLUMN legacy_frozen INTEGER NOT NULL DEFAULT 0;

CREATE TABLE IF NOT EXISTS legacy_institution_exit_jobs (
  id TEXT PRIMARY KEY,
  source_institution_id TEXT NOT NULL,
  target_institution_id TEXT,
  state TEXT NOT NULL,
  mapping_json TEXT NOT NULL DEFAULT '{}',
  preview_json TEXT NOT NULL DEFAULT '{}',
  backup_path TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS legacy_institution_exit_items (
  job_id TEXT NOT NULL,
  kind TEXT NOT NULL,
  source_id TEXT NOT NULL,
  amount REAL,
  settled INTEGER,
  payload_json TEXT NOT NULL DEFAULT '{}',
  PRIMARY KEY (job_id, kind, source_id)
);
