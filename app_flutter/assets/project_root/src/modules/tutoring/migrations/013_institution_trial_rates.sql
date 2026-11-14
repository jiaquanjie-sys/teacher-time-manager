-- M03：机构薪资 — 各年级试听课单价（40 分钟整节）

ALTER TABLE salary_institution_grade_rates ADD COLUMN trial_rate REAL;

UPDATE salary_institution_grade_rates
SET trial_rate = ROUND(hourly_rate / 3.0, 2)
WHERE trial_rate IS NULL;
