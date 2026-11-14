-- 升年级：撤销标记、学生勾选范围
ALTER TABLE institution_grade_promotions ADD COLUMN revoked_at TEXT;

CREATE TABLE IF NOT EXISTS institution_grade_promotion_targets (
  promotion_id TEXT NOT NULL,
  class_id TEXT NOT NULL,
  PRIMARY KEY (promotion_id, class_id)
);
