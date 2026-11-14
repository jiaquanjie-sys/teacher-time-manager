import {createHash} from 'node:crypto';
import sharp from 'sharp';
const fail=(message,status=400)=>Object.assign(new Error(message),{status});
export function installWallpapers(db){db.exec('CREATE TABLE IF NOT EXISTS managed_wallpapers(id TEXT PRIMARY KEY,name TEXT NOT NULL,mime TEXT NOT NULL,data BLOB NOT NULL,created INTEGER NOT NULL); CREATE TABLE IF NOT EXISTS wallpaper_thumbnails(id TEXT PRIMARY KEY,data BLOB NOT NULL)');}
export async function makeWallpaperThumbnail(bytes) {
 try { return await sharp(bytes,{limitInputPixels:80000000,failOn:'error'})
   .rotate().resize({width:480,height:270,fit:'inside',withoutEnlargement:true})
   .flatten({background:'#f1f5f9'}).jpeg({quality:65,mozjpeg:true}).toBuffer();
 } catch { throw fail('图片无法解码或像素过大，请选择有效的PNG/JPEG图片'); }
}
const pending = new WeakMap();
export async function wallpaperThumbnail(db,id) {
 if(!db.prepare('SELECT 1 FROM managed_wallpapers WHERE id=?').get(id))throw fail('壁纸不存在',404);
 const cached=db.prepare('SELECT data FROM wallpaper_thumbnails WHERE id=?').get(id);
 if(cached)return {id,mime:'image/jpeg',data:Buffer.from(cached.data).toString('base64')};
 let jobs=pending.get(db);if(!jobs){jobs=new Map();pending.set(db,jobs);}
 if(!jobs.has(id))jobs.set(id,(async()=>{
   const row=db.prepare('SELECT data FROM managed_wallpapers WHERE id=?').get(id);
   const bytes=await makeWallpaperThumbnail(Buffer.from(row.data));
   if(!db.prepare('SELECT 1 FROM managed_wallpapers WHERE id=?').get(id))throw fail('壁纸不存在',404);
   db.prepare('INSERT OR REPLACE INTO wallpaper_thumbnails VALUES(?,?)').run(id,bytes);
   return {id,mime:'image/jpeg',data:bytes.toString('base64')};
 })().finally(()=>jobs.delete(id)));
 return jobs.get(id);
}
export function wallpaperCatalog(db){return db.prepare('SELECT id,name,mime,created FROM managed_wallpapers ORDER BY created DESC,id').all();}
export function wallpaperImage(db,id){const row=db.prepare('SELECT * FROM managed_wallpapers WHERE id=?').get(id);if(!row)throw fail('壁纸不存在',404);return {id:row.id,mime:row.mime,data:Buffer.from(row.data).toString('base64')};}
export function validateWallpaper(input){
 if(typeof input.name!=='string'||!input.name.trim()||input.name.length>80||typeof input.data!=='string'||input.data.length>8*1024*1024)throw fail('请填写壁纸名称并选择不超过5MB的PNG或JPEG图片');
 const bytes=Buffer.from(input.data,'base64');
 if(!bytes.length||bytes.length>5*1024*1024||bytes.toString('base64')!==input.data)throw fail('图片格式或大小无效');
 const png=bytes.subarray(0,8).equals(Buffer.from('89504e470d0a1a0a','hex'));
 const jpg=bytes[0]===255&&bytes[1]===216&&bytes[2]===255;
 const mime=png?'image/png':jpg?'image/jpeg':null;
 if(!mime)throw fail('只支持PNG或JPEG图片');
 return {bytes,mime};
}
export function addWallpaper(db,input,now,thumbnail){
 const {bytes,mime}=validateWallpaper(input);
 const id=createHash('sha256').update(bytes).digest('hex');
 db.prepare('INSERT INTO managed_wallpapers VALUES(?,?,?,?,?) ON CONFLICT(id) DO UPDATE SET name=excluded.name').run(id,input.name.trim(),mime,bytes,now);
 if(thumbnail)db.prepare('INSERT OR REPLACE INTO wallpaper_thumbnails VALUES(?,?)').run(id,thumbnail);
 return {id};
}
export function rejectUserWallpapers(pack){
 if(pack?.files && Object.keys(pack.files).some(name=>name.startsWith('skins/')||name.startsWith('wallpapers/')))throw fail('背景图片仅允许管理员在后台上传，请使用新版客户端同步资料',403);
}
