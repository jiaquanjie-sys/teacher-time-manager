import sqlite3

db = r"C:\Users\Administrator\Documents\TeacherTimeManager\data.db"
con = sqlite3.connect(db)
cur = con.cursor()
cur.execute(
    """
CREATE TABLE IF NOT EXISTS lesson_prep (
  prep_key TEXT PRIMARY KEY NOT NULL,
  prep_done INTEGER NOT NULL DEFAULT 0,
  updated_at TEXT NOT NULL
)
"""
)
cur.execute("INSERT OR IGNORE INTO schema_version(version) VALUES(38)")
con.commit()
print("ok", max(r[0] for r in cur.execute("SELECT version FROM schema_version")))
print("prep", list(cur.execute("SELECT name FROM sqlite_master WHERE type='table' AND name='lesson_prep'")))
con.close()
