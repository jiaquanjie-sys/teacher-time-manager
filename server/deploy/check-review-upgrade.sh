set -eu
cd /opt/teacher-time-cloud/current
/opt/node-v24.16.0-linux-x64/bin/node --input-type=module <<'JS'
import {DatabaseSync} from 'node:sqlite';
import {reviewCatalog} from './src/reviews.mjs';
const db=new DatabaseSync('/var/lib/teacher-time-cloud/cloud.sqlite',{readOnly:true});
console.log('Review schema:',db.prepare('SELECT * FROM review_schema').all());
console.log('Builtin institutions:',reviewCatalog(db).map(i=>i.name));
console.log('Staff status counts:',db.prepare('SELECT status,count(*) count FROM review_staff GROUP BY status').all());
console.log('Rating range:',db.prepare('SELECT min(rating) min,max(rating) max,count(*) count FROM shared_staff_reviews').get());
console.log('Social tables:',db.prepare("SELECT name FROM sqlite_master WHERE type='table' AND name IN ('review_images','review_likes','review_comments') ORDER BY name").all());
console.log('Foreign keys:',db.prepare('PRAGMA foreign_key_check').all().length);
db.close();
const r=await fetch('https://api.teacherdesk.top/health');console.log('HTTPS health:',r.status,await r.json());
const a=await fetch('https://api.teacherdesk.top/admin/api/reviews');console.log('Anonymous admin access:',a.status);
const html=await (await fetch('https://api.teacherdesk.top/admin/')).text();console.log('Review staff menu:',html.includes('评价审核'));
JS
