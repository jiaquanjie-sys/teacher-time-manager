import {test} from 'node:test';
import sharp from 'sharp';
import assert from 'node:assert/strict';
import {mkdtempSync,rmSync} from 'node:fs';
import {join} from 'node:path';
import {tmpdir} from 'node:os';
import {createService} from '../src/server.mjs';
import {createAdministrator} from '../src/admin-web.mjs';

test('only administrators upload wallpapers; authenticated users select them without embedding files in snapshots',async()=>{
 const directory=mkdtempSync(join(tmpdir(),'ttm-wallpapers-'));
 const service=createService({directory});
 await new Promise(resolve=>service.server.listen(0,'127.0.0.1',resolve));
 const base=`http://127.0.0.1:${service.server.address().port}`;
 let cookie='',csrf='',token='';
 async function call(path,body,method=body?'POST':'GET',admin=false){const response=await fetch(base+path,{method,headers:{'Content-Type':'application/json','X-TTM-Protocol':'2026-12-06','X-TTM-Platform':'windows','X-TTM-Client-Now':String(Date.now()),'X-TTM-Server-Seen':String(Date.now()),...(admin?{Cookie:cookie,'X-CSRF-Token':csrf}:token?{Authorization:`Bearer ${token}`}:{})},body:body?JSON.stringify(body):undefined});return {status:response.status,data:await response.json(),cookie:response.headers.get('set-cookie')};}
 const png=(await sharp({create:{width:1920,height:1080,channels:3,background:'#289dcc'}}).png().toBuffer()).toString('base64');
 try {
  assert.equal((await call('/v1/wallpapers')).status,401);
  assert.equal((await call('/admin/api/wallpapers',{name:'test',data:png})).status,401);
  token=(await call('/v1/register',{phone:'13800000123',realName:'壁纸测试',password:'long-user-password'})).data.token;
  assert.equal((await call('/v1/wallpapers',{name:'test',data:png})).status,404);
  await createAdministrator(service.db,'owner','long-admin-password');
  const login=await call('/admin/api/login',{username:'owner',password:'long-admin-password'});cookie=login.cookie.split(';')[0];csrf=login.data.csrf;
  const previous=csrf;csrf='wrong';assert.equal((await call('/admin/api/wallpapers',{name:'test',data:png},'POST',true)).status,403);csrf=previous;
  assert.equal((await call('/admin/api/wallpapers',{name:'test',data:'bm90LWFuLWltYWdl'},'POST',true)).status,400);
  const added=await call('/admin/api/wallpapers',{name:'默认壁纸',data:png},'POST',true);assert.equal(added.status,201);
  const id=added.data.id;
  assert.equal((await call('/v1/wallpapers')).data.rows[0].id,id);
  assert.equal((await call('/v1/wallpapers/'+id)).data.data,png);
  const thumb=await call('/v1/wallpapers/'+id+'/thumbnail');assert.equal(thumb.status,200);
  const meta=await sharp(Buffer.from(thumb.data.data,'base64')).metadata();
  assert.equal(meta.format,'jpeg');assert.equal(meta.width,480);assert.equal(meta.height,270);
  assert.notEqual(thumb.data.data,png);
  const adminThumb=await fetch(base+'/admin/api/wallpaper-image?id='+id,{headers:{Cookie:cookie}});
  assert.equal(adminThumb.headers.get('content-type'),'image/jpeg');
  assert.equal(Buffer.from(await adminThumb.arrayBuffer()).toString('base64'),thumb.data.data);
  service.db.prepare('DELETE FROM wallpaper_thumbnails').run();
  assert.equal((await call('/v1/wallpapers/'+id+'/thumbnail')).data.data,thumb.data.data);
  assert.equal(service.db.prepare('SELECT count(*) n FROM wallpaper_thumbnails').get().n,1);
  assert.equal((await call('/admin/api/wallpapers',{name:'broken',data:Buffer.from('89504e470d0a1a0a','hex').toString('base64')},'POST',true)).status,400);
  const pack={format:'teacher-time-manager-datapack',version:2,tables:{},files:{'skins/upload.png':{base64:png}}};
  assert.equal((await call('/v1/snapshot',{revision:0,pack},'PUT')).status,403);
  assert.equal(service.db.prepare('SELECT count(*) n FROM snapshots').get().n,0);
  assert.equal((await call('/v1/legacy-migration',{source:'a'.repeat(64),revision:0,originalJson:JSON.stringify(pack),pack})).status,403);
  assert.equal((await call('/v1/snapshot',{revision:0,pack:{...pack,files:{}}},'PUT')).status,200);
  assert.equal((await call('/admin/api/delete-wallpaper',{id},'POST',true)).status,200);
  assert.equal((await call('/v1/wallpapers/'+id)).status,404);
  assert.equal((await call('/v1/wallpapers/'+id+'/thumbnail')).status,404);
  assert.equal(service.db.prepare('SELECT count(*) n FROM wallpaper_thumbnails').get().n,0);
  assert.equal((await call('/v1/wallpapers')).data.rows.length,0);
  assert.equal(service.db.prepare("SELECT count(*) n FROM admin_audit WHERE action IN ('upload-wallpaper','delete-wallpaper')").get().n,2);
 } finally {await service.close();rmSync(directory,{recursive:true,force:true});}
});
