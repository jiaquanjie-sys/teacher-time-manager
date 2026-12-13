import {test} from 'node:test';
import assert from 'node:assert/strict';
import {generateKeyPairSync,sign,createHash} from 'node:crypto';
import {mkdtempSync,rmSync} from 'node:fs';
import {join} from 'node:path';
import {tmpdir} from 'node:os';
import {createService} from '../src/server.mjs';
import {createAdministrator} from '../src/admin-web.mjs';
import {verifyRelease,safeUpdatePath} from '../src/updates.mjs';

test('signed release drafts, authenticated upload, publish, ranges and withdrawal',async()=>{
  const {privateKey,publicKey}=generateKeyPairSync('ed25519');
  const dir=mkdtempSync(join(tmpdir(),'ttm-update-test-'));
  const service=createService({directory:dir,updateKey:publicKey});
  await createAdministrator(service.db,'release-admin','release-password-123');
  await new Promise(r=>service.server.listen(0,'127.0.0.1',r));
  const base=`http://127.0.0.1:${service.server.address().port}`;
  let cookie='',csrf='';
  async function call(path,body,auth=true) {
    return fetch(base+path,{method:body?'POST':'GET',headers:{'Content-Type':'application/json','X-TTM-Protocol':'2026-12-06','X-TTM-Platform':'windows','X-TTM-Client-Now':String(Date.now()),'X-TTM-Server-Seen':String(Date.now()),...(auth?{'Cookie':cookie,'X-CSRF-Token':csrf}:{})},body:body?JSON.stringify(body):undefined});
  }
  const bytes=Buffer.from('test executable bytes');
  const sha=createHash('sha256').update(bytes).digest('hex');
  const data={format:'ttm-update-v1',platform:'windows-x64',version:'0.2.24',build:25,notes:'测试',files:['teacher_time_manager.exe','ttm_updater.exe','data/app.so'].map(path=>({path,size:bytes.length,sha256:sha}))};
  const payload=Buffer.from(JSON.stringify(data));
  const envelope={payload:payload.toString('base64'),signature:sign(null,payload,privateKey).toString('base64')};
  try {
    assert.equal((await call('/admin/api/updates/draft',envelope,false)).status,401);
    const login=await call('/admin/api/login',{username:'release-admin',password:'release-password-123'});
    cookie=login.headers.get('set-cookie').split(';')[0];csrf=(await login.json()).csrf;
    assert.equal((await call('/admin/api/updates/draft',{...envelope,signature:Buffer.alloc(64).toString('base64')})).status,400);
    assert.equal((await call('/admin/api/updates/draft',envelope)).status,200);
    assert.equal((await (await call('/v1/updates/latest')).json()).release,null);
    assert.equal((await call('/admin/api/updates/publish',{build:25})).status,400);
    assert.equal((await call('/admin/api/updates/chunk',{sha256:sha,size:bytes.length,offset:0,data:bytes.subarray(0,5).toString('base64')})).status,200);
    const offset=await (await call('/admin/api/updates/chunk',{sha256:sha,size:bytes.length,offset:0,data:''})).json();assert.equal(offset.offset,5);
    await call('/admin/api/updates/chunk',{sha256:sha,size:bytes.length,offset:5,data:bytes.subarray(5).toString('base64')});
    assert.equal((await call(`/v1/updates/files/${sha}`)).status,404);
    assert.equal((await call('/admin/api/updates/publish',{build:25})).status,200);
    const latest=await (await call('/v1/updates/latest')).json();assert.equal(verifyRelease(latest.release,publicKey).build,25);
    const ranged=await fetch(`${base}/v1/updates/files/${sha}`,{headers:{Range:'bytes=5-'}});
    assert.equal(ranged.status,206);assert.deepEqual(Buffer.from(await ranged.arrayBuffer()),bytes.subarray(5));
    assert.equal((await fetch(`${base}/v1/updates/files/${sha}`,{headers:{Range:'bytes=999-'}})).status,416);
    assert.equal((await call('/admin/api/updates/withdraw',{build:25})).status,200);
    assert.equal((await (await call('/v1/updates/latest')).json()).release,null);
    assert.equal((await call(`/v1/updates/files/${sha}`)).status,404);
    for(const name of ['../data.db','C:/data/app.so','data/../../x','data/NUL','data/a:stream','data/a\\b','data//b','data/con.txt','data/a.'])assert.equal(safeUpdatePath(name),false,name);
  } finally {await service.close();rmSync(dir,{recursive:true,force:true});}
});
