set -eu
cd /opt/teacher-time-cloud/current
/opt/node-v24.16.0-linux-x64/bin/node --input-type=module <<'JS'
import {DatabaseSync} from 'node:sqlite';
import {readFileSync} from 'node:fs';
const source=new DatabaseSync('/var/lib/teacher-time-cloud/cloud.sqlite',{readOnly:true});
const schema=readFileSync('./src/data-pack-schema.sql','utf8');
const tables=JSON.parse(readFileSync('./src/data-pack-tables.json','utf8')).tables;
let index=0;
for(const entry of source.prepare('SELECT revision,payload FROM snapshots UNION ALL SELECT revision,original_payload payload FROM legacy_migrations').iterate()){
 const db=new DatabaseSync(':memory:');
 try{
  db.exec(schema);db.exec('PRAGMA foreign_keys=OFF');const pack=JSON.parse(entry.payload);
  for(const table of Object.keys(pack.tables)){if(!tables.includes(table))throw Error('unknown-table');db.exec('DELETE FROM "'+table+'"');}
  for(const table of tables){for(const row of pack.tables[table]??[]){const keys=Object.keys(row);if(!keys.length)continue;const values=keys.map(k=>{const v=row[k];if(typeof v==='boolean')return v?1:0;if(v&&typeof v==='object')return v.type==='bytes'?Buffer.from(v.hex,'hex'):JSON.stringify(v);return v;});db.prepare('INSERT OR REPLACE INTO "'+table+'" ('+keys.map(k=>'"'+k+'"').join(',')+') VALUES ('+keys.map(()=>'?').join(',')+')').run(...values);}}
  console.log(JSON.stringify({sample:++index,revision:entry.revision,violations:db.prepare('PRAGMA foreign_key_check').all().map(v=>({table:v.table,parent:v.parent,fkid:v.fkid})),tableCount:Object.keys(pack.tables).length}));
 }catch(e){console.log(JSON.stringify({sample:++index,error:e.message}));}finally{db.close();}
}
source.close();
JS