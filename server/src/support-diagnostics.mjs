import {randomBytes,randomUUID,createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
const contract=JSON.parse(readFileSync(new URL('./data-pack-tables.json',import.meta.url),'utf8'));
const fail=(message,status=403)=>Object.assign(new Error(message),{status});
const hash=value=>createHash('sha256').update(value).digest('hex');
export function installSupportDiagnostics(db){
 db.exec(`CREATE TABLE IF NOT EXISTS support_operators(user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,granted_at INTEGER NOT NULL);
 CREATE TABLE IF NOT EXISTS support_grants(token_hash TEXT PRIMARY KEY,user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,expires INTEGER NOT NULL);
 CREATE TABLE IF NOT EXISTS support_access_audit(id TEXT PRIMARY KEY,actor TEXT NOT NULL,target TEXT,action TEXT NOT NULL,reason TEXT NOT NULL,created INTEGER NOT NULL,revision INTEGER);`);
}
export function createSupportDiagnostics({db,clock,rate}){
 const authorized=id=>{if(!db.prepare('SELECT 1 FROM support_operators WHERE user_id=?').get(id))throw fail('此账号没有资料诊断权限');};
 return async ({path,method,id,grant,body,verifyPassword})=>{
  if(!path.startsWith('/v1/support/'))return null;
  if(path==='/v1/support/capabilities'&&method==='GET')return {enabled:!!db.prepare('SELECT 1 FROM support_operators WHERE user_id=?').get(id)};
  authorized(id);
  if(path==='/v1/support/unlock'&&method==='POST'){
   rate(`support-unlock:${id}`,10);
   const input=await body(4096);
   if(typeof input.password!=='string'||input.password.length>128||!await verifyPassword(input.password))throw fail('密码验证失败',401);
   authorized(id);
   const token=randomBytes(32).toString('hex'),expires=clock()+10*60000;
   db.prepare('DELETE FROM support_grants WHERE expires<=?').run(clock());
   db.prepare('INSERT INTO support_grants VALUES(?,?,?)').run(hash(token),id,expires);
   db.prepare('INSERT INTO support_access_audit VALUES(?,?,?,?,?,?,?)').run(randomUUID(),id,null,'unlock','',clock(),null);
   return {token,expires};
  }
  const requireGrant=()=>{
   authorized(id);
   if(typeof grant!=='string'||!db.prepare('SELECT 1 FROM support_grants WHERE token_hash=? AND user_id=? AND expires>?').get(hash(grant),id,clock()))throw fail('请重新验证密码以使用诊断功能',401);
  };
  requireGrant();
  if(path==='/v1/support/users'&&method==='POST'){
   rate(`support-list:${id}`,120);
   const input=await body(4096);requireGrant();
   const q=String(input.q??'').slice(0,100),page=Math.max(1,Math.min(100000,Number(input.page)||1));
   const where="WHERE instr(u.email||coalesce(p.phone,'')||coalesce(p.real_name,''),?)>0";
   return {rows:db.prepare(`SELECT u.id,p.phone,p.real_name name,u.email,s.revision FROM users u LEFT JOIN account_profiles p ON p.user_id=u.id LEFT JOIN snapshots s ON s.user_id=u.id ${where} ORDER BY u.rowid LIMIT 50 OFFSET ?`).all(q,(Math.floor(page)-1)*50),total:db.prepare(`SELECT count(*) n FROM users u LEFT JOIN account_profiles p ON p.user_id=u.id ${where}`).get(q).n};
  }
  if(path==='/v1/support/copy'&&method==='POST'){
   rate(`support-copy:${id}`,30);
   const input=await body(4096);requireGrant();
   const reason=typeof input.reason==='string'?input.reason.trim():'';
   if(!reason||reason.length>200)throw fail('请填写不超过200字的排查原因',400);
   const source=db.prepare('SELECT u.id,p.phone,p.real_name name,s.revision,s.payload FROM users u LEFT JOIN account_profiles p ON p.user_id=u.id JOIN snapshots s ON s.user_id=u.id WHERE u.id=?').get(input.userId??'');
   if(!source)throw fail('该账号尚无已同步的资料',404);
   const original=JSON.parse(source.payload),pack={...original,tables:{}};
   for(const [table,rows] of Object.entries(original.tables??{})){
    if(!contract.tables.includes(table))continue;
    pack.tables[table]=structuredClone(rows);
   }
   for(const row of pack.tables.user_preferences??[]){
    row.llm_settings_json='{}';
    for(const key of Object.keys(row))if(/password|token|secret|api_key/i.test(key))delete row[key];
   }
   const files={};for(const [name,file] of Object.entries(original.files??{}))if(name==='lesson-feedback-curriculum.json'||/^skins\/[A-Za-z0-9_.-]+\.(png|jpg|jpeg|webp)$/i.test(name))files[name]=file;
   pack.files=files;
   // No account/session credentials or arbitrary top-level metadata are copied.
   for(const key of Object.keys(pack))if(!['format','version','schemaVersion','exportedAt','options','tables','files','cleanup'].includes(key))delete pack[key];
   const copiedAt=clock();
   db.prepare('INSERT INTO support_access_audit VALUES(?,?,?,?,?,?,?)').run(randomUUID(),id,source.id,'copy',reason,copiedAt,source.revision);
   return {source:{id:source.id,name:source.name??'',phone:source.phone??'',revision:source.revision,copiedAt},pack};
  }
  throw fail('诊断接口不存在',404);
 };
}
