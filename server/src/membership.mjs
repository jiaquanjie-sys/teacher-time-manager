import { createHash, randomBytes, randomUUID } from 'node:crypto';

export class MembershipError extends Error {
  constructor(message, status = 400) { super(message); this.status = status; }
}
const DAY = 86400000;
export function installMembership(db) {
  db.exec(`CREATE TABLE IF NOT EXISTS memberships(user_id TEXT PRIMARY KEY REFERENCES users(id),expires INTEGER NOT NULL,suspended INTEGER NOT NULL DEFAULT 0);
    CREATE TABLE IF NOT EXISTS activation_codes(id TEXT PRIMARY KEY,code_hash TEXT UNIQUE NOT NULL,days INTEGER NOT NULL,created INTEGER NOT NULL,note TEXT NOT NULL,revoked INTEGER NOT NULL DEFAULT 0,redeemed_by TEXT REFERENCES users(id),redeemed_at INTEGER);
    CREATE TABLE IF NOT EXISTS membership_events(id TEXT PRIMARY KEY,user_id TEXT REFERENCES users(id),kind TEXT NOT NULL,code_id TEXT,created INTEGER NOT NULL,old_expires INTEGER,new_expires INTEGER,note TEXT NOT NULL);
    CREATE TABLE IF NOT EXISTS membership_trials(user_id TEXT PRIMARY KEY REFERENCES users(id),claimed INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS membership_reminders(user_id TEXT NOT NULL REFERENCES users(id),day TEXT NOT NULL,expires INTEGER NOT NULL,PRIMARY KEY(user_id,day));`);
}
export function membership(db, id, now) {
  const row = db.prepare('SELECT expires,suspended FROM memberships WHERE user_id=?').get(id);
  const used = !!db.prepare('SELECT 1 FROM membership_trials WHERE user_id=?').get(id);
  const purchased = !!db.prepare("SELECT 1 FROM membership_events WHERE user_id=? AND kind='redeem'").get(id);
  return { serverTime: now, expiresAt: row?.expires ?? null, suspended: !!row?.suspended,
    trialUsed: used, trialEligible: !used && !purchased && !row?.suspended,
    active: !!row && !row.suspended && row.expires > now };
}
export function claimTrial(db, id, now) {
  db.exec('BEGIN IMMEDIATE');
  try {
    const state = membership(db,id,now);
    if (state.trialEligible) {
      const expires = Math.max(state.expiresAt ?? 0,now) + 30*DAY;
      db.prepare('INSERT INTO membership_trials VALUES(?,?)').run(id,now);
      db.prepare('INSERT INTO memberships(user_id,expires) VALUES(?,?) ON CONFLICT(user_id) DO UPDATE SET expires=excluded.expires').run(id,expires);
      db.prepare('INSERT INTO membership_events VALUES(?,?,?,?,?,?,?,?)').run(randomUUID(),id,'trial',null,now,state.expiresAt,expires,'首次登录赠送30天会员');
    }
    db.exec('COMMIT');
    return membership(db,id,now);
  } catch(e) { db.exec('ROLLBACK'); throw e; }
}
export function claimExpiryReminder(db,id,now) {
  const state = membership(db,id,now);
  const day = new Date(now+8*3600000).toISOString().slice(0,10);
  if (!state.active || state.expiresAt-now > 7*DAY) return {show:false,day};
  const result = db.prepare('INSERT OR IGNORE INTO membership_reminders VALUES(?,?,?)').run(id,day,state.expiresAt);
  return {show:!!result.changes,day,expiresAt:state.expiresAt};
}
export function requireMembership(db, id, now) {
  const state = membership(db, id, now);
  if (!state.active) throw new MembershipError(state.suspended ? '账号会员已停用，请联系管理员' : '会员未开通或已到期，请兑换授权码', 403);
}
export function issueCodes(db, { days, count = 1, note = '', now = Date.now() }) {
  if (![30,180,365].includes(days) || !Number.isInteger(count) || count < 1 || count > 1000 || typeof note !== 'string' || note.length > 200) throw new MembershipError('有效期选择30、180或365天，数量1至1000，备注不超过200字');
  const codes = [];
  db.exec('BEGIN IMMEDIATE');
  try {
    for (let i = 0; i < count; i++) {
      const raw = randomBytes(24).toString('hex').toUpperCase();
      const id = randomUUID();
      db.prepare('INSERT INTO activation_codes(id,code_hash,days,created,note) VALUES(?,?,?,?,?)').run(id, createHash('sha256').update(raw).digest('hex'), days, now, note);
      db.prepare('INSERT INTO membership_events VALUES(?,NULL,?,?,?,NULL,NULL,?)').run(randomUUID(),'issue',id,now,note);
      codes.push({ id, code: `TTM-${raw.match(/.{6}/g).join('-')}`, days });
    }
    db.exec('COMMIT'); return codes;
  } catch (e) { db.exec('ROLLBACK'); throw e; }
}
export function redeemCode(db, id, input, now) {
  if (typeof input !== 'string' || input.length > 120) throw new MembershipError('授权码无效');
  const normalized = input.trim().toUpperCase().replace(/^TTM-/, '').replace(/[-\s]/g, '');
  if (!/^[A-F0-9]{48}$/.test(normalized)) throw new MembershipError('授权码无效');
  db.exec('BEGIN IMMEDIATE');
  try {
    const old = membership(db,id,now);
    if (old.suspended) throw new MembershipError('会员已停用，请联系管理员',403);
    const row = db.prepare('SELECT * FROM activation_codes WHERE code_hash=?').get(createHash('sha256').update(normalized).digest('hex'));
    if (!row || row.revoked || row.redeemed_by) throw new MembershipError('授权码无效、已使用或已停用');
    const expires = Math.max(old.expiresAt ?? 0, now) + row.days * DAY;
    db.prepare('INSERT INTO memberships(user_id,expires) VALUES(?,?) ON CONFLICT(user_id) DO UPDATE SET expires=excluded.expires').run(id,expires);
    db.prepare('UPDATE activation_codes SET redeemed_by=?,redeemed_at=? WHERE id=?').run(id,now,row.id);
    db.prepare('INSERT INTO membership_events VALUES(?,?,?,?,?,?,?,?)').run(randomUUID(),id,'redeem',row.id,now,old.expiresAt,expires,row.note);
    db.exec('COMMIT'); return membership(db,id,now);
  } catch (e) { db.exec('ROLLBACK'); throw e; }
}
export function setSuspended(db, email, suspended, note = '', now = Date.now()) {
  const user = db.prepare('SELECT id FROM users WHERE email=?').get(email.trim().toLowerCase());
  if (!user) throw new MembershipError('账号不存在');
  db.exec('BEGIN IMMEDIATE');
  try {
    db.prepare('INSERT INTO memberships(user_id,expires,suspended) VALUES(?,0,?) ON CONFLICT(user_id) DO UPDATE SET suspended=excluded.suspended').run(user.id, suspended ? 1 : 0);
    db.prepare('INSERT INTO membership_events VALUES(?,?,?,?,?,NULL,NULL,?)').run(randomUUID(),user.id,suspended?'suspend':'resume',null,now,note);
    db.exec('COMMIT');
  } catch (e) { db.exec('ROLLBACK'); throw e; }
}

export function revokeCode(db, id, now = Date.now()) {
  db.exec('BEGIN IMMEDIATE');
  try {
    const result = db.prepare('UPDATE activation_codes SET revoked=1 WHERE id=? AND redeemed_by IS NULL AND revoked=0').run(id);
    if (!result.changes) throw new MembershipError('授权码不存在、已兑换或已停用。已兑换会员请使用 suspend。');
    db.prepare('INSERT INTO membership_events VALUES(?,NULL,?,?,?,NULL,NULL,?)').run(randomUUID(),'revoke-code',id,now,'管理员停用未兑换授权码');
    db.exec('COMMIT');
  } catch (e) { db.exec('ROLLBACK'); throw e; }
}
