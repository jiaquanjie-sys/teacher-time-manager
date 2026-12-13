-- 手动指定金额与机构删除锁定。删除开关仍默认关闭，本迁移不开启它。

ALTER TABLE salary_records ADD COLUMN amount_source TEXT NOT NULL DEFAULT '';

ALTER TABLE institution_deletion_jobs ADD COLUMN locked_at TEXT;

CREATE TABLE IF NOT EXISTS institution_deletion_frozen (
  institution_id TEXT NOT NULL,
  occurrence_key TEXT NOT NULL,
  PRIMARY KEY (institution_id, occurrence_key)
);
