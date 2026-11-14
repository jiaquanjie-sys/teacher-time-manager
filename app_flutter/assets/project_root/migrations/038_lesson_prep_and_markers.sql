-- 038：课表备课状态 + 试听星/备课书独立显示开关
ALTER TABLE user_preferences ADD COLUMN show_trial_star INTEGER NOT NULL DEFAULT 1;
ALTER TABLE user_preferences ADD COLUMN show_lesson_prep INTEGER NOT NULL DEFAULT 1;

CREATE TABLE IF NOT EXISTS lesson_prep (
  prep_key TEXT PRIMARY KEY NOT NULL,
  prep_done INTEGER NOT NULL DEFAULT 0,
  updated_at TEXT NOT NULL
);
