-- 计薪周期自动核算：批次、差额说明与待核对标记。不进入旧客户端强制升级。
CREATE TABLE IF NOT EXISTS salary_period_catchup (
  id INTEGER PRIMARY KEY CHECK(id=1),
  last_month TEXT,
  updated_at TEXT
);

CREATE TABLE IF NOT EXISTS salary_reconciliation_batches (
  id TEXT PRIMARY KEY,
  scope_id TEXT NOT NULL,
  period_key TEXT NOT NULL,
  input_seq INTEGER NOT NULL,
  engine_version TEXT NOT NULL,
  status TEXT NOT NULL,
  reason TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL,
  applied_at TEXT
);

CREATE TABLE IF NOT EXISTS salary_reconciliation_notes (
  id TEXT PRIMARY KEY,
  batch_id TEXT NOT NULL,
  source_type TEXT NOT NULL,
  source_id TEXT NOT NULL,
  line_id TEXT,
  before_fen INTEGER NOT NULL,
  after_fen INTEGER NOT NULL,
  delta_fen INTEGER NOT NULL,
  reason TEXT NOT NULL,
  created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS salary_period_review (
  scope_id TEXT NOT NULL,
  period_key TEXT NOT NULL,
  line_id TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'pending',
  updated_at TEXT NOT NULL,
  PRIMARY KEY (scope_id, period_key, line_id)
);
