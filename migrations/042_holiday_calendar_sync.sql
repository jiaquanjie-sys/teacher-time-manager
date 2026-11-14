-- 042：节假日日历每日检查与最近同步时间
ALTER TABLE user_preferences ADD COLUMN holiday_calendar_checked_date TEXT;
ALTER TABLE user_preferences ADD COLUMN holiday_calendar_synced_at TEXT;
