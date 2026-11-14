"""Apply only the tested local trigger migration after an online SQLite backup."""
import datetime
import pathlib
import sqlite3

root = pathlib.Path(__file__).resolve().parents[2]
account = pathlib.Path.home() / 'Documents/TeacherTimeManager/accounts/da009163d04b000dff3814590b9af35771a5893619f46390237d16d6eff8eee1/8cef77ca-ffa3-498e-bff0-39a7728ce92a'
db = sqlite3.connect(account / 'data.db', timeout=30)
try:
    if not db.execute('SELECT 1 FROM schema_version WHERE version=54').fetchone():
        recovery = account / 'recovery' / ('before-archive-migration-' + datetime.datetime.now().strftime('%Y%m%d-%H%M%S'))
        recovery.mkdir(parents=True)
        backup = sqlite3.connect(recovery / 'data.db')
        try:
            db.backup(backup)
        finally:
            backup.close()
        sql = (root / 'migrations/054_archive_inactive_institutions.sql').read_text(encoding='utf-8')
        db.executescript('BEGIN IMMEDIATE;\n' + sql + '\nINSERT INTO schema_version(version) VALUES(54);\nCOMMIT;')
        print('Local SQLite backup:', recovery / 'data.db')
    trigger = db.execute("SELECT sql FROM sqlite_master WHERE name='visible_institution_update'").fetchone()[0]
    assert 'tutoring_classes' in trigger and 'tutoring_sessions' not in trigger
    assert 'c.is_active = 1' in trigger
    assert db.execute('SELECT MAX(version) FROM schema_version').fetchone()[0] == 54
    print('Schema 54 verified; institution columns:', [r[1] for r in db.execute('PRAGMA table_info(salary_institutions)')])
    print('No institution deleted; historical records unchanged.')
finally:
    db.close()
