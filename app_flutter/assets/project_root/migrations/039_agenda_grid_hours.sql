-- 039：首页周视图课表显示起止小时（默认 8–23）
ALTER TABLE user_preferences ADD COLUMN agenda_grid_start_hour INTEGER NOT NULL DEFAULT 8;
ALTER TABLE user_preferences ADD COLUMN agenda_grid_end_hour INTEGER NOT NULL DEFAULT 23;
