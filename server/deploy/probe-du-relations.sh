set -eu
cd /opt/teacher-time-cloud/current
/opt/node-v24.16.0-linux-x64/bin/node --input-type=module <<'JS'
import {DatabaseSync} from 'node:sqlite';
import {readFileSync} from 'node:fs';
const source=new DatabaseSync('/var/lib/teacher-time-cloud/cloud.sqlite',{readOnly:true});
const row=source.prepare('SELECT revision,payload FROM snapshots WHERE user_id=?').get('b380c242-599f-4ef1-9949-ce7f85dd4409');
const pack=JSON.parse(row.payload);
console.log(JSON.stringify({revision:row.revision,schemaVersion:pack.schemaVersion,options:pack.options,counts:Object.fromEntries(Object.entries(pack.tables).map(([name,rows])=>[name,rows.length])),fileCount:Object.keys(pack.files??{}).length}));
const db=new DatabaseSync(':memory:');db.exec(readFileSync('./src/data-pack-schema.sql','utf8'));db.exec('PRAGMA foreign_keys=OFF');
try{
for(const table of JSON.parse(readFileSync('./src/data-pack-tables.json','utf8')).tables){
 if(!(table in pack.tables))continue;
 db.exec(table==='salary_institutions'?"DELETE FROM salary_institutions WHERE id NOT IN ('inst-default','inst-ruixue')":'DELETE FROM "'+table+'"');
 for(const record of pack.tables[table]){
 const keys=Object.keys(record);if(!keys.length)continue;
 const values=keys.map(k=>{const v=record[k];if(typeof v==='boolean')return v?1:0;if(v&&typeof v==='object')return v.type==='bytes'?Buffer.from(v.hex,'hex'):JSON.stringify(v);return v;});
 db.prepare('INSERT OR REPLACE INTO "'+table+'" ('+keys.map(k=>'"'+k+'"').join(',')+') VALUES ('+keys.map(()=>'?').join(',')+')').run(...values);
 }
}
console.log(JSON.stringify({coldRestoreViolations:db.prepare('PRAGMA foreign_key_check').all().map(v=>({table:v.table,parent:v.parent,fkid:v.fkid}))}));
}finally{db.close();source.close();}
JS