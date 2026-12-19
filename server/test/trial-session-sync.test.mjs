import {test} from 'node:test';
import assert from 'node:assert/strict';
import {mkdtempSync, rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createService} from '../src/server.mjs';
import {bootstrapSync, configureSalaryLedger, pushSync} from '../src/record-sync.mjs';
import {replaceSnapshot} from '../src/data-transfers.mjs';

const stamp = '2026-12-12T00:00:00.000Z';

function trial(id, extra = {}) {
  return {
    id,
    class_id: null,
    scheduled_at: '2026-12-12T01:00:00.000Z',
    actual_start: null,
    actual_end: null,
    status: 'scheduled',
    duration_minutes: 40,
    lesson_type: 'trial',
    notes: '试听',
    completion_snapshot: null,
    trial_kind: 'new_sign',
    institution_id: 'inst-1',
    occurrence_key: null,
    created_at: stamp,
    updated_at: stamp,
    ...extra,
  };
}

test('a classless trial is accepted and a classless regular lesson is rejected', async () => {
  const directory = mkdtempSync(join(tmpdir(), 'ttm-trial-sync-'));
  const service = createService({directory});
  configureSalaryLedger(service.db, {enabled: false});
  try {
    service.db.prepare('INSERT INTO users VALUES(?,?,?,?)').run('a', 'a@example.com', 's', 'h');
    service.db.prepare('INSERT INTO users VALUES(?,?,?,?)').run('b', 'b@example.com', 's', 'h');
    const pack = {
      format: 'teacher-time-manager-datapack',
      version: 2,
      schemaVersion: 53,
      tables: {
        tutoring_sessions: [trial('trial-snap')],
        trial_lessons: [detail('trial-snap')],
      },
      files: {},
    };
    replaceSnapshot(service.db, 'a', 0, pack, 1);
    const stored = JSON.parse(service.db.prepare("SELECT payload FROM snapshots WHERE user_id='a'").get().payload);
    assert.equal(stored.tables.tutoring_sessions.length, 1);
    assert.equal(stored.tables.tutoring_sessions[0].class_id, null);
    assert.equal(stored.tables.tutoring_sessions[0].lesson_type, 'trial');
    assert.equal(stored.tables.tutoring_sessions[0].institution_id, 'inst-1');

    const boot = bootstrapSync(service.db, 'a', {revision: 1});
    const pushed = pushSync(service.db, 'a', {
      generation: boot.generation,
      operationId: 'trial-push-000001',
      records: [{
        table: 'tutoring_sessions',
        key: JSON.stringify(['trial-push']),
        baseVersion: 0,
        row: trial('trial-push'),
      }, {
        table: 'trial_lessons',
        key: JSON.stringify(['tl-trial-push']),
        baseVersion: 0,
        row: detail('trial-push'),
      }],
    }, 2);
    assert.equal(pushed.conflicts, undefined);
    const after = JSON.parse(service.db.prepare("SELECT payload FROM snapshots WHERE user_id='a'").get().payload);
    const row = after.tables.tutoring_sessions.find(item => item.id === 'trial-push');
    assert.equal(row.class_id, null);
    assert.equal(row.lesson_type, 'trial');

    assert.throws(
      () => replaceSnapshot(service.db, 'b', 0, {
        format: 'teacher-time-manager-datapack',
        version: 2,
        tables: {tutoring_sessions: [trial('regular-1', {lesson_type: 'regular', institution_id: null})]},
        files: {},
      }, 3),
      /数据包约束校验失败/,
    );
    assert.throws(
      () => replaceSnapshot(service.db, 'b', 0, {
        format: 'teacher-time-manager-datapack',
        version: 2,
        tables: {tutoring_sessions: [trial('trial-open', {institution_id: null})]},
        files: {},
      }, 4),
      /数据包约束校验失败/,
    );
    assert.equal(service.db.prepare("SELECT payload FROM snapshots WHERE user_id='b'").get(), undefined);
  } finally {
    await service.close();
    rmSync(directory, {recursive: true, force: true});
  }
});

function detail(sessionId, extra = {}) {
  return {
    id: `tl-${sessionId}`,
    student_name: '试听学生',
    grade_level: 'senior_2',
    scheduled_at: '2026-12-12T15:00:00.000Z',
    institution_id: 'inst-1',
    session_id: sessionId,
    notes: '试听学生',
    status: 'scheduled',
    created_at: stamp,
    updated_at: stamp,
    ...extra,
  };
}

function reward(id, extra = {}) {
  return {
    id,
    institution_id: 'inst-1',
    student_name: '试听学生',
    amount: 24.75,
    hours: 0,
    source_session_id: 'trial-a',
    created_at: stamp,
    updated_at: stamp,
    ...extra,
  };
}

test('trial details and rewards round-trip by stable ids and old schemas cannot see the tables', async () => {
  const directory = mkdtempSync(join(tmpdir(), 'ttm-trial-detail-'));
  const service = createService({directory});
  configureSalaryLedger(service.db, {enabled: false});
  try {
    service.db.prepare('INSERT INTO users VALUES(?,?,?,?)').run('a', 'a@example.com', 's', 'h');
    service.db.prepare('INSERT INTO users VALUES(?,?,?,?)').run('b', 'b@example.com', 's', 'h');
    const pack = {
      format: 'teacher-time-manager-datapack',
      version: 2,
      schemaVersion: 53,
      tables: {
        tutoring_sessions: [trial('trial-a')],
        trial_lessons: [detail('trial-a')],
        salary_rewards: [reward('rw-1')],
      },
      files: {},
    };
    replaceSnapshot(service.db, 'a', 0, pack, 1);
    const stored = JSON.parse(service.db.prepare("SELECT payload FROM snapshots WHERE user_id='a'").get().payload);
    assert.equal(stored.tables.trial_lessons[0].session_id, 'trial-a');
    assert.equal(stored.tables.salary_rewards[0].amount, 24.75);
    const again = replaceSnapshot(service.db, 'a', 1, pack, 2);
    const replay = JSON.parse(service.db.prepare("SELECT payload FROM snapshots WHERE user_id='a'").get().payload);
    assert.equal(again, 2);
    assert.equal(replay.tables.trial_lessons.length, 1);
    assert.equal(replay.tables.salary_rewards.length, 1);

    const boot = bootstrapSync(service.db, 'b', {revision: 0});
    const pushed = pushSync(service.db, 'b', {
      generation: boot.generation,
      operationId: 'trial-detail-push-01',
      records: [
        {table: 'tutoring_sessions', key: JSON.stringify(['trial-b']), baseVersion: 0, row: trial('trial-b')},
        {table: 'trial_lessons', key: JSON.stringify(['tl-trial-b']), baseVersion: 0, row: detail('trial-b')},
      ],
    }, 3);
    assert.equal(pushed.conflicts, undefined);
    const repeat = pushSync(service.db, 'b', {
      generation: boot.generation,
      operationId: 'trial-detail-push-01',
      records: [
        {table: 'tutoring_sessions', key: JSON.stringify(['trial-b']), baseVersion: 0, row: trial('trial-b')},
        {table: 'trial_lessons', key: JSON.stringify(['tl-trial-b']), baseVersion: 0, row: detail('trial-b')},
      ],
    }, 4);
    assert.equal(repeat.operationId, 'trial-detail-push-01');
    const after = JSON.parse(service.db.prepare("SELECT payload FROM snapshots WHERE user_id='b'").get().payload);
    assert.equal(after.tables.trial_lessons.filter(row => row.session_id === 'trial-b').length, 1);

    assert.throws(
      () => replaceSnapshot(service.db, 'a', 2, {
        format: 'teacher-time-manager-datapack',
        version: 2,
        schemaVersion: 53,
        tables: {
          tutoring_sessions: [trial('trial-a')],
          trial_lessons: [detail('missing', {session_id: 'missing-session'})],
        },
        files: {},
      }, 5),
      /无法按课次来源关联/,
    );
    assert.throws(
      () => replaceSnapshot(service.db, 'a', 2, {
        format: 'teacher-time-manager-datapack',
        version: 2,
        schemaVersion: 53,
        tables: {
          tutoring_sessions: [trial('trial-a')],
          trial_lessons: [detail('trial-a'), detail('trial-a', {id: 'tl-dup'})],
        },
        files: {},
      }, 6),
      /重复试听明细/,
    );
    assert.throws(
      () => replaceSnapshot(service.db, 'a', 2, {
        format: 'teacher-time-manager-datapack',
        version: 2,
        schemaVersion: 53,
        tables: {tutoring_sessions: [trial('trial-half')]},
        files: {},
      }, 7),
      /缺少明细/,
    );

    const kept = JSON.parse(service.db.prepare("SELECT payload FROM snapshots WHERE user_id='a'").get().payload);
    const {syncSchema} = await import('../src/sync-schema.mjs');
    const hidden = syncSchema.view(52).pack(kept);
    assert.equal(hidden.tables.trial_lessons, undefined);
    assert.equal(hidden.tables.salary_rewards, undefined);
    assert.equal(syncSchema.view(63).pack(kept).tables.trial_lessons.length, 1);
    const legacy = replaceSnapshot(service.db, 'a', 2, {
      format: 'teacher-time-manager-datapack',
      version: 2,
      schemaVersion: 52,
      tables: {tutoring_sessions: [trial('trial-old')]},
      files: {},
    }, 8);
    assert.equal(legacy, 3);
    assert.equal(syncSchema.view(59).knows('trial_lessons'), true);
    assert.equal(syncSchema.view(58).knows('salary_rewards'), false);
    assert.equal(syncSchema.view(52).knows('trial_lessons'), false);
  } finally {
    await service.close();
    rmSync(directory, {recursive: true, force: true});
  }
});
