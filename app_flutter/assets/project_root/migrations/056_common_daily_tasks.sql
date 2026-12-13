-- Common task types, colors, and daily templates.
CREATE TABLE IF NOT EXISTS common_task_types (
  id TEXT PRIMARY KEY,
  label TEXT NOT NULL UNIQUE,
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS common_task_colors (
  id TEXT PRIMARY KEY,
  color TEXT NOT NULL UNIQUE,
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS common_task_templates (
  id TEXT PRIMARY KEY,
  type_label TEXT NOT NULL DEFAULT '',
  title TEXT NOT NULL,
  color TEXT NOT NULL DEFAULT '#22c55e',
  duration_minutes INTEGER NOT NULL DEFAULT 60,
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_common_task_types_sort
  ON common_task_types (sort_order, label);
CREATE INDEX IF NOT EXISTS idx_common_task_colors_sort
  ON common_task_colors (sort_order, color);
CREATE INDEX IF NOT EXISTS idx_common_task_templates_sort
  ON common_task_templates (sort_order, title);

INSERT OR IGNORE INTO common_task_colors (id, color, sort_order, created_at, updated_at) VALUES
  ('ctc-22c55e', '#22c55e', 0, '1970-01-01T00:00:00.000Z', '1970-01-01T00:00:00.000Z'),
  ('ctc-2563eb', '#2563eb', 1, '1970-01-01T00:00:00.000Z', '1970-01-01T00:00:00.000Z'),
  ('ctc-7c3aed', '#7c3aed', 2, '1970-01-01T00:00:00.000Z', '1970-01-01T00:00:00.000Z'),
  ('ctc-db2777', '#db2777', 3, '1970-01-01T00:00:00.000Z', '1970-01-01T00:00:00.000Z'),
  ('ctc-ea580c', '#ea580c', 4, '1970-01-01T00:00:00.000Z', '1970-01-01T00:00:00.000Z'),
  ('ctc-64748b', '#64748b', 5, '1970-01-01T00:00:00.000Z', '1970-01-01T00:00:00.000Z');

INSERT OR IGNORE INTO common_task_types (id, label, sort_order, created_at, updated_at)
SELECT
  'ctt-' || lower(hex(randomblob(8))),
  type_label,
  0,
  '1970-01-01T00:00:00.000Z',
  '1970-01-01T00:00:00.000Z'
FROM (
  SELECT DISTINCT trim(type_label) AS type_label
  FROM custom_tasks
  WHERE trim(type_label) != ''
);
