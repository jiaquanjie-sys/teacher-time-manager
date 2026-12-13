import {test} from 'node:test';
import assert from 'node:assert/strict';
import {mkdtempSync,rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createService} from '../src/server.mjs';
import {createAdministrator} from '../src/admin-web.mjs';

test('phone registration, name collisions, email binding and profile changes preserve account identity',async()=>{
 const directory=mkdtempSync(join(tmpdir(),'ttm-profile-'));const service=createService({directory});
 await new Promise(resolve=>service.server.listen(0,'127.0.0.1',resolve));
 const base=`http://127.0.0.1:${service.server.address().port}`;
 async function call(path,input,token,method=input?'POST':'GET'){
  const response=await fetch(base+path,{method,headers:{'Content-Type':'application/json','X-TTM-Protocol':'2026-12-06','X-TTM-Platform':'windows','X-TTM-Client-Now':String(Date.now()),'X-TTM-Server-Seen':String(Date.now()),...(token?{Authorization:`Bearer ${token}`}:{})},body:input?JSON.stringify(input):undefined});return {status:response.status,data:await response.json()};
 }
 const password='long-user-password';
 try{
  assert.equal((await call('/v1/register',{email:'only@example.com',password})).status,400);
  assert.equal((await call('/v1/register',{phone:'13800000001',password})).status,400);
  assert.equal((await call('/v1/register',{phone:'123',realName:'张三',password})).status,400);
  const a=await call('/v1/register',{phone:'13800000001',realName:'张三',password});assert.equal(a.status,201);
  assert.equal(a.data.profile.email,'');assert.equal(a.data.profile.needsProfile,false);
  assert.equal((await call('/v1/register',{phone:'13800000001',realName:'李四',password})).status,409);
  assert.equal(service.db.prepare('SELECT count(*) n FROM users').get().n,1);
  assert.equal((await call('/v1/login',{identifier:'张三',password})).data.userId,a.data.userId);
  const again=await call('/v1/login',{identifier:'+86 138-0000-0001',password});
  assert.equal(again.data.userId,a.data.userId);
  const token=again.data.token;
  const b=await call('/v1/register',{phone:'13800000002',realName:'张三',password});assert.equal(b.status,201);
  assert.equal((await call('/v1/login',{identifier:'张三',password})).status,409);
  const changes={phone:'13800000001',realName:'张三',email:'Alice@Example.com',password};
  assert.equal((await call('/v1/profile',changes,token,'PUT')).data.email,'alice@example.com');
  const emailed=await call('/v1/login',{identifier:'ALICE@example.com',password});
  assert.equal(emailed.data.userId,a.data.userId);
  let current=emailed.data.token;
  assert.equal((await call('/v1/profile',{...changes,phone:'13800000002'},current,'PUT')).status,409);
  assert.equal((await call('/v1/profile',{...changes,password:'wrong-password'},current,'PUT')).status,403);
  assert.equal((await call('/v1/profile',{...changes,phone:'13800000002',email:'alice@example.com'},b.data.token,'PUT')).status,409);
  assert.equal((await call('/v1/profile',null,b.data.token)).data.email,'');
  const pack={format:'teacher-time-manager-datapack',version:2,tables:{},files:{}};
  assert.equal((await call('/v1/snapshot',{revision:0,pack},current,'PUT')).status,200);
  assert.equal((await call('/v1/profile',{...changes,realName:'张小三',email:'new@example.com'},current,'PUT')).status,200);
  const renamed=await call('/v1/login',{identifier:'张小三',password});
  assert.equal(renamed.data.userId,a.data.userId);
  assert.equal((await call('/v1/snapshot',null,renamed.data.token)).data.revision,1);
  assert.equal((await call('/v1/snapshot',null,b.data.token)).data.pack,null);
  assert.equal((await call('/v1/login',{identifier:'alice@example.com',password})).status,401);
  await createAdministrator(service.db,'owner','long-admin-password');
  const adminLogin=await fetch(base+'/admin/api/login',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({username:'owner',password:'long-admin-password'})});
  const cookie=adminLogin.headers.get('set-cookie').split(';')[0];
  const listed=await fetch(base+'/admin/api/users?q='+encodeURIComponent('张小三'),{headers:{Cookie:cookie}});
  const users=await listed.json();assert.equal(users.total,1);assert.equal(users.rows[0].phone,'13800000001');
  const download=await fetch(base+'/admin/api/download-user?id='+a.data.userId,{headers:{Cookie:cookie}});
  assert.equal(download.status,200);assert.match(download.headers.get('content-disposition'),/filename\*=UTF-8/);
  const archive=await (await fetch(base+'/admin/api/download-all',{headers:{Cookie:cookie}})).json();
  assert.equal(archive.users.find(user=>user.userId===a.data.userId).realName,'张小三');
  assert.equal(archive.users.find(user=>user.userId===b.data.userId).email,null);
 }finally{await service.close();rmSync(directory,{recursive:true,force:true});}
});

test('legacy email user completes profile without creating a new account or losing snapshots',async()=>{
 const directory=mkdtempSync(join(tmpdir(),'ttm-old-profile-'));const service=createService({directory});
 await new Promise(resolve=>service.server.listen(0,'127.0.0.1',resolve));const base=`http://127.0.0.1:${service.server.address().port}`;
 async function call(path,input,token,method='POST'){const response=await fetch(base+path,{method,headers:{'Content-Type':'application/json','X-TTM-Protocol':'2026-12-06','X-TTM-Platform':'windows','X-TTM-Client-Now':String(Date.now()),'X-TTM-Server-Seen':String(Date.now()),...(token?{Authorization:`Bearer ${token}`}:{})},body:input?JSON.stringify(input):undefined});return {status:response.status,data:await response.json()};}
 try{
  const password='long-user-password';
  const first=(await call('/v1/register',{phone:'13800000003',realName:'旧用户',email:'old@example.com',password})).data;
  service.db.prepare('DELETE FROM account_profiles WHERE user_id=?').run(first.userId);
  const login=await call('/v1/login',{email:'old@example.com',password});assert.equal(login.data.profile.needsProfile,true);
  const saved=await call('/v1/profile',{phone:'13800000004',realName:'旧用户',email:'old@example.com',password},login.data.token,'PUT');
  assert.equal(saved.data.userId,first.userId);assert.equal(saved.data.needsProfile,false);
  assert.equal(service.db.prepare('SELECT count(*) n FROM users').get().n,1);
  assert.equal((await call('/v1/login',{identifier:'13800000004',password})).data.userId,first.userId);
 }finally{await service.close();rmSync(directory,{recursive:true,force:true});}
});
