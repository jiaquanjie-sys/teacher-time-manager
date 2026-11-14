set -eu
umask 077
/opt/node-v24.16.0-linux-x64/bin/node --input-type=module <<'JS'
import {randomBytes,randomUUID} from 'node:crypto';
import {writeFileSync,existsSync} from 'node:fs';
const file='/root/ttm-mobile-smoke.json';
if(existsSync(file))throw Error('Existing smoke account must be cleaned first');
const phone='199999'+String(Math.floor(Math.random()*100000)).padStart(5,'0');
const password=randomBytes(24).toString('hex');
async function call(path,method,data,token) {
 const r=await fetch('http://127.0.0.1:8080'+path,{method,headers:{'Content-Type':'application/json',...(token?{Authorization:'Bearer '+token}:{})},body:JSON.stringify(data)});
 const result=await r.json();if(!r.ok)throw Error('Smoke request failed: '+r.status);return result;
}
const auth=await call('/v1/register','POST',{phone,realName:'安卓配套端临时验收',password});
writeFileSync(file,JSON.stringify({...auth,phone,password,purpose:'android-smoke-20261014'}),{mode:0o600});
const now=Date.now();
const tasks=[['备课','准备明日教学内容',30,'整理教学资料'],['会议','教研会议',90,'会议室 A']].map(([type,title,minutes,notes])=>({id:randomUUID(),type_label:type,title,color:'#176B61',scheduled_at:new Date(now+minutes*60000).toISOString(),duration_minutes:45,status:'planned',notes,created_at:new Date(now).toISOString(),updated_at:new Date(now).toISOString()}));
const pack={format:'teacher-time-manager-datapack',version:2,tables:{custom_tasks:tasks},files:{}};
await call('/v1/snapshot','PUT',{revision:0,pack},auth.token);
const state=await fetch('http://127.0.0.1:8080/v1/mobile/state',{headers:{Authorization:'Bearer '+auth.token}}).then(r=>r.json());
console.log('Isolated smoke account created; mobile state:',JSON.stringify(state));
JS
