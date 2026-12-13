import {test} from 'node:test';
import assert from 'node:assert/strict';
import {mkdtempSync, rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createService} from '../src/server.mjs';
import {issueCodes, redeemCode} from '../src/membership.mjs';

const NEW = {'X-TTM-App-Version': '0.2.35', 'X-TTM-Schema': '50'};

test('salary settle, correction and status routes are wired behind authentication', async () => {
  const directory = mkdtempSync(join(tmpdir(), 'ttm-salary-routes-'));
  const service = createService({directory});
  await new Promise(resolve => service.server.listen(0, '127.0.0.1', resolve));
  const base = `http://127.0.0.1:${service.server.address().port}`;
  const call = async (path, method = 'GET', data, token) => {
    const response = await fetch(base + path, {method,
      headers: {'Content-Type': 'application/json', 'X-TTM-Protocol': '2026-12-06', 'X-TTM-Platform': 'windows', 'X-TTM-Client-Now': String(Date.now()),
    'X-TTM-Server-Seen': String(Date.now()), ...NEW, ...(token ? {Authorization: `Bearer ${token}`} : {})},
      body: data ? JSON.stringify(data) : undefined});
    return {status: response.status, body: await response.json()};
  };
  try {
    assert.equal((await call('/v2/salary/status')).status, 401);
    assert.equal((await call('/v2/salary/settle', 'POST', {})).status, 401);
    assert.equal((await call('/v2/salary/corrections/confirm', 'POST', {})).status, 401);
    const account = await call('/v1/register', 'POST', {phone: '13849549111', realName: '测试用户', password: 'test-password-one'});
    redeemCode(service.db, account.body.userId, issueCodes(service.db, {days: 30})[0].code, Date.now());
    const status = await call('/v2/salary/status', 'GET', undefined, account.body.token);
    assert.equal(status.status, 200);
    assert.notEqual((await call('/v2/salary/settle', 'POST', {}, account.body.token)).status, 404);
    assert.notEqual((await call('/v2/salary/corrections/confirm', 'POST', {}, account.body.token)).status, 404);
  } finally {
    await service.close();
    rmSync(directory, {recursive: true, force: true});
  }
});
