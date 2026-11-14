import sqlite3

db = r"C:\Users\Administrator\Documents\TeacherTimeManager\data.db"
con = sqlite3.connect(db)
cur = con.cursor()
cols = {r[1] for r in cur.execute("PRAGMA table_info(user_preferences)")}
for col, sql in [
    (
        "show_trial_star",
        "ALTER TABLE user_preferences ADD COLUMN show_trial_star INTEGER NOT NULL DEFAULT 1",
    ),
    (
        "show_lesson_prep",
        "ALTER TABLE user_preferences ADD COLUMN show_lesson_prep INTEGER NOT NULL DEFAULT 1",
    ),
]:
    if col not in cols:
        cur.execute(sql)
        print("added", col)
    else:
        print("exists", col)

cur.execute(
    """
CREATE TABLE IF NOT EXISTS lesson_prep (
  prep_key TEXT PRIMARY KEY NOT NULL,
  prep_done INTEGER NOT NULL DEFAULT 0,
  updated_at TEXT NOT NULL
)
"""
)
cur.execute(
    "INSERT OR IGNORE INTO schema_version(version, applied_at) VALUES(38, datetime('now'))"
)
con.commit()
print(
    "versions",
    [r[0] for r in cur.execute("SELECT version FROM schema_version ORDER BY version")],
)
print(
    "prep",
    list(cur.execute("SELECT name FROM sqlite_master WHERE name='lesson_prep'")),
)
print(
    "cols",
    [
        r[1]
        for r in cur.execute("PRAGMA table_info(user_preferences)")
        if r[1].startswith("show_")
    ],
)
con.close()
