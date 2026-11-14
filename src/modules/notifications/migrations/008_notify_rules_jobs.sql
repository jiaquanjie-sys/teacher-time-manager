CREATE TABLE IF NOT EXISTS notification_rules (
  id TEXT PRIMARY KEY,
  event_type TEXT NOT NULL,
  lead_minutes INTEGER NOT NULL DEFAULT 30,
  enabled INTEGER NOT NULL DEFAULT 1,
  channel TEXT NOT NULL DEFAULT 'system',
  scope_filter TEXT NOT NULL DEFAULT '{}'
);

CREATE TABLE IF NOT EXISTS notification_jobs (
  id TEXT PRIMARY KEY,
  rule_id TEXT,
  event_type TEXT NOT NULL,
  fire_at TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'pending',
  payload TEXT NOT NULL,
  sent_at TEXT,
  created_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_notification_jobs_status_fire_at
  ON notification_jobs (status, fire_at);

-- N-012 / N-051 去重：同一 eventType + fireAt + sourceEntityId 仅一条
CREATE UNIQUE INDEX IF NOT EXISTS idx_notification_jobs_dedup
  ON notification_jobs (event_type, fire_at, json_extract(payload, '$.sourceEntityId'));

INSERT OR IGNORE INTO notification_rules
  (id, event_type, lead_minutes, enabled, channel, scope_filter)
VALUES
  ('rule-class-before', 'class_before', 30, 1, 'system', '{}');
