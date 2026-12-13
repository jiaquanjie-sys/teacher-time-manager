import {test} from 'node:test';
import assert from 'node:assert/strict';
import {mkdtempSync, rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createService} from '../src/server.mjs';
import {createAdministrator} from '../src/admin-web.mjs';

const NEW = {'X-TTM-App-Version': '0.2.37', 'X-TTM-Schema': '52'};

test('rule submission client routes and the admin review page are wired into the service', async () => {
  const directory = mkdtempSync(join(tmpdir(), 'ttm-submission-routes-'));
  const service = createService({directory});
  await new Promise(resolve => service.server.listen(0, '127.0.0.1', resolve));
  const base = `http://127.0.0.1:${service.server.address().port}`;
  const call = async (path, {method = 'GET', data, token, headers = {}} = {}) => {
    const response = await fetch(base + path, {method,
      headers: {'Content-Type': 'application/json', 'X-TTM-Protocol': '2026-12-06', 'X-TTM-Platform': 'windows', 'X-TTM-Client-Now': String(Date.now()), ...NEW, ...(token ? {Authorization: `Bearer ${token}`} : {}),
    'X-TTM-Server-Seen': String(Date.now()), ...headers},
      body: data ? JSON.stringify(data) : undefined});
    const text = await response.text();
    return {status: response.status, text, body: text.startsWith('{') ? JSON.parse(text) : null, cookie: response.headers.get('set-cookie')};
  };
  try {
    assert.equal((await call('/v1/rule-submissions')).status, 401);
    const account = await call('/v1/register', {method: 'POST', data: {phone: '13849549222', realName: '投稿用户', password: 'test-password-one'}});
    const mine = await call('/v1/rule-submissions', {token: account.body.token});
    assert.equal(mine.status, 200);
    assert.notEqual((await call('/v1/rule-submissions', {method: 'POST', data: {}, token: account.body.token})).status, 404);

    const page = await call('/admin/rule-submissions.js');
    assert.equal(page.status, 200);
    assert.match(page.text, /renderRuleSubmissions/);
    assert.match((await call('/admin/')).text, /data-view="rule-submissions"/);
    assert.equal((await call('/admin/api/rules/submissions')).status, 401);
    await createAdministrator(service.db, 'owner', 'long-admin-password');
    const login = await call('/admin/api/login', {method: 'POST', data: {username: 'owner', password: 'long-admin-password'}});
    const cookie = login.cookie.split(';')[0];
    const queue = await call('/admin/api/rules/submissions', {headers: {Cookie: cookie}});
    assert.equal(queue.status, 200);
  } finally {
    await service.close();
    rmSync(directory, {recursive: true, force: true});
  }
});
