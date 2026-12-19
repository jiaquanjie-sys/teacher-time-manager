import {test} from 'node:test';
import assert from 'node:assert/strict';
import {mkdtempSync,rmSync,readFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {createService} from '../src/server.mjs';
import {configureSalaryLedger} from '../src/record-sync.mjs';
import {validatePack} from '../src/data-transfers.mjs';
import {installUpdates} from '../src/updates.mjs';
import {deleteAccount} from '../src/delete-account.mjs';
import {issueCodes,redeemCode} from '../src/membership.mjs';

const root = new URL('../../', import.meta.url);
const manifest = JSON.parse(readFileSync(new URL('migrations/manifest.json', root), 'utf8')).migrations;
const contract = JSON.parse(readFileSync(new URL('../src/data-pack-tables.json', import.meta.url), 'utf8'));
const syncConfig = JSON.parse(readFileSync(new URL('../src/sync-schema.json', import.meta.url), 'utf8'));
const versionOf = path => Number(path.split('/').at(-1).split('_')[0]);
function schemaAt(version) {
  const db = new DatabaseSync(':memory:');
  for (const path of manifest) if (versionOf(path) <= version) db.exec(readFileSync(new URL(path, root), 'utf8'));
  const tables = new Map();
  for (const {name} of db.prepare("SELECT name FROM sqlite_master WHERE type='table'").all()) {
    tables.set(name, db.prepare(`PRAGMA table_info("${name}")`).all());
  }
  db.close();
  return tables;
}

test('every synced table and column added after the oldest schema is registered, additive and nullable or defaulted', () => {
  const synced = new Set(contract.tables);
  const expected = {};
  for (let v = syncConfig.oldestSchema + 1; v <= contract.schemaVersion; v++) {
    const before = schemaAt(v - 1), after = schemaAt(v);
    const tables = [], columns = {};
    for (const [name, cols] of after) {
      if (!synced.has(name)) continue;
      if (!before.has(name)) { tables.push(name); continue; }
      const old = new Set(before.get(name).map(c => c.name));
      assert.ok([...old].every(c => cols.some(n => n.name === c)), `${name} 不得删列或改名`);
      const added = cols.filter(c => !old.has(c.name));
      for (const c of added) assert.ok(!c.notnull || c.dflt_value != null, `${name}.${c.name} 必须可空或带默认值`);
      if (added.length) columns[name] = added.map(c => c.name).sort();
    }
    if (tables.length || Object.keys(columns).length) expected[v] = {tables: tables.sort(), columns};
  }
  const actual = Object.fromEntries(Object.entries(syncConfig.additions).map(([v, a]) => [v, {
    tables: [...(a.tables ?? [])].sort(),
    columns: Object.fromEntries(Object.entries(a.columns ?? {}).map(([t, cs]) => [t, [...cs].sort()]))}]));
  assert.deepEqual(actual, expected);
  assert.equal(Math.max(...Object.values(syncConfig.apps)), contract.schemaVersion);
});

async function start() {
  const directory = mkdtempSync(join(tmpdir(), 'ttm-rule-framework-'));
  const service = createService({directory});
  await new Promise(resolve => service.server.listen(0, '127.0.0.1', resolve));
  const call = async (path, method = 'GET', data, token, headers = {}) => {
    const response = await fetch(`http://127.0.0.1:${service.server.address().port}${path}`, {method,
      headers: {'Content-Type': 'application/json', 'X-TTM-Protocol': '2026-12-06', 'X-TTM-Platform': 'windows', 'X-TTM-Client-Now': String(Date.now()), ...(token ? {Authorization: `Bearer ${token}`} : {}),
    'X-TTM-Server-Seen': String(Date.now()), ...headers}, body: data ? JSON.stringify(data) : undefined});
    return {status: response.status, body: await response.json()};
  };
  const account = await call('/v1/register', 'POST', {phone: '13849549095', realName: '测试用户', password: 'test-password-one'});
  redeemCode(service.db, account.body.userId, issueCodes(service.db, {days: 30})[0].code, Date.now());
  return {service, call, token: account.body.token, userId: account.body.userId,
    close: async () => { await service.close(); rmSync(directory, {recursive: true, force: true}); }};
}
const OLD = {'X-TTM-App-Version': '0.2.34', 'X-TTM-Schema': '49'};
const NEW = {'X-TTM-App-Version': '0.2.35', 'X-TTM-Schema': '50'};
const institution = (extra = {}) => ({id: 'inst-default', name: '文小星', teacher_name: '', is_default: 1, overtime_bonus_enabled: 0, overtime_bonus_per_hour: 0,
  overtime_bonus_scope: 'excess_only', monthly_hour_quota: null, created_at: '2026-11-01', updated_at: '2026-11-01', complex_salary_rule_json: '',
  lesson_duration_presets: '40,45,60,80,90,120', student_hour_bonus_rule_json: null, salary_rule_kind: 'parttime_fulltime', ...extra});
const ledger = (id, extra = {}) => ({id, source_type: 'session', source_id: 's1', calculation_scope: 'institution', scope_id: 'inst-default', period_key: '2026-11',
  line_id: 'regular', entry_kind: 'normal', amount_fen: 18000, revision_id: 'rev-1', status: 'confirmed', reverses_entry_id: null, reason: '',
  calculation_hash: '', output_hash: '', server_revision: 1, confirmed_at: '2026-11-02T00:00:00Z', settled_at: null, created_at: '2026-11-02T00:00:00Z', ...extra});

test('bootstrap declares only the columns each client may capture; old clients never see framework data', async () => {
  const {service, call, token, close} = await start();
  configureSalaryLedger(service.db, {authority: 'server'});
  try {
    const pack = {format: 'teacher-time-manager-datapack', version: 2, schemaVersion: 50, files: {},
      tables: {salary_institutions: [institution({calc_mode: 'rules', user_visible: 1, official_institution_id: 'wxx'})], salary_ledger_entries: [ledger('l1')]}};
    assert.equal((await call('/v1/snapshot', 'PUT', {revision: 0, pack}, token, NEW)).status, 200);
    for (const headers of [{}, OLD, {'X-TTM-App-Version': '0.2.34', 'X-TTM-Schema': '50'}]) {
      const boot = (await call('/v2/sync/bootstrap', 'POST', {revision: 1}, token, headers)).body;
      assert.equal(boot.schema, 49);
      assert.equal('salary_ledger_entries' in boot.keys, false);
      assert.equal('salary_ledger_entries' in boot.columns, false);
      assert.deepEqual(Object.keys(boot.columns).sort(), Object.keys(boot.keys).sort());
      assert.ok(!boot.columns.salary_institutions.includes('calc_mode'));
      assert.ok(!boot.columns.tutoring_sessions.includes('institution_id'));
      assert.ok(boot.columns.salary_institutions.includes('salary_rule_kind'));
      assert.ok(!boot.columns.user_preferences.includes('llm_settings_json'));
      assert.deepEqual(boot.columns.sync_resources, ['name', 'content']);
      assert.ok(boot.records.every(r => r.table !== 'salary_ledger_entries' && !('calc_mode' in (r.row ?? {}))));
      const snapshot = (await call('/v1/snapshot', 'GET', undefined, token, headers)).body.pack;
      assert.equal('salary_ledger_entries' in snapshot.tables, false);
      assert.equal('calc_mode' in snapshot.tables.salary_institutions[0], false);
    }
    const boot = (await call('/v2/sync/bootstrap', 'POST', {revision: 1}, token, NEW)).body;
    assert.equal(boot.schema, 50);
    assert.ok(boot.columns.salary_institutions.includes('calc_mode'));
    assert.ok(boot.columns.salary_ledger_entries.includes('amount_fen'));
    assert.deepEqual(boot.keys.user_rule_packages, ['package_id', 'version']);
    assert.deepEqual(boot.keys.custom_field_values, ['definition_id', 'owner_type', 'owner_id']);

    // An old push without the new columns keeps them; a push carrying them is refused.
    const row = boot.records.find(r => r.table === 'salary_institutions');
    const op = (id, records) => ({generation: boot.generation, operationId: id.repeat(16), records});
    const {calc_mode, user_visible, official_institution_id, calculation_group_id, ...oldRow} = row.row;
    assert.equal((await call('/v2/sync/push', 'POST', op('a', [{table: 'salary_institutions', key: row.key, baseVersion: row.version, row: {...oldRow, teacher_name: '王老师'}}]), token)).status, 200);
    const kept = (await call('/v2/sync/bootstrap', 'POST', {revision: 2}, token, NEW)).body.records.find(r => r.table === 'salary_institutions');
    assert.deepEqual([kept.row.teacher_name, kept.row.calc_mode, kept.row.official_institution_id], ['王老师', 'rules', 'wxx']);
    // 0.2.34 on a migrated database re-queues whole rows with the new columns and
    // may carry rows of framework tables: both are dropped, the stored values stay,
    // and the receipt only holds what that client can see, so it settles.
    const oldPush = op('b', [{table: 'salary_institutions', key: row.key, baseVersion: kept.version, row: {...kept.row, calc_mode: 'legacy', user_visible: 0}},
      {table: 'salary_ledger_entries', key: '["l2"]', baseVersion: 0, row: ledger('l2')}]);
    const receipt = await call('/v2/sync/push', 'POST', oldPush, token, OLD);
    assert.equal(receipt.status, 200);
    assert.deepEqual(receipt.body.records.map(r => [r.table, r.version]), [['salary_institutions', kept.version]]);
    assert.ok(!('calc_mode' in receipt.body.records[0].row) && !('user_visible' in receipt.body.records[0].row));
    assert.deepEqual((await call('/v2/sync/push', 'POST', oldPush, token, OLD)).body, receipt.body);
    const stored = (await call('/v2/sync/bootstrap', 'POST', {revision: 3}, token, NEW)).body.records;
    assert.deepEqual([stored.find(r => r.table === 'salary_institutions').row.calc_mode, stored.find(r => r.table === 'salary_institutions').row.user_visible], ['rules', 1]);
    assert.equal(stored.some(r => r.key === '["l2"]'), false);
    const strange = await call('/v2/sync/push', 'POST', op('d', [{table: 'salary_institutions', key: row.key, baseVersion: kept.version, row: {...oldRow, unheard_of: 1}}]), token, OLD);
    assert.equal(strange.status, 400);
    assert.equal((await call('/v2/sync/push', 'POST', op('c', [{table: 'salary_ledger_entries', key: '["l2"]', baseVersion: 0, row: ledger('l2', {amount_fen: 500})}]), token, NEW)).status, 200);
    const oldPull = (await call('/v2/sync/pull', 'POST', {generation: boot.generation, cursor: 0}, token)).body;
    assert.ok(oldPull.changes.flatMap(c => c.records).every(r => r.table !== 'salary_ledger_entries' && !('calc_mode' in (r.row ?? {}))));
    const newPull = (await call('/v2/sync/pull', 'POST', {generation: boot.generation, cursor: 0}, token, NEW)).body;
    assert.ok(newPull.changes.flatMap(c => c.records).some(r => r.table === 'salary_ledger_entries'));
  } finally { await close(); }
});

test('data pack validation keeps framework tables and may remove orphaned salary history', () => {
  const tables = {
    salary_institutions: [institution({calc_mode: 'rules'})],
    institution_rule_revisions: [{id: 'rev-1', institution_id: 'inst-default', package_id: 'official.wxx', version: '1.0.0', package_source: 'official',
      content_hash: 'a'.repeat(64), params_snapshot: '{}', reason: '', created_at: '2026-11-01'}],
    institution_rule_effective_events: [{id: 'ev-1', institution_id: 'inst-default', stage: 'session', kind: 'apply', revision_id: 'rev-1',
      effective_from: '2026-11-01', effective_timezone: 'Asia/Shanghai', supersedes_event_id: null, reason: '', created_at: '2026-11-01'}],
    salary_ledger_entries: [ledger('l1'), ledger('l9', {entry_kind: 'reversal', amount_fen: -18000, reverses_entry_id: 'missing', reason: '纠错'})],
    custom_field_definitions: [{id: 'pkg:renewed:1', package_id: 'pkg', field_key: 'renewed', schema_version: 1, owner_type: 'student', value_type: 'bool',
      label: '是否续费', declaration: '{}', status: 'active', created_at: '2026-11-01', updated_at: '2026-11-01'}],
    custom_field_values: [{definition_id: 'pkg:renewed:1', owner_type: 'student', owner_id: 'c1', value: 'true', updated_at: '2026-11-01'}],
  };
  const normalized = JSON.parse(validatePack({format: 'teacher-time-manager-datapack', version: 2, schemaVersion: 50, files: {}, tables}));
  assert.deepEqual(normalized.cleanup.removed, {salary_ledger_entries: 1});
  assert.deepEqual(normalized.tables.salary_ledger_entries.map(r => r.id), ['l1']);
  assert.equal(normalized.tables.custom_field_values.length, 1);
  assert.throws(() => validatePack({format: 'teacher-time-manager-datapack', version: 2, files: {}, tables: {custom_field_definitions: [
    {...tables.custom_field_definitions[0], id: 'renewed'}]}}), /约束校验失败/);
});

test('rule catalog storage keeps published packages immutable and account data removable', async () => {
  const {service, userId, close} = await start();
  const db = service.db;
  try {
    db.prepare("INSERT INTO official_institutions VALUES('wxx','测试官方机构','active',1,1,1)").run();
    const insert = db.prepare('INSERT INTO rule_packages(id,version,official_institution_id,language,content,content_hash,signature,signing_key_id,status,update_policy,created,published_at) VALUES(?,?,?,?,?,?,?,?,?,?,?,?)');
    insert.run('official.wxx', '1.0.0', 'wxx', 1, '{}', 'a'.repeat(64), 'sig', 'k1', 'draft', 'optional', 1, null);
    db.prepare("UPDATE rule_packages SET content='{\"v\":1}' WHERE id='official.wxx'").run();
    db.prepare("UPDATE rule_packages SET status='published',published_at=2 WHERE id='official.wxx'").run();
    for (const sql of ["UPDATE rule_packages SET content='{}'", "UPDATE rule_packages SET update_policy='required'",
      "UPDATE rule_packages SET status='draft',published_at=NULL", 'DELETE FROM rule_packages']) {
      assert.throws(() => db.prepare(sql).run(), /不可修改|不可删除/, sql);
    }
    db.prepare("UPDATE rule_packages SET status='retired',retired_at=3").run();
    assert.throws(() => db.prepare("UPDATE rule_packages SET status='published',retired_at=NULL").run(), /不可修改/);
    assert.throws(() => insert.run('official.wxx', '1.0.0', 'wxx', 1, '{}', 'b'.repeat(64), 'sig', 'k1', 'draft', 'optional', 1, null), /UNIQUE|PRIMARY/);
    db.prepare("INSERT INTO account_rule_assignments VALUES(?,'official.wxx','1.0.0','2026-12',1)").run(userId);
    assert.throws(() => db.prepare("UPDATE account_rule_assignments SET effective_month='2027-01'").run(), /不可修改/);
    assert.throws(() => db.prepare("INSERT INTO account_rule_assignments VALUES(?,'official.wxx','9.9.9','2026-12',1)").run(userId), /FOREIGN KEY/);
    db.prepare("INSERT INTO shared_rule_packages(code,owner_id,package_id,version,content,content_hash,expires_at,created,updated) VALUES('S1',?,'u.pkg','1.0.0','{}','h',NULL,1,1)").run(userId);
    db.prepare("INSERT INTO rule_migration_reports(id,user_id,app_version,rule_language,created,result) VALUES('r1',?,'0.2.35',1,1,'consistent')").run(userId);
    db.prepare("INSERT INTO migration_backup_refs VALUES('b1',?,'op1','obj/1','h','k1',NULL,1)").run(userId);
    db.prepare("INSERT INTO migration_backup_access(ref_id,actor,action,created) VALUES('b1','user','upload',1)").run();
    const phone = db.prepare('SELECT phone FROM account_profiles WHERE user_id=?').get(userId).phone;
    db.exec('BEGIN IMMEDIATE');
    deleteAccount(db, {id: userId, confirmation: phone});
    db.exec('COMMIT');
    assert.equal(db.prepare('SELECT count(*) n FROM shared_rule_packages').get().n, 0);
    assert.equal(db.prepare('SELECT count(*) n FROM account_rule_assignments').get().n, 0);
    assert.equal(db.prepare('SELECT count(*) n FROM migration_backup_access').get().n, 0);
    assert.equal(db.prepare("SELECT user_id FROM rule_migration_reports WHERE id='r1'").get().user_id, null);
  } finally { await close(); }
});

test('release records carry force-install and minimum sync version beside the signed envelope', () => {
  const directory = mkdtempSync(join(tmpdir(), 'ttm-release-policy-'));
  const db = new DatabaseSync(':memory:');
  try {
    db.exec('CREATE TABLE app_releases(build INTEGER PRIMARY KEY,version TEXT NOT NULL,envelope TEXT NOT NULL,status TEXT NOT NULL,created INTEGER NOT NULL,published INTEGER)');
    db.prepare("INSERT INTO app_releases VALUES(36,'0.2.35',?,'published',1,2)").run(JSON.stringify({payload: 'p', signature: 's'}));
    const updates = installUpdates(db, directory, null);
    assert.deepEqual(updates.latest(), {release: {payload: 'p', signature: 's'}, forceInstall: false, minimumSyncVersion: null});
    assert.deepEqual(updates.setPolicy(36, {forceInstall: true, minimumSyncVersion: '0.2.35'}), {build: 36, forceInstall: true, minimumSyncVersion: '0.2.35'});
    assert.deepEqual(updates.latest(), {release: {payload: 'p', signature: 's'}, forceInstall: true, minimumSyncVersion: '0.2.35'});
    assert.equal(updates.setPolicy(36, {minimumSyncVersion: null}).forceInstall, true);
    for (const input of [{forceInstall: 'yes'}, {minimumSyncVersion: 'latest'}]) assert.throws(() => updates.setPolicy(36, input), /格式无效/);
    assert.throws(() => updates.setPolicy(99, {}), /版本不存在/);
    installUpdates(db, directory, null);
  } finally { db.close(); rmSync(directory, {recursive: true, force: true}); }
});
