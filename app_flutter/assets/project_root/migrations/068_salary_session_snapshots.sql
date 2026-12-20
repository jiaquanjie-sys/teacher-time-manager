-- 已完成课次的金额快照。写入后不原地改金额；撤销只把状态标为 void。
CREATE TABLE IF NOT EXISTS salary_session_snapshots (
  id TEXT PRIMARY KEY,
  session_id TEXT NOT NULL,
  completion_version INTEGER NOT NULL,
  revision_id TEXT,
  engine_version TEXT NOT NULL,
  pricing_order_key TEXT,
  amount_fen INTEGER NOT NULL,
  lines_json TEXT NOT NULL DEFAULT '[]',
  source TEXT NOT NULL DEFAULT 'local',
  status TEXT NOT NULL DEFAULT 'active',
  computed_at TEXT NOT NULL,
  UNIQUE(session_id, completion_version)
);
CREATE INDEX IF NOT EXISTS idx_salary_session_snapshots_session
  ON salary_session_snapshots(session_id, status);
