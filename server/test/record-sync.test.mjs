import {test} from 'node:test';
import assert from 'node:assert/strict';
import {mkdtempSync,rmSync,readFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createService} from '../src/server.mjs';
import {bootstrapSync,completeLesson,configureSalaryLedger,pushSync,pullSync} from '../src/record-sync.mjs';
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

const lessonStamp = '2026-12-19T02:00:00.000Z';
const scheduledLesson = (id, extra = {}) => ({
  id, class_id: null, scheduled_at: lessonStamp, actual_start: null, actual_end: null, status: 'scheduled',
  duration_minutes: 60, lesson_type: 'regular', notes: '', completion_snapshot: null, trial_kind: null,
  institution_id: null, pricing_order_key: `${lessonStamp}|000000|${id}`, occurrence_timezone: 'Asia/Shanghai',
  occurrence_local_date: '2026-12-19', linked_schedule_id: null, occurrence_key: null,
  created_at: lessonStamp, updated_at: lessonStamp, ...extra,
});
const completedLesson = (row) => ({
  ...row, actual_start: row.scheduled_at, actual_end: '2026-12-19T03:00:00.000Z', status: 'completed',
  completion_snapshot: '{}', updated_at: '2026-12-19T03:00:00.000Z',
});

function openSyncAccount() {
  const directory = mkdtempSync(join(tmpdir(), 'ttm-field-group-hotfix-'));
  const service = createService({directory});
  configureSalaryLedger(service.db, {enabled: false});
  service.db.prepare('INSERT INTO users VALUES(?,?,?,?)').run('a', 'a@example.com', 's', 'h');
  const boot = bootstrapSync(service.db, 'a', {revision: 0});
  return {
    service, boot, directory,
    close: async () => { await service.close(); rmSync(directory, {recursive: true, force: true}); },
  };
}

function storedLesson(service, id) {
  const row = service.db.prepare(
    "SELECT version, payload, field_stamps FROM sync_records WHERE user_id='a' AND table_name='tutoring_sessions' AND record_key=?",
  ).get(JSON.stringify([id]));
  return {version: row.version, row: JSON.parse(row.payload), stamps: JSON.parse(row.field_stamps)};
}

test('relogin_completion_with_matching_base_is_accepted', async () => {
  const account = openSyncAccount();
  try {
    const created = scheduledLesson('lesson-relogin');
    const first = pushSync(account.service.db, 'a', {
      generation: account.boot.generation,
      operationId: 'create-lesson-relogin1',
      records: [{
        table: 'tutoring_sessions', key: JSON.stringify([created.id]), baseVersion: 0, row: created,
        stamps: {scheduled_at: {updatedAt: 100}, status: {updatedAt: 100}, updated_at: {updatedAt: 100}},
      }],
    }, 100, undefined, 'pc', 'session-a');
    assert.equal(first.conflicts, undefined);
    const before = storedLesson(account.service, created.id);
    const doneRow = completedLesson(created);
    const done = pushSync(account.service.db, 'a', {
      generation: account.boot.generation,
      operationId: 'complete-lesson-relogin',
      records: [{
        table: 'tutoring_sessions', key: JSON.stringify([created.id]), baseVersion: before.version, row: doneRow,
        stamps: {
          actual_start: {updatedAt: 200}, actual_end: {updatedAt: 200},
          status: {updatedAt: 200}, updated_at: {updatedAt: 200}, completion_snapshot: {updatedAt: 200},
        },
      }],
    }, 200, undefined, 'pc', 'session-b');
    assert.equal(done.conflicts, undefined);
    const after = storedLesson(account.service, created.id);
    assert.equal(after.row.scheduled_at, created.scheduled_at);
    assert.equal(after.row.status, 'completed');
    assert.equal(after.stamps.scheduled_at.writerId, 'session-b');
    assert.equal(after.stamps.actual_start.writerId, 'session-b');
    assert.equal(after.stamps.actual_end.writerId, 'session-b');
    const audit = account.service.db.prepare(
      "SELECT field_name FROM field_change_audit WHERE user_id='a' AND operation_id='complete-lesson-relogin'",
    ).all().map(item => item.field_name);
    assert.equal(audit.includes('scheduled_at'), false);
  } finally {
    await account.close();
  }
});

test('relogin_completion_via_complete_endpoint_is_accepted', async () => {
  const account = openSyncAccount();
  try {
    const created = scheduledLesson('lesson-complete');
    pushSync(account.service.db, 'a', {
      generation: account.boot.generation,
      operationId: 'create-lesson-complete1',
      records: [{
        table: 'tutoring_sessions', key: JSON.stringify([created.id]), baseVersion: 0, row: created,
        stamps: {scheduled_at: {updatedAt: 100}, status: {updatedAt: 100}, updated_at: {updatedAt: 100}},
      }],
    }, 100, undefined, 'pc', 'session-a');
    const before = storedLesson(account.service, created.id);
    const doneRow = completedLesson(created);
    const done = completeLesson(account.service.db, 'a', {
      generation: account.boot.generation,
      operationId: 'complete-via-endpoint1',
      record: {
        table: 'tutoring_sessions', key: JSON.stringify([created.id]), baseVersion: before.version, row: doneRow,
        stamps: {
          actual_start: {updatedAt: 200}, actual_end: {updatedAt: 200},
          status: {updatedAt: 200}, updated_at: {updatedAt: 200}, completion_snapshot: {updatedAt: 200},
        },
      },
    }, 200, 'pc', undefined, 'session-b');
    assert.equal(done.records[0].row.status, 'completed');
    const after = storedLesson(account.service, created.id);
    assert.equal(after.row.scheduled_at, created.scheduled_at);
    assert.equal(after.stamps.scheduled_at.writerId, 'session-b');
    assert.equal(after.stamps.actual_start.writerId, 'session-b');
    assert.equal(after.stamps.actual_end.writerId, 'session-b');
  } finally {
    await account.close();
  }
});

test('stale_base_group_edit_still_conflicts', async () => {
  const account = openSyncAccount();
  try {
    const created = scheduledLesson('lesson-stale');
    pushSync(account.service.db, 'a', {
      generation: account.boot.generation,
      operationId: 'create-lesson-stale-01',
      records: [{
        table: 'tutoring_sessions', key: JSON.stringify([created.id]), baseVersion: 0, row: created,
        stamps: {scheduled_at: {updatedAt: 100}, status: {updatedAt: 100}, updated_at: {updatedAt: 100}},
      }],
    }, 100, undefined, 'pc', 'session-a');
    const moved = {...created, scheduled_at: '2026-12-19T04:00:00.000Z', status: 'rescheduled', updated_at: '2026-12-19T04:00:00.000Z'};
    const remote = pushSync(account.service.db, 'a', {
      generation: account.boot.generation,
      operationId: 'reschedule-lesson-stale',
      records: [{
        table: 'tutoring_sessions', key: JSON.stringify([created.id]), baseVersion: 1, row: moved,
        stamps: {scheduled_at: {updatedAt: 150}, status: {updatedAt: 150}, updated_at: {updatedAt: 150}},
      }],
    }, 150, undefined, 'pc', 'session-a');
    assert.equal(remote.conflicts, undefined);
    const stale = pushSync(account.service.db, 'a', {
      generation: account.boot.generation,
      operationId: 'complete-lesson-stale1',
      records: [{
        table: 'tutoring_sessions', key: JSON.stringify([created.id]), baseVersion: 1, row: completedLesson(created),
        stamps: {
          actual_start: {updatedAt: 200}, actual_end: {updatedAt: 200},
          status: {updatedAt: 200}, updated_at: {updatedAt: 200}, completion_snapshot: {updatedAt: 200},
        },
      }],
    }, 200, undefined, 'pc', 'session-b');
    assert.ok(stale.conflicts?.length);
    const after = storedLesson(account.service, created.id);
    assert.equal(after.row.scheduled_at, moved.scheduled_at);
    assert.equal(after.row.status, 'rescheduled');
    assert.equal(after.stamps.scheduled_at.writerId, 'session-a');
  } finally {
    await account.close();
  }
});

test('concurrent_reschedule_and_completion_conflicts_on_server', async () => {
  const account = openSyncAccount();
  try {
    const created = scheduledLesson('lesson-concurrent');
    pushSync(account.service.db, 'a', {
      generation: account.boot.generation,
      operationId: 'create-lesson-conc-001',
      records: [{
        table: 'tutoring_sessions', key: JSON.stringify([created.id]), baseVersion: 0, row: created,
        stamps: {scheduled_at: {updatedAt: 100}, status: {updatedAt: 100}, updated_at: {updatedAt: 100}},
      }],
    }, 100, undefined, 'pc', 'session-a');
    const moved = {...created, scheduled_at: '2026-12-19T06:00:00.000Z', status: 'rescheduled', updated_at: '2026-12-19T05:00:00.000Z'};
    pushSync(account.service.db, 'a', {
      generation: account.boot.generation,
      operationId: 'reschedule-concurrent1',
      records: [{
        table: 'tutoring_sessions', key: JSON.stringify([created.id]), baseVersion: 1, row: moved,
        stamps: {scheduled_at: {updatedAt: 180}, status: {updatedAt: 180}, updated_at: {updatedAt: 180}},
      }],
    }, 180, undefined, 'pc', 'session-phone');
    const localDone = completedLesson(created);
    const conflicted = pushSync(account.service.db, 'a', {
      generation: account.boot.generation,
      operationId: 'complete-concurrent-01',
      records: [{
        table: 'tutoring_sessions', key: JSON.stringify([created.id]), baseVersion: 1, row: localDone,
        stamps: {
          actual_start: {updatedAt: 200}, actual_end: {updatedAt: 200},
          status: {updatedAt: 200}, updated_at: {updatedAt: 200}, completion_snapshot: {updatedAt: 200},
        },
      }],
    }, 200, undefined, 'pc', 'session-b');
    assert.ok(conflicted.conflicts?.length);
    const after = storedLesson(account.service, created.id);
    assert.equal(after.row.status, 'rescheduled');
    assert.equal(after.row.scheduled_at, moved.scheduled_at);
  } finally {
    await account.close();
  }
});

test('duplicate_operation_has_code', async () => {
  const account = openSyncAccount();
  try {
    const first = {generation: account.boot.generation, operationId: 'duplicate-op-000001', records: [{
      table: 'semesters', key: JSON.stringify(['s1']), baseVersion: 0,
      row: {id: 's1', name: '秋', start_date: '2026-08-31', end_date: '2027-01-17', total_teaching_weeks: 18, week1_start_date: '2026-08-31', is_active: 0},
    }]};
    pushSync(account.service.db, 'a', first, 2);
    assert.throws(
      () => pushSync(account.service.db, 'a', {...first, records: [{...first.records[0], row: {...first.records[0].row, name: '春'}}]}, 3),
      error => error.status === 409 && error.code === 'E_OPERATION_REUSED' && error.message === '重复操作内容不一致',
    );
    assert.throws(
      () => pullSync(account.service.db, 'a', {generation: 'old', cursor: 0}),
      error => error.status === 409 && error.code === 'E_GENERATION' && error.message === '同步基准已变化，请重新连接并保留待提交资料',
    );
    assert.throws(
      () => pullSync(account.service.db, 'a', {generation: account.boot.generation, cursor: 999}),
      error => error.status === 409 && error.code === 'E_CURSOR' && error.message === '同步游标无效，需要恢复基准',
    );
    const completeBody = {
      generation: account.boot.generation,
      operationId: 'duplicate-complete-0001',
      record: {table: 'tutoring_sessions', key: JSON.stringify(['lesson-dup']), baseVersion: 0, row: completedLesson(scheduledLesson('lesson-dup'))},
    };
    completeLesson(account.service.db, 'a', completeBody, 4, 'pc', undefined, 'session-a');
    assert.throws(
      () => completeLesson(account.service.db, 'a', {...completeBody, record: {...completeBody.record, row: {...completeBody.record.row, notes: 'changed'}}}, 5, 'pc', undefined, 'session-a'),
      error => error.status === 409 && error.code === 'E_OPERATION_REUSED' && error.message === '重复操作内容不一致',
    );
  } finally {
    await account.close();
  }
});

test('complete_then_push_same_business_content_returns_receipt', async () => {
  const account = openSyncAccount();
  try {
    const created = scheduledLesson('lesson-envelope');
    pushSync(account.service.db, 'a', {
      generation: account.boot.generation,
      operationId: 'create-lesson-envelope1',
      records: [{
        table: 'tutoring_sessions', key: JSON.stringify([created.id]), baseVersion: 0, row: created,
        stamps: {scheduled_at: {updatedAt: 100}, status: {updatedAt: 100}, updated_at: {updatedAt: 100}},
      }],
    }, 100, undefined, 'pc', 'session-a');
    const before = storedLesson(account.service, created.id);
    const doneRow = completedLesson(created);
    const record = {
      table: 'tutoring_sessions', key: JSON.stringify([created.id]), baseVersion: before.version, row: doneRow,
      stamps: {
        actual_start: {updatedAt: 200}, actual_end: {updatedAt: 200},
        status: {updatedAt: 200}, updated_at: {updatedAt: 200}, completion_snapshot: {updatedAt: 200},
      },
    };
    const complete = completeLesson(account.service.db, 'a', {
      generation: account.boot.generation,
      operationId: 'complete-then-push-0001',
      record,
    }, 200, 'pc', undefined, 'session-a');
    const replay = pushSync(account.service.db, 'a', {
      generation: account.boot.generation,
      operationId: 'complete-then-push-0001',
      records: [record],
    }, 201, undefined, 'pc', 'session-a');
    assert.equal(replay.operationId, complete.operationId);
    assert.equal(replay.records[0].row.status, 'completed');
    const after = storedLesson(account.service, created.id);
    assert.equal(after.version, complete.records[0].version);
  } finally {
    await account.close();
  }
});

test('same_id_different_business_content_still_rejected', async () => {
  const account = openSyncAccount();
  try {
    const created = scheduledLesson('lesson-envelope-diff');
    pushSync(account.service.db, 'a', {
      generation: account.boot.generation,
      operationId: 'create-lesson-diff-0001',
      records: [{
        table: 'tutoring_sessions', key: JSON.stringify([created.id]), baseVersion: 0, row: created,
        stamps: {scheduled_at: {updatedAt: 100}, status: {updatedAt: 100}, updated_at: {updatedAt: 100}},
      }],
    }, 100, undefined, 'pc', 'session-a');
    const before = storedLesson(account.service, created.id);
    const doneRow = completedLesson(created);
    completeLesson(account.service.db, 'a', {
      generation: account.boot.generation,
      operationId: 'complete-then-diff-0001',
      record: {
        table: 'tutoring_sessions', key: JSON.stringify([created.id]), baseVersion: before.version, row: doneRow,
      },
    }, 200, 'pc', undefined, 'session-a');
    assert.throws(
      () => pushSync(account.service.db, 'a', {
        generation: account.boot.generation,
        operationId: 'complete-then-diff-0001',
        records: [{
          table: 'tutoring_sessions', key: JSON.stringify([created.id]), baseVersion: before.version,
          row: {...doneRow, notes: 'changed'},
        }],
      }, 201, undefined, 'pc', 'session-a'),
      error => error.status === 409 && error.code === 'E_OPERATION_REUSED' && error.message === '重复操作内容不一致',
    );
  } finally {
    await account.close();
  }
});
