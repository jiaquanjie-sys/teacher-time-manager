import { ProtocolError } from './protocol-session.mjs';
import { retainInstitutionCode } from './institution-codes.mjs';

const blocking = new Set(['locked', 'verifying', 'converting', 'completed']);

export function installInstitutionDeletion(db) {
  db.exec(`
    CREATE TABLE IF NOT EXISTS institution_deletion_control (
      id INTEGER PRIMARY KEY CHECK(id = 1),
      enabled INTEGER NOT NULL DEFAULT 0,
      auto_clean_enabled INTEGER NOT NULL DEFAULT 0
    );
    INSERT OR IGNORE INTO institution_deletion_control(id, enabled) VALUES (1, 0);
    CREATE TABLE IF NOT EXISTS institution_deletion_jobs (
      user_id TEXT NOT NULL,
      institution_id TEXT NOT NULL,
      state TEXT NOT NULL,
      updated_at INTEGER NOT NULL,
      PRIMARY KEY (user_id, institution_id)
    );
    CREATE TABLE IF NOT EXISTS institution_deletion_frozen (
      user_id TEXT NOT NULL,
      institution_id TEXT NOT NULL,
      occurrence_key TEXT NOT NULL,
      PRIMARY KEY (user_id, institution_id, occurrence_key)
    );
  `);
  const columns = new Set(
    db.prepare('PRAGMA table_info(institution_deletion_control)').all().map((column) => column.name),
  );
  if (!columns.has('auto_clean_enabled')) {
    db.exec('ALTER TABLE institution_deletion_control ADD COLUMN auto_clean_enabled INTEGER NOT NULL DEFAULT 0');
  }
}

export const DELETION_AUTO_CLEAN_AT = Date.parse('2027-01-01T00:00:00+08:00');

function enabled(db) {
  return db.prepare('SELECT enabled FROM institution_deletion_control WHERE id = 1').get()?.enabled === 1;
}

function autoCleanEnabled(db) {
  return db.prepare('SELECT auto_clean_enabled FROM institution_deletion_control WHERE id = 1').get()?.auto_clean_enabled === 1;
}

/** Default off. Both switches and the 2027 Asia/Shanghai date are required. */
export function runDueInstitutionDeletions(db, now) {
  if (!enabled(db) || !autoCleanEnabled(db) || now < DELETION_AUTO_CLEAN_AT) return 0;
  const jobs = db.prepare(
    `SELECT user_id, institution_id FROM institution_deletion_jobs
     WHERE state NOT IN ('completed','cancelled','failed')`,
  ).all();
  let done = 0;
  for (const job of jobs) {
    try {
      advanceInstitutionDeletion(db, job.user_id, { institutionId: job.institution_id }, now);
      done++;
    } catch {
      // Blocked jobs stay until the next sweep.
    }
  }
  return done;
}

export function startInstitutionDeletion(db, userId, input, now) {
  if (!enabled(db)) {
    throw new ProtocolError(403, '机构删除尚未开放', 'E_DELETION_DISABLED');
  }
  const institutionId = input?.institutionId;
  if (typeof institutionId !== 'string' || institutionId.length < 1 || institutionId.length > 80) {
    throw new ProtocolError(400, '机构无效', 'E_INSTITUTION');
  }
  const existing = db.prepare(
    'SELECT state FROM institution_deletion_jobs WHERE user_id = ? AND institution_id = ?',
  ).get(userId, institutionId);
  if (!existing) {
    db.prepare(
      'INSERT INTO institution_deletion_jobs(user_id, institution_id, state, updated_at) VALUES (?,?,?,?)',
    ).run(userId, institutionId, 'locked', now);
    freezeKnownOccurrences(db, userId, institutionId);
  }
  return {
    institutionId,
    state: existing?.state ?? 'locked',
    blockers: deletionBlockers(db, userId, institutionId),
  };
}

export function cancelInstitutionDeletion(db, userId, input, now) {
  if (!enabled(db)) {
    throw new ProtocolError(403, '机构删除尚未开放', 'E_DELETION_DISABLED');
  }
  const institutionId = input?.institutionId;
  if (typeof institutionId !== 'string' || institutionId.length < 1 || institutionId.length > 80) {
    throw new ProtocolError(400, '机构无效', 'E_INSTITUTION');
  }
  const existing = db.prepare(
    'SELECT state FROM institution_deletion_jobs WHERE user_id = ? AND institution_id = ?',
  ).get(userId, institutionId);
  if (!existing || existing.state === 'cancelled' || existing.state === 'failed') {
    throw new ProtocolError(409, '没有进行中的删除', 'E_DELETION_STATE');
  }
  if (existing.state === 'completed') {
    throw new ProtocolError(409, '删除已完成，不能取消', 'E_DELETION_STATE');
  }
  db.prepare(
    'UPDATE institution_deletion_jobs SET state = ?, updated_at = ? WHERE user_id = ? AND institution_id = ?',
  ).run('cancelled', now, userId, institutionId);
  db.prepare(
    'DELETE FROM institution_deletion_frozen WHERE user_id = ? AND institution_id = ?',
  ).run(userId, institutionId);
  return { institutionId, state: 'cancelled' };
}

const deletionOrder = ['locked', 'verifying', 'converting', 'completed'];

export function advanceInstitutionDeletion(db, userId, input, now) {
  if (!enabled(db)) {
    throw new ProtocolError(403, '机构删除尚未开放', 'E_DELETION_DISABLED');
  }
  const institutionId = input?.institutionId;
  if (typeof institutionId !== 'string' || institutionId.length < 1 || institutionId.length > 80) {
    throw new ProtocolError(400, '机构无效', 'E_INSTITUTION');
  }
  const existing = db.prepare(
    'SELECT state FROM institution_deletion_jobs WHERE user_id = ? AND institution_id = ?',
  ).get(userId, institutionId);
  if (!existing || existing.state === 'cancelled' || existing.state === 'failed') {
    throw new ProtocolError(409, '没有进行中的删除', 'E_DELETION_STATE');
  }
  if (existing.state === 'completed') return { institutionId, state: 'completed' };
  const index = deletionOrder.indexOf(existing.state);
  if (index < 0 || index + 1 >= deletionOrder.length) {
    throw new ProtocolError(409, '删除状态无法继续', 'E_DELETION_STATE');
  }
  const next = deletionOrder[index + 1];
  if (next === 'completed') assertCanFinishDeletion(db, userId, institutionId);
  if (next === 'converting') convertDeletedInstitution(db, userId, institutionId, now);
  if (next === 'completed') hideDeletedInstitution(db, userId, institutionId, now);
  db.prepare(
    'UPDATE institution_deletion_jobs SET state = ?, updated_at = ? WHERE user_id = ? AND institution_id = ?',
  ).run(next, now, userId, institutionId);
  return { institutionId, state: next };
}

function patchSyncRow(db, userId, table, key, mutate) {
  const stored = db.prepare(
    'SELECT version, payload FROM sync_records WHERE user_id = ? AND table_name = ? AND record_key = ?',
  ).get(userId, table, key);
  if (!stored?.payload) return null;
  const row = JSON.parse(stored.payload);
  mutate(row);
  const version = stored.version + 1;
  db.prepare(
    'UPDATE sync_records SET version = ?, payload = ? WHERE user_id = ? AND table_name = ? AND record_key = ?',
  ).run(version, JSON.stringify(row), userId, table, key);
  return { table, key, version, row };
}

function upsertSyncRow(db, userId, table, key, row) {
  const stored = db.prepare(
    'SELECT version FROM sync_records WHERE user_id = ? AND table_name = ? AND record_key = ?',
  ).get(userId, table, key);
  const version = (stored?.version ?? 0) + 1;
  db.prepare(`INSERT INTO sync_records(user_id,table_name,record_key,version,payload) VALUES(?,?,?,?,?)
    ON CONFLICT(user_id,table_name,record_key) DO UPDATE SET version=excluded.version,payload=excluded.payload`)
    .run(userId, table, key, version, JSON.stringify(row));
  return { table, key, version, row };
}

function publishDeletionChanges(db, userId, records, operationId) {
  const ready = records.filter(Boolean);
  if (!ready.length) return;
  const account = db.prepare('SELECT cursor FROM sync_accounts WHERE user_id=?').get(userId);
  if (!account) return;
  const cursor = account.cursor + 1;
  db.prepare('UPDATE sync_accounts SET cursor=? WHERE user_id=?').run(cursor, userId);
  db.prepare('INSERT INTO sync_changes(user_id,cursor,payload) VALUES(?,?,?)').run(
    userId,
    cursor,
    JSON.stringify({ records: ready, operationId }),
  );
}

function patchSnapshotTable(db, userId, table, mutateRows) {
  const snapshot = db.prepare('SELECT revision, payload FROM snapshots WHERE user_id = ?').get(userId);
  if (!snapshot?.payload) return;
  const pack = JSON.parse(snapshot.payload);
  if (!pack.tables || typeof pack.tables !== 'object') return;
  const rows = Array.isArray(pack.tables[table]) ? pack.tables[table] : [];
  pack.tables[table] = mutateRows(rows);
  db.prepare('UPDATE snapshots SET revision = ?, payload = ? WHERE user_id = ?')
    .run(snapshot.revision + 1, JSON.stringify(pack), userId);
}

function convertDeletedInstitution(db, userId, institutionId, now) {
  const stamp = new Date(now).toISOString();
  const records = [];
  const obligations = db.prepare(
    `SELECT record_key, payload FROM sync_records
     WHERE user_id = ? AND table_name = 'salary_obligations' AND payload IS NOT NULL`,
  ).all(userId);
  for (const item of obligations) {
    const row = JSON.parse(item.payload);
    if (row.institution_id !== institutionId || row.status !== 'active') continue;
    records.push(patchSyncRow(db, userId, 'salary_obligations', item.record_key, next => {
      next.status = 'cancelled';
    }));
    const event = {
      id: `${row.id}:cancelled:deletion`,
      obligation_id: row.id,
      event_type: 'cancelled',
      created_at: stamp,
    };
    records.push(upsertSyncRow(db, userId, 'salary_obligation_events', JSON.stringify([event.id]), event));
  }
  publishDeletionChanges(db, userId, records, `institution-deletion:${institutionId}:convert`);
  patchSnapshotTable(db, userId, 'salary_obligations', rows => rows.map(row => (
    row.institution_id === institutionId && row.status === 'active'
      ? { ...row, status: 'cancelled' }
      : row
  )));
}

function hideDeletedInstitution(db, userId, institutionId, now) {
  const stamp = new Date(now).toISOString();
  const key = JSON.stringify([institutionId]);
  const current = db.prepare(
    'SELECT payload FROM sync_records WHERE user_id = ? AND table_name = ? AND record_key = ?',
  ).get(userId, 'salary_institutions', key);
  const previousCode = current?.payload ? JSON.parse(current.payload).public_code : null;
  retainInstitutionCode(db, userId, institutionId, previousCode, now);
  const records = [patchSyncRow(db, userId, 'salary_institutions', key, row => {
    row.name = '已删除机构';
    row.public_code = null;
    row.deletion_state = 'completed';
    row.user_visible = 0;
    row.updated_at = stamp;
  })];
  const classes = db.prepare(
    `SELECT record_key, payload FROM sync_records
     WHERE user_id = ? AND table_name = 'tutoring_classes' AND payload IS NOT NULL
       AND json_extract(payload, '$.institution_id') = ?`,
  ).all(userId, institutionId);
  for (const item of classes) {
    records.push(patchSyncRow(db, userId, 'tutoring_classes', item.record_key, row => {
      row.institution_id = null;
      row.updated_at = stamp;
    }));
  }
  publishDeletionChanges(db, userId, records, `institution-deletion:${institutionId}:hide`);
  patchSnapshotTable(db, userId, 'salary_institutions', rows => rows.map(row => (
    row.id === institutionId
      ? { ...row, name: '已删除机构', public_code: null, deletion_state: 'completed', user_visible: 0, updated_at: stamp }
      : row
  )));
  patchSnapshotTable(db, userId, 'tutoring_classes', rows => rows.map(row => (
    row.institution_id === institutionId
      ? { ...row, institution_id: null, updated_at: stamp }
      : row
  )));
}

function institutionClassIds(db, userId, institutionId) {
  return new Set(db.prepare(
    `SELECT json_extract(payload, '$.id') AS id FROM sync_records
     WHERE user_id = ? AND table_name = 'tutoring_classes' AND payload IS NOT NULL
       AND json_extract(payload, '$.institution_id') = ?`,
  ).all(userId, institutionId).map(row => row.id).filter(id => typeof id === 'string' && id));
}

export function deletionBlockers(db, userId, institutionId) {
  const reasons = [];
  const classIds = institutionClassIds(db, userId, institutionId);
  const sessions = db.prepare(
    `SELECT payload FROM sync_records
     WHERE user_id = ? AND table_name = 'tutoring_sessions' AND payload IS NOT NULL`,
  ).all(userId);
  let openLesson = false;
  let badTrial = false;
  for (const item of sessions) {
    const row = JSON.parse(item.payload);
    const belongs = row.institution_id === institutionId || classIds.has(row.class_id);
    if (!belongs) continue;
    if (!openLesson && (row.status === 'scheduled' || row.status === 'rescheduled')) {
      reasons.push('还有未记课的课程，不能完成删除');
      openLesson = true;
    }
    if (badTrial || row.lesson_type !== 'trial') continue;
    const notes = typeof row.notes === 'string' ? row.notes : '';
    const converted = notes.match(/转化→([^｜]*)/);
    if (notes.includes('转化→') && !(converted?.[1] ?? '').trim()) {
      reasons.push('试听备注无法识别，不能完成删除');
      badTrial = true;
    } else if (notes.includes('奖励待:')) {
      const hours = Number(notes.match(/奖励待:([\d.]+)/)?.[1]);
      if (!Number.isFinite(hours) || hours <= 0) {
        reasons.push('试听奖励备注无法识别，不能完成删除');
        badTrial = true;
      } else if (!notes.includes('奖励已发')) {
        reasons.push('还有未确定的奖励，不能完成删除');
        badTrial = true;
      }
    }
    if (!badTrial && typeof row.completion_snapshot === 'string' && row.completion_snapshot.trim()) {
      try {
        const decoded = JSON.parse(row.completion_snapshot);
        if (!decoded || typeof decoded !== 'object' || Array.isArray(decoded)) throw new Error('bad');
      } catch {
        reasons.push('试听快照无法识别，不能完成删除');
        badTrial = true;
      }
    }
  }
  const schedules = db.prepare(
    `SELECT payload FROM sync_records
     WHERE user_id = ? AND table_name = 'tutoring_schedules' AND payload IS NOT NULL`,
  ).all(userId);
  if (schedules.some(item => classIds.has(JSON.parse(item.payload).class_id))) {
    reasons.push('还有排课模板，不能完成删除');
  }
  const periods = db.prepare(
    `SELECT payload FROM sync_records
     WHERE user_id = ? AND table_name = 'salary_period_records' AND payload IS NOT NULL`,
  ).all(userId);
  if (periods.some(item => {
    const row = JSON.parse(item.payload);
    return row.status === 'preview' && row.scope_id === institutionId;
  })) {
    reasons.push('还有未结算的奖金周期，不能完成删除');
  }
  return reasons;
}

function assertCanFinishDeletion(db, userId, institutionId) {
  const reasons = deletionBlockers(db, userId, institutionId);
  if (reasons.length) throw new ProtocolError(409, reasons[0], 'E_DELETION_BLOCKED');
}

function freezeKnownOccurrences(db, userId, institutionId) {
  const classIds = new Set(db.prepare(
    `SELECT json_extract(payload, '$.id') AS id FROM sync_records
     WHERE user_id = ? AND table_name = 'tutoring_classes' AND payload IS NOT NULL
       AND json_extract(payload, '$.institution_id') = ?`,
  ).all(userId, institutionId).map(row => row.id).filter(id => typeof id === 'string' && id));
  const insert = db.prepare(
    'INSERT OR IGNORE INTO institution_deletion_frozen(user_id, institution_id, occurrence_key) VALUES (?,?,?)',
  );
  const sessions = db.prepare(
    `SELECT json_extract(payload, '$.occurrence_key') AS occurrence_key,
            json_extract(payload, '$.institution_id') AS institution_id,
            json_extract(payload, '$.class_id') AS class_id
     FROM sync_records
     WHERE user_id = ? AND table_name = 'tutoring_sessions' AND payload IS NOT NULL`,
  ).all(userId);
  for (const row of sessions) {
    if (typeof row.occurrence_key !== 'string' || !row.occurrence_key) continue;
    if (row.institution_id === institutionId || classIds.has(row.class_id)) {
      insert.run(userId, institutionId, row.occurrence_key);
    }
  }
  const schedules = db.prepare(
    `SELECT json_extract(payload, '$.id') AS id, json_extract(payload, '$.class_id') AS class_id
     FROM sync_records
     WHERE user_id = ? AND table_name = 'tutoring_schedules' AND payload IS NOT NULL`,
  ).all(userId);
  for (const row of schedules) {
    if (typeof row.id === 'string' && row.id && classIds.has(row.class_id)) {
      insert.run(userId, institutionId, `schedule:${row.id}`);
    }
  }
}

function classInstitution(db, userId, classId) {
  if (typeof classId !== 'string' || !classId) return null;
  const row = db.prepare(
    `SELECT json_extract(payload, '$.institution_id') AS institution_id
     FROM sync_records WHERE user_id = ? AND table_name = 'tutoring_classes' AND record_key = ?`,
  ).get(userId, JSON.stringify([classId]));
  return typeof row?.institution_id === 'string' && row.institution_id ? row.institution_id : null;
}

export function assertInstitutionWrite(db, userId, table, row, isNew, previous = null) {
  if (table === 'salary_institutions' && row) {
    if (previous?.calc_mode === 'rules' && row.calc_mode && row.calc_mode !== 'rules') {
      throw new ProtocolError(409, '已经转成规则模式的机构不能改回旧算法', 'E_LEGACY_INSTITUTION');
    }
    if (previous?.deletion_state === 'completed' && row.deletion_state !== 'completed') {
      throw new ProtocolError(409, '已退出的旧机构不能重新启用', 'E_LEGACY_INSTITUTION');
    }
  }
  if (!enabled(db) || !row) return;
  if (table !== 'tutoring_sessions' && table !== 'tutoring_schedules' && table !== 'tutoring_classes') return;
  const institutionId = (typeof row.institution_id === 'string' && row.institution_id)
    ? row.institution_id
    : classInstitution(db, userId, row.class_id);
  if (!institutionId) return;
  const job = db.prepare(
    'SELECT state FROM institution_deletion_jobs WHERE user_id = ? AND institution_id = ?',
  ).get(userId, institutionId);
  if (!job || !blocking.has(job.state)) return;
  if (!isNew) {
    const previousId = (typeof previous?.institution_id === 'string' && previous.institution_id)
      ? previous.institution_id
      : classInstitution(db, userId, previous?.class_id);
    if (previousId === institutionId) return;
    throw new ProtocolError(409, '该机构已锁定，不能把课程改入该机构', 'E_INSTITUTION_LOCKED');
  }
  if (table === 'tutoring_sessions') {
    if (typeof row.occurrence_key === 'string' && row.occurrence_key) {
      const frozen = db.prepare(
        'SELECT 1 FROM institution_deletion_frozen WHERE user_id = ? AND institution_id = ? AND occurrence_key = ?',
      ).get(userId, institutionId, row.occurrence_key);
      if (frozen) return;
    }
    if (typeof row.linked_schedule_id === 'string' && row.linked_schedule_id) {
      const frozen = db.prepare(
        'SELECT 1 FROM institution_deletion_frozen WHERE user_id = ? AND institution_id = ? AND occurrence_key = ?',
      ).get(userId, institutionId, `schedule:${row.linked_schedule_id}`);
      if (frozen) return;
    }
  }
  throw new ProtocolError(409, '该机构已锁定，不能新增课程', 'E_INSTITUTION_LOCKED');
}
