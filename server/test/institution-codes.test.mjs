import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createService } from '../src/server.mjs';
import { allocateInstitutionCode } from '../src/institution-codes.mjs';

async function start() {
  const directory = mkdtempSync(join(tmpdir(), 'ttm-codes-'));
  const now = 1_700_000_000_000;
  const service = createService({ directory, clock: () => now });
  await new Promise(resolve => service.server.listen(0, '127.0.0.1', resolve));
  const base = `http://127.0.0.1:${service.server.address().port}`;
  const headers = {
    'Content-Type': 'application/json',
    'X-TTM-Protocol': '2026-12-06',
    'X-TTM-Platform': 'windows',
    'X-TTM-Client-Now': String(now),
    'X-TTM-Server-Seen': String(now),
  };
  const call = (path, body, extra = {}) => fetch(base + path, {
    method: 'POST',
    headers: { ...headers, ...extra },
    body: JSON.stringify(body),
  }).then(async response => ({ status: response.status, data: await response.json() }));
  return { call, service, close: async () => { await service.close(); rmSync(directory, { recursive: true, force: true }); } };
}

test('an institution code is allocated once and is not reused', async () => {
  const { call, service, close } = await start();
  try {
    const registered = await call('/v1/register', { phone: '13800000992', realName: '编号用户', password: 'long-user-password' });
    assert.equal(registered.status, 201);
    const auth = { Authorization: `Bearer ${registered.data.token}` };
    const first = await call('/v1/institution-codes', { requestId: 'request-0001', name: '文小星' }, auth);
    assert.equal(first.status, 200);
    assert.equal(first.data.code.length, 8);
    assert.equal(first.data.replay, false);
    const created = JSON.parse(service.db.prepare('SELECT payload FROM snapshots WHERE user_id=?').get(registered.data.userId).payload);
    const institution = created.tables.salary_institutions.find(row => row.id === first.data.instanceId);
    assert.equal(institution.public_code, first.data.code);
    assert.equal(institution.name, '文小星');
    assert.equal(institution.calc_mode, 'rules');
    const again = await call('/v1/institution-codes', { requestId: 'request-0001', name: '文小星' }, auth);
    assert.deepEqual([again.data.code, again.data.instanceId, again.data.replay], [first.data.code, first.data.instanceId, true]);
    const second = await call('/v1/institution-codes', { requestId: 'request-0002', name: '另一所' }, auth);
    assert.notEqual(second.data.code, first.data.code);
    const rows = service.db.prepare('SELECT code, state FROM institution_code_reservations ORDER BY request_id').all();
    assert.equal(rows.length, 2);
    assert.deepEqual(rows.map(row => row.state), ['bound', 'bound']);
    service.db.prepare('INSERT INTO snapshots(user_id, revision, payload) VALUES(?,?,?) ON CONFLICT(user_id) DO UPDATE SET payload=excluded.payload').run(
      registered.data.userId, 1, JSON.stringify({ tables: { salary_institutions: [{ public_code: '23456789' }] } }));
    assert.throws(
      () => allocateInstitutionCode(service.db, registered.data.userId, { requestId: 'request-0008', name: '已占用' }, 1_700_000_000_000, () => '23456789'),
      error => error.status === 503 && error.code === 'E_CODE',
    );
    let attempt = 0;
    const issued = allocateInstitutionCode(service.db, registered.data.userId, { requestId: 'request-0009', name: '新的' }, 1_700_000_000_000, () => {
      attempt += 1;
      return attempt === 1 ? '23456789' : 'ABCDEFGH';
    });
    assert.equal(issued.code, 'ABCDEFGH');
    assert.equal(issued.replay, false);
  } finally { await close(); }
});
