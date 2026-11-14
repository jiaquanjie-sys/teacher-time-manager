set -eu
cd /opt/teacher-time-cloud/current
/opt/node-v24.16.0-linux-x64/bin/node --input-type=module <<'JS'
import {DatabaseSync} from 'node:sqlite';
const db=new DatabaseSync('/var/lib/teacher-time-cloud/cloud.sqlite',{readOnly:true});
const row=db.prepare('SELECT revision,payload FROM snapshots WHERE user_id=?').get('b380c242-599f-4ef1-9949-ce7f85dd4409');
if(!row)throw Error('snapshot missing');console.log(JSON.stringify({revision:row.revision,pack:JSON.parse(row.payload)}));db.close();
JS