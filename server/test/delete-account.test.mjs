import {test} from 'node:test';
import assert from 'node:assert/strict';
import {mkdtempSync,rmSync} from 'node:fs';
import {join} from 'node:path';
import {tmpdir} from 'node:os';
import {createService} from '../src/server.mjs';
import {createAdministrator} from '../src/admin-web.mjs';

test('admin account deletion confirms identity, revokes sessions, cleans relations atomically and isolates other users',async()=>{
 const directory=mkdtempSync(join(tmpdir(),'ttm-delete-'));
 const service=createService({directory});const db=service.db;
 await new Promise(r=>service.server.listen(0,'127.0.0.1',r));
 const base=`http://127.0.0.1:${service.server.address().port}`;
 let cookie='',csrf='';
 const call=(path,body,admin=true)=>fetch(base+path,{method:body?'POST':'GET',headers:{'Content-Type':'application/json','X-TTM-Protocol':'2026-12-06','X-TTM-Platform':'windows','X-TTM-Client-Now':String(Date.now()),'X-TTM-Server-Seen':String(Date.now()),...(admin?{Cookie:cookie,'X-CSRF-Token':csrf}:{})},body:body?JSON.stringify(body):undefined});
 try {
  const a=await (await call('/v1/register',{phone:'13800000001',realName:'删除测试',password:'password-12345'},false)).json();
  const b=await (await call('/v1/register',{phone:'13800000002',realName:'保留测试',password:'password-12345'},false)).json();
  const input={id:a.userId,confirmation:'13800000001'};
  assert.equal((await call('/admin/api/delete-user',input)).status,401);
  await createAdministrator(db,'delete-admin','admin-password-123');
  const login=await call('/admin/api/login',{username:'delete-admin',password:'admin-password-123'});
  cookie=login.headers.get('set-cookie').split(';')[0];csrf=(await login.json()).csrf;
  assert.equal((await call('/admin/api/delete-user',{...input,confirmation:'wrong'})).status,400);
  const correct=csrf;csrf='wrong';assert.equal((await call('/admin/api/delete-user',input)).status,403);csrf=correct;
  for(const id of [a.userId,b.userId]) {
    db.prepare('INSERT INTO snapshots VALUES(?,?,?)').run(id,1,'{}');
    db.prepare('INSERT INTO snapshot_history VALUES(?,?,?)').run(id,1,'{}');
    db.prepare('INSERT OR REPLACE INTO memberships VALUES(?,?,?)').run(id,9999999999999,0);
  }
  db.prepare('INSERT INTO activation_codes VALUES(?,?,?,?,?,?,?,?)').run('code','digest',30,1,'test',0,a.userId,1);
  const institution=db.prepare('SELECT id FROM review_institutions LIMIT 1').get().id;
  for(const [id,user] of [['a-review',a.userId],['b-review',b.userId]]) {
    db.prepare('INSERT INTO shared_staff_reviews VALUES(?,?,?,?,?,?,?,?,?,?)').run(id,institution,user,'老师','老师','consultant',9,'测试',1,1);
  }
  db.prepare('INSERT INTO review_comments VALUES(?,?,?,?,?,?)').run('comment','b-review',a.userId,null,'删除',1);
  db.prepare('INSERT INTO review_comments VALUES(?,?,?,?,?,?)').run('reply','b-review',b.userId,'comment','保留回复',1);
  db.prepare('INSERT INTO review_likes VALUES(?,?)').run('b-review',a.userId);
  db.exec("CREATE TRIGGER stop_delete BEFORE DELETE ON users BEGIN SELECT RAISE(ABORT,'injected'); END;");
  assert.equal((await call('/admin/api/delete-user',input)).status,500);
  assert.ok(db.prepare('SELECT 1 FROM snapshots WHERE user_id=?').get(a.userId));
  assert.equal(db.prepare('SELECT revoked FROM activation_codes').get().revoked,0);
  db.exec('DROP TRIGGER stop_delete');
  assert.equal((await call('/admin/api/delete-user',input)).status,200);
  assert.equal(db.prepare('SELECT count(*) n FROM users').get().n,1);
  assert.ok(db.prepare('SELECT 1 FROM snapshots WHERE user_id=?').get(b.userId));
  assert.equal(db.prepare('SELECT parent_id FROM review_comments WHERE id=?').get('reply').parent_id,null);
  assert.equal(db.prepare('SELECT revoked FROM activation_codes').get().revoked,1);
  assert.equal(db.prepare('PRAGMA foreign_key_check').all().length,0);
  assert.equal((await fetch(base+'/v1/snapshot',{headers:{Authorization:`Bearer ${a.token}`}})).status,401);
  assert.equal((await call('/v1/login',{identifier:'13800000001',password:'password-12345'},false)).status,401);
  assert.equal(db.prepare("SELECT count(*) n FROM admin_audit WHERE action='delete-user'").get().n,1);
 }finally{await service.close();rmSync(directory,{recursive:true,force:true});}
});
