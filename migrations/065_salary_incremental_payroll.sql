-- 本机增量核算：变更日志、关联缓存。不参与云同步。

ALTER TABLE salary_payroll_state ADD COLUMN change_seq INTEGER NOT NULL DEFAULT 0;
ALTER TABLE salary_payroll_state ADD COLUMN applied_seq INTEGER NOT NULL DEFAULT 0;
ALTER TABLE salary_payroll_state ADD COLUMN applying INTEGER NOT NULL DEFAULT 0;
ALTER TABLE salary_payroll_state ADD COLUMN graph_key TEXT;
ALTER TABLE salary_payroll_state ADD COLUMN cache_format INTEGER NOT NULL DEFAULT 1;

CREATE TABLE IF NOT EXISTS salary_payroll_changes (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  kind TEXT NOT NULL,
  entity_id TEXT,
  institution_id TEXT,
  student_id TEXT,
  before_institution_id TEXT,
  after_institution_id TEXT,
  before_student_id TEXT,
  after_student_id TEXT,
  before_status TEXT,
  after_status TEXT,
  occurred_at TEXT,
  created_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_salary_payroll_changes_kind
  ON salary_payroll_changes(kind, institution_id, student_id);

CREATE TABLE IF NOT EXISTS salary_payroll_student_institutions (
  student_id TEXT NOT NULL,
  institution_id TEXT NOT NULL,
  PRIMARY KEY (student_id, institution_id)
);

CREATE TABLE IF NOT EXISTS salary_payroll_conversions (
  trial_session_id TEXT PRIMARY KEY,
  from_institution_id TEXT,
  to_class_id TEXT,
  to_institution_id TEXT
);

INSERT OR IGNORE INTO salary_payroll_student_institutions(student_id, institution_id)
SELECT id, institution_id FROM tutoring_classes
WHERE institution_id IS NOT NULL AND institution_id != '';

INSERT OR IGNORE INTO salary_payroll_student_institutions(student_id, institution_id)
SELECT s.class_id, COALESCE(NULLIF(s.institution_id, ''), c.institution_id)
FROM tutoring_sessions s
LEFT JOIN tutoring_classes c ON c.id = s.class_id
WHERE s.class_id IS NOT NULL
  AND COALESCE(NULLIF(s.institution_id, ''), c.institution_id) IS NOT NULL
  AND COALESCE(NULLIF(s.institution_id, ''), c.institution_id) != '';

INSERT OR REPLACE INTO salary_payroll_conversions(
  trial_session_id, from_institution_id, to_class_id, to_institution_id
)
SELECT
  s.id,
  COALESCE(NULLIF(s.institution_id, ''), c.institution_id),
  json_extract(s.completion_snapshot, '$.conversion.toClassId'),
  (
    SELECT institution_id FROM tutoring_classes
    WHERE id = json_extract(s.completion_snapshot, '$.conversion.toClassId')
  )
FROM tutoring_sessions s
LEFT JOIN tutoring_classes c ON c.id = s.class_id
WHERE s.completion_snapshot IS NOT NULL
  AND json_valid(s.completion_snapshot)
  AND json_extract(s.completion_snapshot, '$.conversion.toClassId') IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_tutoring_sessions_class_status
  ON tutoring_sessions(class_id, status);
CREATE INDEX IF NOT EXISTS idx_tutoring_sessions_institution_status
  ON tutoring_sessions(institution_id, status);
CREATE INDEX IF NOT EXISTS idx_tutoring_sessions_linked_schedule
  ON tutoring_sessions(linked_schedule_id);
CREATE INDEX IF NOT EXISTS idx_tutoring_sessions_actual_start
  ON tutoring_sessions(actual_start);

DROP TRIGGER IF EXISTS payroll_session_ai;
DROP TRIGGER IF EXISTS payroll_session_au;
DROP TRIGGER IF EXISTS payroll_session_ad;
DROP TRIGGER IF EXISTS payroll_class_ai;
DROP TRIGGER IF EXISTS payroll_class_au;
DROP TRIGGER IF EXISTS payroll_class_ad;
DROP TRIGGER IF EXISTS payroll_institution_ai;
DROP TRIGGER IF EXISTS payroll_institution_au;
DROP TRIGGER IF EXISTS payroll_institution_ad;
DROP TRIGGER IF EXISTS payroll_revision_ai;
DROP TRIGGER IF EXISTS payroll_revision_au;
DROP TRIGGER IF EXISTS payroll_revision_ad;
DROP TRIGGER IF EXISTS payroll_event_ai;
DROP TRIGGER IF EXISTS payroll_event_au;
DROP TRIGGER IF EXISTS payroll_event_ad;
DROP TRIGGER IF EXISTS payroll_group_rev_ai;
DROP TRIGGER IF EXISTS payroll_group_rev_au;
DROP TRIGGER IF EXISTS payroll_group_rev_ad;
DROP TRIGGER IF EXISTS payroll_group_event_ai;
DROP TRIGGER IF EXISTS payroll_group_event_au;
DROP TRIGGER IF EXISTS payroll_group_event_ad;
DROP TRIGGER IF EXISTS payroll_membership_ai;
DROP TRIGGER IF EXISTS payroll_membership_au;
DROP TRIGGER IF EXISTS payroll_membership_ad;
DROP TRIGGER IF EXISTS payroll_field_ai;
DROP TRIGGER IF EXISTS payroll_field_au;
DROP TRIGGER IF EXISTS payroll_field_ad;
DROP TRIGGER IF EXISTS payroll_pref_au;
DROP TRIGGER IF EXISTS payroll_obligation_ai;
DROP TRIGGER IF EXISTS payroll_obligation_au;
DROP TRIGGER IF EXISTS payroll_obligation_ad;
DROP TRIGGER IF EXISTS payroll_package_ai;
DROP TRIGGER IF EXISTS payroll_package_au;
DROP TRIGGER IF EXISTS payroll_package_ad;
DROP TRIGGER IF EXISTS payroll_grade_ai;
DROP TRIGGER IF EXISTS payroll_grade_au;
DROP TRIGGER IF EXISTS payroll_grade_ad;

CREATE TRIGGER payroll_session_ai AFTER INSERT ON tutoring_sessions
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(
    kind, entity_id, institution_id, student_id,
    after_institution_id, after_student_id, after_status, occurred_at, created_at
  ) VALUES (
    'session', NEW.id,
    COALESCE(NULLIF(NEW.institution_id, ''), (SELECT institution_id FROM tutoring_classes WHERE id = NEW.class_id)),
    NEW.class_id,
    COALESCE(NULLIF(NEW.institution_id, ''), (SELECT institution_id FROM tutoring_classes WHERE id = NEW.class_id)),
    NEW.class_id, NEW.status,
    COALESCE(NEW.actual_start, NEW.scheduled_at),
    strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
  );
  INSERT INTO salary_payroll_student_institutions(student_id, institution_id)
  SELECT NEW.class_id, COALESCE(NULLIF(NEW.institution_id, ''), (SELECT institution_id FROM tutoring_classes WHERE id = NEW.class_id))
  WHERE NEW.class_id IS NOT NULL
    AND COALESCE(NULLIF(NEW.institution_id, ''), (SELECT institution_id FROM tutoring_classes WHERE id = NEW.class_id)) IS NOT NULL
    AND NOT EXISTS (
      SELECT 1 FROM salary_payroll_student_institutions
      WHERE student_id = NEW.class_id
        AND institution_id = COALESCE(NULLIF(NEW.institution_id, ''), (SELECT institution_id FROM tutoring_classes WHERE id = NEW.class_id))
    );
  INSERT OR REPLACE INTO salary_payroll_conversions(
    trial_session_id, from_institution_id, to_class_id, to_institution_id
  )
  SELECT NEW.id,
    COALESCE(NULLIF(NEW.institution_id, ''), (SELECT institution_id FROM tutoring_classes WHERE id = NEW.class_id)),
    json_extract(NEW.completion_snapshot, '$.conversion.toClassId'),
    (SELECT institution_id FROM tutoring_classes WHERE id = json_extract(NEW.completion_snapshot, '$.conversion.toClassId'))
  WHERE json_valid(NEW.completion_snapshot)
    AND json_extract(NEW.completion_snapshot, '$.conversion.toClassId') IS NOT NULL;
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

CREATE TRIGGER payroll_session_au AFTER UPDATE ON tutoring_sessions
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(
    kind, entity_id, institution_id, student_id,
    before_institution_id, after_institution_id,
    before_student_id, after_student_id,
    before_status, after_status, occurred_at, created_at
  ) VALUES (
    'session', NEW.id,
    COALESCE(NULLIF(NEW.institution_id, ''), (SELECT institution_id FROM tutoring_classes WHERE id = NEW.class_id)),
    NEW.class_id,
    COALESCE(NULLIF(OLD.institution_id, ''), (SELECT institution_id FROM tutoring_classes WHERE id = OLD.class_id)),
    COALESCE(NULLIF(NEW.institution_id, ''), (SELECT institution_id FROM tutoring_classes WHERE id = NEW.class_id)),
    OLD.class_id, NEW.class_id, OLD.status, NEW.status,
    COALESCE(NEW.actual_start, NEW.scheduled_at, OLD.actual_start, OLD.scheduled_at),
    strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
  );
  INSERT INTO salary_payroll_student_institutions(student_id, institution_id)
  SELECT NEW.class_id, COALESCE(NULLIF(NEW.institution_id, ''), (SELECT institution_id FROM tutoring_classes WHERE id = NEW.class_id))
  WHERE NEW.class_id IS NOT NULL
    AND COALESCE(NULLIF(NEW.institution_id, ''), (SELECT institution_id FROM tutoring_classes WHERE id = NEW.class_id)) IS NOT NULL
    AND NOT EXISTS (
      SELECT 1 FROM salary_payroll_student_institutions
      WHERE student_id = NEW.class_id
        AND institution_id = COALESCE(NULLIF(NEW.institution_id, ''), (SELECT institution_id FROM tutoring_classes WHERE id = NEW.class_id))
    );
  DELETE FROM salary_payroll_conversions WHERE trial_session_id = NEW.id;
  INSERT OR REPLACE INTO salary_payroll_conversions(
    trial_session_id, from_institution_id, to_class_id, to_institution_id
  )
  SELECT NEW.id,
    COALESCE(NULLIF(NEW.institution_id, ''), (SELECT institution_id FROM tutoring_classes WHERE id = NEW.class_id)),
    json_extract(NEW.completion_snapshot, '$.conversion.toClassId'),
    (SELECT institution_id FROM tutoring_classes WHERE id = json_extract(NEW.completion_snapshot, '$.conversion.toClassId'))
  WHERE json_valid(NEW.completion_snapshot)
    AND json_extract(NEW.completion_snapshot, '$.conversion.toClassId') IS NOT NULL;
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

CREATE TRIGGER payroll_session_ad AFTER DELETE ON tutoring_sessions
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(
    kind, entity_id, institution_id, student_id,
    before_institution_id, before_student_id, before_status, occurred_at, created_at
  ) VALUES (
    'session', OLD.id,
    COALESCE(NULLIF(OLD.institution_id, ''), (SELECT institution_id FROM tutoring_classes WHERE id = OLD.class_id)),
    OLD.class_id,
    COALESCE(NULLIF(OLD.institution_id, ''), (SELECT institution_id FROM tutoring_classes WHERE id = OLD.class_id)),
    OLD.class_id, OLD.status,
    COALESCE(OLD.actual_start, OLD.scheduled_at),
    strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
  );
  DELETE FROM salary_payroll_conversions WHERE trial_session_id = OLD.id;
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

CREATE TRIGGER payroll_class_ai AFTER INSERT ON tutoring_classes
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(kind, entity_id, institution_id, student_id, after_institution_id, after_student_id, created_at)
  VALUES ('student', NEW.id, NEW.institution_id, NEW.id, NEW.institution_id, NEW.id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
  INSERT INTO salary_payroll_student_institutions(student_id, institution_id)
  SELECT NEW.id, NEW.institution_id
  WHERE NEW.institution_id IS NOT NULL AND NEW.institution_id != ''
    AND NOT EXISTS (
      SELECT 1 FROM salary_payroll_student_institutions
      WHERE student_id = NEW.id AND institution_id = NEW.institution_id
    );
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1, graph_key = NULL,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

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
  SELECT NEW.id, NEW.institution_id
  WHERE NEW.institution_id IS NOT NULL AND NEW.institution_id != '';
  INSERT INTO salary_payroll_student_institutions(student_id, institution_id)
  SELECT NEW.id, COALESCE(NULLIF(s.institution_id, ''), NEW.institution_id)
  FROM tutoring_sessions s
  WHERE s.class_id = NEW.id
    AND COALESCE(NULLIF(s.institution_id, ''), NEW.institution_id) IS NOT NULL
    AND COALESCE(NULLIF(s.institution_id, ''), NEW.institution_id) != ''
    AND NOT EXISTS (
      SELECT 1 FROM salary_payroll_student_institutions
      WHERE student_id = NEW.id
        AND institution_id = COALESCE(NULLIF(s.institution_id, ''), NEW.institution_id)
    );
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1, graph_key = NULL,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

CREATE TRIGGER payroll_class_ad AFTER DELETE ON tutoring_classes
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(kind, entity_id, institution_id, student_id, before_institution_id, before_student_id, created_at)
  VALUES ('student', OLD.id, OLD.institution_id, OLD.id, OLD.institution_id, OLD.id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
  DELETE FROM salary_payroll_student_institutions WHERE student_id = OLD.id;
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1, graph_key = NULL,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

CREATE TRIGGER payroll_institution_ai AFTER INSERT ON salary_institutions
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(kind, entity_id, institution_id, created_at)
  VALUES ('institution', NEW.id, NEW.id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1, graph_key = NULL,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

CREATE TRIGGER payroll_institution_au AFTER UPDATE ON salary_institutions
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(kind, entity_id, institution_id, before_institution_id, after_institution_id, created_at)
  VALUES ('institution', NEW.id, NEW.id, OLD.id, NEW.id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1, graph_key = NULL,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

CREATE TRIGGER payroll_institution_ad AFTER DELETE ON salary_institutions
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(kind, entity_id, institution_id, created_at)
  VALUES ('institution', OLD.id, OLD.id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1, graph_key = NULL,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

CREATE TRIGGER payroll_revision_ai AFTER INSERT ON institution_rule_revisions
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(kind, entity_id, institution_id, created_at)
  VALUES ('rule', NEW.id, NEW.institution_id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1, graph_key = NULL,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

CREATE TRIGGER payroll_revision_au AFTER UPDATE ON institution_rule_revisions
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(kind, entity_id, institution_id, created_at)
  VALUES ('rule', NEW.id, NEW.institution_id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1, graph_key = NULL,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

CREATE TRIGGER payroll_revision_ad AFTER DELETE ON institution_rule_revisions
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(kind, entity_id, institution_id, created_at)
  VALUES ('rule', OLD.id, OLD.institution_id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1, graph_key = NULL,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

CREATE TRIGGER payroll_event_ai AFTER INSERT ON institution_rule_effective_events
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(kind, entity_id, institution_id, created_at)
  VALUES ('rule', NEW.id, NEW.institution_id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1, graph_key = NULL,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

CREATE TRIGGER payroll_event_au AFTER UPDATE ON institution_rule_effective_events
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(kind, entity_id, institution_id, created_at)
  VALUES ('rule', NEW.id, NEW.institution_id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1, graph_key = NULL,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

CREATE TRIGGER payroll_event_ad AFTER DELETE ON institution_rule_effective_events
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(kind, entity_id, institution_id, created_at)
  VALUES ('rule', OLD.id, OLD.institution_id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1, graph_key = NULL,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

CREATE TRIGGER payroll_group_rev_ai AFTER INSERT ON salary_group_rule_revisions
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(kind, entity_id, created_at)
  VALUES ('group', NEW.id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1, graph_key = NULL,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

CREATE TRIGGER payroll_group_rev_au AFTER UPDATE ON salary_group_rule_revisions
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(kind, entity_id, created_at)
  VALUES ('group', NEW.id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1, graph_key = NULL,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

CREATE TRIGGER payroll_group_rev_ad AFTER DELETE ON salary_group_rule_revisions
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(kind, entity_id, created_at)
  VALUES ('group', OLD.id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1, graph_key = NULL,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

CREATE TRIGGER payroll_group_event_ai AFTER INSERT ON salary_group_rule_effective_events
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(kind, entity_id, created_at)
  VALUES ('group', NEW.id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1, graph_key = NULL,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

CREATE TRIGGER payroll_group_event_au AFTER UPDATE ON salary_group_rule_effective_events
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(kind, entity_id, created_at)
  VALUES ('group', NEW.id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1, graph_key = NULL,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

CREATE TRIGGER payroll_group_event_ad AFTER DELETE ON salary_group_rule_effective_events
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(kind, entity_id, created_at)
  VALUES ('group', OLD.id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1, graph_key = NULL,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

CREATE TRIGGER payroll_membership_ai AFTER INSERT ON salary_group_membership_events
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(kind, entity_id, institution_id, created_at)
  VALUES ('group', NEW.id, NEW.institution_id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1, graph_key = NULL,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

CREATE TRIGGER payroll_membership_au AFTER UPDATE ON salary_group_membership_events
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(kind, entity_id, institution_id, created_at)
  VALUES ('group', NEW.id, NEW.institution_id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1, graph_key = NULL,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

CREATE TRIGGER payroll_membership_ad AFTER DELETE ON salary_group_membership_events
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(kind, entity_id, institution_id, created_at)
  VALUES ('group', OLD.id, OLD.institution_id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1, graph_key = NULL,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

CREATE TRIGGER payroll_field_ai AFTER INSERT ON custom_field_values
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(kind, entity_id, student_id, institution_id, created_at)
  VALUES (
    'field', NEW.owner_id,
    CASE WHEN NEW.owner_type = 'student' THEN NEW.owner_id END,
    CASE WHEN NEW.owner_type = 'institution' THEN NEW.owner_id END,
    strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
  );
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

CREATE TRIGGER payroll_field_au AFTER UPDATE ON custom_field_values
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(kind, entity_id, student_id, institution_id, created_at)
  VALUES (
    'field', NEW.owner_id,
    CASE WHEN NEW.owner_type = 'student' THEN NEW.owner_id END,
    CASE WHEN NEW.owner_type = 'institution' THEN NEW.owner_id END,
    strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
  );
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

CREATE TRIGGER payroll_field_ad AFTER DELETE ON custom_field_values
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(kind, entity_id, student_id, institution_id, created_at)
  VALUES (
    'field', OLD.owner_id,
    CASE WHEN OLD.owner_type = 'student' THEN OLD.owner_id END,
    CASE WHEN OLD.owner_type = 'institution' THEN OLD.owner_id END,
    strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
  );
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

CREATE TRIGGER payroll_pref_au AFTER UPDATE ON user_preferences
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(kind, entity_id, created_at)
  VALUES ('preference', 'timezone', strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1, graph_key = NULL,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

CREATE TRIGGER payroll_obligation_ai AFTER INSERT ON salary_obligations
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(kind, entity_id, institution_id, student_id, created_at)
  VALUES ('obligation', NEW.id, NEW.institution_id, NEW.student_id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

CREATE TRIGGER payroll_obligation_au AFTER UPDATE ON salary_obligations
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(kind, entity_id, institution_id, student_id, created_at)
  VALUES ('obligation', NEW.id, NEW.institution_id, NEW.student_id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

CREATE TRIGGER payroll_obligation_ad AFTER DELETE ON salary_obligations
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(kind, entity_id, institution_id, student_id, created_at)
  VALUES ('obligation', OLD.id, OLD.institution_id, OLD.student_id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

CREATE TRIGGER payroll_package_ai AFTER INSERT ON user_rule_packages
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(kind, entity_id, created_at)
  VALUES ('rule', NEW.package_id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1, graph_key = NULL,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

CREATE TRIGGER payroll_package_au AFTER UPDATE ON user_rule_packages
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(kind, entity_id, created_at)
  VALUES ('rule', NEW.package_id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1, graph_key = NULL,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

CREATE TRIGGER payroll_package_ad AFTER DELETE ON user_rule_packages
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(kind, entity_id, created_at)
  VALUES ('rule', OLD.package_id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1, graph_key = NULL,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

CREATE TRIGGER payroll_grade_ai AFTER INSERT ON salary_institution_grade_rates
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(kind, entity_id, institution_id, created_at)
  VALUES ('rule', NEW.institution_id, NEW.institution_id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

CREATE TRIGGER payroll_grade_au AFTER UPDATE ON salary_institution_grade_rates
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(kind, entity_id, institution_id, created_at)
  VALUES ('rule', NEW.institution_id, NEW.institution_id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

CREATE TRIGGER payroll_grade_ad AFTER DELETE ON salary_institution_grade_rates
WHEN COALESCE((SELECT applying FROM salary_payroll_state WHERE id = 1), 0) = 0
BEGIN
  INSERT INTO salary_payroll_changes(kind, entity_id, institution_id, created_at)
  VALUES ('rule', OLD.institution_id, OLD.institution_id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
  UPDATE salary_payroll_state SET dirty = 1, change_seq = change_seq + 1,
    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = 1;
END;

UPDATE salary_payroll_state SET dirty = 1, cache_format = 1 WHERE id = 1;
