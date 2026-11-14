-- 记课完成时冻结学生卡片展示信息（年级、省市、教材等），不随后续编辑班级而变。
ALTER TABLE tutoring_sessions ADD COLUMN completion_snapshot TEXT;

UPDATE tutoring_sessions
SET completion_snapshot = (
  SELECT json_object(
    'gradeLevel', c.grade_level,
    'className', c.name,
    'subject', c.subject,
    'province', c.province,
    'city', c.city,
    'textbookVersionPreset', c.textbook_version_preset,
    'textbookVersionCustom', c.textbook_version_custom,
    'academicPerformance', c.academic_performance,
    'schoolProgress', c.school_progress
  )
  FROM tutoring_classes c
  WHERE c.id = tutoring_sessions.class_id
)
WHERE status = 'completed'
  AND completion_snapshot IS NULL;
