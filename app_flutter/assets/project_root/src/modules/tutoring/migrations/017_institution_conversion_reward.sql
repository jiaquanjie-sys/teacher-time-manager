-- 各年级试听转化奖励课时（按该年级正式课 hourly_rate 计薪）
ALTER TABLE salary_institution_grade_rates ADD COLUMN conversion_reward_hours REAL NOT NULL DEFAULT 0;
