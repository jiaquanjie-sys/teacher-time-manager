import {readFileSync} from 'node:fs';
const relations=JSON.parse(readFileSync(new URL('./data-pack-relations.json',import.meta.url),'utf8'));
const exists=(db,t)=>!!db.prepare("SELECT 1 FROM sqlite_master WHERE type='table' AND name=?").get(t);
const condition=r=>`"${r[1]}" IS NOT NULL ${r[3]==='required'?'':`AND "${r[1]}"<>''`} AND NOT EXISTS (SELECT 1 FROM "${r[2]}" p WHERE p.id="${r[0]}"."${r[1]}"${r.length>4?` AND p."${r[4]}"="${r[0]}"."${r[4]}"`:''})`;
export function cleanRelations(db,deleted=()=>{},detached=()=>{}) {
 const report={removed:{},detached:{}};
 const count=(kind,table)=>report[kind][table]=(report[kind][table]??0)+1;
 for(let pass=0;pass<100;pass++) {
  let n=0;const seen=new Set();
  for(const row of db.prepare('PRAGMA foreign_key_check').all()) {
   const key=`${row.table}:${row.rowid}`;if(seen.has(key))continue;seen.add(key);
   db.prepare(`DELETE FROM "${row.table}" WHERE rowid=?`).run(row.rowid);
   deleted(row.table,Number(row.rowid));count('removed',row.table);n++;
  }
  for(const r of relations.required) {
   if(!exists(db,r[0])||!exists(db,r[2]))continue;
   for(const row of db.prepare(`SELECT rowid FROM "${r[0]}" WHERE ${condition(r)}`).all()) {
    db.prepare(`DELETE FROM "${r[0]}" WHERE rowid=?`).run(row.rowid);
    deleted(r[0],Number(row.rowid));count('removed',r[0]);n++;
   }
  }
  if(!n)break;if(pass===99)throw Error('cleanup did not converge');
 }
 for(const r of relations.optional) {
  if(!exists(db,r[0])||!exists(db,r[2]))continue;
  for(const row of db.prepare(`SELECT rowid FROM "${r[0]}" WHERE ${condition(r)}`).all()) {
   db.prepare(`UPDATE "${r[0]}" SET "${r[1]}"=NULL WHERE rowid=?`).run(row.rowid);
   detached(r[0],Number(row.rowid),r[1]);count('detached',r[0]);
  }
 }
 if(db.prepare('PRAGMA foreign_key_check').all().length)throw Error('cleanup incomplete');
 return report;
}
