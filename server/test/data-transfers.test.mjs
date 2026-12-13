import {test} from 'node:test';
import assert from 'node:assert/strict';
import {mkdtempSync,rmSync} from 'node:fs';
import {join} from 'node:path';
import {tmpdir} from 'node:os';
import {createHash} from 'node:crypto';
import {createService} from '../src/server.mjs';
import {createAdministrator} from '../src/admin-web.mjs';

test('data requests enforce approval, isolation, fixed exports, optimistic imports and admin downloads',async()=>{
 const directory=mkdtempSync(join(tmpdir(),'ttm-transfers-'));
 const service=createService({directory});
 await new Promise(resolve=>service.server.listen(0,'127.0.0.1',resolve));
 const base=`http://127.0.0.1:${service.server.address().port}`;
 let cookie='',csrf='';
 async function call(path,body,token,method=body?'POST':'GET') {
  const res=await fetch(base+path,{method,headers:{'Content-Type':'application/json','X-TTM-Protocol':'2026-12-06','X-TTM-Platform':'windows','X-TTM-Client-Now':String(Date.now()),'X-TTM-Server-Seen':String(Date.now()),Cookie:cookie,'X-CSRF-Token':csrf,...(token?{Authorization:`Bearer ${token}`}:{})},body:body?JSON.stringify(body):undefined});
  return {status:res.status,data:await res.json(),cookie:res.headers.get('set-cookie')};
 }
 const pack=name=>({format:'teacher-time-manager-datapack',version:2,tables:{semesters:[{id:name,name,start_date:'2026-08-31',end_date:'2027-01-17',total_teaching_weeks:18,week1_start_date:'2026-08-31',is_active:1}]},files:{}});
 try {
  const a=(await call('/v1/register',{phone:'13845272317',realName:'测试用户',email:'a@example.com',password:'long-user-password'})).data;
  const b=(await call('/v1/register',{phone:'13879233666',realName:'测试用户',email:'b@example.com',password:'long-user-password'})).data;
  await call('/v1/snapshot',{revision:0,pack:pack('first')},a.token,'PUT');
  const request=(await call('/v1/data-requests',{kind:'export',reason:'备份'},a.token)).data.id;
  assert.equal((await call('/v1/data-download?id='+request,null,a.token)).status,403);
  assert.equal((await call('/v1/data-requests',{kind:'export',reason:'重复'},a.token)).status,409);
  assert.equal((await call('/v1/data-requests',null,b.token)).data.rows.length,0);
  assert.equal((await call('/admin/api/download-all')).status,401);
  await createAdministrator(service.db,'owner','long-admin-password');
  const login=await call('/admin/api/login',{username:'owner',password:'long-admin-password'});cookie=login.cookie.split(';')[0];csrf=login.data.csrf;
  const decision={id:request,approve:true,note:'同意备份'};
  service.db.exec("CREATE TRIGGER reject_transfer_audit BEFORE INSERT ON admin_audit WHEN NEW.action='approve-data-request' BEGIN SELECT RAISE(ABORT,'test failure'); END");
  assert.equal((await call('/admin/api/data-requests',decision)).status,500);
  assert.equal(service.db.prepare('SELECT status FROM data_requests WHERE id=?').get(request).status,'pending');
  service.db.exec('DROP TRIGGER reject_transfer_audit');
  assert.equal((await call('/admin/api/data-requests',decision)).status,200);
  assert.equal((await call('/admin/api/data-requests',decision)).status,409);
  await call('/v1/snapshot',{revision:1,pack:pack('second')},a.token,'PUT');
  assert.equal((await call('/v1/data-download?id='+request,null,a.token)).data.pack.tables.semesters[0].name,'first');
  assert.equal((await call('/v1/data-download?id='+request,null,b.token)).status,403);
  const imp=(await call('/v1/data-requests',{kind:'import',reason:'恢复旧资料'},a.token)).data.id;
  assert.equal((await call('/admin/api/data-requests',{id:imp,approve:true,note:'恢复',revision:1,pack:pack('import')})).status,409);
  assert.equal((await call('/admin/api/data-requests',{id:imp,approve:true,note:'恢复',revision:2,pack:{...pack('import'),tables:{malicious:[]}}})).status,400);
  assert.equal((await call('/admin/api/data-requests',{id:imp,approve:true,note:'恢复',revision:2,pack:pack('import')})).status,200);
  assert.equal((await call('/v1/snapshot',null,a.token)).data.pack.tables.semesters[0].name,'import');
  assert.equal((await call('/admin/api/download-user?id='+a.userId)).data.tables.semesters[0].name,'import');
  const all=(await call('/admin/api/download-all')).data;
  assert.equal(all.users.length,2);assert.equal(JSON.stringify(all).includes('password_hash'),false);
  assert.equal(service.db.prepare('SELECT count(*) n FROM snapshot_history WHERE user_id=?').get(a.userId).n,2);
 }finally {await service.close();rmSync(directory,{recursive:true,force:true});}
});

test('legacy upload is atomic, idempotent and cannot migrate the same source to another account',async()=>{
 const directory=mkdtempSync(join(tmpdir(),'ttm-legacy-'));const service=createService({directory});
 await new Promise(resolve=>service.server.listen(0,'127.0.0.1',resolve));
 const base=`http://127.0.0.1:${service.server.address().port}`;
 async function call(path,body,token){const res=await fetch(base+path,{method:'POST',headers:{'Content-Type':'application/json','X-TTM-Protocol':'2026-12-06','X-TTM-Platform':'windows','X-TTM-Client-Now':String(Date.now()),'X-TTM-Server-Seen':String(Date.now()),...(token?{Authorization:`Bearer ${token}`}:{})},body:JSON.stringify(body)});return {status:res.status,data:await res.json()};}
 try {
  const a=(await call('/v1/register',{phone:'13845272317',realName:'测试用户',email:'a@example.com',password:'long-user-password'})).data;
  const b=(await call('/v1/register',{phone:'13879233666',realName:'测试用户',email:'b@example.com',password:'long-user-password'})).data;
  const pack={format:'teacher-time-manager-datapack',version:2,tables:{},files:{}};
  const originalJson=JSON.stringify({...pack,exportedAt:'old'});
  const input={source:'a'.repeat(64),revision:0,pack,originalJson};
  assert.equal((await call('/v1/legacy-migration',{...input,revision:99},a.token)).status,409);
  assert.equal(service.db.prepare('SELECT count(*) n FROM legacy_migrations').get().n,0);
  const result=await call('/v1/legacy-migration',input,a.token);
  assert.equal(result.status,200);assert.equal(result.data.revision,1);
  assert.equal(result.data.originalDigest,createHash('sha256').update(originalJson).digest('hex'));
  const retry=await call('/v1/legacy-migration',input,a.token);assert.equal(retry.data.revision,1);assert.equal(retry.data.alreadyMigrated,true);
  assert.equal((await call('/v1/legacy-migration',input,b.token)).status,409);
  assert.equal((await call('/v1/legacy-migration',{...input,source:'c'.repeat(64),revision:1},a.token)).status,409);
  assert.equal(service.db.prepare('SELECT original_payload FROM legacy_migrations').get().original_payload,originalJson);
  assert.equal((await call('/v1/legacy-migration',{...input,source:'b'.repeat(64),originalJson:'bad'},a.token)).status,400);
 }finally {await service.close();rmSync(directory,{recursive:true,force:true});}
});
