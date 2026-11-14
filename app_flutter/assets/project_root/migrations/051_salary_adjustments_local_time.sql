-- 计薪规则框架：待确认调整建议随账号同步；规则模式课次冻结本地开始时间。只新增表和列。
-- 调整建议由服务器复算写入（客户端推送的行服务器不保存），其他设备据此显示「需确认调整」。
CREATE TABLE IF NOT EXISTS salary_adjustment_suggestions (
  id TEXT PRIMARY KEY,
  source_type TEXT NOT NULL CHECK(source_type IN ('session', 'obligation', 'period')),
  source_id TEXT NOT NULL,
  scope_id TEXT NOT NULL DEFAULT '',
  period_key TEXT,
  line_id TEXT NOT NULL,
  entry_id TEXT,
  current_fen INTEGER NOT NULL DEFAULT 0,
  expected_fen INTEGER NOT NULL DEFAULT 0,
  reason TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'open' CHECK(status IN ('open', 'applied', 'superseded')),
  server_revision INTEGER,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_salary_adjustment_suggestions_source ON salary_adjustment_suggestions(source_type, source_id, status);

-- 记课时按冻结时区写入的本地开始时间（HH:mm），之后时区数据变化也不改变历史课次。
ALTER TABLE tutoring_sessions ADD COLUMN occurrence_local_time TEXT;
