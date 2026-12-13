import {test} from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import {mkdtempSync,rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join,resolve,relative} from 'node:path';
import {createHash} from 'node:crypto';
import {createService} from '../src/server.mjs';
const hash = value => createHash('sha256').update(value).digest('hex');

for (const admin of [false,true]) for (const expire of [false,true]) {
 test(`${admin?'admin':'user'} write rejects session ${expire?'expiry':'revocation'} during body upload`,async()=>{
  const directory=mkdtempSync(join(tmpdir(),'ttm-session-race-'));
  let now=1000;
  const service=createService({directory,clock:()=>now});
  await new Promise(resolve=>service.server.listen(0,'127.0.0.1',resolve));
  const token='a'.repeat(64), csrf='b'.repeat(64);
  try {
   service.db.prepare('INSERT INTO users VALUES(?,?,?,?)').run('u','audit@example.com','unused','unused');
   service.db.prepare('INSERT INTO memberships VALUES(?,?,0)').run('u',100000);
   if(admin){
    service.db.prepare('INSERT INTO administrators VALUES(?,?,?,?)').run('a','audit','unused','unused');
    service.db.prepare('INSERT INTO admin_sessions VALUES(?,?,?,?)').run(hash(token),'a',csrf,5000);
   }else service.db.prepare('INSERT INTO sessions(token_hash,user_id,expires,platform,device_class) VALUES(?,?,?,?,?)').run(hash(token),'u',5000,'windows','pc');
   const payload=JSON.stringify(admin?{days:30,count:1,note:'audit'}:{revision:0,pack:{format:'teacher-time-manager-datapack',version:2,tables:{},files:{}}});
   const started=new Promise(resolve=>service.server.once('request',resolve));
   let request;
   const response=new Promise((resolve,reject)=>{
    request=http.request({host:'127.0.0.1',port:service.server.address().port,
     path:admin?'/admin/api/issue':'/v1/snapshot',method:admin?'POST':'PUT',
     headers:{'Content-Type':'application/json','X-TTM-Protocol':'2026-12-06','X-TTM-Platform':'windows','X-TTM-Client-Now':String(now),'X-TTM-Server-Seen':String(now),...(admin?{Cookie:`ttm_admin=${token}`,'X-CSRF-Token':csrf}:{Authorization:`Bearer ${token}`})}},res=>{
      res.resume();res.on('end',()=>resolve(res.statusCode));
     });request.on('error',reject);
   });
   request.write(payload.slice(0,1));await started;
   if(expire)now=6000;
   else service.db.exec(`DELETE FROM ${admin?'admin_sessions':'sessions'}`);
   request.end(payload.slice(1));
   assert.equal(await response,401);
   assert.equal(service.db.prepare(`SELECT count(*) n FROM ${admin?'activation_codes':'snapshots'}`).get().n,0);
  }finally{
   await service.close();
   if(relative(resolve(tmpdir()),resolve(directory)).startsWith('..'))throw Error('Unexpected temp path');
   rmSync(directory,{recursive:true,force:true});
  }
 });
}
