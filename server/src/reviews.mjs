import { randomUUID } from 'node:crypto';
import { installRuleCatalog,institutionNameKey } from './rule-catalog-store.mjs';
const fail=(message,status=400)=>Object.assign(new Error(message),{status});
const clean=(value,max,label)=>{if(typeof value!=='string')throw fail(`${label}无效`);const text=value.normalize('NFKC').trim().replace(/\s+/g,' ');if(!text||text.length>max)throw fail(`${label}需1至${max}字`);return text;};
// 评价目录 = 设置了 show_in_reviews 的官方机构；评价数据按 review_institutions.official_institution_id 归属。
const reviewEnabled="EXISTS(SELECT 1 FROM official_institutions o WHERE o.id=i.official_institution_id AND o.show_in_reviews=1)";
// 名称（含改名前的旧名、睿学教育等别名）→ 进入评价目录的官方机构 ID。
function reviewOfficialId(db,name){
 const key=institutionNameKey(name);
 const direct=db.prepare('SELECT id,name FROM official_institutions WHERE show_in_reviews=1').all().find(o=>institutionNameKey(o.name)===key);
 return direct?.id??db.prepare('SELECT o.id FROM official_institution_aliases a JOIN official_institutions o ON o.id=a.official_institution_id WHERE a.name_key=? AND o.show_in_reviews=1').get(key)?.id??null;
}
const reviewInstitution=(db,officialId,key)=>db.prepare('SELECT id FROM review_institutions WHERE official_institution_id=? ORDER BY name_key=? DESC,rowid LIMIT 1').get(officialId,key);
// 每个进入评价目录的官方机构至少有一条评价机构记录，无评价时也出现在目录中。
export function ensureReviewInstitutions(db){
 db.exec(`UPDATE review_institutions SET official_institution_id=(SELECT a.official_institution_id FROM official_institution_aliases a WHERE a.name_key=review_institutions.name_key) WHERE official_institution_id IS NULL`);
 for(const official of db.prepare('SELECT o.id,o.name FROM official_institutions o WHERE o.show_in_reviews=1 AND NOT EXISTS(SELECT 1 FROM review_institutions i WHERE i.official_institution_id=o.id)').all()){
  const key=institutionNameKey(official.name);
  const existing=db.prepare('SELECT id,official_institution_id FROM review_institutions WHERE name_key=?').get(key);
  if(!existing)db.prepare('INSERT INTO review_institutions(id,name,name_key,official_institution_id) VALUES(?,?,?,?)').run(randomUUID(),official.name,key,official.id);
  else if(existing.official_institution_id==null)db.prepare('UPDATE review_institutions SET official_institution_id=? WHERE id=?').run(official.id,existing.id);
 }
}
export function installReviews(db){
 installRuleCatalog(db);
 db.exec(`CREATE TABLE IF NOT EXISTS review_institutions(id TEXT PRIMARY KEY,name TEXT NOT NULL,name_key TEXT UNIQUE NOT NULL);
 CREATE TABLE IF NOT EXISTS shared_staff_reviews(id TEXT PRIMARY KEY,institution_id TEXT NOT NULL REFERENCES review_institutions(id),user_id TEXT NOT NULL REFERENCES users(id),staff_name TEXT NOT NULL,staff_key TEXT NOT NULL,role TEXT NOT NULL CHECK(role IN ('consultant','head_teacher')),rating INTEGER NOT NULL CHECK(rating BETWEEN 1 AND 5),comment TEXT NOT NULL,created INTEGER NOT NULL,updated INTEGER NOT NULL,UNIQUE(institution_id,user_id,staff_key,role));
 CREATE TABLE IF NOT EXISTS review_schema(version INTEGER PRIMARY KEY);
 CREATE TABLE IF NOT EXISTS review_staff(id TEXT PRIMARY KEY,institution_id TEXT NOT NULL REFERENCES review_institutions(id),name TEXT NOT NULL,name_key TEXT NOT NULL,role TEXT NOT NULL CHECK(role IN ('consultant','head_teacher')),status TEXT NOT NULL CHECK(status IN ('pending','approved','rejected')),note TEXT NOT NULL DEFAULT '',created INTEGER NOT NULL,updated INTEGER NOT NULL,UNIQUE(institution_id,name_key,role));`);
 if(!db.prepare('SELECT 1 FROM review_schema WHERE version=2').get()){
  db.exec('BEGIN IMMEDIATE');
  try{
   db.exec(`CREATE TABLE shared_staff_reviews_v2(id TEXT PRIMARY KEY,institution_id TEXT NOT NULL REFERENCES review_institutions(id),user_id TEXT NOT NULL REFERENCES users(id),staff_name TEXT NOT NULL,staff_key TEXT NOT NULL,role TEXT NOT NULL CHECK(role IN ('consultant','head_teacher')),rating INTEGER NOT NULL CHECK(rating BETWEEN 1 AND 10),comment TEXT NOT NULL,created INTEGER NOT NULL,updated INTEGER NOT NULL,UNIQUE(institution_id,user_id,staff_key,role));
    INSERT INTO shared_staff_reviews_v2 SELECT id,institution_id,user_id,staff_name,staff_key,role,rating*2,comment,created,updated FROM shared_staff_reviews;
    DROP TABLE shared_staff_reviews;
    ALTER TABLE shared_staff_reviews_v2 RENAME TO shared_staff_reviews;`);
   for(const row of db.prepare('SELECT institution_id,staff_key,staff_name,role,min(created) created,max(updated) updated FROM shared_staff_reviews GROUP BY institution_id,staff_key,role').all()){
    db.prepare("INSERT INTO review_staff VALUES(?,?,?,?,?,'approved','历史已公开人员迁移',?,?)").run(randomUUID(),row.institution_id,row.staff_name,row.staff_key,row.role,row.created,row.updated);
   }
   db.exec('INSERT INTO review_schema VALUES(2); COMMIT');
  }catch(e){db.exec('ROLLBACK');throw e;}
 }
 db.exec('CREATE INDEX IF NOT EXISTS idx_shared_reviews ON shared_staff_reviews(institution_id,role,updated)');
 db.exec(`CREATE TABLE IF NOT EXISTS review_moderation(review_id TEXT PRIMARY KEY REFERENCES shared_staff_reviews(id) ON DELETE CASCADE,status TEXT NOT NULL CHECK(status IN ('pending','approved','rejected')),note TEXT NOT NULL DEFAULT '',updated INTEGER NOT NULL);`);
 if(!db.prepare('SELECT 1 FROM review_schema WHERE version=3').get()){
  db.exec("BEGIN IMMEDIATE; INSERT OR IGNORE INTO review_moderation SELECT r.id,CASE WHEN EXISTS(SELECT 1 FROM review_staff s WHERE s.institution_id=r.institution_id AND s.name_key=r.staff_key AND s.role=r.role AND s.status='approved') THEN 'approved' ELSE 'pending' END,'历史评价迁移',r.updated FROM shared_staff_reviews r; INSERT INTO review_schema VALUES(3); COMMIT");
 }
 if(!db.prepare("SELECT 1 FROM pragma_table_info('review_institutions') WHERE name='official_institution_id'").get())db.exec('ALTER TABLE review_institutions ADD COLUMN official_institution_id TEXT REFERENCES official_institutions(id)');
 db.exec('CREATE INDEX IF NOT EXISTS idx_review_institutions_official ON review_institutions(official_institution_id)');
 ensureReviewInstitutions(db);
 db.exec(`CREATE TABLE IF NOT EXISTS review_staff_requests(staff_id TEXT NOT NULL REFERENCES review_staff(id),user_id TEXT NOT NULL REFERENCES users(id),created INTEGER NOT NULL,PRIMARY KEY(staff_id,user_id)); INSERT OR IGNORE INTO review_schema VALUES(4);`);
 db.exec(`CREATE TABLE IF NOT EXISTS review_images(id TEXT PRIMARY KEY,review_id TEXT NOT NULL REFERENCES shared_staff_reviews(id) ON DELETE CASCADE,mime TEXT NOT NULL,data TEXT NOT NULL);
 CREATE TABLE IF NOT EXISTS review_likes(review_id TEXT NOT NULL REFERENCES shared_staff_reviews(id) ON DELETE CASCADE,user_id TEXT NOT NULL REFERENCES users(id),PRIMARY KEY(review_id,user_id));
 CREATE TABLE IF NOT EXISTS review_comments(id TEXT PRIMARY KEY,review_id TEXT NOT NULL REFERENCES shared_staff_reviews(id) ON DELETE CASCADE,user_id TEXT NOT NULL REFERENCES users(id),parent_id TEXT REFERENCES review_comments(id) ON DELETE CASCADE,content TEXT NOT NULL,created INTEGER NOT NULL);
 CREATE INDEX IF NOT EXISTS idx_review_comments ON review_comments(review_id,created);
 INSERT OR IGNORE INTO review_schema VALUES(5);`);
}
const approved="EXISTS(SELECT 1 FROM review_staff s WHERE s.institution_id=r.institution_id AND s.name_key=r.staff_key AND s.role=r.role AND s.status='approved') AND EXISTS(SELECT 1 FROM review_moderation m WHERE m.review_id=r.id AND m.status='approved')";
export function reviewCatalog(db){return db.prepare(`SELECT i.id,o.name name,count(r.id) count,round(avg(r.rating),1) average FROM review_institutions i JOIN official_institutions o ON o.id=i.official_institution_id AND o.show_in_reviews=1 LEFT JOIN shared_staff_reviews r ON r.institution_id=i.id AND ${approved} GROUP BY i.id ORDER BY o.name,i.name`).all();}
export function listSharedReviews(db,userId,{institutionId,role,page=1,staffId,sort='latest'}){
 if(!['latest','likes'].includes(sort))throw fail('排序无效');
 if(!['consultant','head_teacher'].includes(role))throw fail('评价角色无效');
 if(!db.prepare(`SELECT 1 FROM review_institutions i WHERE i.id=? AND ${reviewEnabled}`).get(institutionId))throw fail('仅内置机构支持评价',403);
 const args=[institutionId,role];
 let where=`r.institution_id=? AND r.role=? AND ${approved}`;
 let person;
 if(staffId){
  person=db.prepare("SELECT * FROM review_staff WHERE id=? AND institution_id=? AND role=? AND status='approved'").get(staffId,institutionId,role);
  if(!person)throw fail('人员不存在或尚未通过审核',404);
  where+=' AND r.staff_key=?';args.push(person.name_key);
 }
 const summary=db.prepare(`SELECT count(*) count,round(avg(r.rating),1) average FROM shared_staff_reviews r WHERE ${where}`).get(...args);
 const distribution=db.prepare(`SELECT rating,count(*) count FROM shared_staff_reviews r WHERE ${where} GROUP BY rating`).all(...args);
 const staff=db.prepare(`SELECT s.id,s.name,count(r.id) count,round(avg(r.rating),1) average FROM review_staff s LEFT JOIN shared_staff_reviews r ON r.institution_id=s.institution_id AND r.staff_key=s.name_key AND r.role=s.role AND EXISTS(SELECT 1 FROM review_moderation m WHERE m.review_id=r.id AND m.status='approved') WHERE s.institution_id=? AND s.role=? AND s.status='approved' GROUP BY s.id ORDER BY s.name`).all(institutionId,role);
 const rows=db.prepare(`SELECT r.id,r.staff_name name,r.rating,r.comment,date(r.updated/1000,'unixepoch','+8 hours') day,r.user_id=? isMine,(SELECT count(*) FROM review_likes l WHERE l.review_id=r.id) likes,EXISTS(SELECT 1 FROM review_likes l WHERE l.review_id=r.id AND l.user_id=?) liked,(SELECT count(*) FROM review_comments c WHERE c.review_id=r.id) comments FROM shared_staff_reviews r WHERE ${where} ORDER BY ${sort==='likes'?'likes DESC,':''}r.updated DESC,r.id LIMIT 30 OFFSET ?`).all(userId,userId,...args,(page-1)*30).map(r=>({...r,isMine:!!r.isMine,liked:!!r.liked,author:'匿名用户',images:db.prepare('SELECT id FROM review_images WHERE review_id=? ORDER BY id').all(r.id).map(i=>i.id)}));
 const pending=db.prepare(`SELECT r.id,r.staff_name name,r.rating,r.comment,CASE WHEN s.status!='approved' THEN s.status ELSE m.status END status,CASE WHEN s.status!='approved' THEN s.note ELSE m.note END note,s.status staffStatus,m.status reviewStatus FROM shared_staff_reviews r JOIN review_staff s ON s.institution_id=r.institution_id AND s.name_key=r.staff_key AND s.role=r.role JOIN review_moderation m ON m.review_id=r.id WHERE r.user_id=? AND r.institution_id=? AND r.role=? AND (s.status!='approved' OR m.status!='approved') ${person?'AND r.staff_key=?':''} ORDER BY r.updated DESC`).all(userId,...args);
 const applications=db.prepare(`SELECT s.id,s.name,s.status,s.note FROM review_staff_requests a JOIN review_staff s ON s.id=a.staff_id WHERE a.user_id=? AND s.institution_id=? AND s.role=? AND s.status!='approved' ORDER BY a.created DESC`).all(userId,institutionId,role);
 const mine=person?db.prepare('SELECT r.id,r.staff_name name,r.rating,r.comment,m.status,m.note FROM shared_staff_reviews r JOIN review_moderation m ON m.review_id=r.id WHERE r.user_id=? AND r.institution_id=? AND r.role=? AND r.staff_key=?').get(userId,institutionId,role,person.name_key):null;
 if(mine)mine.images=db.prepare('SELECT id FROM review_images WHERE review_id=? ORDER BY id').all(mine.id).map(i=>i.id);
 return {summary,distribution,staff,rows,pending,applications,mine:mine??null,page,sort,scoreScale:10};
}
export function saveSharedReview(db,userId,input,now){
 const institutionName=clean(input.institutionName,100,'机构名称'),name=clean(input.name,80,'人员姓名');
 // Previous clients submit 1-5; new clients explicitly declare the ten-point scale.
 const scale=input.scoreScale??5;
 if(![5,10].includes(scale)||!['consultant','head_teacher'].includes(input.role)||!Number.isInteger(input.rating)||input.rating<1||input.rating>scale)throw fail('请选择角色和1至10分评分');
 if(typeof input.comment!=='string'||input.comment.length>2000)throw fail('点评最多2000字');
 const rating=scale===5?input.rating*2:input.rating,key=institutionName.toLocaleLowerCase('en-US'),staffKey=name.toLocaleLowerCase('en-US');
 const officialId=reviewOfficialId(db,institutionName);
 if(!officialId)throw fail('仅内置机构支持评价',403);
 db.exec('BEGIN IMMEDIATE');
 try{
  let institution=reviewInstitution(db,officialId,key);
  if(!institution){institution={id:randomUUID()};db.prepare('INSERT INTO review_institutions(id,name,name_key,official_institution_id) VALUES(?,?,?,?)').run(institution.id,institutionName,key,officialId);}
  if(input.id!=null){const old=typeof input.id==='string'&&db.prepare('SELECT * FROM shared_staff_reviews WHERE id=? AND user_id=?').get(input.id,userId);if(!old)throw fail('只能修改自己的评价',403);if(old.institution_id!==institution.id||old.staff_key!==staffKey||old.role!==input.role)throw fail('修改评分时不能更换机构、人员或角色');}
  let person=db.prepare('SELECT * FROM review_staff WHERE institution_id=? AND name_key=? AND role=?').get(institution.id,staffKey,input.role);
  if(!person||person.status!=='approved')throw fail('请先添加人员，管理员审核通过后才可以评价',409);
  if(input.staffId!=null&&input.staffId!==person.id)throw fail('人员资料不匹配',400);
  const old=db.prepare('SELECT id,updated FROM shared_staff_reviews WHERE institution_id=? AND user_id=? AND staff_key=? AND role=?').get(institution.id,userId,staffKey,input.role),id=old?.id??randomUUID();
  now=Math.max(now,(old?.updated??-1)+1);
  const images=input.images??(old?db.prepare('SELECT id FROM review_images WHERE review_id=?').all(id).map(i=>i.id):[]);
  if(!Array.isArray(images)||images.length>6)throw fail('最多6张图片');
  const prepared=images.map(value=>{
   if(typeof value!=='string')throw fail('图片无效');
   const existing=db.prepare('SELECT * FROM review_images WHERE id=? AND review_id=?').get(value,id);
   if(existing)return existing;
   const match=/^data:image\/(png|jpeg|gif|webp);base64,([A-Za-z0-9+/]+={0,2})$/.exec(value);
   if(!match||value.length>2800000)throw fail('图片仅支持PNG/JPEG/GIF/WebP，每张不超过2MB');
   const bytes=Buffer.from(match[2],'base64');
   const valid=match[1]==='png'?bytes.subarray(0,8).equals(Buffer.from('89504e470d0a1a0a','hex')):match[1]==='jpeg'?bytes[0]===255&&bytes[1]===216&&bytes[2]===255:match[1]==='gif'?['GIF87a','GIF89a'].includes(bytes.subarray(0,6).toString()):bytes.subarray(0,4).toString()==='RIFF'&&bytes.subarray(8,12).toString()==='WEBP';
   if(!valid||bytes.length>2*1024*1024)throw fail('图片格式无效或超过2MB');
   return {id:randomUUID(),mime:`image/${match[1]}`,data:match[2]};
  });
  if(old)db.prepare('UPDATE shared_staff_reviews SET rating=?,comment=?,updated=? WHERE id=?').run(rating,input.comment.trim(),now,id);
  else db.prepare('INSERT INTO shared_staff_reviews VALUES(?,?,?,?,?,?,?,?,?,?)').run(id,institution.id,userId,name,staffKey,input.role,rating,input.comment.trim(),now,now);
  db.prepare("INSERT INTO review_moderation VALUES(?,'pending','',?) ON CONFLICT(review_id) DO UPDATE SET status='pending',note='',updated=excluded.updated").run(id,now);
  db.prepare('DELETE FROM review_images WHERE review_id=?').run(id);
  for(const image of prepared)db.prepare('INSERT INTO review_images VALUES(?,?,?,?)').run(image.id,id,image.mime,image.data);
  db.exec('COMMIT');return {id,institutionId:institution.id,status:'pending',staffStatus:person.status,scoreScale:10};
 }catch(e){db.exec('ROLLBACK');throw e;}
}
export function requestReviewStaff(db,userId,input,now){
 const institutionName=clean(input.institutionName,100,'机构名称'),name=clean(input.name,80,'人员姓名');
 const officialId=reviewOfficialId(db,institutionName);
 if(!officialId||!['consultant','head_teacher'].includes(input.role))throw fail('请选择内置机构及人员角色');
 const institution=reviewInstitution(db,officialId,institutionNameKey(db.prepare('SELECT name FROM official_institutions WHERE id=?').get(officialId).name));
 if(!institution)throw fail('机构不存在',404);
 const nameKey=name.toLocaleLowerCase('en-US');
 db.exec('BEGIN IMMEDIATE');
 try{
  let person=db.prepare('SELECT id,status FROM review_staff WHERE institution_id=? AND name_key=? AND role=?').get(institution.id,nameKey,input.role);
  if(!person){person={id:randomUUID(),status:'pending'};db.prepare("INSERT INTO review_staff VALUES(?,?,?,?,?,'pending','',?,?)").run(person.id,institution.id,name,nameKey,input.role,now,now);}
  else if(person.status==='rejected'){db.prepare("UPDATE review_staff SET status='pending',note='',updated=? WHERE id=?").run(now,person.id);person.status='pending';}
  db.prepare('INSERT INTO review_staff_requests VALUES(?,?,?) ON CONFLICT(staff_id,user_id) DO UPDATE SET created=excluded.created').run(person.id,userId,now);
  db.exec('COMMIT');return {id:person.id,status:person.status};
 }catch(e){db.exec('ROLLBACK');throw e;}
}
export function deleteSharedReview(db,userId,id){if(!db.prepare('DELETE FROM shared_staff_reviews WHERE id=? AND user_id=?').run(id,userId).changes)throw fail('评价不存在或无权删除',404);return {ok:true};}
export function staffQueue(db,status='pending',page=1){
 if(!['all','pending','approved','rejected'].includes(status))throw fail('审核状态无效');
 return db.prepare(`SELECT s.id,s.name,s.role,s.status,s.note,s.created,i.name institution,(SELECT count(*) FROM shared_staff_reviews r WHERE r.institution_id=s.institution_id AND r.staff_key=s.name_key AND r.role=s.role) reviews FROM review_staff s JOIN review_institutions i ON i.id=s.institution_id WHERE (?='all' OR s.status=?) ORDER BY s.updated DESC LIMIT 50 OFFSET ?`).all(status,status,(page-1)*50);
}
export function moderateStaff(db,{id,approve,verified,note},actor,now){
 if(typeof id!=='string'||typeof approve!=='boolean'||typeof note!=='string'||!note.trim()||note.length>200)throw fail('请填写审核原因（1至200字）');
 if(approve&&verified!==true)throw fail('请先确认该人员确实属于该机构');
 db.exec('BEGIN IMMEDIATE');
 try{
  if(!db.prepare("UPDATE review_staff SET status=?,note=?,updated=? WHERE id=? AND status='pending'").run(approve?'approved':'rejected',note.trim(),now,id).changes)throw fail('人员不存在或已完成审核',409);
  db.prepare('INSERT INTO admin_audit VALUES(?,?,?,?,?,?)').run(randomUUID(),actor,approve?'approve-review-staff':'reject-review-staff',id,note.trim(),now);
  db.exec('COMMIT');return {ok:true};
 }catch(e){db.exec('ROLLBACK');throw e;}
}
export function reviewQueue(db,status='pending',page=1){
 if(!['all','pending','approved','rejected'].includes(status))throw fail('审核状态无效');
 return db.prepare(`SELECT r.id,r.staff_name name,r.role,r.rating,r.comment,r.updated revision,m.status,m.note,i.name institution,s.status staffStatus FROM shared_staff_reviews r JOIN review_moderation m ON m.review_id=r.id JOIN review_institutions i ON i.id=r.institution_id JOIN review_staff s ON s.institution_id=r.institution_id AND s.name_key=r.staff_key AND s.role=r.role WHERE (?='all' OR m.status=?) AND ${reviewEnabled} ORDER BY r.updated DESC LIMIT 50 OFFSET ?`).all(status,status,(page-1)*50).map(r=>({...r,images:db.prepare('SELECT id FROM review_images WHERE review_id=?').all(r.id).map(i=>i.id)}));
}
export function moderateReview(db,{id,approve,note,revision},actor,now){
 if(typeof id!=='string'||typeof approve!=='boolean'||typeof note!=='string'||!note.trim()||note.length>200||!Number.isInteger(revision))throw fail('请填写审核原因并刷新评价');
 db.exec('BEGIN IMMEDIATE');
 try{
  const row=db.prepare(`SELECT * FROM shared_staff_reviews r WHERE r.id=? AND r.updated=? AND EXISTS(SELECT 1 FROM review_institutions i WHERE i.id=r.institution_id AND ${reviewEnabled})`).get(id,revision);
  if(!row)throw fail('评价已修改或不存在，请刷新后审核',409);
  if(approve&&!db.prepare("SELECT 1 FROM review_staff WHERE institution_id=? AND name_key=? AND role=? AND status='approved'").get(row.institution_id,row.staff_key,row.role))throw fail('请先核实并通过该人员的机构任职审核');
  db.prepare('UPDATE review_moderation SET status=?,note=?,updated=? WHERE review_id=?').run(approve?'approved':'rejected',note.trim(),now,id);
  db.prepare('INSERT INTO admin_audit VALUES(?,?,?,?,?,?)').run(randomUUID(),actor,approve?'approve-review':'reject-review',id,note.trim(),now);
  db.exec('COMMIT');return {ok:true};
 }catch(e){db.exec('ROLLBACK');throw e;}
}
function publicReview(db,id){const row=db.prepare(`SELECT r.id FROM shared_staff_reviews r WHERE r.id=? AND ${approved}`).get(id);if(!row)throw fail('评价不存在或尚未公开',404);}
export function getReviewImage(db,userId,id,{admin=false}={}){
 const row=db.prepare('SELECT i.*,r.user_id FROM review_images i JOIN shared_staff_reviews r ON r.id=i.review_id WHERE i.id=?').get(id);
 if(!row)throw fail('图片不存在',404);
 if(!admin&&row.user_id!==userId)publicReview(db,row.review_id);
 return {mime:row.mime,data:row.data};
}
export function likeReview(db,userId,id,liked){
 if(typeof liked!=='boolean')throw fail('点赞状态无效');publicReview(db,id);
 if(liked)db.prepare('INSERT OR IGNORE INTO review_likes VALUES(?,?)').run(id,userId);else db.prepare('DELETE FROM review_likes WHERE review_id=? AND user_id=?').run(id,userId);
 return {liked,likes:db.prepare('SELECT count(*) n FROM review_likes WHERE review_id=?').get(id).n};
}
export function listReviewComments(db,userId,id,page=1){
 publicReview(db,id);
 const rows=db.prepare("SELECT id,parent_id parentId,content,created,user_id=? isMine FROM review_comments WHERE review_id=? ORDER BY created,id LIMIT 30 OFFSET ?").all(userId,id,(page-1)*30).map(r=>({...r,isMine:!!r.isMine,author:'匿名用户'}));
 return {rows,total:db.prepare('SELECT count(*) n FROM review_comments WHERE review_id=?').get(id).n,page};
}
export function addReviewComment(db,userId,id,input,now){
 publicReview(db,id);const content=clean(input.content,1000,'评论');
 let parent=null;if(input.parentId){parent=db.prepare('SELECT id,parent_id FROM review_comments WHERE id=? AND review_id=?').get(input.parentId,id);if(!parent)throw fail('回复的评论不存在',404);}
 const commentId=randomUUID();db.prepare('INSERT INTO review_comments VALUES(?,?,?,?,?,?)').run(commentId,id,userId,(parent?.parent_id??parent?.id)??null,content,now);return {id:commentId};
}
export function removeReviewComment(db,userId,id){if(!db.prepare('DELETE FROM review_comments WHERE id=? AND user_id=?').run(id,userId).changes)throw fail('评论不存在或无权删除',404);return {ok:true};}
export function adminDeleteReviewData(db,{id,note},actor,now,type){
 if(typeof id!=='string'||typeof note!=='string'||!note.trim()||note.length>200)throw fail('请填写删除原因');
 db.exec('BEGIN IMMEDIATE');try{
  if(type==='staff'){
   const person=db.prepare('SELECT * FROM review_staff WHERE id=?').get(id);if(!person)throw fail('人员不存在',404);
   db.prepare('DELETE FROM shared_staff_reviews WHERE institution_id=? AND staff_key=? AND role=?').run(person.institution_id,person.name_key,person.role);
   db.prepare('DELETE FROM review_staff_requests WHERE staff_id=?').run(id);db.prepare('DELETE FROM review_staff WHERE id=?').run(id);
  }else{
   const table=type==='comment'?'review_comments':'shared_staff_reviews';
   if(!db.prepare(`DELETE FROM ${table} WHERE id=?`).run(id).changes)throw fail('记录不存在',404);
  }
  db.prepare('INSERT INTO admin_audit VALUES(?,?,?,?,?,?)').run(randomUUID(),actor,`delete-review-${type}`,id,note.trim(),now);
  db.exec('COMMIT');return {ok:true};
 }catch(e){db.exec('ROLLBACK');throw e;}
}
export function adminReviewComments(db,page=1){return db.prepare('SELECT c.id,c.content,c.parent_id parentId,c.created,r.staff_name name,i.name institution FROM review_comments c JOIN shared_staff_reviews r ON r.id=c.review_id JOIN review_institutions i ON i.id=r.institution_id ORDER BY c.created DESC LIMIT 50 OFFSET ?').all((page-1)*50);}
