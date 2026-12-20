-- 非主设备本机计算金额：只在本机显示，不进入同步日志，不写正式账本。
CREATE TABLE IF NOT EXISTS local_salary_preview (
  session_id TEXT PRIMARY KEY,
  amount_fen INTEGER NOT NULL,
  status TEXT NOT NULL DEFAULT 'local',
  source_stamp INTEGER,
  updated_at TEXT NOT NULL
);
