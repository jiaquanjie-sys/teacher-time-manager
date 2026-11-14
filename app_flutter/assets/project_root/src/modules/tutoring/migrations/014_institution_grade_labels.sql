-- M03：机构年级档位支持自定义名称与排序

ALTER TABLE salary_institution_grade_rates ADD COLUMN grade_label TEXT;
ALTER TABLE salary_institution_grade_rates ADD COLUMN sort_order INTEGER NOT NULL DEFAULT 0;

UPDATE salary_institution_grade_rates
SET grade_label = CASE grade_level
  WHEN 'junior_high' THEN '初中'
  WHEN 'senior_1' THEN '高一'
  WHEN 'senior_2' THEN '高二'
  WHEN 'senior_3' THEN '高三'
  ELSE grade_level
END
WHERE grade_label IS NULL OR grade_label = '';

UPDATE salary_institution_grade_rates
SET sort_order = CASE grade_level
  WHEN 'junior_high' THEN 1
  WHEN 'senior_1' THEN 2
  WHEN 'senior_2' THEN 3
  WHEN 'senior_3' THEN 4
  ELSE sort_order
END
WHERE sort_order = 0;
