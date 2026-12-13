import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createService } from '../src/server.mjs';
import { installMobilePush } from '../src/mobile-push.mjs';

test('push registrations isolate accounts, coalesce revisions, retry and revoke on logout', async () => {
  const directory = mkdtempSync(join(tmpdir(), 'ttm-mobile-push-'));
  let now = Date.now(), fail = false;
  const deliveries = [];
  const service = createService({ directory, clock: () => now,
    pushSender: async (token, revision) => { if(fail)throw Error('offline');deliveries.push({token,revision});return 'sent'; } });
  await new Promise(resolve => service.server.listen(0, '127.0.0.1', resolve));
  const call = async (path, method = 'GET', data, token) => {
    const r = await fetch(`http://127.0.0.1:${service.server.address().port}${path}`, {
      method, headers: { 'Content-Type': 'application/json', 'X-TTM-Protocol': '2026-12-06', 'X-TTM-Platform': 'windows', 'X-TTM-Client-Now':String(now),'X-TTM-Server-Seen':String(now),...(token ? {Authorization:`Bearer ${token}`} : {}) },
      body: data ? JSON.stringify(data) : undefined });
    return { status: r.status, body: await r.json() };
  };
  try {
    const a = (await call('/v1/register','POST',{phone:'13800001901',realName:'推送甲',password:'mobile-password-a'})).body;
    const b = (await call('/v1/register','POST',{phone:'13800001902',realName:'推送乙',password:'mobile-password-b'})).body;
    const deviceA='device-a-token-1234567890',deviceB='device-b-token-1234567890';
    assert.equal((await call('/v1/mobile/push','POST',{token:deviceA})).status,401);
    assert.equal((await call('/v1/mobile/push','POST',{token:'bad'},a.token)).status,400);
    assert.equal((await call('/v1/mobile/push','POST',{token:deviceA},a.token)).body.enabled,true);
    await call('/v1/mobile/push','POST',{token:deviceB},b.token);
    service.db.prepare('INSERT INTO snapshots VALUES(?,?,?)').run(a.userId,3,'{}');
    await service.mobilePush.pump();
    assert.deepEqual(deliveries,[{token:deviceA,revision:3}]);
    await service.mobilePush.pump();assert.equal(deliveries.length,1);
    service.db.prepare('UPDATE snapshots SET revision=5 WHERE user_id=?').run(a.userId);
    fail=true;await service.mobilePush.pump();assert.equal(deliveries.length,1);
    assert.equal(service.db.prepare('SELECT revision FROM mobile_push_devices WHERE token=?').get(deviceA).revision,3);
    fail=false;now+=31000;await service.mobilePush.pump();
    assert.deepEqual(deliveries.at(-1),{token:deviceA,revision:5});
    // One device's logout must not revoke another desktop/mobile session.
    const other=(await call('/v1/login','POST',{identifier:'13800001901',password:'mobile-password-a'})).body;
    await call('/v1/logout','POST',{},a.token);
    assert.equal(service.db.prepare('SELECT count(*) n FROM mobile_push_devices WHERE token=?').get(deviceA).n,0);
    assert.equal((await call('/v1/snapshot','GET',undefined,other.token)).status,200);
    assert.equal(service.db.prepare('SELECT count(*) n FROM mobile_push_devices WHERE token=?').get(deviceB).n,1);
    await call('/v1/mobile/push','DELETE',undefined,b.token);
    assert.equal(service.db.prepare('SELECT count(*) n FROM mobile_push_devices').get().n,0);
  } finally {await service.close();rmSync(directory,{recursive:true,force:true});}
});

test('push remains optional; expired sessions receive no messages', async () => {
  const directory=mkdtempSync(join(tmpdir(),'ttm-mobile-expiry-'));
  const service=createService({directory,pushSender:null});
  await new Promise(resolve=>service.server.listen(0,'127.0.0.1',resolve));
  try {
    service.db.prepare('INSERT INTO users VALUES(?,?,?,?)').run('u','push@example.com','s','00');
    service.db.prepare('INSERT INTO sessions(token_hash,user_id,expires,platform,device_class) VALUES(?,?,?,?,?)').run('s','u',0,'android','phone');
    assert.deepEqual(service.mobilePush.register('u','s','expired-device-1234567890'),{enabled:false});
    service.db.prepare('INSERT INTO snapshots VALUES(?,?,?)').run('u',1,'{}');
    let deliveries=0;
    const enabled=installMobilePush(service.db,{sender:async()=>{deliveries++;return 'sent';}});
    try {await enabled.pump();assert.equal(deliveries,0);} finally {await enabled.close();}
    assert.equal(service.db.prepare('SELECT revision FROM mobile_push_devices').get().revision,0);
  } finally {await service.close();rmSync(directory,{recursive:true,force:true});}
});
