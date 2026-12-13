import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createService } from '../src/server.mjs';
import { issueCodes, redeemCode } from '../src/membership.mjs';

test('accounts isolate snapshots, reject stale writes, persist data and revoke logout', async () => {
  const directory = mkdtempSync(join(tmpdir(),'ttm-cloud-'));
  let service = createService({ directory });
  async function listen() { await new Promise(resolve => service.server.listen(0,'127.0.0.1',resolve)); }
  await listen();
  async function call(path, method='GET', data, token) {
    const response = await fetch(`http://127.0.0.1:${service.server.address().port}${path}`, {
      method, headers: { 'Content-Type':'application/json', 'X-TTM-Protocol':'2026-12-06', 'X-TTM-Platform':'windows', 'X-TTM-Client-Now':String(Date.now()),'X-TTM-Server-Seen':String(Date.now()), ...(token ? { Authorization:`Bearer ${token}` } : {}) },
      body: data ? JSON.stringify(data) : undefined,
    });
    return { status:response.status, body:await response.json() };
  }
  try {
    const a = await call('/v1/register','POST',{phone:'13849549093',realName:'测试用户',email:'one@example.com',password:'test-password-one'});
    const b = await call('/v1/register','POST',{phone:'13840560552',realName:'测试用户',email:'two@example.com',password:'test-password-two'});
    assert.equal(a.status,201); assert.equal(b.status,201);
    const code = issueCodes(service.db,{days:30})[0].code;
    redeemCode(service.db,a.body.userId,code,Date.now());
    assert.equal((await call('/v1/snapshot')).status,401);
    assert.equal((await call('/v1/login','POST',{phone:'13849549093',realName:'测试用户',email:'one@example.com',password:'wrong-password'})).status,401);
    const pack = {format:'teacher-time-manager-datapack',version:2,tables:{semesters:[{id:'semester',name:'private',start_date:'2026-08-31',end_date:'2027-01-17',week1_start_date:'2026-08-31',total_teaching_weeks:18}]},files:{}};
    assert.equal((await call('/v1/snapshot','PUT',{revision:0,pack},a.body.token)).body.revision,1);
    assert.equal((await call('/v1/snapshot','GET',undefined,b.body.token)).body.pack,null);
    assert.equal((await call('/v1/snapshot','PUT',{revision:0,pack},a.body.token)).status,409);
    assert.equal((await call('/v1/snapshot','GET',undefined,a.body.token)).body.pack.tables.semesters[0].name,'private');
    assert.equal((await call('/v1/register','POST',{phone:'13849549093',realName:'测试用户',email:'ONE@example.com',password:'test-password-one'})).status,409);
    await service.close();
    service = createService({ directory }); await listen();
    const login = await call('/v1/login','POST',{phone:'13849549093',realName:'测试用户',email:'one@example.com',password:'test-password-one'});
    assert.equal(login.status,200);
    assert.equal((await call('/v1/snapshot','GET',undefined,login.body.token)).body.revision,1);
    await call('/v1/logout','POST',{},login.body.token);
    assert.equal((await call('/v1/snapshot','GET',undefined,login.body.token)).status,401);
  } finally { await service.close(); rmSync(directory,{recursive:true,force:true}); }
});

test('closed registration, malformed body and session expiry are enforced', async () => {
  const directory = mkdtempSync(join(tmpdir(),'ttm-cloud-'));
  let now = 0;
  const service = createService({ directory, registration:false, clock:()=>now });
  await new Promise(resolve => service.server.listen(0,'127.0.0.1',resolve));
  const url = `http://127.0.0.1:${service.server.address().port}`;
  try {
    const opened = {'Content-Type':'application/json','X-TTM-Protocol':'2026-12-06','X-TTM-Platform':'windows','X-TTM-Client-Now':String(now)};
    assert.equal((await fetch(`${url}/v1/register`,{method:'POST',headers:opened,body:JSON.stringify({phone:'13845272317',realName:'测试用户',email:'a@example.com',password:'password-long'})})).status,403);
    assert.equal((await fetch(`${url}/v1/login`,{method:'POST',headers:opened,body:'invalid'})).status,400);
    service.db.prepare('INSERT INTO users VALUES(?,?,?,?)').run('test','test@example.com','salt','00');
    const { createHash } = await import('node:crypto');
    const token = 'a'.repeat(64);
    service.db.prepare('INSERT INTO sessions(token_hash,user_id,expires,platform,device_class) VALUES(?,?,?,?,?)').run(createHash('sha256').update(token).digest('hex'),'test',10,'windows','pc');
    now = 11;
    assert.equal((await fetch(`${url}/v1/snapshot`,{headers:{Authorization:`Bearer ${token}`}})).status,401);
  } finally { await service.close(); rmSync(directory,{recursive:true,force:true}); }
});
