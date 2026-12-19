set -eu
/opt/node-v24.16.0-linux-x64/bin/node --input-type=module <<'JS'
import {DatabaseSync} from 'node:sqlite';
const db=new DatabaseSync('/var/lib/teacher-time-cloud/cloud.sqlite',{timeout:5000});
const before=db.prepare('SELECT enabled, auto_clean_enabled FROM institution_deletion_control WHERE id=1').get();
if (!before || Number(before.auto_clean_enabled ?? 0) !== 0) throw Error('auto clean must stay off');
db.prepare('UPDATE institution_deletion_control SET enabled=1 WHERE id=1').run();
const after=db.prepare('SELECT enabled, auto_clean_enabled FROM institution_deletion_control WHERE id=1').get();
if (Number(after.enabled) !== 1 || Number(after.auto_clean_enabled ?? 0) !== 0) throw Error('switch mismatch');
console.log(JSON.stringify({enabled: after.enabled, autoClean: after.auto_clean_enabled}));
db.close();
JS
