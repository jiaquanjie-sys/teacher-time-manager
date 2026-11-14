set -eu
export PATH=/opt/node-v24.16.0-linux-x64/bin:$PATH
cd /opt/teacher-time-cloud/current
systemctl start teacher-time-backup.service
test "$(systemctl show teacher-time-backup.service -p Result --value)" = success
install -m 600 -o teacher-time-cloud -g teacher-time-cloud /root/TeacherTimeManager-0.2.28.ttmupdate /var/lib/teacher-time-cloud/release-29.ttmupdate
runuser -u teacher-time-cloud -- node --input-type=module <<'JS'
import {readFileSync} from 'node:fs';
import {createPublicKey,createHash,randomUUID} from 'node:crypto';
import {DatabaseSync} from 'node:sqlite';
import {installUpdates,verifyRelease} from './src/updates.mjs';
const bytes=readFileSync('/var/lib/teacher-time-cloud/release-29.ttmupdate');
if(bytes.subarray(0,8).toString()!=='TTMUPD1\n')throw Error('Bad package header');
const length=bytes.readUInt32LE(8);
const envelope=JSON.parse(bytes.subarray(12,12+length).toString());
const key=createPublicKey(readFileSync('./src/update-public-key.pem'));
const manifest=verifyRelease(envelope,key);
if(manifest.build!==29||manifest.version!=='0.2.28')throw Error('Unexpected version');
let offset=12+length;
const files=manifest.files.map(f=>{
 const data=bytes.subarray(offset,offset+f.size);offset+=f.size;
 if(data.length!==f.size||createHash('sha256').update(data).digest('hex')!==f.sha256)throw Error('Corrupt file '+f.path);
 return {...f,data};
});
if(offset!==bytes.length)throw Error('Unexpected package length');
const db=new DatabaseSync('/var/lib/teacher-time-cloud/cloud.sqlite');
db.exec('PRAGMA foreign_keys=ON; PRAGMA busy_timeout=10000');
const updates=installUpdates(db,'/var/lib/teacher-time-cloud',key);
updates.draft(envelope,Date.now());
for(const file of files){
 let pos=0;
 do {
   const result=updates.chunk({sha256:file.sha256,size:file.size,offset:pos,data:file.data.subarray(pos,pos+384*1024).toString('base64')});
   if(result.complete)break;
   if(result.offset===pos)throw Error('Upload made no progress');
   pos=result.offset;
 }while(pos<file.size);
}
db.exec('BEGIN IMMEDIATE');
try {
 updates.publish(29,Date.now());
 db.prepare('INSERT INTO admin_audit VALUES(?,?,?,?,?,?)').run(randomUUID(),'server-maintenance','updates-publish','29','User-authorized settings navigation fix 0.2.28',Date.now());
 db.exec('COMMIT');
}catch(e){db.exec('ROLLBACK');throw e;}
console.log(JSON.stringify(updates.list().find(r=>r.build===29)));
db.close();
JS
curl -fsS https://api.teacherdesk.top/v1/updates/latest | node --input-type=module -e "let s='';for await(const c of process.stdin)s+=c;const m=JSON.parse(Buffer.from(JSON.parse(s).release.payload,'base64'));if(m.build!==29)throw Error('Published release not visible');console.log('Public update endpoint verified: '+m.version+' build '+m.build)"
