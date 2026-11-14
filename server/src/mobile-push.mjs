import { readFileSync } from 'node:fs';
import { createSign } from 'node:crypto';

// A version hint only: task titles, locations and account data never go to FCM.
export function createFcmSender(filename = process.env.FCM_SERVICE_ACCOUNT_FILE) {
  if (!filename) return null;
  const account = JSON.parse(readFileSync(filename, 'utf8'));
  if (!account.project_id || !account.client_email || !account.private_key) throw new Error('Invalid FCM service account');
  let access = null;
  const b64 = value => Buffer.from(JSON.stringify(value)).toString('base64url');
  async function accessToken() {
    const now = Math.floor(Date.now() / 1000);
    if (access && access.expires > now + 60) return access.token;
    const unsigned = `${b64({ alg: 'RS256', typ: 'JWT' })}.${b64({ iss: account.client_email,
      scope: 'https://www.googleapis.com/auth/firebase.messaging', aud: 'https://oauth2.googleapis.com/token', iat: now, exp: now + 3600 })}`;
    const sign = createSign('RSA-SHA256'); sign.update(unsigned);
    const assertion = `${unsigned}.${sign.sign(account.private_key, 'base64url')}`;
    const response = await fetch('https://oauth2.googleapis.com/token', {
      method: 'POST', signal: AbortSignal.timeout(10000),
      body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion })
    });
    if (!response.ok) throw new Error('FCM authorization unavailable');
    const result = await response.json();
    access = { token: result.access_token, expires: now + result.expires_in };
    return access.token;
  }
  return async (token, revision) => {
    const bearer = await accessToken();
    const response = await fetch(`https://fcm.googleapis.com/v1/projects/${encodeURIComponent(account.project_id)}/messages:send`, {
      method: 'POST', signal: AbortSignal.timeout(10000),
      headers: { Authorization: `Bearer ${bearer}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({ message: { token, data: { type: 'snapshot_changed', revision: String(revision) },
        android: { priority: 'normal', collapse_key: 'snapshot_changed', ttl: '86400s' } } })
    });
    if (!response.ok) {
      const result = await response.json().catch(() => ({}));
      const invalid = result.error?.details?.some(d => d.errorCode === 'UNREGISTERED');
      if (invalid) return 'unregistered';
      throw new Error('FCM delivery unavailable');
    }
    return 'sent';
  };
}

export function installMobilePush(db, { sender = null, clock = Date.now } = {}) {
  db.exec(`CREATE TABLE IF NOT EXISTS mobile_push_devices(
    token TEXT PRIMARY KEY, user_id TEXT NOT NULL REFERENCES users(id),
    session_hash TEXT NOT NULL REFERENCES sessions(token_hash) ON DELETE CASCADE,
    revision INTEGER NOT NULL, updated INTEGER NOT NULL,
    retry_at INTEGER NOT NULL DEFAULT 0, failures INTEGER NOT NULL DEFAULT 0);`);
  let busy = false;
  let stopped = false;
  let active = Promise.resolve();
  const register = (id, sessionHash, token) => {
    if (typeof token !== 'string' || token.length < 20 || token.length > 4096 || !/^[\w:.-]+$/.test(token)) {
      const e = new Error('推送标识无效'); e.status = 400; throw e;
    }
    const revision = db.prepare('SELECT revision FROM snapshots WHERE user_id=?').get(id)?.revision ?? 0;
    db.prepare(`INSERT INTO mobile_push_devices(token,user_id,session_hash,revision,updated) VALUES(?,?,?,?,?)
      ON CONFLICT(token) DO UPDATE SET user_id=excluded.user_id,session_hash=excluded.session_hash,
      revision=CASE WHEN mobile_push_devices.user_id=excluded.user_id THEN mobile_push_devices.revision ELSE excluded.revision END,
      updated=excluded.updated`).run(token, id, sessionHash, revision, clock());
    db.prepare(`DELETE FROM mobile_push_devices WHERE user_id=? AND token NOT IN
      (SELECT token FROM mobile_push_devices WHERE user_id=? ORDER BY updated DESC,token LIMIT 10)`).run(id,id);
    return { enabled: sender !== null };
  };
  const remove = (id, sessionHash) => db.prepare('DELETE FROM mobile_push_devices WHERE user_id=? AND session_hash=?').run(id, sessionHash);
  const pump = () => {
    if (busy || stopped || !sender) return active;
    busy = true;
    active = (async () => {
      const rows = db.prepare(`SELECT p.token,p.session_hash,s.revision FROM mobile_push_devices p
        JOIN sessions a ON a.token_hash=p.session_hash AND a.expires>?
        JOIN snapshots s ON s.user_id=p.user_id WHERE s.revision>p.revision AND p.retry_at<=?
        ORDER BY p.retry_at,p.updated LIMIT 25`).all(clock(),clock());
      for (const row of rows) {
        if (stopped) break;
        // Registration may have changed while another device's request awaited.
        if (!db.prepare('SELECT 1 FROM mobile_push_devices p JOIN sessions a ON a.token_hash=p.session_hash WHERE p.token=? AND p.session_hash=? AND a.expires>?').get(row.token,row.session_hash,clock())) continue;
        try {
          const result = await sender(row.token, row.revision);
          if (result === 'unregistered') db.prepare('DELETE FROM mobile_push_devices WHERE token=? AND session_hash=?').run(row.token,row.session_hash);
          else db.prepare('UPDATE mobile_push_devices SET revision=?,retry_at=0,failures=0 WHERE token=? AND session_hash=?').run(row.revision,row.token,row.session_hash);
        } catch {
          db.prepare('UPDATE mobile_push_devices SET failures=min(failures+1,8),retry_at=?+min(3600000,30000*(1<<min(failures,7))) WHERE token=? AND session_hash=?').run(clock(),row.token,row.session_hash);
        }
      }
    })().finally(() => { busy = false; });
    return active;
  };
  const timer = sender ? setInterval(() => { pump().catch(() => {}); }, 15000) : null;
  timer?.unref();
  return { register, remove, pump, enabled: sender !== null,
    async close() { stopped = true; if(timer)clearInterval(timer); await active; } };
}
