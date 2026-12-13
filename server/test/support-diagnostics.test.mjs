import {test} from 'node:test';
import assert from 'node:assert/strict';
import {mkdtempSync,rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createService} from '../src/server.mjs';
import {createSupportDiagnostics} from '../src/support-diagnostics.mjs';

test('support requires explicit role and fresh password; copies sanitize credentials without source writes',async()=>{
 const directory=mkdtempSync(join(tmpdir(),'ttm-support-'));let now=100000;
 const service=createService({directory,clock:()=>now});await new Promise(r=>service.server.listen(0,'127.0.0.1',r));
 const base=`http://127.0.0.1:${service.server.address().port}`;
 async function call(path,body,token,grant){const response=await fetch(base+path,{method:body?'POST':'GET',headers:{'Content-Type':'application/json','X-TTM-Protocol':'2026-12-06','X-TTM-Platform':'windows','X-TTM-Client-Now':String(now),'X-TTM-Server-Seen':String(now),...(token?{Authorization:'Bearer '+token}:{}),...(grant?{'X-TTM-Support-Token':grant}:{})},body:body?JSON.stringify(body):undefined});return {status:response.status,data:await response.json()};}
 try{
  const admin=(await call('/v1/register',{phone:'13700000000',realName:'管理员',password:'long-support-password'})).data;
  const target=(await call('/v1/register',{phone:'13800000000',realName:'测试用户',password:'long-target-password'})).data;
  const pack={format:'teacher-time-manager-datapack',version:2,schemaVersion:52,options:{},tables:{user_preferences:[{id:'default',llm_settings_json:'secret-api-key'}],semesters:[],sessions:[{token:'not-business-data'}]},files:{},token:'must-not-copy'};
  service.db.prepare('INSERT INTO snapshots VALUES(?,?,?)').run(target.userId,7,JSON.stringify(pack));
  assert.equal((await call('/v1/support/capabilities',null,target.token)).data.enabled,false);
  assert.equal((await call('/v1/support/unlock',{password:'long-target-password'},target.token)).status,403);
  service.db.prepare('INSERT INTO support_operators VALUES(?,?)').run(admin.userId,now);
  assert.equal((await call('/v1/support/capabilities',null,admin.token)).data.enabled,true);
  assert.equal((await call('/v1/support/users',{},admin.token)).status,401);
  assert.equal((await call('/v1/support/unlock',{password:'wrong'},admin.token)).status,401);
  const unlock=await call('/v1/support/unlock',{password:'long-support-password'},admin.token);assert.equal(unlock.status,200);
  const grant=unlock.data.token;
  assert.equal((await call('/v1/support/users',{q:'13800000000'},admin.token,grant)).data.rows[0].id,target.userId);
  assert.equal((await call('/v1/support/copy',{userId:target.userId},admin.token,grant)).status,400);
  const before=service.db.prepare('SELECT * FROM snapshots ORDER BY user_id').all();
  const sessions=service.db.prepare('SELECT * FROM sessions ORDER BY token_hash').all();
  const copy=await call('/v1/support/copy',{userId:target.userId,reason:'复现薪资问题'},admin.token,grant);
  assert.equal(copy.status,200);assert.equal(copy.data.source.revision,7);
  assert.equal(copy.data.pack.tables.user_preferences[0].llm_settings_json,'{}');
  assert.ok(!copy.data.pack.token);assert.ok(!copy.data.pack.tables.sessions);
  assert.deepEqual(service.db.prepare('SELECT * FROM snapshots ORDER BY user_id').all(),before);
  assert.deepEqual(service.db.prepare('SELECT * FROM sessions ORDER BY token_hash').all(),sessions);
  assert.equal(service.db.prepare("SELECT count(*) n FROM support_access_audit WHERE action='copy'").get().n,1);
  assert.equal((await call('/v1/support/copy',{userId:target.userId,reason:'冒用'},target.token,grant)).status,403);
  const routes=createSupportDiagnostics({db:service.db,clock:()=>now,rate:()=>{}});
  await assert.rejects(()=>routes({path:'/v1/support/users',method:'POST',id:admin.userId,grant,
    body:async()=>{now+=600001;return{};}}),error=>error.status===401);
  now-=600001;
  now+=600001;
  assert.equal((await call('/v1/support/users',{},admin.token,grant)).status,401);
  now-=600001;
  service.db.prepare('DELETE FROM support_operators WHERE user_id=?').run(admin.userId);
  assert.equal((await call('/v1/support/users',{},admin.token,grant)).status,403);
 }finally{await new Promise(r=>service.server.close(r));service.db.close();rmSync(directory,{recursive:true,force:true});}
});
