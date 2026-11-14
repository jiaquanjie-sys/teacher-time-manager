-- 学生移动记录（D56）：学生换机构写入只能追加的事件，含逐课改动，供历史查看与回退精确撤销。只新增表。
-- 不对学生、机构、课次声明外键（与迁移 050 的历史表相同）；只能追加，salary_write_guard.maintenance=1 时放行
-- （数据包导入、资料清理、逐条同步应用服务器记录）。
CREATE TABLE IF NOT EXISTS student_institution_events (
  id TEXT PRIMARY KEY,
  operation_id TEXT NOT NULL,
  kind TEXT NOT NULL DEFAULT 'move' CHECK(kind IN ('move', 'reverse')),
  reverses_event_id TEXT REFERENCES student_institution_events(id),
  student_id TEXT NOT NULL,
  from_institution_id TEXT,
  to_institution_id TEXT NOT NULL,
  from_grade_level TEXT NOT NULL,
  to_grade_level TEXT NOT NULL,
  effective_from TEXT NOT NULL,
  effective_timezone TEXT NOT NULL DEFAULT 'Asia/Shanghai',
  mode TEXT NOT NULL CHECK(mode IN ('framework', 'legacy')),
  session_changes TEXT NOT NULL DEFAULT '[]',
  kept_session_ids TEXT NOT NULL DEFAULT '[]',
  include_settled INTEGER NOT NULL DEFAULT 0 CHECK(include_settled IN (0, 1)),
  reason TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL,
  CHECK((kind = 'reverse') = (reverses_event_id IS NOT NULL))
);
CREATE INDEX IF NOT EXISTS idx_student_institution_events_student ON student_institution_events(student_id, effective_from);
CREATE INDEX IF NOT EXISTS idx_student_institution_events_operation ON student_institution_events(operation_id);
CREATE UNIQUE INDEX IF NOT EXISTS idx_student_institution_events_reverses ON student_institution_events(reverses_event_id) WHERE reverses_event_id IS NOT NULL;

CREATE TRIGGER IF NOT EXISTS guard_student_institution_events_update
BEFORE UPDATE ON student_institution_events
WHEN COALESCE((SELECT maintenance FROM salary_write_guard WHERE id = 1), 0) = 0
  AND json_array(OLD.id, OLD.operation_id, OLD.kind, OLD.reverses_event_id, OLD.student_id, OLD.from_institution_id,
    OLD.to_institution_id, OLD.from_grade_level, OLD.to_grade_level, OLD.effective_from, OLD.effective_timezone, OLD.mode,
    OLD.session_changes, OLD.kept_session_ids, OLD.include_settled, OLD.reason, OLD.created_at)
   IS NOT json_array(NEW.id, NEW.operation_id, NEW.kind, NEW.reverses_event_id, NEW.student_id, NEW.from_institution_id,
    NEW.to_institution_id, NEW.from_grade_level, NEW.to_grade_level, NEW.effective_from, NEW.effective_timezone, NEW.mode,
    NEW.session_changes, NEW.kept_session_ids, NEW.include_settled, NEW.reason, NEW.created_at)
BEGIN
  SELECT RAISE(ABORT, '学生移动记录只能追加，不能修改');
END;
CREATE TRIGGER IF NOT EXISTS guard_student_institution_events_delete
BEFORE DELETE ON student_institution_events
WHEN COALESCE((SELECT maintenance FROM salary_write_guard WHERE id = 1), 0) = 0
BEGIN
  SELECT RAISE(ABORT, '学生移动记录只能追加，不能删除');
END;
