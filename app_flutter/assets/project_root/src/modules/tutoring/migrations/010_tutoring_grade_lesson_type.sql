-- M03: 年级档位课时费 + 课型（正式/试听）+ occurrence 匹配键

ALTER TABLE tutoring_classes ADD COLUMN grade_level TEXT NOT NULL DEFAULT 'senior_1';

ALTER TABLE tutoring_sessions ADD COLUMN lesson_type TEXT NOT NULL DEFAULT 'regular';
ALTER TABLE tutoring_sessions ADD COLUMN occurrence_key TEXT;

CREATE INDEX IF NOT EXISTS idx_tutoring_sessions_occurrence_key
  ON tutoring_sessions (occurrence_key);

CREATE UNIQUE INDEX IF NOT EXISTS idx_tutoring_sessions_occurrence_completed
  ON tutoring_sessions (occurrence_key)
  WHERE status = 'completed' AND occurrence_key IS NOT NULL AND occurrence_key != '';
