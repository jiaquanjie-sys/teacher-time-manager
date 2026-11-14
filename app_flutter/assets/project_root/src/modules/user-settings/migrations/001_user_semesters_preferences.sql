CREATE TABLE IF NOT EXISTS semesters (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  start_date TEXT NOT NULL,
  end_date TEXT NOT NULL,
  total_teaching_weeks INTEGER NOT NULL,
  week1_start_date TEXT NOT NULL,
  is_active INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS user_preferences (
  id TEXT PRIMARY KEY,
  wake_time TEXT DEFAULT '06:30',
  sleep_time TEXT DEFAULT '23:00',
  lunch_start TEXT DEFAULT '12:00',
  lunch_end TEXT DEFAULT '13:00',
  work_days TEXT DEFAULT '1,2,3,4,5',
  default_reminder_minutes INTEGER DEFAULT 30,
  enable_notifications INTEGER DEFAULT 1,
  enable_auto_scheduling INTEGER DEFAULT 0,
  timezone TEXT DEFAULT 'Asia/Shanghai'
);
