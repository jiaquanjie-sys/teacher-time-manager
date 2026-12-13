import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync,mkdtempSync,rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createHash} from 'node:crypto';
import {validatePack} from '../src/data-transfers.mjs';
import {createService} from '../src/server.mjs';
const fixture=()=>JSON.parse(readFileSync(new URL('./fixtures/orphan-pack.json',import.meta.url),'utf8'));
test('purification removes every declared orphan chain and logical orphan while retaining optional historical records',()=>{
 const original=fixture(),before=JSON.stringify(original);
 const cleaned=JSON.parse(validatePack(original));
 assert.equal(JSON.stringify(original),before);
 for(const table of ['schedule_entries','study_tasks','fitness_plans','import_items','institution_staff_reviews'])assert.equal(cleaned.tables[table].length,0,table);
 for(const table of ['tutoring_classes','tutoring_sessions','salary_records','tutoring_schedules','tutoring_schedule_dates','lesson_feedback_records','salary_rules','study_sessions'])assert.equal(cleaned.tables[table].length,1,table);
 assert.equal(cleaned.tables.tutoring_classes[0].id,'keep-class');
 assert.equal(cleaned.tables.salary_records[0].id,'keep-pay');
 assert.equal(cleaned.tables.tutoring_sessions[0].linked_schedule_id,null);
 assert.equal(cleaned.tables.study_sessions[0].task_id,null);
 assert.equal(cleaned.tables.fitness_logs[0].plan_id,null);
 assert.equal(cleaned.tables.lesson_feedback_records[0].generated_text,'Keep historical feedback');
 assert.equal(cleaned.tables.lesson_feedback_records[0].template_id,null);
 assert.equal(cleaned.cleanup.removed.salary_institution_grade_rates,1);
 assert.equal(cleaned.cleanup.removed.tutoring_schedule_dates,2);
 assert.deepEqual(JSON.parse(validatePack(cleaned)),cleaned);
});
test('invalid columns, duplicate occurrences and attachment tampering remain errors instead of silently dropping data',()=>{
 const bad=fixture();bad.tables.tutoring_classes[0].unknown='bad';assert.throws(()=>validatePack(bad));
 const duplicate=fixture();duplicate.tables.tutoring_sessions=[{...duplicate.tables.tutoring_sessions[0],occurrence_key:'same'}, {...duplicate.tables.tutoring_sessions[0],id:'different',occurrence_key:'same'}];assert.throws(()=>validatePack(duplicate));
 const media=fixture();media.files={'lesson-feedback-curriculum.json':{base64:'e30=',sha256:'invalid'}};assert.throws(()=>validatePack(media));
});
test('ordinary upload purifies transactionally, returns canonical data and audits; legacy archive preserves the original',async()=>{
 const directory=mkdtempSync(join(tmpdir(),'ttm-clean-api-'));const service=createService({directory});
 await new Promise(resolve=>service.server.listen(0,'127.0.0.1',resolve));
 const base=`http://127.0.0.1:${service.server.address().port}`;
 async function call(path,input,token,method='POST'){const res=await fetch(base+path,{method,headers:{'Content-Type':'application/json','X-TTM-Protocol':'2026-12-06','X-TTM-Platform':'windows','X-TTM-Client-Now':String(Date.now()),'X-TTM-Server-Seen':String(Date.now()),...(token?{Authorization:`Bearer ${token}`}:{})},body:input?JSON.stringify(input):undefined});return {status:res.status,data:await res.json()};}
 try{
  const a=(await call('/v1/register',{phone:'13800000331',realName:'清理测试',password:'long-user-password'})).data;
  const b=(await call('/v1/register',{phone:'13800000332',realName:'迁移测试',password:'long-user-password'})).data;
  const result=await call('/v1/snapshot',{revision:0,pack:fixture()},a.token,'PUT');
  assert.equal(result.status,200);assert.equal(result.data.cleanup.removed.salary_institution_grade_rates,1);
  assert.equal(result.data.pack.tables.tutoring_sessions.length,1);
  assert.equal(service.db.prepare('SELECT count(*) n FROM data_cleanup_events').get().n,1);
  assert.equal((await call('/v1/snapshot',null,b.token,'GET')).data.pack,null);
  assert.equal((await call('/v1/snapshot',{revision:0,pack:fixture()},a.token,'PUT')).status,409);
  service.db.exec("CREATE TRIGGER deny_cleanup BEFORE INSERT ON data_cleanup_events BEGIN SELECT RAISE(ABORT,'test rollback');END");
  assert.equal((await call('/v1/snapshot',{revision:1,pack:fixture()},a.token,'PUT')).status,500);
  assert.equal((await call('/v1/snapshot',null,a.token,'GET')).data.revision,1);
  assert.equal(service.db.prepare('SELECT count(*) n FROM data_cleanup_events').get().n,1);
  service.db.exec('DROP TRIGGER deny_cleanup');
  const originalJson=JSON.stringify(fixture());
  const migration=await call('/v1/legacy-migration',{source:'d'.repeat(64),revision:0,pack:fixture(),originalJson},b.token);
  assert.equal(migration.status,200);
  assert.equal(migration.data.originalDigest,createHash('sha256').update(originalJson).digest('hex'));
  assert.equal(service.db.prepare('SELECT original_payload FROM legacy_migrations WHERE user_id=?').get(b.userId).original_payload,originalJson);
  assert.equal(migration.data.pack.tables.salary_records.length,1);
 }finally{await service.close();rmSync(directory,{recursive:true,force:true});}
});
