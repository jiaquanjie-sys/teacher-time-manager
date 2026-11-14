-- 为机构年级配置添加"计费归并 key"字段
-- billing_grade_level 为空时表示使用自身 grade_level 计费
-- 版本号由 Flutter MigrationRunner 写入 schema_version，SQL 内不要再 INSERT。
ALTER TABLE salary_institution_grade_rates
  ADD COLUMN billing_grade_level TEXT NOT NULL DEFAULT '';
