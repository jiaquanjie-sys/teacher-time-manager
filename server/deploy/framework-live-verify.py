"""Verify production with this app's own saved session; never print credentials."""
import base64
import ctypes
from ctypes import wintypes
import hashlib
import json
import pathlib
import sqlite3
import sys
import urllib.request
import urllib.error
import os
import subprocess

root = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(root / 'server' / '.deploy-deps'))
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PublicKey

base = 'https://api.teacherdesk.top'
origin = hashlib.sha256(base.encode()).hexdigest()
user_id = '8cef77ca-ffa3-498e-bff0-39a7728ce92a'
support = pathlib.Path.home() / 'AppData/Roaming/TeacherTimeManager/时间工作台'

class Blob(ctypes.Structure):
    _fields_ = [('length', wintypes.DWORD), ('data', ctypes.POINTER(ctypes.c_ubyte))]

crypt = ctypes.WinDLL('Crypt32.dll', use_last_error=True)
crypt.CryptUnprotectData.argtypes = [ctypes.POINTER(Blob), ctypes.c_void_p, ctypes.c_void_p,
                                    ctypes.c_void_p, ctypes.c_void_p, wintypes.DWORD, ctypes.POINTER(Blob)]
crypt.CryptUnprotectData.restype = wintypes.BOOL
kernel = ctypes.WinDLL('Kernel32.dll')
kernel.LocalFree.argtypes = [ctypes.c_void_p]
encrypted = (support / 'flutter_secure_storage.dat').read_bytes()
buffer = (ctypes.c_ubyte * len(encrypted)).from_buffer_copy(encrypted)
source_blob, plain_blob = Blob(len(encrypted), buffer), Blob()
if not crypt.CryptUnprotectData(ctypes.byref(source_blob), None, None, None, None, 0, ctypes.byref(plain_blob)):
    raise RuntimeError('Time manager secure storage unavailable')
try:
    app_store = json.loads(ctypes.string_at(plain_blob.data, plain_blob.length))
finally:
    kernel.LocalFree(plain_blob.data)

def stored(name):
    return json.loads(app_store[name])

def request(path, token=None, body=None, app_version='0.2.37', schema='52'):
    headers = {'Content-Type': 'application/json', 'X-TTM-App-Version': app_version, 'X-TTM-Schema': schema}
    if token:
        headers['Authorization'] = 'Bearer ' + token
    req = urllib.request.Request(base + path, headers=headers,
                                 data=json.dumps(body).encode() if body is not None else None)
    with urllib.request.urlopen(req, timeout=60) as response:
        return json.load(response)

offline_key = 'ttm.offline.' + origin + '.' + user_id
token = stored(offline_key)['token'] if offline_key in app_store else None
try:
    if token is None:
        raise urllib.error.HTTPError(base, 401, 'No cached session', {}, None)
    status = request('/v2/rule-migration/status', token)
except urllib.error.HTTPError as error:
    if error.code != 401:
        raise
    login = stored('ttm.login.' + origin)
    session = request('/v1/login', body={'identifier': login['email'], 'password': login['password']})
    if session['userId'] != user_id:
        raise RuntimeError('Saved account differs from expected workspace')
    token = session['token']
    status = request('/v2/rule-migration/status', token)

catalog = request('/v1/rule-catalog', token)
if len(catalog['packages']) != 4:
    raise RuntimeError('Expected four published official rule packages')
public = Ed25519PublicKey.from_public_bytes(base64.b64decode('IsoZOvrIIP8t8dDRDHFPmwoAE3junzVES56lZebVtWQ='))
packages = []
for entry in catalog['packages']:
    package = request('/v1/rule-packages/' + entry['id'] + '/' + entry['version'], token)
    if hashlib.sha256(package['content'].encode()).hexdigest() != package['contentHash']:
        raise RuntimeError('Rule package digest mismatch')
    signature = next(s for s in package['signatures'] if s['keyId'] == 'ed25519:4707a931a2d44aa9')
    statement = {'alg': 'ed25519', 'contentHash': package['contentHash'], 'format': 'ttm-rule-signature-v1',
                 'keyId': signature['keyId'], 'packageId': package['id'], 'version': package['version']}
    public.verify(base64.b64decode(signature['signature']), json.dumps(statement, separators=(',', ':')).encode())
    packages.append(package)

output = root / 'packaging/phase2-production-verification'
output.mkdir(parents=True, exist_ok=True)
(output / 'official-packages.json').write_text(json.dumps(packages, ensure_ascii=False), encoding='utf-8')
dbpath = pathlib.Path.home() / 'Documents/TeacherTimeManager/accounts' / origin / user_id / 'data.db'
source = sqlite3.connect(dbpath.as_uri() + '?mode=ro', uri=True)
copy = sqlite3.connect(output / 'account-copy.db')
try:
    source.backup(copy)
    version = copy.execute('SELECT MAX(version) FROM schema_version').fetchone()[0]
    records = copy.execute('SELECT COUNT(*) FROM salary_records').fetchone()[0]
    modes = copy.execute('SELECT id,calc_mode FROM salary_institutions WHERE user_visible=1 ORDER BY id').fetchall()
    ledger = copy.execute("SELECT COUNT(*),COALESCE(SUM(amount_fen),0) FROM salary_ledger_entries WHERE entry_kind<>'reversal'").fetchone()
finally:
    copy.close()
    source.close()
safe_status = {k: status.get(k) for k in ['supported', 'stateVersion', 'lastOperation', 'compatibilityEndsOn', 'compatibility']}
safe_status['state'] = {k: status['state'].get(k) for k in ['status', 'effective_from', 'server_revision']} if status.get('state') else None
summary = {'authenticatedProductionAccount': True, 'verifiedOfficialPackages': len(packages),
                  'workspaceCopySchema': version, 'salaryRecordCount': records,
                  'localInstitutionModes': modes, 'localLedgerCountAndFen': ledger,
                  'migrationStatus': safe_status}
if status.get('state'):
    old_client = request('/v1/snapshot', token, app_version='0.2.34', schema='49')
    old_tables = old_client.get('pack', {}).get('tables', {})
    if not old_tables or 'salary_ledger_entries' in old_tables or 'rule_migration_state' in old_tables:
        raise RuntimeError('Old client schema isolation failed')
    if any('calc_mode' in row for row in old_tables.get('salary_institutions', [])):
        raise RuntimeError('Old client received framework-only columns')
    summary['oldClientSchemaIsolationVerified'] = True
    before_file = output / 'before-first-switch.db'
    if before_file.exists():
        old_db, new_db = sqlite3.connect(before_file), sqlite3.connect(output / 'account-copy.db')
        try:
            sql = 'SELECT id,calculated_amount,adjusted_amount,is_settled FROM salary_records ORDER BY id'
            if old_db.execute(sql).fetchall() != new_db.execute(sql).fetchall():
                raise RuntimeError('Original salary records changed')
            summary['originalSalaryRecordsUnchanged'] = True
        finally:
            old_db.close()
            new_db.close()
(output / 'final-verification.json').write_text(json.dumps(summary, ensure_ascii=False, indent=2), encoding='utf-8')
print(json.dumps(summary, ensure_ascii=False))
if '--commit' in sys.argv:
    child_env = dict(os.environ, TTM_PRODUCTION_VERIFY_DIR=str(output), TTM_PRODUCTION_TOKEN=token,
                     TTM_PRODUCTION_MIGRATION_COMMIT='1')
    result = subprocess.run(['D:/flutter/bin/flutter.bat', '--no-version-check', 'test', '--no-pub',
                             'tool/production_migration_verify_test.dart'],
                            cwd=root / 'app_flutter', env=child_env)
    sys.exit(result.returncode)
