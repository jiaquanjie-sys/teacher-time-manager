import { randomInt, randomUUID } from 'node:crypto';
import { ProtocolError } from './protocol-session.mjs';
import { validatePack } from './data-transfers.mjs';

const ALPHABET = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';

export function installInstitutionCodes(db) {
  db.exec(`
    CREATE TABLE IF NOT EXISTS institution_code_reservations(
      code TEXT PRIMARY KEY,
      account_id TEXT NOT NULL,
      instance_id TEXT NOT NULL,
      state TEXT NOT NULL,
      request_id TEXT NOT NULL,
      created_at INTEGER NOT NULL,
      UNIQUE(account_id, request_id)
    );
  `);
}

function randomCode() {
  return Array.from({ length: 8 }, () => ALPHABET[randomInt(ALPHABET.length)]).join('');
}

function reserved(db, accountId, requestId) {
  return db.prepare(
    'SELECT code, instance_id FROM institution_code_reservations WHERE account_id=? AND request_id=?',
  ).get(accountId, requestId);
}

/** A code already reserved, or already stored on a known snapshot or sync row, stays occupied. */
function codeOccupied(db, code) {
  if (db.prepare('SELECT 1 FROM institution_code_reservations WHERE code=?').get(code)) return true;
  const needles = [`%"public_code":"${code}"%`, `%"public_code": "${code}"%`];
  const tables = db.prepare(
    "SELECT name FROM sqlite_master WHERE type='table' AND name IN ('snapshots','sync_records')",
  ).all();
  for (const table of tables) {
    for (const needle of needles) {
      if (db.prepare(`SELECT 1 FROM "${table.name}" WHERE payload LIKE ? LIMIT 1`).get(needle)) return true;
    }
  }
  return false;
}

function isUnique(error) {
  return String(error?.message ?? error).includes('UNIQUE');
}

/** Keep a deleted institution's public code occupied so it is never issued again. */
export function retainInstitutionCode(db, accountId, institutionId, code, now) {
  const trimmed = typeof code === 'string' ? code.trim() : '';
  if (!trimmed || !accountId || !institutionId) return;
  installInstitutionCodes(db);
  if (db.prepare('SELECT 1 FROM institution_code_reservations WHERE code=?').get(trimmed)) return;
  const stamp = typeof now === 'number' ? now : Date.parse(now);
  db.prepare(
    'INSERT OR IGNORE INTO institution_code_reservations(code, account_id, instance_id, state, request_id, created_at) VALUES (?,?,?,?,?,?)',
  ).run(trimmed, accountId, institutionId, 'retired', `retired:${institutionId}`, Number.isFinite(stamp) ? stamp : Date.now());
}

function iso(now) {
  return new Date(now).toISOString();
}

function persistInstitution(db, accountId, row, requestId, now) {
  const key = JSON.stringify([row.id]);
  const payload = JSON.stringify(row);
  const snapshot = db.prepare('SELECT revision, payload FROM snapshots WHERE user_id=?').get(accountId);
  const pack = snapshot
    ? JSON.parse(snapshot.payload)
    : { format: 'teacher-time-manager-datapack', version: 2, tables: {}, files: {} };
  if (!pack.tables || typeof pack.tables !== 'object' || Array.isArray(pack.tables)) pack.tables = {};
  if (!pack.files || typeof pack.files !== 'object' || Array.isArray(pack.files)) pack.files = {};
  const rows = Array.isArray(pack.tables.salary_institutions) ? pack.tables.salary_institutions : [];
  pack.tables.salary_institutions = rows.filter(item => item?.id !== row.id).concat([row]);
  pack.format = pack.format || 'teacher-time-manager-datapack';
  pack.version = pack.version || 2;
  let stored;
  try {
    stored = validatePack(pack);
  } catch {
    stored = JSON.stringify(pack);
  }
  const revision = (snapshot?.revision ?? 0) + 1;
  db.prepare('INSERT INTO snapshots(user_id, revision, payload) VALUES(?,?,?) ON CONFLICT(user_id) DO UPDATE SET revision=excluded.revision, payload=excluded.payload')
    .run(accountId, revision, stored);
  const old = db.prepare(
    'SELECT version FROM sync_records WHERE user_id=? AND table_name=? AND record_key=?',
  ).get(accountId, 'salary_institutions', key);
  const version = (old?.version ?? 0) + 1;
  db.prepare(`INSERT INTO sync_records(user_id,table_name,record_key,version,payload) VALUES(?,?,?,?,?)
    ON CONFLICT(user_id,table_name,record_key) DO UPDATE SET version=excluded.version,payload=excluded.payload`)
    .run(accountId, 'salary_institutions', key, version, payload);
  const account = db.prepare('SELECT cursor FROM sync_accounts WHERE user_id=?').get(accountId);
  if (account) {
    const cursor = account.cursor + 1;
    db.prepare('UPDATE sync_accounts SET cursor=? WHERE user_id=?').run(cursor, accountId);
    db.prepare('INSERT INTO sync_changes(user_id,cursor,payload) VALUES(?,?,?)').run(
      accountId,
      cursor,
      JSON.stringify({
        records: [{ table: 'salary_institutions', key, version, row }],
        operationId: `institution-code-${requestId}`,
      }),
    );
  }
}

/**
 * Allocate a public institution code and bind a new instance id.
 * The same request id returns the original binding. A code is never deleted.
 * [pick] is the candidate generator; the HTTP route leaves it as the random generator.
 */
export function allocateInstitutionCode(db, accountId, input, now, pick = randomCode) {
  const requestId = input?.requestId;
  if (typeof requestId !== 'string' || requestId.length < 8 || requestId.length > 80) {
    throw new ProtocolError(400, '机构编号请求无效', 'E_CODE');
  }
  const name = typeof input?.name === 'string' ? input.name.trim() : '';
  if (!name || name.length > 80) {
    throw new ProtocolError(400, '机构名称无效', 'E_CODE');
  }
  const existing = reserved(db, accountId, requestId);
  if (existing) return { code: existing.code, instanceId: existing.instance_id, replay: true };
  const insert = db.prepare(
    'INSERT INTO institution_code_reservations(code, account_id, instance_id, state, request_id, created_at) VALUES (?,?,?,?,?,?)',
  );
  db.exec('BEGIN IMMEDIATE');
  try {
    const again = reserved(db, accountId, requestId);
    if (again) {
      db.exec('COMMIT');
      return { code: again.code, instanceId: again.instance_id, replay: true };
    }
    for (let attempt = 0; attempt < 12; attempt++) {
      const candidate = pick();
      if (typeof candidate !== 'string' || !candidate || codeOccupied(db, candidate)) continue;
      const instanceId = randomUUID();
      try {
        insert.run(candidate, accountId, instanceId, 'bound', requestId, now);
        persistInstitution(db, accountId, {
          id: instanceId,
          name,
          teacher_name: '',
          is_default: 0,
          created_at: iso(now),
          updated_at: iso(now),
          calc_mode: 'rules',
          user_visible: 1,
          public_code: candidate,
        }, requestId, now);
        db.exec('COMMIT');
        return { code: candidate, instanceId, replay: false };
      } catch (error) {
        if (!isUnique(error)) throw error;
        const raced = reserved(db, accountId, requestId);
        if (raced) {
          db.exec('COMMIT');
          return { code: raced.code, instanceId: raced.instance_id, replay: true };
        }
      }
    }
    throw new ProtocolError(503, '机构编号暂时无法分配，请稍后再试', 'E_CODE');
  } catch (error) {
    try { db.exec('ROLLBACK'); } catch { /* the statement failure already ended the transaction */ }
    throw error;
  }
}
