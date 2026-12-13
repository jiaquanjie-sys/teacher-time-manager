import {test} from 'node:test';
import assert from 'node:assert/strict';
import {mkdtempSync,rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createService} from '../src/server.mjs';
import {staffQueue,moderateStaff,moderateReview,reviewQueue,installReviews,saveSharedReview,listSharedReviews} from '../src/reviews.mjs';
import {DatabaseSync} from 'node:sqlite';
test('five point migration is lossless, idempotent and preserves established staff',()=>{
 const db=new DatabaseSync(':memory:');
 try{
  db.exec(`PRAGMA foreign_keys=ON; CREATE TABLE users(id TEXT PRIMARY KEY); INSERT INTO users VALUES('u');
   CREATE TABLE review_institutions(id TEXT PRIMARY KEY,name TEXT NOT NULL,name_key TEXT UNIQUE NOT NULL);
   INSERT INTO review_institutions VALUES('i','文小星','文小星');
   CREATE TABLE shared_staff_reviews(id TEXT PRIMARY KEY,institution_id TEXT REFERENCES review_institutions(id),user_id TEXT REFERENCES users(id),staff_name TEXT,staff_key TEXT,role TEXT,rating INTEGER CHECK(rating BETWEEN 1 AND 5),comment TEXT,created INTEGER,updated INTEGER,UNIQUE(institution_id,user_id,staff_key,role));
   INSERT INTO shared_staff_reviews VALUES('r','i','u','老师','老师','consultant',5,'原评价',1,2);`);
  installReviews(db);installReviews(db);
  const result=listSharedReviews(db,'u',{institutionId:'i',role:'consultant'});
  assert.equal(result.summary.average,10);assert.equal(result.rows[0].comment,'原评价');
  assert.equal(staffQueue(db,'approved').length,1);
  assert.equal(db.prepare('PRAGMA foreign_key_check').all().length,0);
  // A previous desktop client omits scoreScale; its five points still mean ten.
  saveSharedReview(db,'u',{institutionName:'文小星',name:'老师',role:'consultant',rating:4,comment:'更新'},3);
  assert.equal(listSharedReviews(db,'u',{institutionId:'i',role:'consultant'}).pending[0].rating,8);
 }finally{db.close();}
});
test('staff registration precedes reviews, approved cards exist without ratings, and reviews stay anonymous',async()=>{
 const directory=mkdtempSync(join(tmpdir(),'ttm-reviews-'));
 const service=createService({directory});
 await new Promise(r=>service.server.listen(0,'127.0.0.1',r));
 const base=`http://127.0.0.1:${service.server.address().port}`;
 async function call(path,method='GET',body,token){const r=await fetch(base+path,{method,headers:{'Content-Type':'application/json','X-TTM-Protocol':'2026-12-06','X-TTM-Platform':'windows','X-TTM-Client-Now':String(Date.now()),'X-TTM-Server-Seen':String(Date.now()),...(token?{Authorization:`Bearer ${token}`}:{})},body:body?JSON.stringify(body):undefined});return {status:r.status,data:await r.json()};}
 try{
  const a=(await call('/v1/register','POST',{phone:'13881001175',realName:'测试用户',email:'review-a@example.com',password:'password-for-review'})).data;
  const b=(await call('/v1/register','POST',{phone:'13822732739',realName:'测试用户',email:'review-b@example.com',password:'password-for-review'})).data;
  const input={institutionName:'文小星',name:'张老师',role:'consultant',rating:10,scoreScale:10,comment:'沟通及时'};
  assert.equal((await call('/v1/review-staff','POST',input)).status,401);
  assert.equal((await call('/v1/review-staff','POST',{...input,institutionName:'私课'},a.token)).status,400);
  assert.equal((await call('/v1/reviews','POST',input,a.token)).status,409);
  assert.equal(service.db.prepare('SELECT count(*) n FROM shared_staff_reviews').get().n,0);
  const first=await call('/v1/review-staff','POST',input,a.token);assert.equal(first.status,200);assert.equal(first.data.status,'pending');
  const duplicate=await call('/v1/review-staff','POST',input,a.token);assert.equal(duplicate.data.id,first.data.id);
  const institutionId=service.db.prepare("SELECT id FROM review_institutions WHERE name_key='文小星'").get().id;
  const path=`/v1/reviews?institutionId=${institutionId}&role=consultant`;
  assert.equal((await call(path,'GET',undefined,a.token)).data.applications.length,1);
  assert.equal((await call(path,'GET',undefined,b.token)).data.applications.length,0);
  assert.equal((await call(path,'GET',undefined,b.token)).data.staff.length,0);
  assert.equal((await call('/v1/reviews','POST',input,a.token)).status,409);
  assert.throws(()=>moderateStaff(service.db,{id:first.data.id,approve:true,verified:false,note:'verify'},'owner',Date.now()),/确认/);
  moderateStaff(service.db,{id:first.data.id,approve:true,verified:true,note:'已核实任职'},'owner',Date.now());
  const roster=(await call(path,'GET',undefined,b.token)).data;
  assert.equal(roster.staff.length,1);assert.equal(roster.staff[0].count,0);assert.equal(roster.staff[0].average,null);
  assert.equal((await call('/v1/reviews','POST',{...input,rating:11},a.token)).status,400);
  const review=await call('/v1/reviews','POST',{...input,staffId:first.data.id},a.token);assert.equal(review.status,200);
  await call('/v1/reviews','POST',{...input,rating:6},b.token);
  assert.equal((await call(path,'GET',undefined,a.token)).data.summary.count,0);
  function approveReviews(){for(const r of reviewQueue(service.db))moderateReview(service.db,{id:r.id,revision:r.revision,approve:true,note:'审核通过'},'owner',Date.now());}
  approveReviews();
  const personPath=path+`&staffId=${first.data.id}`;
  let data=(await call(personPath,'GET',undefined,a.token)).data;
  assert.equal(data.summary.count,2);assert.equal(data.summary.average,8);assert.equal(data.mine.rating,10);
  assert.equal(data.rows.filter(r=>r.isMine).length,1);
  for(const secret of [a.userId,b.userId,'review-a@example.com','review-b@example.com','user_id','email','username'])assert.ok(!JSON.stringify(data).includes(secret));
  assert.ok(data.rows.every(r=>r.author==='匿名用户'));
  assert.equal((await call('/v1/reviews','POST',{...input,id:review.data.id},b.token)).status,403);
  assert.equal((await call(`/v1/reviews/${review.data.id}`,'DELETE',undefined,b.token)).status,404);
  const before=reviewQueue(service.db,'approved').find(r=>r.id===review.data.id);
  await call('/v1/reviews','POST',{...input,rating:8},a.token);
  assert.throws(()=>moderateReview(service.db,{id:before.id,revision:before.revision,approve:true,note:'过期审核'},'owner',Date.now()),/已修改/);
  assert.equal((await call(personPath,'GET',undefined,b.token)).data.summary.count,1);
  approveReviews();assert.equal((await call(personPath,'GET',undefined,a.token)).data.summary.average,7);
  const second=await call('/v1/review-staff','POST',{...input,name:'新老师'},a.token);
  moderateStaff(service.db,{id:second.data.id,approve:false,note:'暂未核实'},'owner',Date.now());
  assert.equal((await call(path,'GET',undefined,a.token)).data.applications[0].status,'rejected');
  await call('/v1/review-staff','POST',{...input,name:'新老师'},a.token);
  moderateStaff(service.db,{id:second.data.id,approve:true,verified:true,note:'任职已核实'},'owner',Date.now());
  await call('/v1/reviews','POST',{...input,name:'新老师',rating:1},b.token);approveReviews();
  assert.equal((await call(personPath,'GET',undefined,b.token)).data.summary.count,2);
  assert.equal((await call(path+'&staffId=missing','GET',undefined,a.token)).status,404);
  service.db.prepare('UPDATE memberships SET expires=0 WHERE user_id=?').run(a.userId);
  assert.equal((await call('/v1/reviews','POST',input,a.token)).status,403);
  assert.equal((await call('/v1/review-staff','POST',{...input,name:'无会员'},a.token)).status,403);
  assert.equal((await call(`/v1/reviews/${review.data.id}`,'DELETE',undefined,a.token)).status,200);
  assert.equal((await call(personPath,'GET',undefined,b.token)).data.summary.count,1);
 }finally{await service.close();rmSync(directory,{recursive:true,force:true});}
});
