set -eu
/opt/node-v24.16.0-linux-x64/bin/node --input-type=module <<'NODE'
import {DatabaseSync} from 'node:sqlite';
import {createHash} from 'node:crypto';
import {readdirSync,readFileSync,writeFileSync} from 'node:fs';
const db=new DatabaseSync('/var/lib/teacher-time-cloud/cloud.sqlite',{readOnly:true});
db.exec('BEGIN');
const hash=x=>createHash('sha256').update(x).digest('hex').slice(0,12);
const target='e4c33a07-d73f-4ba3-bd1b-1744c5dbe459';
const pick=(r,ks)=>r&&Object.fromEntries(ks.filter(k=>k in r).map(k=>[k,r[k]]));
function inspect(row,source){
 const p=JSON.parse(row.payload),t=p.tables??{};
 const s=(t.tutoring_sessions??[]).find(s=>s.id===target);
 if(!s)return;
 const c=(t.tutoring_classes??[]).find(c=>c.id===s.class_id);
 const i=(t.salary_institutions??[]).find(i=>i.id===(s.institution_id??c?.institution_id));
 let snap;try{snap=JSON.parse(s.completion_snapshot??'null')}catch{}
 console.log(JSON.stringify({source,revision:row.revision,schema:p.schemaVersion,
 session:pick(s,['id','class_id','institution_id','scheduled_at','actual_start','duration_minutes','lesson_type','trial_kind','status','updated_at','created_at']),
 snapshotKeys:snap&&Object.keys(snap),snapshot:pick(snap??{},['gradeLevel','attendance','noShowAmount','hourlyRate','trialRate','calculatedAmount','amount','durationMinutes','institutionId']),
 student:pick(c??{},['id','grade_level','custom_hourly_rate','institution_id','updated_at']),
 institution:pick(i??{},['id','salary_rule_kind','updated_at','student_hour_bonus_rule_json']),
 rates:(t.salary_institution_grade_rates??[]).filter(r=>r.institution_id===i?.id).map(r=>pick(r,['grade_level','hourly_rate','trial_rate','conversion_reward_hours','updated_at'])),
 salary:(t.salary_records??[]).filter(r=>r.session_id===target).map(r=>pick(r,['id','session_id','calculated_amount','adjusted_amount','is_settled','settled_at','created_at','updated_at']))}));
}
const rows=db.prepare('SELECT user_id,revision,payload FROM snapshots').all();
const user=rows.find(r=>hash(r.user_id)==='ce2f6a2c4cdb');
if(!user)throw Error('Account not found');
inspect(user,'current');
for(const r of db.prepare('SELECT revision,payload FROM snapshot_history WHERE user_id=? ORDER BY revision').all(user.user_id))inspect(r,'history');
console.log('syncTables',JSON.stringify(db.prepare("SELECT name FROM sqlite_master WHERE type='table' AND name LIKE 'sync_%'").all()));
const report=JSON.parse(readFileSync('/root/framework-precheck-20261107/precheck-report.json','utf8'));
const summary={};
const audit=[];
for(const a of report.accounts){
 const row=rows.find(r=>'user-'+hash(r.user_id)===a.label);
 const t=JSON.parse(row.payload).tables??{};
 for(const item of a.items){
  const key=item.code;
  const z=summary[key]??={count:0,settled:0,adjusted:0,beforeEffective:0,afterEffective:0,oldFen:0,newFen:0};
  z.count++;
  if(item.sessionId){
   const r=t.salary_records?.find(r=>r.session_id===item.sessionId);
   if(r?.is_settled===1||r?.is_settled===true)z.settled++;
   if(r?.adjusted_amount!=null)z.adjusted++;
   if(item.date<'2026-11-01')z.beforeEffective++;else z.afterEffective++;
  }
  z.oldFen+=Math.round(Number(item.old??0)*100);z.newFen+=Math.round(Number(item.new??0)*100);
  const record=item.sessionId?t.salary_records?.find(r=>r.session_id===item.sessionId):null;
  audit.push({account:a.label,...item,settled:record?.is_settled===1||record?.is_settled===true,adjusted:record?.adjusted_amount!=null,
   disposition:item.code==='L1'?'年视图显示改为逐月奖励之和；不改课次账目':item.date<'2026-11-01'?'生效日前课次冻结 legacy-v0，保留原入账金额':'历史价格已由备份查实；待确认迁移参数或保留旧算法'});
 }
}
console.log('differenceSummary',JSON.stringify(summary));
db.exec('ROLLBACK');db.close();
let previous='';
const evidence=[];
for(const name of readdirSync('/var/backups/teacher-time-cloud').filter(x=>/^cloud-2026110[1-7].*\.sqlite$/.test(x)).sort()){
 const b=new DatabaseSync('/var/backups/teacher-time-cloud/'+name,{readOnly:true});
 try{
  const r=b.prepare('SELECT revision,payload FROM snapshots WHERE user_id=?').get(user.user_id);
  if(!r)continue;
  const t=JSON.parse(r.payload).tables??{},s=t.tutoring_sessions?.find(s=>s.id===target);
  const c=t.tutoring_classes?.find(c=>c.id===s?.class_id);
  const i=t.salary_institutions?.find(i=>i.id===(s?.institution_id??c?.institution_id));
  const state={session:s&&pick(s,['duration_minutes','status','updated_at']),institution:i&&pick(i,['updated_at']),rates:t.salary_institution_grade_rates?.filter(r=>r.institution_id===i?.id).map(r=>pick(r,['grade_level','hourly_rate','trial_rate'])),salary:t.salary_records?.filter(r=>r.session_id===target).map(r=>pick(r,['calculated_amount','adjusted_amount','is_settled','created_at']))};
  const value=JSON.stringify(state);
  if(value!==previous){const e={backup:name,revision:r.revision,...state};evidence.push(e);console.log('backupEvidence',JSON.stringify(e));previous=value;}
 }finally{b.close();}
}
writeFileSync('/root/framework-precheck-20261107/difference-audit.json',JSON.stringify({summary,evidence,audit},null,2)+'\n',{mode:0o600});
NODE
