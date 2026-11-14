-- 升年级执行快照：撤销时原样恢复，不按档位逻辑推算
CREATE TABLE IF NOT EXISTS institution_grade_promotion_effects (
  id TEXT PRIMARY KEY,
  promotion_id TEXT NOT NULL,
  class_id TEXT NOT NULL,
  previous_grade_level TEXT NOT NULL,
  new_grade_level TEXT NOT NULL,
  previous_history_id TEXT,
  promotion_history_id TEXT NOT NULL,
  created_at TEXT NOT NULL,
  UNIQUE (promotion_id, class_id)
);

CREATE INDEX IF NOT EXISTS idx_promotion_effects_promotion
  ON institution_grade_promotion_effects (promotion_id);
