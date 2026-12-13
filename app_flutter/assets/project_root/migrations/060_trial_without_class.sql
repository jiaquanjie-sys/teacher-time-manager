-- ttm-rebuild-table
-- 试听可以不挂班级。class_id 改为可空；空值表示这条记录本身就是试听，不存在隐藏班级。
-- 重建表会删掉挂在 tutoring_sessions 上的触发器，这里按 058 重新建回可见性触发器。

CREATE TABLE tutoring_sessions_next (
  id TEXT PRIMARY KEY,
  class_id TEXT REFERENCES tutoring_classes(id),
  scheduled_at TEXT NOT NULL,
  actual_start TEXT,
  actual_end TEXT,
  status TEXT NOT NULL,
  duration_minutes INTEGER,
  notes TEXT NOT NULL DEFAULT '',
  linked_schedule_id TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  lesson_type TEXT NOT NULL DEFAULT 'regular',
  occurrence_key TEXT,
  completion_snapshot TEXT,
  trial_kind TEXT,
  institution_id TEXT,
  pricing_order_key TEXT,
  occurrence_timezone TEXT,
  occurrence_local_date TEXT,
  occurrence_local_time TEXT
);

INSERT INTO tutoring_sessions_next (
  id, class_id, scheduled_at, actual_start, actual_end, status, duration_minutes,
  notes, linked_schedule_id, created_at, updated_at, lesson_type, occurrence_key,
  completion_snapshot, trial_kind, institution_id, pricing_order_key,
  occurrence_timezone, occurrence_local_date, occurrence_local_time)
SELECT
  id, class_id, scheduled_at, actual_start, actual_end, status, duration_minutes,
  notes, linked_schedule_id, created_at, updated_at, lesson_type, occurrence_key,
  completion_snapshot, trial_kind, institution_id, pricing_order_key,
  occurrence_timezone, occurrence_local_date, occurrence_local_time
FROM tutoring_sessions;

DROP TRIGGER IF EXISTS visible_institution_insert;
DROP TRIGGER IF EXISTS visible_institution_update;
DROP TRIGGER IF EXISTS visible_institution_session_insert;
DROP TRIGGER IF EXISTS visible_institution_session_update;
DROP TABLE tutoring_sessions;
ALTER TABLE tutoring_sessions_next RENAME TO tutoring_sessions;

CREATE INDEX IF NOT EXISTS idx_tutoring_sessions_class_id
  ON tutoring_sessions (class_id);
CREATE INDEX IF NOT EXISTS idx_tutoring_sessions_scheduled_at
  ON tutoring_sessions (scheduled_at);
CREATE INDEX IF NOT EXISTS idx_tutoring_sessions_occurrence_key
  ON tutoring_sessions (occurrence_key);
CREATE UNIQUE INDEX IF NOT EXISTS idx_tutoring_sessions_occurrence_completed
  ON tutoring_sessions (occurrence_key)
  WHERE status = 'completed' AND occurrence_key IS NOT NULL AND occurrence_key != '';
CREATE INDEX IF NOT EXISTS idx_tutoring_sessions_institution_date
  ON tutoring_sessions(institution_id, occurrence_local_date);
CREATE UNIQUE INDEX IF NOT EXISTS idx_tutoring_sessions_pricing_order
  ON tutoring_sessions(pricing_order_key) WHERE pricing_order_key IS NOT NULL;

CREATE TRIGGER visible_institution_session_insert
AFTER INSERT ON tutoring_sessions
WHEN NEW.institution_id IS NOT NULL
 AND EXISTS (
   SELECT 1 FROM salary_institutions i
   WHERE i.id = NEW.institution_id AND i.user_visible = 0 AND i.calc_mode = 'rules'
 )
BEGIN
  UPDATE salary_institutions SET user_visible = 1
  WHERE id = NEW.institution_id AND user_visible = 0 AND calc_mode = 'rules';
END;

CREATE TRIGGER visible_institution_session_update
AFTER UPDATE OF institution_id ON tutoring_sessions
WHEN NEW.institution_id IS NOT NULL
 AND EXISTS (
   SELECT 1 FROM salary_institutions i
   WHERE i.id = NEW.institution_id AND i.user_visible = 0 AND i.calc_mode = 'rules'
 )
BEGIN
  UPDATE salary_institutions SET user_visible = 1
  WHERE id = NEW.institution_id AND user_visible = 0 AND calc_mode = 'rules';
END;

CREATE TRIGGER visible_institution_insert
AFTER INSERT ON salary_institutions
WHEN NEW.user_visible = 0 AND NEW.calc_mode = 'rules' AND (
  EXISTS (SELECT 1 FROM tutoring_classes c WHERE c.institution_id = NEW.id)
  OR EXISTS (SELECT 1 FROM tutoring_sessions s WHERE s.institution_id = NEW.id)
  OR EXISTS (SELECT 1 FROM institution_staff_reviews r WHERE r.institution_id = NEW.id))
BEGIN
  UPDATE salary_institutions SET user_visible = 1 WHERE id = NEW.id AND calc_mode = 'rules';
END;

CREATE TRIGGER visible_institution_update
AFTER UPDATE OF user_visible ON salary_institutions
WHEN NEW.user_visible = 0 AND NEW.calc_mode = 'rules' AND EXISTS (
  SELECT 1 FROM tutoring_classes c
  WHERE c.is_active = 1 AND c.institution_id = NEW.id
)
BEGIN
  UPDATE salary_institutions SET user_visible = 1 WHERE id = NEW.id AND calc_mode = 'rules';
END;
