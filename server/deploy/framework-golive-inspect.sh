set -eu
systemctl is-active teacher-time-cloud teacher-time-backup.timer caddy
stat -c '%U:%G %a' /etc/teacher-time-cloud/rule-signing-key.pem
cd /opt/teacher-time-cloud/current
/opt/node-v24.16.0-linux-x64/bin/node --input-type=module <<'NODE'
import {DatabaseSync} from 'node:sqlite';
import {readFileSync,existsSync} from 'node:fs';
import {createHash} from 'node:crypto';
const db=new DatabaseSync('/var/lib/teacher-time-cloud/cloud.sqlite',{readOnly:true});
const tables=db.prepare("SELECT name FROM sqlite_master WHERE type='table'").all().map(r=>r.name);
console.log('Framework installed',tables.includes('rule_packages'));
console.log('Releases',db.prepare('SELECT build,version,status FROM app_releases ORDER BY build DESC LIMIT 8').all());
console.log('Schema',JSON.parse(readFileSync('src/data-pack-tables.json','utf8')).schemaVersion);
console.log('Initial admin credentials file exists',existsSync('/root/teacher-time-admin-initial.json'));
if(tables.includes('rule_packages'))console.log('Rule packages',db.prepare('SELECT id,version,status FROM rule_packages').all());
const hash=x=>createHash('sha256').update(x).digest('hex').slice(0,12);
const r=db.prepare('SELECT user_id,payload FROM snapshots').all().find(r=>hash(r.user_id)==='ce2f6a2c4cdb');
const t=JSON.parse(r.payload).tables;
const i=t.salary_institutions.find(i=>i.id==='75f57991-be5d-4d99-a629-f16585da77bf');
console.log('Retained institution',JSON.stringify({mode:i.calc_mode??'legacy',amount:t.salary_records.find(r=>r.session_id==='e4c33a07-d73f-4ba3-bd1b-1744c5dbe459').calculated_amount}));
db.close();
NODE
curl -fsS https://api.teacherdesk.top/health
