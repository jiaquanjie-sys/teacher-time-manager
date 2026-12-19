-- 本机实际核算进度。只用于检测未完成写账并在重启后恢复，不参与云同步。

CREATE TABLE IF NOT EXISTS salary_payroll_state (
  id INTEGER PRIMARY KEY CHECK (id = 1),
  input_stamp INTEGER,
  obligation_stamp INTEGER,
  dirty INTEGER NOT NULL DEFAULT 1,
  last_error TEXT,
  updated_at TEXT
);

INSERT OR IGNORE INTO salary_payroll_state (id, dirty) VALUES (1, 1);
