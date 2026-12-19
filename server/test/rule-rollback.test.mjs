import {test} from 'node:test';
import assert from 'node:assert/strict';
import {mkdtempSync, rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createService} from '../src/server.mjs';
import {issueCodes, redeemCode} from '../src/membership.mjs';
import {DatabaseSync} from 'node:sqlite';
import {installRuleMigration} from '../src/rule-migration.mjs';

const HEADERS = {'X-TTM-App-Version': '0.2.37', 'X-TTM-Schema': '52'};

async function harness() {
  const directory = mkdtempSync(join(tmpdir(), 'ttm-rule-rollback-'));
  const now = Date.parse('2026-11-06T04:00:00.000Z');
  const service = createService({directory, clock: () => now});
  await new Promise(resolve => service.server.listen(0, '127.0.0.1', resolve));
  const base = `http://127.0.0.1:${service.server.address().port}`;
  const call = async (path, method = 'GET', data, token) => {
    const response = await fetch(base + path, {method,
      headers: {'Content-Type': 'application/json', 'X-TTM-Protocol': '2026-12-06', 'X-TTM-Platform': 'windows', 'X-TTM-Client-Now':String(now),'X-TTM-Server-Seen':String(now),...HEADERS, ...(token ? {Authorization: `Bearer ${token}`} : {})},
      body: data ? JSON.stringify(data) : undefined});
    return {status: response.status, body: await response.json()};
  };
  return {service, call, close: async () => { await service.close(); rmSync(directory, {recursive: true, force: true}); }};
}

test('operation table from task 11 is rebuilt once to accept rollback, rebind and forced switch, keeping its rows', () => {
  const db = new DatabaseSync(':memory:');
  db.exec(`CREATE TABLE users(id TEXT PRIMARY KEY); INSERT INTO users VALUES('u');
    CREATE TABLE rule_migration_operations(operation_id TEXT PRIMARY KEY, user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      kind TEXT NOT NULL CHECK(kind IN ('switch','legacy_import')), idempotency_key TEXT NOT NULL, device TEXT NOT NULL DEFAULT '',
      status TEXT NOT NULL CHECK(status IN ('prepared','committed','abandoned')), base_state_version INTEGER NOT NULL, digest TEXT, receipt TEXT,
      created INTEGER NOT NULL, updated INTEGER NOT NULL, committed_at INTEGER, UNIQUE(user_id,idempotency_key));
    INSERT INTO rule_migration_operations VALUES('mig-old','u','switch','k1','A','committed',0,'d','{}',1,1,1);`);
  installRuleMigration(db);
  installRuleMigration(db);
  db.prepare("INSERT INTO rule_migration_operations VALUES('mig-new','u','rollback','k2','A','prepared',1,NULL,NULL,2,2,NULL)").run();
  assert.deepEqual(db.prepare('SELECT operation_id,kind FROM rule_migration_operations ORDER BY created').all().map(r => [r.operation_id, r.kind]),
    [['mig-old', 'switch'], ['mig-new', 'rollback']]);
  assert.throws(() => db.prepare("INSERT INTO rule_migration_operations VALUES('mig-x','u','rollback','k3','A','prepared',1,NULL,NULL,3,3,NULL)").run(),
    /UNIQUE/, '每个账号同时只有一个准备中的操作');
  db.close();
});

test('rollback to the legacy algorithm is rejected after legacy institutions are retired', async () => {
  const h = await harness();
  try {
    const registered = await h.call('/v1/register', 'POST', {phone: '13849549444', realName: '回退用户', password: 'test-password-one'});
    const token = registered.body.token;
    const userId = registered.body.userId;
    redeemCode(h.service.db, userId, issueCodes(h.service.db, {days: 365})[0].code, Date.parse('2026-11-06T04:00:00.000Z'));
    const status = (await h.call('/v2/rule-migration/status', 'GET', undefined, token)).body;
    assert.equal(status.rollback, false);
    const closed = await h.call('/v2/rule-migration/begin', 'POST', {
      idempotencyKey: 'rollback-key-retired-01',
      stateVersion: status.stateVersion,
      kind: 'rollback',
    }, token);
    assert.deepEqual([closed.status, closed.body.code], [409, 'E_ROLLBACK_FORBIDDEN']);
    assert.match(String(closed.body.message ?? ''), /不能回退到旧算法/);
  } finally {
    await h.close();
  }
});
