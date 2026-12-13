import {test} from 'node:test';
import assert from 'node:assert/strict';
import {mkdtempSync,rmSync,readFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createService} from '../src/server.mjs';
import {createSyncSchema,syncSchema} from '../src/sync-schema.mjs';
import {issueCodes,redeemCode} from '../src/membership.mjs';

// Synthetic history: pretend schema 49 introduced lesson_prep and courses.block_fill_color,
// so a schema-48 client stands in for any older installed client.
const config = {oldestSchema:48,apps:{'0.2.33':48,'0.2.34':49},additions:{'49':{tables:['lesson_prep'],columns:{courses:['block_fill_color']}}}};
const OLD = {'X-TTM-App-Version':'0.2.33','X-TTM-Schema':'48'};
const NEW = {'X-TTM-App-Version':'0.2.34','X-TTM-Schema':'49'};
const FORGED = {'X-TTM-App-Version':'0.2.33','X-TTM-Schema':'999'};
const course = (id,name,extra={}) => ({id,name,class_name:'',location:'',duration_minutes:45,color:'#3b82f6',created_at:'2026-11-01',updated_at:'2026-11-01',
  block_accent_color:null,prev_block_fill_color:null,prev_block_accent_color:null,...extra});

test('headers negotiate a schema no higher than the app version whitelist', () => {
  const s = createSyncSchema({config,current:49});
  const h = v => Object.fromEntries(Object.entries(v).map(([k,x]) => [k.toLowerCase(),x]));
  assert.deepEqual(s.negotiate({}),{app:null,schema:48});
  assert.deepEqual(s.negotiate({'x-ttm-app-version':'0.2.34'}),{app:null,schema:48});
  assert.deepEqual(s.negotiate(h(OLD)),{app:'0.2.33',schema:48});
  assert.deepEqual(s.negotiate(h(NEW)),{app:'0.2.34',schema:49});
  assert.equal(s.negotiate(h(FORGED)).schema,48);
  assert.equal(s.negotiate({'x-ttm-app-version':'9.9.9','x-ttm-schema':'999'}).schema,49);
  assert.equal(s.negotiate({'x-ttm-app-version':'0.1.0','x-ttm-schema':'49'}).schema,48);
  assert.equal(s.negotiate({'x-ttm-app-version':'0.2.34-dev','x-ttm-schema':'49'}).schema,48);
  assert.doesNotThrow(() => s.requireWritable({app:null}));
  const gated = createSyncSchema({config,current:49,minimumVersion:'0.2.34'});
  assert.throws(() => gated.requireWritable(gated.negotiate({})),e => e.status===426 && e.message==='请更新软件后再保存到云端');
  assert.throws(() => gated.requireWritable(gated.negotiate(h(OLD))),/请更新软件/);
  assert.doesNotThrow(() => gated.requireWritable(gated.negotiate(h(NEW))));
  assert.throws(() => createSyncSchema({config:{...config,apps:{'0.2.35':50}},current:49}),/配置无效/);
  assert.throws(() => createSyncSchema({config:{...config,additions:{'48':{}}},current:49}),/配置无效/);
  assert.throws(() => createSyncSchema({config,current:49,minimumVersion:'latest'}),/配置无效/);
  // The shipped whitelist must let the current desktop release reach the server schema.
  const release = /updateVersion = '([^']+)'/.exec(readFileSync(new URL('../../app_flutter/lib/domain/services/update_version.dart',import.meta.url),'utf8'))[1];
  assert.equal(syncSchema.negotiate({'x-ttm-app-version':release,'x-ttm-schema':String(syncSchema.current)}).schema,syncSchema.current);
});

async function start(options) {
  const directory = mkdtempSync(join(tmpdir(),'ttm-sync-schema-'));
  const service = createService({directory,syncSchemaConfig:config,...options});
  await new Promise(resolve => service.server.listen(0,'127.0.0.1',resolve));
  const call = async (path,method='GET',data,token,headers={}) => {
    const response = await fetch(`http://127.0.0.1:${service.server.address().port}${path}`,{method,
      headers:{'Content-Type':'application/json','X-TTM-Protocol':'2026-12-06','X-TTM-Platform':'windows','X-TTM-Client-Now':String(Date.now()),'X-TTM-Server-Seen':String(Date.now()),...(token?{Authorization:`Bearer ${token}`}:{}),...headers},body:data?JSON.stringify(data):undefined});
    return {status:response.status,body:await response.json()};
  };
  const account = await call('/v1/register','POST',{phone:'13849549093',realName:'测试用户',password:'test-password-one'});
  redeemCode(service.db,account.body.userId,issueCodes(service.db,{days:30})[0].code,Date.now());
  return {service,call,token:account.body.token,close:async () => {await service.close();rmSync(directory,{recursive:true,force:true});}};
}

test('old clients never receive unknown tables or columns and never erase them', async () => {
  const {call,token,close} = await start();
  try {
    const pack = {format:'teacher-time-manager-datapack',version:2,schemaVersion:49,files:{},
      tables:{courses:[course('c1','语文',{block_fill_color:'#ff0000'}),course('c2','数学',{block_fill_color:'#00ff00'})],lesson_prep:[{prep_key:'k',prep_done:1,updated_at:'2026-11-01'}]}};
    assert.equal((await call('/v1/snapshot','PUT',{revision:0,pack},token,NEW)).body.revision,1);
    for (const headers of [{},OLD,FORGED]) {
      const old = (await call('/v1/snapshot','GET',undefined,token,headers)).body.pack;
      assert.equal(old.schemaVersion,48);
      assert.equal('lesson_prep' in old.tables,false);
      assert.ok(old.tables.courses.every(r => !('block_fill_color' in r)));
    }
    const full = (await call('/v1/snapshot','GET',undefined,token,NEW)).body.pack;
    assert.equal(full.tables.courses[0].block_fill_color,'#ff0000');
    assert.equal(full.tables.lesson_prep.length,1);
    const state = await call('/v1/mobile/state','GET',undefined,token);
    assert.deepEqual(Object.keys(state.body).sort(),['pushEnabled','revision']);

    // An old whole-pack write keeps hidden columns and tables.
    const stale = {format:'teacher-time-manager-datapack',version:2,schemaVersion:48,files:{},tables:{courses:[course('c1','语文改'),course('c2','数学')].map(({block_fill_color,...r}) => r)}};
    assert.equal((await call('/v1/snapshot','PUT',{revision:1,pack:stale},token)).status,200);
    let kept = (await call('/v1/snapshot','GET',undefined,token,NEW)).body.pack;
    assert.equal(kept.schemaVersion,49);
    assert.deepEqual(kept.tables.courses.map(r => [r.name,r.block_fill_color]),[['语文改','#ff0000'],['数学','#00ff00']]);
    assert.equal(kept.tables.lesson_prep.length,1);
    // An old client whose database gained newer tables or columns: they are silently
    // dropped and the stored values stay; a column the server does not know is still refused.
    const leaking = structuredClone(stale);
    leaking.schemaVersion = 49;
    leaking.tables.courses[0].block_fill_color = '#000000';
    leaking.tables.lesson_prep = [{prep_key:'k',prep_done:0,updated_at:'2026-11-03'}];
    assert.equal((await call('/v1/snapshot','PUT',{revision:2,pack:leaking},token,OLD)).status,200);
    kept = (await call('/v1/snapshot','GET',undefined,token,NEW)).body.pack;
    assert.deepEqual(kept.tables.courses.map(r => [r.name,r.block_fill_color]),[['语文改','#ff0000'],['数学','#00ff00']]);
    assert.deepEqual(kept.tables.lesson_prep.map(r => r.prep_done),[1]);
    const unknown = structuredClone(stale);
    unknown.tables.courses[0].no_such_column = 1;
    assert.equal((await call('/v1/snapshot','PUT',{revision:3,pack:unknown},token,OLD)).status,400);

    // Record sync bootstrap and pull are trimmed, including the table list.
    const boot = (await call('/v2/sync/bootstrap','POST',{revision:3},token)).body;
    assert.equal('lesson_prep' in boot.keys,false);
    assert.ok(boot.records.every(r => r.table !== 'lesson_prep' && !('block_fill_color' in (r.row ?? {}))));
    assert.equal('lesson_prep' in boot.pack.tables,false);
    assert.ok(boot.basePack.tables.courses.every(r => !('block_fill_color' in r)));
    assert.ok((await call('/v2/sync/bootstrap','POST',{revision:3},token,NEW)).body.keys.lesson_prep);
    const c1 = boot.records.find(r => r.key === '["c1"]');
    const op = (id,records) => ({generation:boot.generation,operationId:id.repeat(16),records});

    // Old push: accepted, response trimmed, hidden column preserved.
    const pushed = await call('/v2/sync/push','POST',op('a',[{table:'courses',key:'["c1"]',baseVersion:c1.version,row:{...c1.row,name:'语文二'}}]),token);
    assert.equal(pushed.status,200);
    assert.equal('block_fill_color' in pushed.body.records[0].row,false);
    const now = (await call('/v2/sync/bootstrap','POST',{revision:4},token,NEW)).body.records.find(r => r.key === '["c1"]');
    assert.deepEqual([now.row.name,now.row.block_fill_color,now.version],['语文二','#ff0000',c1.version+1]);
    // Hidden tables and columns pushed by an old client are dropped, not stored and not echoed.
    const dropped = await call('/v2/sync/push','POST',op('b',[{table:'lesson_prep',key:'["k"]',baseVersion:1,row:{prep_key:'k',prep_done:0,updated_at:'2026-11-02'}},
      {table:'courses',key:'["c1"]',baseVersion:now.version,row:{...now.row,block_fill_color:'#123456'}}]),token,OLD);
    assert.equal(dropped.status,200);
    assert.deepEqual(dropped.body.records.map(r => [r.table,r.version,'block_fill_color' in r.row]),[['courses',now.version,false]]);
    const after = (await call('/v2/sync/bootstrap','POST',{revision:5},token,NEW)).body.records;
    assert.equal(after.find(r => r.key === '["c1"]').row.block_fill_color,'#ff0000');
    assert.deepEqual(after.filter(r => r.table === 'lesson_prep').map(r => [r.version,r.row.prep_done]),[[1,1]]);
    const strange = await call('/v2/sync/push','POST',op('g',[{table:'courses',key:'["c1"]',baseVersion:now.version,row:{...now.row,no_such_column:1}}]),token,OLD);
    assert.equal(strange.status,400);

    // A new device edits only hidden data: old pulls get no unknown table or column.
    await call('/v2/sync/push','POST',op('c',[{table:'lesson_prep',key:'["k"]',baseVersion:1,row:{prep_key:'k',prep_done:0,updated_at:'2026-11-02'}},
      {table:'courses',key:'["c2"]',baseVersion:1,row:{...course('c2','数学'),block_fill_color:'#0000ff'}}]),token,NEW);
    const pulled = (await call('/v2/sync/pull','POST',{generation:boot.generation,cursor:0},token,FORGED)).body;
    const seen = pulled.changes.flatMap(c => c.records);
    assert.ok(seen.every(r => r.table !== 'lesson_prep' && !('block_fill_color' in (r.row ?? {}))));
    assert.ok(seen.some(r => r.key === '["c2"]'));
    const newPull = (await call('/v2/sync/pull','POST',{generation:boot.generation,cursor:0},token,NEW)).body;
    assert.ok(newPull.changes.flatMap(c => c.records).some(r => r.table === 'lesson_prep'));

    // Same field changed on both sides: conflict, trimmed for the old device.
    const conflict = (await call('/v2/sync/push','POST',op('d',[{table:'courses',key:'["c2"]',baseVersion:1,row:{...boot.records.find(r => r.key === '["c2"]').row,name:'数学乙'}}]),token)).body;
    assert.equal(conflict.conflicts.length,1);
    assert.equal('block_fill_color' in conflict.conflicts[0].row,false);

    // A delete stays a tombstone: a stale old device cannot resurrect it.
    const current = (await call('/v2/sync/bootstrap','POST',{revision:4},token,NEW)).body.records.find(r => r.key === '["c1"]');
    await call('/v2/sync/push','POST',op('e',[{table:'courses',key:'["c1"]',baseVersion:current.version,row:null}]),token,NEW);
    const revived = (await call('/v2/sync/push','POST',op('f',[{table:'courses',key:'["c1"]',baseVersion:current.version,row:{...c1.row,name:'复活'}}]),token)).body;
    assert.deepEqual(revived.conflicts.map(c => c.row),[null]);
    assert.equal((await call('/v2/sync/bootstrap','POST',{revision:5},token,NEW)).body.records.find(r => r.key === '["c1"]').row,null);
  } finally {await close();}
});

test('minimum sync version rejects old or unlabelled writes and reconnects but keeps reads open', async () => {
  const {call,token,close} = await start({minSyncVersion:'0.2.34'});
  try {
    const pack = {format:'teacher-time-manager-datapack',version:2,files:{},tables:{courses:[course('c1','语文')]}};
    for (const headers of [{},OLD]) {
      const rejected = await call('/v1/snapshot','PUT',{revision:0,pack},token,headers);
      assert.deepEqual([rejected.status,rejected.body.message],[426,'请更新软件后再保存到云端']);
    }
    assert.equal((await call('/v1/snapshot','PUT',{revision:0,pack},token,NEW)).status,200);
    assert.equal((await call('/v1/snapshot','GET',undefined,token)).body.pack.tables.courses[0].name,'语文');
    assert.equal((await call('/v1/mobile/state','GET',undefined,token)).body.revision,1);
    // Old desktop clients cannot reconnect, so their cached edits are never reconciled away.
    for (const headers of [{},OLD,{'X-TTM-App-Version':'0.2.34'}]) {
      const refused = await call('/v2/sync/bootstrap','POST',{revision:1},token,headers);
      assert.deepEqual([refused.status,refused.body.message],[426,'请更新软件后再保存到云端']);
    }
    // A refused bootstrap leaves no record-sync state behind.
    assert.equal((await call('/v1/snapshot','PUT',{revision:1,pack},token,NEW)).status,200);
    const boot = (await call('/v2/sync/bootstrap','POST',{revision:2},token,NEW)).body;
    assert.equal(boot.records[0].row.name,'语文');
    const body = {generation:boot.generation,operationId:'a'.repeat(16),records:[{table:'courses',key:'["c1"]',baseVersion:boot.records[0].version,row:{...boot.records[0].row,name:'新'}}]};
    const rejected = await call('/v2/sync/push','POST',body,token);
    assert.deepEqual([rejected.status,rejected.body.message],[426,'请更新软件后再保存到云端']);
    assert.equal((await call('/v2/sync/pull','POST',{generation:boot.generation,cursor:0},token)).status,200);
    // The same queued operation is accepted once the client is updated.
    assert.equal((await call('/v2/sync/push','POST',body,token,NEW)).body.records[0].row.name,'新');
  } finally {await close();}
});

test('without a minimum sync version a client that does not speak this protocol is still rejected', async () => {
  const {call,token,close} = await start();
  try {
    const pack = {format:'teacher-time-manager-datapack',version:2,files:{},tables:{courses:[course('c1','语文')]}};
    const omitted = {'X-TTM-Protocol': '', 'X-TTM-Platform': 'windows', 'X-TTM-Client-Now': String(Date.now())};
    const rejected = await call('/v1/snapshot','PUT',{revision:0,pack},token,omitted);
    assert.equal(rejected.status, 426);
    assert.equal(rejected.body.code, 'E_PROTOCOL');
    assert.equal((await call('/v1/snapshot','PUT',{revision:0,pack},token)).status,200);
  } finally {await close();}
});

test('a deleted record is not restored when the client adopts the tombstone version', async () => {
  const {call,token,close} = await start();
  try {
    const pack = {format:'teacher-time-manager-datapack',version:2,files:{},tables:{courses:[course('c1','语文')]}};
    await call('/v1/snapshot','PUT',{revision:0,pack},token,NEW);
    const boot = (await call('/v2/sync/bootstrap','POST',{revision:1},token,NEW)).body;
    const current = boot.records.find(r => r.key === '["c1"]');
    const op = (id, records) => ({generation:boot.generation, operationId:id, records});
    await call('/v2/sync/push','POST',op('d'.repeat(16),[{table:'courses',key:'["c1"]',baseVersion:current.version,row:null}]),token,NEW);
    const deleted = (await call('/v2/sync/bootstrap','POST',{revision:2},token,NEW)).body.records.find(r => r.key === '["c1"]');
    const revived = await call('/v2/sync/push','POST',op('e'.repeat(16),[{table:'courses',key:'["c1"]',baseVersion:deleted.version,row:{...current.row,name:'复活'}}]),token,NEW);
    assert.equal(revived.body.conflicts[0].row, null);
    assert.equal((await call('/v2/sync/bootstrap','POST',{revision:3},token,NEW)).body.records.find(r => r.key === '["c1"]').row, null);
  } finally {await close();}
});
