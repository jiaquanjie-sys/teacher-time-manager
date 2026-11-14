-- 学校节次作息（JSON）：可在设置页手动调整，供教务课表导入解析使用
ALTER TABLE user_preferences ADD COLUMN school_period_timetable_json TEXT NOT NULL DEFAULT '';
