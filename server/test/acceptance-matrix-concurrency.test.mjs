import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createService } from '../src/server.mjs';
import { bootstrapSync, pushSync } from '../src/record-sync.mjs';
import { SKEW_LIMIT_MS } from '../src/protocol-session.mjs';

/**
 * Acceptance matrix evidence (automated slice):
 * 4 PC session eviction / phone concurrent online
 * 5 equal-time field merge: PC beats phone
 * 6 clock skew boundary
 * 7 lost-response idempotent push (same operationId + digest)
 * Crash-safe local snapshot replace: app_flutter/test/local_snapshot_replace_test.dart
 */

async function start(now = 1_700_000_000_000) {
  const directory = mkdtempSync(join(tmpdir(), 'ttm-accept-'));
  let clock = now;
  const service = createService({ directory, clock: () => clock });
  await new Promise(resolve => service.server.listen(0, '127.0.0.1', resolve));
  const base = `http://127.0.0.1:${service.server.address().port}`;
  const headers = (platform, skew = 0, seen = clock) => ({
    'Content-Type': 'application/json',
    'X-TTM-Protocol': '2026-12-06',
    'X-TTM-Platform': platform,
    'X-TTM-Client-Now': String(clock + skew),
    'X-TTM-Server-Seen': String(seen),
  });
  const call = (path, body, extra = {}) => fetch(base + path, {
    method: 'POST',
    headers: { ...headers('windows'), ...extra },
    body: JSON.stringify(body),
  }).then(async response => ({
    status: response.status,
    data: await response.json(),
  }));
  return {
    call,
    headers,
    service,
    close: async () => {
      await service.close();
      rmSync(directory, { recursive: true, force: true });
    },
  };
}

const account = { phone: '13800000995', realName: '验收用户', password: 'long-user-password' };

function classRow(name) {
  return {
    id: 'c1',
    name,
    subject: '',
    student_count: 1,
    grade_level: 'senior_1',
    custom_hourly_rate: null,
    institution_id: null,
    default_duration_minutes: 60,
    default_location: '',
    province: '',
    city: '',
    textbook_version_preset: '',
    textbook_version_custom: '',
    academic_performance: '',
    school_progress: '',
    is_active: 1,
    created_at: '2026-12-01T00:00:00.000Z',
    updated_at: '2026-12-01T00:00:00.000Z',
  };
}

test('matrix 4/6: second PC login drops the first; phone stays; skew boundary holds', async () => {
  const { call, headers, close } = await start();
  try {
    const first = await call('/v1/register', account, headers('windows'));
    assert.equal(first.status, 201);
    const phone = await call('/v1/login', account, headers('android'));
    assert.equal(phone.status, 200);
    const second = await call('/v1/login', account, headers('macos'));
    assert.equal(second.status, 200);
    const stale = await call('/v1/logout', {}, {
      ...headers('windows'),
      Authorization: `Bearer ${first.data.token}`,
    });
    assert.equal(stale.status, 401);
    const kept = await call('/v1/logout', {}, {
      ...headers('android'),
      Authorization: `Bearer ${phone.data.token}`,
    });
    assert.equal(kept.status, 200);
    assert.equal((await call('/v1/login', account, headers('windows', SKEW_LIMIT_MS))).status, 200);
    const late = await call('/v1/login', account, headers('windows', SKEW_LIMIT_MS + 1));
    assert.equal(late.status, 409);
    assert.equal(late.data.code, 'E_CLOCK_SKEW');
  } finally {
    await close();
  }
});

test('matrix 5/7: equal-time PC beats phone; lost response replays the same receipt', async () => {
  const { service, close } = await start();
  try {
    service.db.prepare('INSERT INTO users VALUES(?,?,?,?)').run('u', 'u@example.com', 's', 'h');
    const boot = bootstrapSync(service.db, 'u', { revision: 0 });
    const phone = pushSync(service.db, 'u', {
      generation: boot.generation,
      operationId: 'accept-phone-000001',
      records: [{
        table: 'tutoring_classes',
        key: JSON.stringify(['c1']),
        baseVersion: 0,
        row: classRow('手机名'),
        stamps: { name: { updatedAt: 10 } },
      }],
    }, 10, undefined, 'phone', 'phone-writer');
    assert.equal(phone.conflicts, undefined);

    const pcInput = {
      generation: boot.generation,
      operationId: 'accept-pc-000000001',
      records: [{
        table: 'tutoring_classes',
        key: JSON.stringify(['c1']),
        baseVersion: phone.records[0].version,
        row: classRow('电脑名'),
        stamps: { name: { updatedAt: 10 } },
      }],
    };
    const pc = pushSync(service.db, 'u', pcInput, 20, undefined, 'pc', 'pc-writer');
    assert.equal(pc.conflicts, undefined);
    const stored = JSON.parse(service.db.prepare(
      "SELECT payload FROM sync_records WHERE user_id='u' AND table_name='tutoring_classes'",
    ).get().payload);
    assert.equal(stored.name, '电脑名');

    const again = pushSync(service.db, 'u', pcInput, 30, undefined, 'pc', 'pc-writer');
    assert.equal(again.operationId, 'accept-pc-000000001');
    assert.equal(again.cursor, pc.cursor);
    const replayed = JSON.parse(service.db.prepare(
      "SELECT payload FROM sync_records WHERE user_id='u' AND table_name='tutoring_classes'",
    ).get().payload);
    assert.equal(replayed.name, '电脑名');
  } finally {
    await close();
  }
});
