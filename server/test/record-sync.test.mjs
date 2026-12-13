import {test} from 'node:test';
import assert from 'node:assert/strict';
import {mkdtempSync,rmSync,readFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createService} from '../src/server.mjs';
import {bootstrapSync,configureSalaryLedger,pushSync,pullSync} from '../src/record-sync.mjs';
import {replaceSnapshot} from '../src/data-transfers.mjs';

const semester = (id,name) => ({id,name,start_date:'2026-08-31',end_date:'2027-01-17',total_teaching_weeks:18,week1_start_date:'2026-08-31',is_active:0});
test('record sync preserves concurrent devices, immutable receipts, tombstones and atomic groups', async()=>{
  const directory=mkdtempSync(join(tmpdir(),'ttm-record-sync-'));
  const s=createService({directory});
  try {
    s.db.prepare('INSERT INTO users VALUES(?,?,?,?)').run('a','a@example.com','s','h');
    const pack={format:'teacher-time-manager-datapack',version:2,tables:{semesters:[semester('a','old'),semester('b','other')]},files:{}};
    replaceSnapshot(s.db,'a',0,pack,1);
    const boot=bootstrapSync(s.db,'a',{revision:1});
    const op=(id,items)=>({generation:boot.generation,operationId:id.repeat(16),records:items});
    const change=(id,name,baseVersion=1)=>({table:'semesters',key:JSON.stringify([id]),baseVersion,row:semester(id,name)});
    const first=op('a',[change('a','first')]);
    const receipt=pushSync(s.db,'a',first,2);
    assert.equal(receipt.records[0].version,2);
    // An unlabelled snapshot written by a current client carries the current structure label.
    assert.equal(JSON.parse(s.db.prepare("SELECT payload FROM snapshots WHERE user_id='a'").get().payload).schemaVersion,
      JSON.parse(readFileSync(new URL('../src/data-pack-tables.json',import.meta.url),'utf8')).schemaVersion);
    assert.deepEqual(pushSync(s.db,'a',first,3),receipt);
    assert.throws(()=>pushSync(s.db,'a',{...first,records:[change('a','tampered')]},4),/重复操作/);
    assert.ok(pushSync(s.db,'a',op('b',[change('a','second'),change('b','untouched')]),5).conflicts.length);
    assert.equal(bootstrapSync(s.db,'a',{}).records.find(r=>r.key==='["b"]').row.name,'other');
    assert.ok(!pushSync(s.db,'a',op('c',[change('b','independent')]),6).conflicts);
    assert.throws(()=>replaceSnapshot(s.db,'a',3,pack,7),/逐条同步/);
    const del={table:'semesters',key:'["a"]',baseVersion:2,row:null};
    pushSync(s.db,'a',op('d',[del]),8);
    assert.ok(pushSync(s.db,'a',op('e',[change('a','stale',2)]),9).conflicts.length);
    const pulled=pullSync(s.db,'a',{generation:boot.generation,cursor:0});
    assert.equal(pulled.changes.length,3);
    assert.equal(pulled.changes.at(-1).records[0].row,null);
    assert.equal(pulled.revision,s.db.prepare("SELECT revision FROM snapshots WHERE user_id='a'").get().revision);
    assert.ok(pulled.keys.semesters);
    assert.ok(pulled.columns.semesters.includes('name'));
    assert.equal(typeof pulled.schema,'number');
    assert.throws(()=>pullSync(s.db,'a',{generation:'old',cursor:0}),/基准已变化/);
    assert.throws(()=>pullSync(s.db,'a',{generation:boot.generation,cursor:999}),/游标无效/);
  } finally {await s.close();rmSync(directory,{recursive:true,force:true});}
});

test('deleting a schedule without clearing lesson links is rejected and does not change lessons or pay', async()=>{
  const directory=mkdtempSync(join(tmpdir(),'ttm-schedule-link-'));
  const s=createService({directory});
  configureSalaryLedger(s.db,{enabled:false});
  const stamp='2026-11-01T00:00:00.000Z';
  const session={id:'lesson-1',class_id:'class-1',scheduled_at:'2026-11-02T01:00:00.000Z',actual_start:'2026-11-02T01:00:00.000Z',actual_end:null,status:'completed',duration_minutes:60,lesson_type:'regular',notes:'',completion_snapshot:'{}',trial_kind:null,institution_id:null,pricing_order_key:'2026-11-02T01:00:00.000Z|000000|lesson-1',occurrence_timezone:'Asia/Shanghai',occurrence_local_date:'2026-11-02',linked_schedule_id:'sched-1',occurrence_key:null,created_at:stamp,updated_at:stamp};
  const pack={format:'teacher-time-manager-datapack',version:2,tables:{
    tutoring_classes:[{id:'class-1',name:'class-1',institution_id:null,grade_level:'senior_1',created_at:stamp,updated_at:stamp}],
    tutoring_schedules:[{id:'sched-1',class_id:'class-1',day_of_week:1,start_time:'09:00',end_time:'10:00',effective_from:'2026-11-02',effective_to:null,recurrence:'once',created_at:stamp,updated_at:stamp}],
    tutoring_sessions:[session],
    salary_records:[{id:'pay-1',session_id:'lesson-1',calculated_amount:120,adjusted_amount:null,adjustment_reason:null,is_settled:0,settled_at:null,created_at:stamp}],
  },files:{}};
  try {
    s.db.prepare('INSERT INTO users VALUES(?,?,?,?)').run('a','a@example.com','s','h');
    replaceSnapshot(s.db,'a',0,pack,1);
    const before=JSON.parse(s.db.prepare("SELECT payload FROM snapshots WHERE user_id='a'").get().payload);
    const boot=bootstrapSync(s.db,'a',{revision:1});
    const op=(id,records)=>({generation:boot.generation,operationId:id,records});
    const scheduleKey=JSON.stringify(['sched-1']);
    const lessonKey=JSON.stringify(['lesson-1']);
    assert.throws(()=>pushSync(s.db,'a',op('schedule-delete-1',[
      {table:'tutoring_schedules',key:scheduleKey,baseVersion:1,row:null},
    ]),2),(error)=>error.status===422&&/关联资料不完整/.test(error.message));
    const rejected=JSON.parse(s.db.prepare("SELECT payload FROM snapshots WHERE user_id='a'").get().payload);
    assert.equal(rejected.tables.tutoring_schedules.length,1);
    assert.equal(rejected.tables.tutoring_sessions.length,1);
    assert.equal(rejected.tables.tutoring_sessions[0].linked_schedule_id,'sched-1');
    assert.equal(rejected.tables.tutoring_sessions[0].id,'lesson-1');
    assert.equal(rejected.tables.salary_records[0].calculated_amount,before.tables.salary_records[0].calculated_amount);
    const cleared={...session,linked_schedule_id:null};
    const accepted=pushSync(s.db,'a',op('schedule-delete-2',[
      {table:'tutoring_schedules',key:scheduleKey,baseVersion:1,row:null},
      {table:'tutoring_sessions',key:lessonKey,baseVersion:1,row:cleared},
    ]),3);
    assert.equal(accepted.conflicts,undefined);
    const after=JSON.parse(s.db.prepare("SELECT payload FROM snapshots WHERE user_id='a'").get().payload);
    assert.equal(after.tables.tutoring_schedules.length,0);
    assert.equal(after.tables.tutoring_sessions.length,1);
    assert.equal(after.tables.tutoring_sessions[0].id,'lesson-1');
    assert.equal(after.tables.tutoring_sessions[0].linked_schedule_id,null);
    assert.equal(after.tables.tutoring_sessions[0].duration_minutes,60);
    assert.equal(after.tables.salary_records.length,1);
    assert.equal(after.tables.salary_records[0].calculated_amount,120);
    assert.equal(after.tables.salary_records[0].session_id,'lesson-1');
  } finally {await s.close();rmSync(directory,{recursive:true,force:true});}
});
