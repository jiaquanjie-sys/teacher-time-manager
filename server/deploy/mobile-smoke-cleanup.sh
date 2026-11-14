set -eu
/opt/node-v24.16.0-linux-x64/bin/node --input-type=module <<'JS'
import {readFileSync,unlinkSync} from 'node:fs';
import {DatabaseSync} from 'node:sqlite';
const file='/root/ttm-mobile-smoke.json';
const account=JSON.parse(readFileSync(file,'utf8'));
if(account.purpose!=='android-smoke-20261014')throw Error('Wrong smoke account');
const db=new DatabaseSync('/var/lib/teacher-time-cloud/cloud.sqlite');
db.exec('PRAGMA foreign_keys=ON;PRAGMA busy_timeout=5000');
const profile=db.prepare('SELECT phone,real_name FROM account_profiles WHERE user_id=?').get(account.userId);
if(!profile || profile.phone!==account.phone || profile.real_name!=='安卓配套端临时验收')throw Error('Identity mismatch; cleanup refused');
db.exec('BEGIN IMMEDIATE');
try {
 for(const row of db.prepare("SELECT name FROM sqlite_master WHERE type='table'").all()) {
  if(!/^[a-z_]+$/.test(row.name))continue;
  for(const fk of db.prepare(`PRAGMA foreign_key_list("${row.name}")`).all()) {
   if(fk.table==='users' && /^[a-z_]+$/.test(fk.from))db.prepare(`DELETE FROM "${row.name}" WHERE "${fk.from}"=?`).run(account.userId);
  }
 }
 if(db.prepare('DELETE FROM users WHERE id=?').run(account.userId).changes!==1)throw Error('Missing smoke account');
 db.exec('COMMIT');
} catch(e) {db.exec('ROLLBACK');throw e;}
db.close();unlinkSync(file);
console.log('Only the isolated Android smoke account and its related data were removed.');
JS
