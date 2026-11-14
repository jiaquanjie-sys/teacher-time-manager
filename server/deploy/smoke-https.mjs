import assert from 'node:assert/strict';
import {randomUUID,randomBytes} from 'node:crypto';
const base='https://api.teacherdesk.top';
async function call(path,method='GET',data,token){
 const r=await fetch(base+path,{method,headers:{'Content-Type':'application/json',...(token?{Authorization:`Bearer ${token}`}:{})},body:data?JSON.stringify(data):undefined,signal:AbortSignal.timeout(20000)});
 return {status:r.status,body:await r.json()};
}
const email=`deployment-${randomUUID()}@deployment-test.invalid`;
const password=randomBytes(32).toString('hex');
const a=await call('/v1/register','POST',{email,password});
assert.equal(a.status,201);
console.log('Test account:',email);
const token=a.body.token;
const m=await call('/v1/membership','GET',undefined,token);
assert.equal(m.body.active,true);assert.equal(m.body.trialUsed,true);
assert.ok(Math.abs(m.body.expiresAt-m.body.serverTime-30*86400000)<60000);
const pack={format:'teacher-time-manager-datapack',version:2,tables:{semesters:[{name:'deployment smoke test'}]},files:{}};
assert.equal((await call('/v1/snapshot','PUT',{revision:0,pack},token)).body.revision,1);
const b=await call('/v1/login','POST',{email,password});assert.equal(b.status,200);
assert.deepEqual((await call('/v1/snapshot','GET',undefined,b.body.token)).body.pack,pack);
assert.equal((await call('/v1/snapshot','PUT',{revision:0,pack},b.body.token)).status,409);
await call('/v1/logout','POST',{},token);await call('/v1/logout','POST',{},b.body.token);
assert.equal((await call('/v1/membership','GET',undefined,b.body.token)).status,401);
console.log('PASS: HTTPS, registration, automatic 30-day trial, login, cloud save/restore, stale-write protection, logout.');
