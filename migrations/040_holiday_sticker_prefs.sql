-- 040：周视图表头节假日贴图开关与 A/B 方案
ALTER TABLE user_preferences ADD COLUMN show_holiday_sticker INTEGER NOT NULL DEFAULT 1;
ALTER TABLE user_preferences ADD COLUMN holiday_sticker_style TEXT NOT NULL DEFAULT 'a';
