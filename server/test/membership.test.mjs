import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createService } from '../src/server.mjs';
import { issueCodes, redeemCode, membership, setSuspended, revokeCode, claimTrial, claimExpiryReminder } from '../src/membership.mjs';

test('redemption is once-only, binds account, stacks renewals and respects suspension', async () => {
  const directory = mkdtempSync(join(tmpdir(),'ttm-member-'));
  const service = createService({directory});
  const db = service.db;
  try {
    db.prepare('INSERT INTO users VALUES(?,?,?,?)').run('a','a@example.com','salt','hash');
    db.prepare('INSERT INTO users VALUES(?,?,?,?)').run('b','b@example.com','salt','hash');
    const codes = issueCodes(db,{days:30,count:4,now:100});
    const first = redeemCode(db,'a',codes[0].code.toLowerCase(),1000);
    assert.equal(first.expiresAt,1000+30*86400000);
    assert.equal(membership(db,'b',1000).active,false);
    assert.throws(()=>redeemCode(db,'b',codes[0].code,1000),/已使用/);
    const renewed = redeemCode(db,'a',codes[1].code,2000);
    assert.equal(renewed.expiresAt,1000+60*86400000);
    assert.equal(membership(db,'a',renewed.expiresAt).active,false);
    const late = redeemCode(db,'a',codes[2].code,renewed.expiresAt+100);
    assert.equal(late.expiresAt,renewed.expiresAt+100+30*86400000);
    setSuspended(db,'a@example.com',true,'refund',3000);
    assert.equal(membership(db,'a',3000).active,false);
    assert.throws(()=>redeemCode(db,'a',codes[3].code,3000),/停用/);
    assert.equal(db.prepare('SELECT redeemed_by FROM activation_codes WHERE id=?').get(codes[3].id).redeemed_by,null);
    setSuspended(db,'a@example.com',false,'resume',3001);
    assert.equal(membership(db,'a',3001).expiresAt,late.expiresAt);
    assert.equal(membership(db,'a',3001).active,true);
    revokeCode(db,codes[3].id,3002);
    assert.throws(()=>redeemCode(db,'a',codes[3].code,3003),/停用/);
    assert.throws(()=>revokeCode(db,codes[0].id,3003),/已兑换/);
    const stored = db.prepare('SELECT code_hash FROM activation_codes').all();
    assert.ok(stored.every(r=>!codes.some(c=>r.code_hash===c.code)));
    assert.equal(db.prepare("SELECT COUNT(*) AS n FROM membership_events WHERE kind='redeem'").get().n,3);
  } finally { await service.close(); rmSync(directory,{recursive:true,force:true}); }
});

test('API independently blocks unpaid, expired and suspended uploads while allowing download', async () => {
  const directory = mkdtempSync(join(tmpdir(),'ttm-member-api-'));
  let now = 1000;
  const service = createService({directory,clock:()=>now});
  await new Promise(resolve=>service.server.listen(0,'127.0.0.1',resolve));
  const base = `http://127.0.0.1:${service.server.address().port}`;
  let token;
  async function call(path,method='GET',payload) {
    const res = await fetch(base+path,{method,headers:{'Content-Type':'application/json','X-TTM-Protocol':'2026-12-06','X-TTM-Platform':'windows','X-TTM-Client-Now':String(now),'X-TTM-Server-Seen':String(now),...(token?{Authorization:`Bearer ${token}`}:{})},body:payload?JSON.stringify(payload):undefined});
    return {status:res.status,body:await res.json()};
  }
  try {
    const user = await call('/v1/register','POST',{phone:'13862843023',realName:'测试用户',email:'member@example.com',password:'password-long'});
    token=user.body.token;
    assert.equal((await call('/v1/membership')).body.expiresAt,now+30*86400000);
    service.db.prepare('UPDATE memberships SET expires=? WHERE user_id=?').run(now,user.body.userId);
    const payload={revision:0,pack:{format:'teacher-time-manager-datapack',version:2,tables:{},files:{}}};
    assert.equal((await call('/v1/snapshot','PUT',payload)).status,403);
    const code=issueCodes(service.db,{days:30,now})[0].code;
    assert.equal((await call('/v1/membership/redeem','POST',{code})).body.active,true);
    assert.equal((await call('/v1/snapshot','PUT',payload)).status,200);
    const extra = issueCodes(service.db,{days:30,now})[0].code;
    const parallel = await Promise.all([call('/v1/membership/redeem','POST',{code:extra}),call('/v1/membership/redeem','POST',{code:extra})]);
    assert.deepEqual(parallel.map(r=>r.status).sort(),[200,400]);
    assert.equal((await call('/v1/membership')).body.expiresAt,now+60*86400000);
    setSuspended(service.db,'member@example.com',true,'refund',now);
    assert.equal((await call('/v1/snapshot','PUT',{...payload,revision:1})).status,403);
    assert.equal((await call('/v1/snapshot')).body.revision,1);
    setSuspended(service.db,'member@example.com',false,'',now);
    service.db.prepare('UPDATE memberships SET expires=?').run(now);
    assert.equal((await call('/v1/membership')).body.active,false);
    assert.equal((await call('/v1/snapshot','PUT',{...payload,revision:1})).status,403);
    assert.equal((await call('/v1/snapshot')).status,200);
    assert.equal((await call('/v1/membership/redeem','POST',{code})).status,400);
    assert.equal((await call('/v1/membership/redeem','POST',{code:'invalid'})).status,400);
  } finally { await service.close(); rmSync(directory,{recursive:true,force:true}); }
});

test('free trial is idempotent and expiry reminder is once per server day', async () => {
  const directory = mkdtempSync(join(tmpdir(),'ttm-trial-'));
  const service = createService({directory});
  const db=service.db; const day=86400000;
  try {
    db.prepare('INSERT INTO users VALUES(?,?,?,?)').run('trial','trial@example.com','salt','hash');
    assert.equal(claimTrial(db,'trial',0).expiresAt,30*day);
    assert.equal(claimTrial(db,'trial',day).expiresAt,30*day);
    assert.equal(claimTrial(db,'trial',31*day).expiresAt,30*day);
    assert.equal(membership(db,'trial',31*day).trialEligible,false);
    assert.equal(claimExpiryReminder(db,'trial',22*day).show,false);
    assert.equal(claimExpiryReminder(db,'trial',23*day).show,true);
    assert.equal(claimExpiryReminder(db,'trial',23*day+1000).show,false);
    assert.equal(claimExpiryReminder(db,'trial',24*day).show,true);
    assert.equal(claimExpiryReminder(db,'trial',30*day).show,false);
  } finally { await service.close(); rmSync(directory,{recursive:true,force:true}); }
});
