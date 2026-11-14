import {DatabaseSync} from 'node:sqlite';
import {resolve} from 'node:path';
import {randomUUID} from 'node:crypto';
import {installSupportDiagnostics} from '../src/support-diagnostics.mjs';
const [operation,phone]=process.argv.slice(2);
if(!['grant','revoke'].includes(operation)||!/^1[3-9]\d{9}$/.test(phone??''))throw Error('Usage: support-operator.mjs grant|revoke PHONE');
const db=new DatabaseSync(resolve(process.env.DATA_DIR??'./data','cloud.sqlite'));
try{
 db.exec('PRAGMA foreign_keys=ON; PRAGMA busy_timeout=5000');
 installSupportDiagnostics(db);
 const user=db.prepare('SELECT user_id FROM account_profiles WHERE phone=?').get(phone);
 if(!user)throw Error('指定手机号没有现有账号，未创建新账号或授予权限');
 db.exec('BEGIN IMMEDIATE');
 try{
  if(operation==='grant')db.prepare('INSERT OR IGNORE INTO support_operators VALUES(?,?)').run(user.user_id,Date.now());
  else db.prepare('DELETE FROM support_operators WHERE user_id=?').run(user.user_id);
  db.prepare('DELETE FROM support_grants WHERE user_id=?').run(user.user_id);
  db.prepare('INSERT INTO support_access_audit VALUES(?,?,?,?,?,?,?)').run(randomUUID(),'deployment',user.user_id,operation,'用户授权配置诊断权限',Date.now(),null);
  db.exec('COMMIT');
 }catch(e){db.exec('ROLLBACK');throw e;}
 console.log(JSON.stringify({userId:user.user_id,diagnosticRole:operation==='grant'}));
}finally{db.close();}
