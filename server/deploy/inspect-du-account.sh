set -eu
cd /opt/teacher-time-cloud/current
/opt/node-v24.16.0-linux-x64/bin/node --input-type=module <<'JS'
import {DatabaseSync} from 'node:sqlite';
const db=new DatabaseSync('/var/lib/teacher-time-cloud/cloud.sqlite',{readOnly:true});
const rows=db.prepare("SELECT p.user_id,p.real_name,substr(p.phone,-4) phoneLast4,s.revision,length(s.payload) bytes,(SELECT count(*) FROM legacy_migrations l WHERE l.user_id=p.user_id) migrations FROM account_profiles p LEFT JOIN snapshots s ON s.user_id=p.user_id WHERE p.real_name LIKE ?").all('杜%');
console.log(JSON.stringify(rows));db.close();
JS