import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createService } from '../src/server.mjs';
import { SKEW_LIMIT_MS } from '../src/protocol-session.mjs';

async function start() {
  const directory = mkdtempSync(join(tmpdir(), 'ttm-protocol-'));
  let now = 1_700_000_000_000;
  const service = createService({ directory, clock: () => now });
  await new Promise(resolve => service.server.listen(0, '127.0.0.1', resolve));
  const base = `http://127.0.0.1:${service.server.address().port}`;
  const call = (path, body, headers) => fetch(base + path, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', ...headers },
    body: JSON.stringify(body),
  }).then(async response => ({ status: response.status, data: await response.json() }));
  const client = (platform, skew = 0) => ({
    'X-TTM-Protocol': '2026-12-06',
    'X-TTM-Platform': platform,
    'X-TTM-Client-Now':String(now + skew),'X-TTM-Server-Seen':String(now + skew),
  });
  return {
    call, client, service,
    setNow(value) { now = value; },
    close: async () => { await service.close(); rmSync(directory, { recursive: true, force: true }); },
  };
}

const account = { phone: '13800000991', realName: '协议用户', password: 'long-user-password' };

test('login without the protocol generation is told to update', async () => {
  const { call, close } = await start();
  try {
    const rejected = await call('/v1/register', account, {});
    assert.equal(rejected.status, 426);
    assert.equal(rejected.data.code, 'E_PROTOCOL');
  } finally { await close(); }
});

test('a new PC login removes the previous PC session and a phone can stay online', async () => {
  const { call, client, close } = await start();
  try {
    const first = await call('/v1/register', account, client('windows'));
    assert.equal(first.status, 201);
    const phone = await call('/v1/login', account, client('android'));
    assert.equal(phone.status, 200);
    const second = await call('/v1/login', account, client('macos'));
    assert.equal(second.status, 200);
    const stale = await call('/v1/logout', {}, { ...client('windows'), Authorization: `Bearer ${first.data.token}` });
    assert.equal(stale.status, 401);
    const kept = await call('/v1/logout', {}, { ...client('android'), Authorization: `Bearer ${phone.data.token}` });
    assert.equal(kept.status, 200);
  } finally { await close(); }
});

test('clock skew allows five minutes and rejects a larger gap', async () => {
  const { call, client, close } = await start();
  try {
    assert.equal((await call('/v1/register', account, client('windows', SKEW_LIMIT_MS))).status, 201);
    const late = await call('/v1/login', account, client('windows', SKEW_LIMIT_MS + 1));
    assert.equal(late.status, 409);
    assert.equal(late.data.code, 'E_CLOCK_SKEW');
  } finally { await close(); }
});

test('a stale or missing server-seen token is rejected on writes', async () => {
  const { call, client, close } = await start();
  try {
    const registered = await call('/v1/register', account, client('windows'));
    assert.equal(registered.status, 201);
    const auth = { Authorization: `Bearer ${registered.data.token}` };
    const missing = await call('/v1/logout', {}, {
      'X-TTM-Protocol': '2026-12-06',
      'X-TTM-Platform': 'windows',
      'X-TTM-Client-Now': '1700000000000',
      ...auth,
    });
    assert.equal(missing.status, 409);
    assert.equal(missing.data.code, 'E_CLOCK_STALE');
    const stale = await call('/v1/logout', {}, {
      ...client('windows'),
      ...auth,
      'X-TTM-Server-Seen': '1',
    });
    assert.equal(stale.status, 409);
    assert.equal(stale.data.code, 'E_CLOCK_STALE');
  } finally { await close(); }
});
