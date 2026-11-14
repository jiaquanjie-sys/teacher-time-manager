set -eu
/opt/node-v24.16.0-linux-x64/bin/node --input-type=module <<'JS'
import {readFileSync} from 'node:fs';
const account=JSON.parse(readFileSync('/root/ttm-mobile-smoke.json','utf8'));
if(account.purpose!=='android-smoke-20261014')throw Error('Wrong smoke account');
const headers={Authorization:'Bearer '+account.token,'Content-Type':'application/json'};
const url='http://127.0.0.1:8080/v1/snapshot';
const current=await fetch(url,{headers}).then(r=>r.json());
const task=current.pack.tables.custom_tasks[0];
task.title='手机提醒验收';task.notes='合成任务，用于确认后台通知';
task.scheduled_at=new Date(Date.now()+11*60000).toISOString();
task.updated_at=new Date().toISOString();
const r=await fetch(url,{method:'PUT',headers,body:JSON.stringify({revision:current.revision,pack:current.pack})});
if(!r.ok)throw Error('Smoke update failed');
console.log('Synthetic task updated, reminder due in one minute; revision:',(await r.json()).revision);
JS
