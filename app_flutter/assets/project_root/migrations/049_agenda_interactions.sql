ALTER TABLE user_preferences ADD COLUMN agenda_shortcuts_json TEXT NOT NULL DEFAULT '';
CREATE TABLE IF NOT EXISTS school_agenda_overrides (
  id TEXT PRIMARY KEY,
  source_key TEXT UNIQUE,
  source_start TEXT,
  target_start TEXT NOT NULL,
  duration_minutes INTEGER NOT NULL CHECK(duration_minutes > 0),
  payload_json TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS school_agenda_overrides_target ON school_agenda_overrides(target_start);
