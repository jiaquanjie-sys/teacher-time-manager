import sqlite3

DB = r"C:\Users\Administrator\Documents\TeacherTimeManager\data.db"
con = sqlite3.connect(DB)
cur = con.cursor()

cols = {r[1] for r in cur.execute("PRAGMA table_info(salary_institutions)")}
if "salary_rule_kind" not in cols:
    cur.execute(
        "ALTER TABLE salary_institutions "
        "ADD COLUMN salary_rule_kind TEXT NOT NULL DEFAULT 'grade_hourly'"
    )
    print("ALTER salary_rule_kind applied")
else:
    print("salary_rule_kind already exists")

cur.execute(
    "UPDATE salary_institutions SET salary_rule_kind = 'student_hour_bonus' "
    "WHERE id = 'inst-ruixue'"
)
cur.execute(
    "UPDATE salary_institutions SET salary_rule_kind = 'fulltime' "
    "WHERE id = 'inst-default'"
)
print(
    "kinds:",
    list(cur.execute("SELECT id, salary_rule_kind FROM salary_institutions")),
)

ver = cur.execute("SELECT COALESCE(MAX(version), 0) FROM schema_version").fetchone()[0]
if ver < 45:
    cur.execute("INSERT INTO schema_version(version) VALUES (45)")
    print("schema_version 45 inserted")
else:
    print("schema_version already", ver)

con.commit()
cols = {r[1] for r in cur.execute("PRAGMA table_info(salary_institutions)")}
print("has col", "salary_rule_kind" in cols)
print(
    "version check",
    cur.execute("SELECT version FROM schema_version WHERE version = 45").fetchone(),
)
con.close()
