import {test} from 'node:test';
import assert from 'node:assert/strict';
import {mkdtempSync,rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createService} from '../src/server.mjs';
import {createAdministrator} from '../src/admin-web.mjs';

test('admin user ordering is global, stable, filtered and whitelist-only',async()=>{
  const directory=mkdtempSync(join(tmpdir(),'ttm-user-order-'));
  const service=createService({directory,clock:()=>20000});
  await new Promise(resolve=>service.server.listen(0,'127.0.0.1',resolve));
  const base=`http://127.0.0.1:${service.server.address().port}`;
  try{
    await createAdministrator(service.db,'owner','long-admin-password');
    const login=await fetch(base+'/admin/api/login',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({username:'owner',password:'long-admin-password'})});
    assert.equal(login.status,200);
    const cookie=login.headers.get('set-cookie').split(';')[0];
    for(let i=0;i<56;i++){
      const id='u'+String(i).padStart(2,'0');
      service.db.prepare('INSERT INTO users(id,email,salt,password_hash) VALUES(?,?,?,?)').run(id,id+'@example.com','unused','unused');
      service.db.prepare('INSERT INTO user_activity(user_id,registered,last_login,snapshot_updated) VALUES(?,?,?,?)').run(id,i===55?null:1000-i,i===55?null:i===0?9000:2000+i,i===1?10000:null);
    }
    const list=async(query='')=>{const response=await fetch(base+'/admin/api/users'+query,{headers:{Cookie:cookie}});assert.equal(response.status,200);return response.json();};
    const first=await list();const second=await list('?page=2');
    assert.equal(first.rows[0].id,'u54');assert.equal(first.total,56);
    assert.equal(second.rows.at(-1).id,'u55');
    assert.equal(new Set([...first.rows,...second.rows].map(r=>r.id)).size,56);
    assert.equal((await list('?sort=registered_desc')).rows[0].id,'u00');
    const active=await list('?sort=activity');
    assert.deepEqual(active.rows.slice(0,3).map(r=>r.id),['u01','u00','u54']);
    assert.equal(active.rows[0].last_active,10000);
    assert.equal((await list('?sort=activity&q=u00')).rows[0].id,'u00');
    const invalid=await fetch(base+'/admin/api/users?sort='+encodeURIComponent('registered;DROP TABLE users'),{headers:{Cookie:cookie}});
    assert.equal(invalid.status,400);assert.equal((await list()).total,56);
  }finally{await new Promise(resolve=>service.server.close(resolve));service.db.close();rmSync(directory,{recursive:true,force:true});}
});
