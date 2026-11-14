"""Apply migration 050 to the live account database, then verify it.

Usage:
  python tools/apply_050_live.py                 # live account database (see .cursor/rules)
  python tools/apply_050_live.py --db COPY.db    # any other database, e.g. a test copy

Refuses to run while teacher_time_manager.exe is open. Backs the database up
first, executes the migration statement by statement in one transaction and
records schema_version 50. Re-running only verifies.
"""
import argparse
import datetime
import json
import re
import sqlite3
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
VERSION = 50
MIGRATION = ROOT / 'migrations' / '050_salary_rule_framework.sql'
LIVE = (Path.home() / 'Documents' / 'TeacherTimeManager' / 'accounts'
        / 'da009163d04b000dff3814590b9af35771a5893619f46390237d16d6eff8eee1'
        / '8cef77ca-ffa3-498e-bff0-39a7728ce92a' / 'data.db')
ALTERED = ['salary_institutions', 'tutoring_sessions']


def statements(sql):
    pending = ''
    for chunk in sql.split(';'):
        pending += chunk + ';'
        if sqlite3.complete_statement(pending):
            text = pending.strip()
            pending = ''
            body = '\n'.join(l for l in text.splitlines() if not l.strip().startswith('--')).strip()
            if body and body != ';':
                yield text
    if pending.strip(' \n;'):
        raise SystemExit('迁移 SQL 末尾有不完整的语句')


def app_running():
    if sys.platform != 'win32':
        return False
    out = subprocess.run(['tasklist', '/FI', 'IMAGENAME eq teacher_time_manager.exe', '/NH'],
                         capture_output=True, text=True).stdout
    return 'teacher_time_manager.exe' in out.lower()


def expected_schema():
    manifest = json.loads((ROOT / 'migrations' / 'manifest.json').read_text(encoding='utf-8'))
    db = sqlite3.connect(':memory:')
    for name in manifest['migrations']:
        db.executescript((ROOT / name).read_text(encoding='utf-8'))
    tables = [r[0] for r in db.execute("SELECT name FROM sqlite_master WHERE type='table' ORDER BY name")]
    columns = {t: [r[1] for r in db.execute(f'PRAGMA table_info("{t}")')] for t in tables}
    triggers = {r[0] for r in db.execute("SELECT name FROM sqlite_master WHERE type='trigger'")}
    indexes = {r[0] for r in db.execute("SELECT name FROM sqlite_master WHERE type='index' AND name NOT LIKE 'sqlite_%'")}
    db.close()
    return columns, triggers, indexes


def new_tables():
    return sorted({m.group(1) for m in re.finditer(
        r'CREATE TABLE IF NOT EXISTS (\w+)', MIGRATION.read_text(encoding='utf-8'))})


def verify(db):
    columns, triggers, indexes = expected_schema()
    failures = []
    for table in ALTERED + new_tables():
        rows = db.execute(f'PRAGMA table_info("{table}")').fetchall()
        print(f'PRAGMA table_info({table}):')
        for r in rows:
            print(f'  {r[0]:>2} {r[1]:<26} {r[2]:<8} notnull={r[3]} default={r[4]} pk={r[5]}')
        actual = [r[1] for r in rows]
        missing = [c for c in columns[table] if c not in actual]
        if missing:
            failures.append(f'{table} 缺少列 {missing}')
    have_triggers = {r[0] for r in db.execute("SELECT name FROM sqlite_master WHERE type='trigger'")}
    have_indexes = {r[0] for r in db.execute("SELECT name FROM sqlite_master WHERE type='index'")}
    if triggers - have_triggers:
        failures.append(f'缺少触发器 {sorted(triggers - have_triggers)}')
    if indexes - have_indexes:
        failures.append(f'缺少索引 {sorted(indexes - have_indexes)}')
    versions = [r[0] for r in db.execute('SELECT version FROM schema_version ORDER BY version')]
    print('SELECT version FROM schema_version:', versions[-5:], f'(共 {len(versions)} 行, MAX={max(versions)})')
    if VERSION not in versions:
        failures.append('schema_version 缺少 50')
    print('salary_write_guard:', db.execute('SELECT id, maintenance FROM salary_write_guard').fetchall())
    print('机构可见状态:', db.execute(
        'SELECT id, name, calc_mode, user_visible FROM salary_institutions ORDER BY id').fetchall())
    fk = db.execute('PRAGMA foreign_key_check').fetchall()
    print('PRAGMA foreign_key_check:', fk if fk else 'OK')
    print('PRAGMA integrity_check:', db.execute('PRAGMA integrity_check').fetchone()[0])
    if failures:
        raise SystemExit('核对失败：\n' + '\n'.join(failures))
    print('核对通过：迁移 050 的表、列、触发器、索引与 schema_version 均已存在。')


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--db', type=Path, default=LIVE)
    args = parser.parse_args()
    path = args.db.resolve()
    if not path.exists():
        raise SystemExit(f'数据库不存在：{path}')
    if path == LIVE.resolve() and app_running():
        raise SystemExit('软件正在运行（teacher_time_manager.exe），请先完全退出软件再执行。')
    db = sqlite3.connect(path, isolation_level=None)
    try:
        db.execute('PRAGMA busy_timeout=5000')
        db.execute('PRAGMA foreign_keys=ON')
        current = db.execute('SELECT MAX(version) FROM schema_version').fetchone()[0]
        print('数据库:', path)
        print('执行前 schema_version MAX =', current)
        if db.execute('SELECT 1 FROM schema_version WHERE version=?', (VERSION,)).fetchone() is None:
            if current != VERSION - 1:
                raise SystemExit(f'预期结构版本 {VERSION - 1}，实际为 {current}，已停止')
            stamp = datetime.datetime.now().strftime('%Y%m%d-%H%M%S')
            backup = path.with_name(f'{path.name}.before050-{stamp}.sqlite')
            target = sqlite3.connect(backup)
            db.backup(target)
            target.close()
            print('已备份:', backup)
            db.execute('BEGIN IMMEDIATE')
            try:
                for statement in statements(MIGRATION.read_text(encoding='utf-8')):
                    try:
                        db.execute(statement)
                    except sqlite3.OperationalError as error:
                        if 'duplicate column name' not in str(error):
                            raise
                        print('列已存在，跳过:', statement.splitlines()[-1][:100])
                db.execute('INSERT OR IGNORE INTO schema_version(version) VALUES (?)', (VERSION,))
                db.execute('COMMIT')
            except Exception:
                db.execute('ROLLBACK')
                raise
            print('已执行迁移 050')
        else:
            print('schema_version 已有 50，只做核对')
        verify(db)
    finally:
        db.close()


if __name__ == '__main__':
    main()
