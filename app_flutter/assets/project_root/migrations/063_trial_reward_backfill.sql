-- Reliable old trials become independent trial_lessons rows. The student
-- name is taken only from the app's own note format. Anomalous notes are
-- left in place and are not guessed. Historical amounts are not settled.
-- Pool classes stay attached until a later verified detach.

INSERT INTO trial_lessons (
  id, student_name, grade_level, scheduled_at, institution_id, session_id,
  notes, status, created_at, updated_at
)
SELECT
  'tl-' || s.id,
  CASE
    WHEN instr(trim(COALESCE(s.notes, '')), '｜') > 1
      THEN trim(substr(trim(s.notes), 1, instr(trim(s.notes), '｜') - 1))
    WHEN trim(COALESCE(s.notes, '')) <> ''
      AND trim(s.notes) <> '试听课'
      AND instr(s.notes, '转化→') = 0
      AND instr(s.notes, '奖励') = 0
      THEN trim(s.notes)
    ELSE NULL
  END,
  c.grade_level,
  s.scheduled_at,
  COALESCE(NULLIF(trim(s.institution_id), ''), NULLIF(trim(c.institution_id), '')),
  s.id,
  COALESCE(s.notes, ''),
  s.status,
  s.scheduled_at,
  s.scheduled_at
FROM tutoring_sessions s
JOIN tutoring_classes c ON c.id = s.class_id
WHERE s.lesson_type = 'trial'
  AND c.subject = '试听'
  AND c.name LIKE '试听课·%'
  AND trim(COALESCE(c.grade_level, '')) <> ''
  AND COALESCE(NULLIF(trim(s.institution_id), ''), NULLIF(trim(c.institution_id), '')) IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM trial_lessons t WHERE t.session_id = s.id)
  AND CASE
    WHEN instr(trim(COALESCE(s.notes, '')), '｜') > 1
      THEN trim(substr(trim(s.notes), 1, instr(trim(s.notes), '｜') - 1))
    WHEN trim(COALESCE(s.notes, '')) <> ''
      AND trim(s.notes) <> '试听课'
      AND instr(s.notes, '转化→') = 0
      AND instr(s.notes, '奖励') = 0
      THEN trim(s.notes)
    ELSE NULL
  END IS NOT NULL;

INSERT INTO salary_rewards (
  id, institution_id, student_name, amount, hours, source_session_id,
  created_at, updated_at
)
SELECT
  'rw-' || s.id,
  COALESCE(NULLIF(trim(s.institution_id), ''), NULLIF(trim(c.institution_id), '')),
  '转化奖励',
  COALESCE(r.adjusted_amount, r.calculated_amount, 0),
  0,
  s.id,
  s.scheduled_at,
  s.scheduled_at
FROM tutoring_sessions s
JOIN salary_records r ON r.session_id = s.id
LEFT JOIN tutoring_classes c ON c.id = s.class_id
WHERE s.notes LIKE '试听转化奖励%'
  AND NOT EXISTS (
    SELECT 1 FROM salary_rewards x WHERE x.source_session_id = s.id
  );

CREATE UNIQUE INDEX IF NOT EXISTS idx_trial_lessons_session
  ON trial_lessons(session_id)
  WHERE session_id IS NOT NULL AND trim(session_id) <> '';

CREATE UNIQUE INDEX IF NOT EXISTS idx_salary_rewards_source_session
  ON salary_rewards(source_session_id)
  WHERE source_session_id IS NOT NULL AND trim(source_session_id) <> '';
