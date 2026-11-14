import {DatabaseSync} from 'node:sqlite';
import {performance} from 'node:perf_hooks';
import {gzipSync} from 'node:zlib';
import {syncSchema} from '/opt/teacher-time-cloud/current/src/sync-schema.mjs';
import {syncKeys} from '/opt/teacher-time-cloud/current/src/record-sync.mjs';
const db=new DatabaseSync('/var/lib/teacher-time-cloud/cloud.sqlite',{readOnly:true});
const view=syncSchema.view(syncSchema.current);
for(const id of ['8cef77ca-ffa3-498e-bff0-39a7728ce92a','fc729d66-d920-4d64-9828-25f4b7f493ae']) {
 const start=performance.now();
 const snapshot=db.prepare('SELECT revision,payload FROM snapshots WHERE user_id=?').get(id);
 const state=db.prepare('SELECT generation,cursor FROM sync_accounts WHERE user_id=?').get(id);
 if(!snapshot||!state)continue;
 const pack=view.pack(JSON.parse(snapshot.payload));
 const snapshotJson=JSON.stringify({revision:snapshot.revision,pack});
 const snapshotMs=performance.now()-start;
 const b=performance.now();
 const records=db.prepare('SELECT table_name,record_key,version,payload FROM sync_records WHERE user_id=? ORDER BY table_name,record_key').all(id)
 .filter(r=>view.knows(r.table_name)).map(r=>({table:r.table_name,key:r.record_key,version:r.version,row:view.row(r.table_name,r.payload==null?null:JSON.parse(r.payload))}));
 const boot=JSON.stringify({...state,revision:snapshot.revision,basePack:pack,pack,records,keys:syncKeys,schema:view.schema});
 console.log(JSON.stringify({account:id.slice(0,8),revision:snapshot.revision,snapshotMs,bootstrapBuildMs:performance.now()-b,records:records.length,snapshotBytes:Buffer.byteLength(snapshotJson),bootstrapBytes:Buffer.byteLength(boot),gzipSnapshotBytes:gzipSync(snapshotJson).length,gzipBootstrapBytes:gzipSync(boot).length}));
}
db.close();
