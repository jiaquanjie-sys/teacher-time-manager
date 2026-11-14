-- 045：机构薪资主规则类型（一机构一种，互不覆盖）
-- grade_hourly | fulltime | student_hour_bonus

ALTER TABLE salary_institutions ADD COLUMN salary_rule_kind TEXT NOT NULL DEFAULT 'grade_hourly';

UPDATE salary_institutions
SET salary_rule_kind = 'student_hour_bonus'
WHERE id = 'inst-ruixue';

UPDATE salary_institutions
SET salary_rule_kind = 'fulltime'
WHERE id = 'inst-default';
