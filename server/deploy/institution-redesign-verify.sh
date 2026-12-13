set -eu
node=/opt/node-v24.16.0-linux-x64/bin/node
"$node" --input-type=module <<'JS'
import {DatabaseSync} from 'node:sqlite';
const db=new DatabaseSync('/var/lib/teacher-time-cloud/cloud.sqlite',{readOnly:true});
const c=db.prepare('SELECT enabled, auto_clean_enabled FROM institution_deletion_control WHERE id=1').get();
if(!c||c.enabled!==0||(c.auto_clean_enabled??0)!==0) throw Error('deletion enabled');
console.log(JSON.stringify({deletionDisabled:true,control:c}));
db.close();
JS
curl -fsS https://api.teacherdesk.top/v1/updates/latest | "$node" --input-type=module -e 'let s="";for await(const c of process.stdin)s+=c;const r=JSON.parse(s),m=JSON.parse(Buffer.from(r.release.payload,"base64"));if(m.version!=="0.2.47"||m.build!==63||r.forceInstall!==true||r.minimumSyncVersion!==null)throw Error("update mismatch");console.log("update ok",m.version,m.build);'
