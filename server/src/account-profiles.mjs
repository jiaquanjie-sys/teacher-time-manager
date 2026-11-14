const fail=(message,status=400)=>Object.assign(new Error(message),{status});
export function installProfiles(db) {
  db.exec(`CREATE TABLE IF NOT EXISTS account_profiles(user_id TEXT PRIMARY KEY REFERENCES users(id),phone TEXT UNIQUE NOT NULL,real_name TEXT NOT NULL);
    CREATE INDEX IF NOT EXISTS account_profiles_name ON account_profiles(real_name COLLATE NOCASE);`);
}
export function phoneNumber(value) {
  if(typeof value!=='string') throw fail('请输入手机号');
  const phone=value.normalize('NFKC').trim().replace(/[\s-]/g,'').replace(/^\+86/,'');
  if(!/^1[3-9]\d{9}$/.test(phone)) throw fail('请输入有效的11位手机号');
  return phone;
}
export function realName(value) {
  const name=typeof value==='string'?value.normalize('NFKC').trim().replace(/\s+/g,' '):'';
  if(!name||name.length>40||!/^\p{L}[\p{L}\p{M} ·.\-]*$/u.test(name)) throw fail('请填写真实姓名（最多40字，不含数字或特殊符号）');
  return name;
}
export function emailAddress(value) {
  if(value==null||value==='') return null;
  const email=typeof value==='string'?value.trim().toLowerCase():'';
  if(email.length>254||!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)||email.endsWith('@phone.invalid')) throw fail('邮箱格式无效');
  return email;
}
export function accountProfile(db,id) {
  const row=db.prepare('SELECT u.id,u.email,p.phone,p.real_name FROM users u LEFT JOIN account_profiles p ON p.user_id=u.id WHERE u.id=?').get(id);
  return {userId:row.id,phone:row.phone??'',realName:row.real_name??'',email:row.email.endsWith('@phone.invalid')?'':row.email,needsProfile:!row.phone||!row.real_name};
}
export function findLogin(db,value) {
  const identifier=typeof value==='string'?value.normalize('NFKC').trim():'';
  if(!identifier||identifier.length>254) throw fail('请输入手机号、姓名或邮箱');
  if(identifier.includes('@')) return identifier.toLowerCase().endsWith('@phone.invalid')?undefined:db.prepare('SELECT * FROM users WHERE email=?').get(identifier.toLowerCase());
  if(/^[+\d\s-]+$/.test(identifier)) {
    const phone=phoneNumber(identifier);
    return db.prepare('SELECT u.* FROM users u JOIN account_profiles p ON p.user_id=u.id WHERE p.phone=?').get(phone);
  }
  const rows=db.prepare('SELECT u.* FROM users u JOIN account_profiles p ON p.user_id=u.id WHERE p.real_name=? COLLATE NOCASE LIMIT 2').all(realName(identifier));
  if(rows.length>1) throw fail('存在同名用户，请使用手机号或邮箱登录',409);
  return rows[0];
}
