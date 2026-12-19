set -eu
curl -fsS https://api.teacherdesk.top/health
printf '\n'
/opt/node-v24.16.0-linux-x64/bin/node --input-type=module <<'JS'
import {DatabaseSync} from 'node:sqlite';
const db=new DatabaseSync('/var/lib/teacher-time-cloud/cloud.sqlite',{readOnly:true});
const control=db.prepare('SELECT enabled, auto_clean_enabled FROM institution_deletion_control WHERE id=1').get();
const payroll=db.prepare("SELECT 1 AS ok FROM sqlite_master WHERE type='table' AND name='payroll_devices'").get();
console.log(JSON.stringify({control, payrollTable: Boolean(payroll)}));
db.close();
JS
