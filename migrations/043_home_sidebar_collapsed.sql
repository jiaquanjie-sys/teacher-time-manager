-- 043：首页右侧栏折叠状态
ALTER TABLE user_preferences ADD COLUMN home_sidebar_collapsed INTEGER NOT NULL DEFAULT 0;
