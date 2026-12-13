import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createService } from '../src/server.mjs';
import { assertInstitutionWrite, DELETION_AUTO_CLEAN_AT, runDueInstitutionDeletions } from '../src/institution-deletion.mjs';
import { ProtocolError } from '../src/protocol-session.mjs';

async function start() {
  const directory = mkdtempSync(join(tmpdir(), 'ttm-deletion-'));
  const now = 1_700_000_000_000;
  const service = createService({ directory, clock: () => now });
  await new Promise(resolve => service.server.listen(0, '127.0.0.1', resolve));
  const base = `http://127.0.0.1:${service.server.address().port}`;
  const headers = {
    'Content-Type': 'application/json',
    'X-TTM-Protocol': '2026-12-06',
    'X-TTM-Platform': 'windows',
    'X-TTM-Client-Now': String(now),
    'X-TTM-Server-Seen': String(now),
  };
  const call = (path, body, extra = {}) => fetch(base + path, {
    method: 'POST',
    headers: { ...headers, ...extra },
    body: JSON.stringify(body),
  }).then(async response => ({ status: response.status, data: await response.json() }));
  return { call, service, close: async () => { await service.close(); rmSync(directory, { recursive: true, force: true }); } };
}

test('institution deletion stays disabled until the switch is turned on', async () => {
  const { call, service, close } = await start();
  try {
    const registered = await call('/v1/register', { phone: '13800000993', realName: '删除用户', password: 'long-user-password' });
    assert.equal(registered.status, 201);
    const auth = { Authorization: `Bearer ${registered.data.token}` };
    const refused = await call('/v1/institution-deletions', { institutionId: 'inst-x' }, auth);
    assert.equal(refused.status, 403);
    assert.equal(refused.data.code, 'E_DELETION_DISABLED');
    service.db.prepare('UPDATE institution_deletion_control SET enabled = 1 WHERE id = 1').run();
    const started = await call('/v1/institution-deletions', { institutionId: 'inst-x' }, auth);
    assert.equal(started.status, 200);
    assert.equal(started.data.state, 'locked');
    assert.throws(
      () => assertInstitutionWrite(service.db, registered.data.userId, 'tutoring_sessions', { institution_id: 'inst-x' }, true),
      (error) => error instanceof ProtocolError && error.code === 'E_INSTITUTION_LOCKED',
    );
  } finally { await close(); }
});

test('a locked institution keeps frozen occurrences and rejects a forged one', async () => {
  const { call, service, close } = await start();
  try {
    const registered = await call('/v1/register', { phone: '13800000994', realName: '冻结用户', password: 'long-user-password' });
    assert.equal(registered.status, 201);
    const userId = registered.data.userId;
    const auth = { Authorization: `Bearer ${registered.data.token}` };
    const insert = service.db.prepare(
      'INSERT INTO sync_records(user_id, table_name, record_key, version, payload) VALUES (?,?,?,?,?)',
    );
    insert.run(userId, 'tutoring_classes', '["c1"]', 1, JSON.stringify({ id: 'c1', institution_id: 'inst-x' }));
    insert.run(userId, 'tutoring_sessions', '["s1"]', 1, JSON.stringify({
      id: 's1', institution_id: 'inst-x', class_id: 'c1', occurrence_key: 'real-occ',
    }));
    insert.run(userId, 'tutoring_sessions', '["s2"]', 1, JSON.stringify({
      id: 's2', institution_id: null, class_id: 'c1', occurrence_key: 'class-occ',
    }));
    insert.run(userId, 'tutoring_schedules', '["sch1"]', 1, JSON.stringify({
      id: 'sch1', class_id: 'c1',
    }));
    service.db.prepare('UPDATE institution_deletion_control SET enabled = 1 WHERE id = 1').run();
    const started = await call('/v1/institution-deletions', { institutionId: 'inst-x' }, auth);
    assert.equal(started.data.state, 'locked');
    assert.doesNotThrow(() => assertInstitutionWrite(
      service.db, userId, 'tutoring_sessions',
      { institution_id: 'inst-x', occurrence_key: 'real-occ' }, true,
    ));
    assert.doesNotThrow(() => assertInstitutionWrite(
      service.db, userId, 'tutoring_sessions',
      { institution_id: 'inst-x', occurrence_key: 'class-occ' }, true,
    ));
    assert.doesNotThrow(() => assertInstitutionWrite(
      service.db, userId, 'tutoring_sessions',
      { class_id: 'c1', linked_schedule_id: 'sch1' }, true,
    ));
    assert.throws(
      () => assertInstitutionWrite(
        service.db, userId, 'tutoring_sessions',
        { class_id: 'c1', occurrence_key: 'forged-occ' }, true,
      ),
      (error) => error instanceof ProtocolError && error.code === 'E_INSTITUTION_LOCKED',
    );
    assert.throws(
      () => assertInstitutionWrite(
        service.db, userId, 'tutoring_sessions',
        { institution_id: 'inst-x', occurrence_key: 'forged-occ' }, true,
      ),
      (error) => error instanceof ProtocolError && error.code === 'E_INSTITUTION_LOCKED',
    );
    assert.throws(
      () => assertInstitutionWrite(
        service.db, userId, 'tutoring_schedules',
        { institution_id: 'inst-x' }, true,
      ),
      (error) => error instanceof ProtocolError && error.code === 'E_INSTITUTION_LOCKED',
    );
    assert.throws(
      () => assertInstitutionWrite(
        service.db, userId, 'tutoring_sessions',
        { institution_id: 'inst-x', occurrence_key: 'real-occ' }, false,
        { institution_id: 'inst-other' },
      ),
      (error) => error instanceof ProtocolError && error.code === 'E_INSTITUTION_LOCKED',
    );
    const cancelled = await call('/v1/institution-deletions', { action: 'cancel', institutionId: 'inst-x' }, auth);
    assert.equal(cancelled.status, 200);
    assert.equal(cancelled.data.state, 'cancelled');
    assert.doesNotThrow(() => assertInstitutionWrite(
      service.db, userId, 'tutoring_sessions',
      { institution_id: 'inst-x', occurrence_key: 'forged-occ' }, true,
    ));
    const again = await call('/v1/institution-deletions', { action: 'cancel', institutionId: 'inst-x' }, auth);
    assert.equal(again.status, 409);
    assert.equal(again.data.code, 'E_DELETION_STATE');
  } finally { await close(); }
});

test('unfinished lessons block the final deletion step', async () => {
  const { call, service, close } = await start();
  try {
    const registered = await call('/v1/register', { phone: '13800000995', realName: '阻断用户', password: 'long-user-password' });
    const userId = registered.data.userId;
    const auth = { Authorization: `Bearer ${registered.data.token}` };
    service.db.prepare('INSERT INTO sync_records(user_id, table_name, record_key, version, payload) VALUES (?,?,?,?,?)')
      .run(userId, 'tutoring_sessions', '["s-open"]', 1, JSON.stringify({
        id: 's-open', institution_id: 'inst-x', class_id: 'c1', status: 'scheduled', lesson_type: 'regular', notes: '',
      }));
    service.db.prepare('UPDATE institution_deletion_control SET enabled = 1 WHERE id = 1').run();
    assert.equal((await call('/v1/institution-deletions', { institutionId: 'inst-x' }, auth)).data.state, 'locked');
    assert.equal((await call('/v1/institution-deletions', { action: 'advance', institutionId: 'inst-x' }, auth)).data.state, 'verifying');
    assert.equal((await call('/v1/institution-deletions', { action: 'advance', institutionId: 'inst-x' }, auth)).data.state, 'converting');
    const blocked = await call('/v1/institution-deletions', { action: 'advance', institutionId: 'inst-x' }, auth);
    assert.equal(blocked.status, 409);
    assert.equal(blocked.data.code, 'E_DELETION_BLOCKED');
    service.db.prepare(`UPDATE sync_records SET payload = ? WHERE user_id = ? AND record_key = ?`)
      .run(JSON.stringify({
        id: 's-open', institution_id: 'inst-x', class_id: 'c1', status: 'cancelled', lesson_type: 'regular', notes: '',
      }), userId, '["s-open"]');
    const finished = await call('/v1/institution-deletions', { action: 'advance', institutionId: 'inst-x' }, auth);
    assert.equal(finished.status, 200);
    assert.equal(finished.data.state, 'completed');
  } finally { await close(); }
});

test('converting a deletion cancels unearned obligations and hides the institution', async () => {
  const { call, service, close } = await start();
  try {
    const registered = await call('/v1/register', { phone: '13800000996', realName: '转换用户', password: 'long-user-password' });
    const userId = registered.data.userId;
    const auth = { Authorization: `Bearer ${registered.data.token}` };
    const insert = service.db.prepare(
      'INSERT INTO sync_records(user_id, table_name, record_key, version, payload) VALUES (?,?,?,?,?)',
    );
    insert.run(userId, 'salary_institutions', '["inst-x"]', 1, JSON.stringify({
      id: 'inst-x', name: '文小星', public_code: 'ABCDEFGH', user_visible: 1,
    }));
    insert.run(userId, 'tutoring_classes', '["c1"]', 1, JSON.stringify({
      id: 'c1', institution_id: 'inst-x',
    }));
    insert.run(userId, 'salary_obligations', '["ob1"]', 1, JSON.stringify({
      id: 'ob1', institution_id: 'inst-x', status: 'active',
    }));
    insert.run(userId, 'salary_obligations', '["ob2"]', 1, JSON.stringify({
      id: 'ob2', institution_id: 'inst-x', status: 'fulfilled',
    }));
    service.db.prepare('UPDATE institution_deletion_control SET enabled = 1 WHERE id = 1').run();
    await call('/v1/institution-deletions', { institutionId: 'inst-x' }, auth);
    await call('/v1/institution-deletions', { action: 'advance', institutionId: 'inst-x' }, auth);
    const converting = await call('/v1/institution-deletions', { action: 'advance', institutionId: 'inst-x' }, auth);
    assert.equal(converting.data.state, 'converting');
    const active = JSON.parse(service.db.prepare(
      "SELECT payload FROM sync_records WHERE user_id=? AND record_key='[\"ob1\"]'",
    ).get(userId).payload);
    const kept = JSON.parse(service.db.prepare(
      "SELECT payload FROM sync_records WHERE user_id=? AND record_key='[\"ob2\"]'",
    ).get(userId).payload);
    assert.equal(active.status, 'cancelled');
    assert.equal(kept.status, 'fulfilled');
    const finished = await call('/v1/institution-deletions', { action: 'advance', institutionId: 'inst-x' }, auth);
    assert.equal(finished.data.state, 'completed');
    const hidden = JSON.parse(service.db.prepare(
      "SELECT payload FROM sync_records WHERE user_id=? AND table_name='salary_institutions'",
    ).get(userId).payload);
    const student = JSON.parse(service.db.prepare(
      "SELECT payload FROM sync_records WHERE user_id=? AND table_name='tutoring_classes'",
    ).get(userId).payload);
    assert.equal(hidden.name, '已删除机构');
    assert.equal(hidden.public_code, null);
    assert.equal(hidden.deletion_state, 'completed');
    assert.equal(student.institution_id, null);
  } finally { await close(); }
});

test('auto-clean stays off until both switches and 2027', async () => {
  const { call, service, close } = await start();
  try {
    const registered = await call('/v1/register', { phone: '13800000994', realName: '清理用户', password: 'long-user-password' });
    const auth = { Authorization: `Bearer ${registered.data.token}` };
    service.db.prepare('UPDATE institution_deletion_control SET enabled = 1 WHERE id = 1').run();
    assert.equal((await call('/v1/institution-deletions', { institutionId: 'inst-x' }, auth)).status, 200);
    assert.equal(runDueInstitutionDeletions(service.db, DELETION_AUTO_CLEAN_AT), 0);
    service.db.prepare('UPDATE institution_deletion_control SET auto_clean_enabled = 1 WHERE id = 1').run();
    assert.equal(runDueInstitutionDeletions(service.db, DELETION_AUTO_CLEAN_AT - 1), 0);
    assert.equal(runDueInstitutionDeletions(service.db, DELETION_AUTO_CLEAN_AT), 1);
    const job = service.db.prepare(
      'SELECT state FROM institution_deletion_jobs WHERE institution_id = ?',
    ).get('inst-x');
    assert.equal(job.state, 'verifying');
  } finally { await close(); }
});
