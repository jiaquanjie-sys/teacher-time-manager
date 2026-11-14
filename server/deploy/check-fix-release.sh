set -eu
export PATH=/opt/node-v24.16.0-linux-x64/bin:$PATH
cd /opt/teacher-time-cloud/current
node --input-type=module <<'JS'
import {DatabaseSync} from 'node:sqlite';
const db=new DatabaseSync('/var/lib/teacher-time-cloud/cloud.sqlite',{readOnly:true});
console.log(db.prepare('SELECT build,version,status FROM app_releases ORDER BY build DESC LIMIT 5').all());db.close();
JS