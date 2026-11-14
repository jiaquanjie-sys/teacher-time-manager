ALTER TABLE user_preferences ADD COLUMN clock_source TEXT NOT NULL DEFAULT 'local';
ALTER TABLE user_preferences ADD COLUMN network_clock_offset_ms INTEGER NOT NULL DEFAULT 0;
ALTER TABLE user_preferences ADD COLUMN network_clock_synced_at TEXT;

CREATE TABLE IF NOT EXISTS public_calendar_holidays (
  date_key TEXT PRIMARY KEY,
  year INTEGER NOT NULL,
  name TEXT,
  kind TEXT NOT NULL CHECK (kind IN ('holiday', 'workday')),
  source TEXT NOT NULL DEFAULT 'timor.tech',
  fetched_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_public_calendar_holidays_year
  ON public_calendar_holidays (year);
