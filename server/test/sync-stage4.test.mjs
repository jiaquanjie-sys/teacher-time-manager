import {test} from 'node:test';
import assert from 'node:assert/strict';
import {mkdtempSync, rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createService} from '../src/server.mjs';
import {bootstrapSync, configureSalaryLedger, pushSync} from '../src/record-sync.mjs';
import {replaceSnapshot} from '../src/data-transfers.mjs';
import {issueCodes, redeemCode} from '../src/membership.mjs';
import {createSyncSchema} from '../src/sync-schema.mjs';

const config = {
  oldestSchema: 48,
  apps: {'0.2.33': 48, '0.2.34': 49},
  additions: {'49': {tables: ['lesson_prep'], columns: {courses: ['block_fill_color']}}},
};
const OLD = {'X-TTM-App-Version': '0.2.33', 'X-TTM-Schema': '48'};
const NEW = {'X-TTM-App-Version': '0.2.34', 'X-TTM-Schema': '49'};
const course = (id, name, extra = {}) => ({
  id, name, class_name: '', location: '', duration_minutes: 45, color: '#3b82f6',
  created_at: '2026-11-01', updated_at: '2026-11-01',
  block_accent_color: null, prev_block_fill_color: null, prev_block_accent_color: null, ...extra,
});
const lessonStamp = '2026-12-19T02:00:00.000Z';
const scheduledLesson = (id, extra = {}) => ({
  id, class_id: null, scheduled_at: lessonStamp, actual_start: null, actual_end: null, status: 'scheduled',
  duration_minutes: 60, lesson_type: 'regular', notes: '', completion_snapshot: null, trial_kind: null,
  institution_id: null, pricing_order_key: `${lessonStamp}|000000|${id}`, occurrence_timezone: 'Asia/Shanghai',
  occurrence_local_date: '2026-12-19', linked_schedule_id: null, occurrence_key: null,
  created_at: lessonStamp, updated_at: lessonStamp, ...extra,
});

test('cleanup_only_has_explicit_supported_operation', async () => {
  const directory = mkdtempSync(join(tmpdir(), 'ttm-cleanup-only-'));
  const s = createService({directory});
  try {
    s.db.prepare('INSERT INTO users VALUES(?,?,?,?)').run('a', 'a@example.com', 's', 'h');
    replaceSnapshot(s.db, 'a', 0, {format: 'teacher-time-manager-datapack', version: 2, tables: {}, files: {}}, 1);
    const boot = bootstrapSync(s.db, 'a', {revision: 1});
    assert.throws(() => pushSync(s.db, 'a', {
      generation: boot.generation, operationId: 'emptyrecords000001', records: [],
    }, 2), /同步操作格式无效/);
    const receipt = pushSync(s.db, 'a', {
      generation: boot.generation,
      operationId: 'cleanuponly000001',
      records: [],
      cleanup: {removed: {salary_institution_grade_rates: 1}},
    }, 3);
    assert.equal(receipt.records.length, 0);
    assert.equal(receipt.cleanup.removed.salary_institution_grade_rates, 1);
    const again = pushSync(s.db, 'a', {
      generation: boot.generation,
      operationId: 'cleanuponly000001',
      records: [],
      cleanup: {removed: {salary_institution_grade_rates: 1}},
    }, 4);
    assert.deepEqual(again, receipt);
  } finally {
    await s.close();
    rmSync(directory, {recursive: true, force: true});
  }
});

test('complete_and_push_use_same_negotiated_view', async () => {
  const directory = mkdtempSync(join(tmpdir(), 'ttm-complete-view-'));
  const service = createService({directory, syncSchemaConfig: config});
  configureSalaryLedger(service.db, {enabled: false});
  await new Promise(resolve => service.server.listen(0, '127.0.0.1', resolve));
  const call = async (path, method = 'GET', data, token, headers = {}) => {
    const response = await fetch(`http://127.0.0.1:${service.server.address().port}${path}`, {
      method,
      headers: {
        'Content-Type': 'application/json',
        'X-TTM-Protocol': '2026-12-06',
        'X-TTM-Platform': 'windows',
        'X-TTM-Client-Now': String(Date.now()),
        'X-TTM-Server-Seen': String(Date.now()),
        ...(token ? {Authorization: `Bearer ${token}`} : {}),
        ...headers,
      },
      body: data ? JSON.stringify(data) : undefined,
    });
    return {status: response.status, body: await response.json(), headers: response.headers};
  };
  try {
    const account = await call('/v1/register', 'POST', {
      phone: '13849549094', realName: '测试用户', password: 'test-password-one',
    });
    redeemCode(service.db, account.body.userId, issueCodes(service.db, {days: 30})[0].code, Date.now());
    const token = account.body.token;
    const pack = {
      format: 'teacher-time-manager-datapack', version: 2, schemaVersion: 49, files: {},
      tables: {
        courses: [course('c1', '语文', {block_fill_color: '#ff0000'})],
      },
    };
    assert.equal((await call('/v1/snapshot', 'PUT', {revision: 0, pack}, token, NEW)).status, 200);
    const bootOld = (await call('/v2/sync/bootstrap', 'POST', {revision: 1}, token, OLD)).body;
    const bootNew = (await call('/v2/sync/bootstrap', 'POST', {revision: 1}, token, NEW)).body;
    const oldCourse = bootOld.records.find(r => r.key === '["c1"]');
    const newCourse = bootNew.records.find(r => r.key === '["c1"]');
    assert.equal('block_fill_color' in (oldCourse.row ?? {}), false);
    assert.equal(newCourse.row.block_fill_color, '#ff0000');
    for (const [id, headers, generation] of [
      ['s-old', OLD, bootOld.generation],
      ['s-new', NEW, bootNew.generation],
    ]) {
      const created = await call('/v2/sync/push', 'POST', {
        generation, operationId: `createlesson${id}0001`,
        records: [{table: 'tutoring_sessions', key: JSON.stringify([id]), baseVersion: 0, row: scheduledLesson(id)}],
      }, token, headers);
      assert.equal(created.status, 200, id);
    }

    const combinations = [
      {name: 'old-complete', headers: OLD, path: '/v2/lessons/complete', body: {
        generation: bootOld.generation, operationId: 'completeold0000001',
        record: {table: 'tutoring_sessions', key: '["s-old"]', baseVersion: 1,
          row: scheduledLesson('s-old', {status: 'completed', actual_start: lessonStamp, actual_end: '2026-12-19T03:00:00.000Z', completion_snapshot: '{}'})},
      }},
      {name: 'old-push', headers: OLD, path: '/v2/sync/push', body: {
        generation: bootOld.generation, operationId: 'pushold0000000001',
        records: [{table: 'courses', key: '["c1"]', baseVersion: oldCourse.version, row: {...oldCourse.row, name: '语文旧'}}],
      }},
      {name: 'new-complete', headers: NEW, path: '/v2/lessons/complete', body: {
        generation: bootNew.generation, operationId: 'completenew0000001',
        record: {table: 'tutoring_sessions', key: '["s-new"]', baseVersion: 1,
          row: scheduledLesson('s-new', {status: 'completed', actual_start: lessonStamp, actual_end: '2026-12-19T03:00:00.000Z', completion_snapshot: '{}'})},
      }},
    ];
    for (const item of combinations) {
      const result = await call(item.path, 'POST', item.body, token, item.headers);
      assert.equal(result.status, 200, `${item.name} ${result.body.message ?? ''}`);
      const rows = result.body.records ?? [];
      if (item.headers === OLD) {
        assert.ok(rows.every(r => !('block_fill_color' in (r.row ?? {}))), item.name);
      }
    }
    const latest = (await call('/v2/sync/bootstrap', 'POST', {}, token, NEW)).body.records
      .find(r => r.key === '["c1"]');
    const newPush = await call('/v2/sync/push', 'POST', {
      generation: bootNew.generation, operationId: 'pushnew0000000001',
      records: [{table: 'courses', key: '["c1"]', baseVersion: latest.version, row: {...latest.row, name: '语文新'}}],
    }, token, NEW);
    assert.equal(newPush.status, 200, newPush.body.message ?? '');
    assert.equal(newPush.body.records[0].row.block_fill_color, '#ff0000');
    const hidden = (await call('/v2/sync/bootstrap', 'POST', {}, token, NEW)).body.records
      .find(r => r.key === '["c1"]');
    assert.equal(hidden.row.block_fill_color, '#ff0000');
  } finally {
    await service.close();
    rmSync(directory, {recursive: true, force: true});
  }
});

test('rate limit responses declare retry-after', async () => {
  const directory = mkdtempSync(join(tmpdir(), 'ttm-retry-after-'));
  let now = 1_700_000_000_000;
  const service = createService({directory, clock: () => now});
  await new Promise(resolve => service.server.listen(0, '127.0.0.1', resolve));
  try {
    const headers = {
      'Content-Type': 'application/json',
      'X-TTM-Protocol': '2026-12-06',
      'X-TTM-Platform': 'windows',
      'X-TTM-Client-Now': String(now),
      'X-TTM-Server-Seen': String(now),
    };
    const register = await fetch(`http://127.0.0.1:${service.server.address().port}/v1/register`, {
      method: 'POST', headers, body: JSON.stringify({
        phone: '13849549095', realName: '测试用户', password: 'test-password-one',
      }),
    });
    const account = await register.json();
    redeemCode(service.db, account.userId, issueCodes(service.db, {days: 30})[0].code, now);
    let last;
    for (let i = 0; i < 301; i++) {
      last = await fetch(`http://127.0.0.1:${service.server.address().port}/v1/membership`, {
        headers: {...headers, Authorization: `Bearer ${account.token}`},
      });
    }
    assert.equal(last.status, 429);
    assert.ok(Number(last.headers.get('retry-after')) >= 1);
  } finally {
    await service.close();
    rmSync(directory, {recursive: true, force: true});
  }
});

test('pull advertises schema columns for ordinary refresh', () => {
  const view = createSyncSchema({config, current: 49}).view(48);
  assert.equal(view.knows('lesson_prep'), false);
});
