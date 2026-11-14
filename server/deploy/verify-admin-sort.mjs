import {readFileSync} from 'node:fs';
const base='http://127.0.0.1:8080';
const credentials=JSON.parse(readFileSync('/root/teacher-time-admin-initial.json','utf8'));
const login=await fetch(base+'/admin/api/login',{method:'POST',headers:{'Content-Type':'application/json',Origin:base},body:JSON.stringify({username:credentials.username,password:credentials.password})});
const data=await login.json();if(!login.ok)throw Error('Admin verification login failed');
const cookie=login.headers.get('set-cookie').split(';')[0];
try{
 for(const sort of ['registered_asc','registered_desc','activity']){
  const response=await fetch(base+'/admin/api/users?sort='+sort,{headers:{Cookie:cookie}});
  const result=await response.json();if(!response.ok||result.sort!==sort)throw Error('User sort failed: '+sort);
  const field=sort==='activity'?'last_active':'registered';
  const values=result.rows.map(r=>r[field]);
  let unknown=false,previous;
  for(const value of values){if(value==null){unknown=true;continue;}if(unknown)throw Error('Unknown time ordered before known');if(previous!=null&&(sort==='registered_asc'?value<previous:value>previous))throw Error('Unexpected order');previous=value;}
  console.log(JSON.stringify({sort,rows:result.rows.length,total:result.total,orderVerified:true}));
 }
 const script=await (await fetch(base+'/admin/app.js')).text();
 const css=await (await fetch(base+'/admin/style.css')).text();
 if(!script.includes('最近活跃优先')||!css.includes('overflow-y:auto')||!css.includes('min-height:0'))throw Error('Admin assets mismatch');
 const latest=await (await fetch(base+'/v1/updates/latest')).json();
 const manifest=JSON.parse(Buffer.from(latest.release.payload,'base64'));
 if(latest.forceInstall!==false||latest.minimumSyncVersion!==null)throw Error('Unexpected client update policy');
 console.log(JSON.stringify({assetsVerified:true,clientVersion:manifest.version,clientBuild:manifest.build,forceInstall:latest.forceInstall,minimumSyncVersion:latest.minimumSyncVersion}));
}finally{
 await fetch(base+'/admin/api/logout',{method:'POST',headers:{Cookie:cookie,Origin:base,'Content-Type':'application/json','X-CSRF-Token':data.csrf},body:'{}'});
}
