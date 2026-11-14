-- 044：睿学教育 — 按学生累计课时加价 + 试听新签/扩科一口价；试听类型可改

ALTER TABLE salary_institutions ADD COLUMN student_hour_bonus_rule_json TEXT;

ALTER TABLE tutoring_sessions ADD COLUMN trial_kind TEXT
  CHECK (trial_kind IS NULL OR trial_kind IN ('new_sign', 'expand'));

INSERT OR IGNORE INTO salary_institutions (
  id, name, teacher_name, is_default,
  overtime_bonus_enabled, overtime_bonus_per_hour, overtime_bonus_scope,
  monthly_hour_quota, complex_salary_rule_json, lesson_duration_presets,
  student_hour_bonus_rule_json, created_at, updated_at
) VALUES (
  'inst-ruixue',
  '睿学教育',
  '',
  0,
  0,
  0,
  'excess_only',
  NULL,
  '',
  '',
  '{"enabled":true,"tiers":[{"afterHours":20,"addPerHour":15},{"afterHours":40,"addPerHour":5}],"trialFlat":{"newSignConverted":80,"newSignUnconverted":30,"expandConverted":50,"expandUnconverted":30}}',
  datetime('now'),
  datetime('now')
);
