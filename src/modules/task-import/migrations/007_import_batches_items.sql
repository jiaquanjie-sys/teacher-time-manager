CREATE TABLE IF NOT EXISTS import_batches (
  id TEXT PRIMARY KEY,
  source TEXT NOT NULL,
  raw_content TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'parsing',
  created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS import_items (
  id TEXT PRIMARY KEY,
  batch_id TEXT NOT NULL REFERENCES import_batches(id),
  raw_line TEXT NOT NULL,
  parsed_title TEXT NOT NULL DEFAULT '',
  parsed_deadline TEXT,
  parsed_duration_minutes INTEGER,
  parsed_type TEXT NOT NULL DEFAULT 'unknown',
  parsed_priority TEXT NOT NULL DEFAULT 'medium',
  parsed_category TEXT NOT NULL DEFAULT 'other',
  confidence REAL NOT NULL DEFAULT 0,
  user_confirmed INTEGER NOT NULL DEFAULT 0,
  target_module TEXT,
  target_entity_id TEXT,
  created_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_import_items_batch_id
  ON import_items (batch_id);
