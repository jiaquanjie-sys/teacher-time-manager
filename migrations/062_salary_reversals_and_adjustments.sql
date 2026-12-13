-- 撤销记课保留冲销，规则重算保留差额。原薪资行仍按原流程撤下，冲销和差额单独留下。

CREATE TABLE IF NOT EXISTS salary_reversals (
  id TEXT PRIMARY KEY,
  session_id TEXT NOT NULL,
  salary_record_id TEXT NOT NULL UNIQUE,
  amount REAL NOT NULL,
  reason TEXT NOT NULL,
  created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS salary_amount_adjustments (
  id TEXT PRIMARY KEY,
  session_id TEXT NOT NULL,
  previous_amount REAL NOT NULL,
  next_amount REAL NOT NULL,
  delta_amount REAL NOT NULL,
  reason TEXT NOT NULL,
  created_at TEXT NOT NULL
);
