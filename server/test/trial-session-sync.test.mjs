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
      tables: {tutoring_sessions: [trial('trial-snap')]},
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
