const fs = await import('node:fs');
const assert = (await import('node:assert/strict')).default;
const credentials=JSON.parse(fs.readFileSync('data/admin-initial-credentials.json','utf8'));
const base='https://api.teacherdesk.top';
for(const path of ['/health','/admin/','/admin/app.js','/admin/style.css']){
 const response=await fetch(base+path,{signal:AbortSignal.timeout(20000)});assert.equal(response.status,200);console.log(path,response.status);
 if(path==='/admin/')assert.match(await response.text(),/管理后台/);
}
const login=await fetch(base+'/admin/api/login',{method:'POST',headers:{'Content-Type':'application/json',Origin:base},body:JSON.stringify({username:credentials.username,password:credentials.password})});
assert.equal(login.status,200);
const cookie=login.headers.get('set-cookie');assert.match(cookie,/Secure/);assert.match(cookie,/HttpOnly/);
const session=await login.json();
const headers={Cookie:cookie.split(';')[0]};
for(const path of ['me','overview','users','codes','audit','reviews?status=all','review-staff?status=all','review-comments']){const response=await fetch(base+'/admin/api/'+path,{headers});assert.equal(response.status,200);await response.json();console.log('Authenticated '+path,200);}
const logout=await fetch(base+'/admin/api/logout',{method:'POST',headers:{...headers,'Content-Type':'application/json','X-CSRF-Token':session.csrf,Origin:base},body:'{}'});assert.equal(logout.status,200);
assert.equal((await fetch(base+'/admin/api/me',{headers})).status,401);
console.log('HTTPS login, secure cookie and logout verified. No business records changed.');
