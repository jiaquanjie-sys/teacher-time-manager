import {test} from 'node:test';
import assert from 'node:assert/strict';
import {mkdtempSync,rmSync,readFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createService} from '../src/server.mjs';
import {bootstrapSync,pushSync,pullSync} from '../src/record-sync.mjs';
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
    assert.throws(()=>pullSync(s.db,'a',{generation:'old',cursor:0}),/基准已变化/);
    assert.throws(()=>pullSync(s.db,'a',{generation:boot.generation,cursor:999}),/游标无效/);
  } finally {await s.close();rmSync(directory,{recursive:true,force:true});}
});
