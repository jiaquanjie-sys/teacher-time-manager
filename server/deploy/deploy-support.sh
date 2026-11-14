set -eu
app=/opt/teacher-time-cloud/current
node=/opt/node-v24.16.0-linux-x64/bin/node
cd "$app"
printf '%s\n' '7c354d96b633dc853789a6be957102172706753943a1561f5a3b9f2fd7ce463a  src/server.mjs' | sha256sum -c -
systemctl start teacher-time-backup.service
test "$(systemctl show teacher-time-backup.service -p Result --value)" = success
stamp=$(date -u +%Y%m%d-%H%M%S)
rollback=/opt/teacher-time-cloud/support-before-$stamp.tar
tar -cf "$rollback" src/server.mjs
rollback_on_error(){ trap - EXIT; tar -xf "$rollback" -C "$app"; systemctl restart teacher-time-cloud; }
trap rollback_on_error EXIT
tar -xf /root/support-update.tar -C "$app"
"$node" --check src/server.mjs
"$node" --check src/support-diagnostics.mjs
systemctl restart teacher-time-cloud
for attempt in 1 2 3 4 5; do if curl -fsS http://127.0.0.1:8080/health >/dev/null; then break; fi; sleep 1; done
curl -fsS http://127.0.0.1:8080/health
DATA_DIR=/var/lib/teacher-time-cloud "$node" tool/support-operator.mjs grant 13700000000
"$node" --input-type=module <<'JS'
import {DatabaseSync} from 'node:sqlite';
const db=new DatabaseSync('/var/lib/teacher-time-cloud/cloud.sqlite',{readOnly:true});
const rows=db.prepare('SELECT o.user_id FROM support_operators o JOIN account_profiles p ON p.user_id=o.user_id WHERE p.phone=?').all('13700000000');
if(rows.length!==1||rows[0].user_id!=='fc729d66-d920-4d64-9828-25f4b7f493ae')throw Error('Wrong diagnostic account');
if(db.prepare('PRAGMA quick_check').get().quick_check!=='ok')throw Error('Database integrity failed');
console.log(JSON.stringify({diagnosticRoleVerified:true,userId:rows[0].user_id}));db.close();
for(const path of ['/v1/support/capabilities','/v1/support/users']){
 const r=await fetch('http://127.0.0.1:8080'+path);if(r.status!==401)throw Error('Unauthenticated access accepted');
}
const r=await fetch('http://127.0.0.1:8080/v1/updates/latest');const d=await r.json();
if(d.forceInstall!==false||d.minimumSyncVersion!==null)throw Error('Client update policy changed');
console.log('Support endpoints protected; optional client policy unchanged');
JS
systemctl is-active teacher-time-cloud caddy teacher-time-backup.timer
trap - EXIT
printf '\nRollback archive: %s\n' "$rollback"
