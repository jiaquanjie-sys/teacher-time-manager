import {DatabaseSync,backup} from 'node:sqlite';
import {readdirSync,existsSync,readFileSync} from 'node:fs';
import {join,resolve,relative} from 'node:path';
import {homedir} from 'node:os';
const root=resolve(homedir(),'Documents','TeacherTimeManager');
const files=[];
function walk(dir){if(!existsSync(dir))return;for(const item of readdirSync(dir,{withFileTypes:true})){if(item.isSymbolicLink())continue;const path=join(dir,item.name);if(item.isDirectory())walk(path);else if(item.name==='data.db')files.push(path);}}
if(existsSync(join(root,'data.db')))files.push(join(root,'data.db'));
walk(join(root,'accounts'));
const sql=readFileSync(new URL('../migrations/049_agenda_interactions.sql',import.meta.url),'utf8');
for(const path of files){
 if(relative(root,path).startsWith('..'))throw Error('Unexpected path');
 const db=new DatabaseSync(path);
 try{
  db.exec('PRAGMA foreign_keys=ON; PRAGMA busy_timeout=5000');
  if(!db.prepare('SELECT 1 FROM schema_version WHERE version=49').get()){
   await backup(db,`${path}.before049-${Date.now()}.sqlite`);
   db.exec('BEGIN IMMEDIATE');
   try{db.exec(sql);db.prepare('INSERT INTO schema_version(version) VALUES(49)').run();db.exec('COMMIT');}catch(e){db.exec('ROLLBACK');throw e;}
  }
  if(!db.prepare('SELECT 1 FROM schema_version WHERE version=49').get()||!db.prepare('PRAGMA table_info(user_preferences)').all().some(c=>c.name==='agenda_shortcuts_json')||!db.prepare("SELECT 1 FROM sqlite_master WHERE name='school_agenda_overrides'").get())throw Error('Schema verification failed');
  console.log('Verified migration 49:',relative(root,path));
 }finally{db.close();}
}
console.log('Databases checked:',files.length);
