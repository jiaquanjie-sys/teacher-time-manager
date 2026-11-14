set -eu
systemctl is-active teacher-time-cloud.service caddy.service
sha256sum /opt/teacher-time-cloud/current/src/server.mjs
/opt/node-v24.16.0-linux-x64/bin/node --input-type=module <<'JS'
import {DatabaseSync} from 'node:sqlite';
const db=new DatabaseSync('/var/lib/teacher-time-cloud/cloud.sqlite',{readOnly:true});
const row=db.prepare('SELECT user_id FROM account_profiles WHERE phone=?').get('13700000000');
if(!row)throw Error('指定账号不存在');
console.log(JSON.stringify({operatorUserId:row.user_id,accountFound:true}));db.close();
JS
