import {readFileSync,writeFileSync} from 'node:fs';
import {createHash,createPublicKey} from 'node:crypto';
import {verifyRelease} from '/opt/teacher-time-cloud/current/src/updates.mjs';
const mode=process.argv[2];
const releaseVersion=process.argv[3]??'0.2.37';
const releaseBuild=Number(process.argv[4]??38);
// Only use this flag after the user explicitly requests a forced update.
const forceInstall=process.argv.includes('--force-install');
if(!/^\d+\.\d+\.\d+$/.test(releaseVersion)||!Number.isSafeInteger(releaseBuild)||releaseBuild<38)throw Error('Invalid release');
if(!['client','policy','rules','status'].includes(mode))throw Error('Expected client, policy, rules or status');
const base='http://127.0.0.1:8080';
let cookie='',csrf='';
async function call(path,body){
 const r=await fetch(base+'/admin/api/'+path,{method:body?'POST':'GET',signal:AbortSignal.timeout(120000),
  headers:{Cookie:cookie,...(body?{'Content-Type':'application/json',Origin:base,'X-CSRF-Token':csrf}:{})},
  body:body?JSON.stringify(body):undefined});
 const d=await r.json();if(!r.ok)throw Error(path+' '+r.status+' '+(d.message??'Request failed'));
 if(path==='login'){cookie=r.headers.get('set-cookie').split(';')[0];csrf=d.csrf;}
 return d;
}
const credentials=JSON.parse(readFileSync('/root/teacher-time-admin-initial.json','utf8'));
await call('login',{username:credentials.username,password:credentials.password});
try{
 const signing=await call('rules/signing');
 if(signing.keyId!=='ed25519:4707a931a2d44aa9')throw Error('Unexpected rule signing key: '+JSON.stringify(signing));
 if(mode==='client'){
  const bytes=readFileSync('/root/TeacherTimeManager-'+releaseVersion+'.ttmupdate');
  if(bytes.subarray(0,8).toString()!=='TTMUPD1\n')throw Error('Invalid package');
  const n=bytes.readUInt32LE(8),envelope=JSON.parse(bytes.subarray(12,12+n));
  const key=createPublicKey(readFileSync('/opt/teacher-time-cloud/current/src/update-public-key.pem'));
  const m=verifyRelease(envelope,key);
  if(m.version!==releaseVersion||m.build!==releaseBuild)throw Error('Unexpected client version');
  let offset=12+n;
  const files=m.files.map(f=>{const data=bytes.subarray(offset,offset+f.size);offset+=f.size;
   if(data.length!==f.size||createHash('sha256').update(data).digest('hex')!==f.sha256)throw Error('Corrupt package: '+f.path);
   return {...f,data};});
  if(offset!==bytes.length)throw Error('Invalid package length');
  const list=await call('updates');
  const existing=list.rows?.find(r=>r.build===releaseBuild);
  if(existing?.status==='published')console.log('Client already published');
  else{
   const draft=await call('updates/draft',envelope),missing=new Set(draft.missing.map(f=>f.sha256));
   for(const f of files){
    if(!missing.has(f.sha256))continue;
    let pos=0;
    do{const r=await call('updates/chunk',{sha256:f.sha256,size:f.size,offset:pos,data:f.data.subarray(pos,pos+384*1024).toString('base64')});
     if(r.complete)break;if(r.offset===pos)throw Error('Upload stalled');pos=r.offset;
    }while(pos<f.size);
   }
   await call('updates/publish',{build:releaseBuild});
  }
  // Always apply the requested policy, including re-runs after the build is already public.
  await call('updates/policy',{build:releaseBuild,forceInstall,minimumSyncVersion:null});
  console.log('Client published: '+releaseVersion+' build '+releaseBuild+', forceInstall='+forceInstall+', minimumSyncVersion=null');
 }
 if(mode==='policy'){
  const result=await call('updates/policy',{build:releaseBuild,forceInstall,minimumSyncVersion:null});
  console.log('Update policy: '+JSON.stringify(result));
 }
 if(mode==='rules'){
  const updates=await (await fetch(base+'/v1/updates/latest')).json();
  const manifest=JSON.parse(Buffer.from(updates.release.payload,'base64'));
  if(manifest.build!==38)throw Error('Trusted client must be published before official rules');
  const institutions=await call('rules/institutions');
  if(!institutions.rows.some(i=>i.id==='generic'))await call('rules/institutions',{id:'generic',name:'通用规则',showInReviews:false});
  const packages=(await call('rules/packages')).rows;
  for(const [id,institution] of [['official.wenxiaoxing-parttime','wenxiaoxing'],['official.ruixue','ruixue'],['official.grade-hourly','generic'],['official.grade-hourly-overtime','generic']]){
   if(packages.some(p=>p.id===id&&p.version==='1.0.0'&&p.status==='published'))continue;
   const text=readFileSync('/root/framework-rule-packs/rule-packs/official/'+id+'.ttmrule','utf8');
   const saved=await call('rules/packages/save',{text,officialInstitutionId:institution,notes:'计薪规则框架首次上线'});
   if(!saved.accepted)throw Error(id+' gates failed: '+JSON.stringify(saved.report));
   await call('rules/packages/publish',{id,version:'1.0.0',updatePolicy:'optional',note:'用户授权正式上线；保留已确认机构的旧算法与历史原账'});
   console.log('Official rule published: '+id+'@1.0.0');
  }
  await call('rule-framework-settings',{compatibilityEndsOn:'2027-02-07'});
 }
 const status={signing,updates:await call('updates'),packages:(await call('rules/packages')).rows,
  settings:await call('rule-framework-settings')};
 writeFileSync('/root/framework-published-status.json',JSON.stringify(status,null,2)+'\n',{mode:0o600});
 console.log(JSON.stringify({signing:status.signing,packages:status.packages.map(p=>({id:p.id,version:p.version,status:p.status})),settings:status.settings}));
}finally{await call('logout',{});}
