import {test} from 'node:test';
import assert from 'node:assert/strict';
import {mkdtempSync, rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createService} from '../src/server.mjs';
import {bootstrapSync, pushSync, completeLesson} from '../src/record-sync.mjs';
import {claimPayrollDevice, switchPayrollDevice} from '../src/payroll-device.mjs';

const stamp = '2026-11-01T00:00:00.000Z';
const deviceA = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const deviceB = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';

function account() {
  const directory = mkdtempSync(join(tmpdir(), 'ttm-payroll-device-'));
  const service = createService({directory});
  service.db.prepare('INSERT INTO users VALUES(?,?,?,?)').run('u', 'u@example.com', 's', 'h');
  const now = Date.parse('2026-12-18T02:00:00.000Z');
  const boot = bootstrapSync(service.db, 'u', {revision: 0});
  let n = 0;
  const version = (table, key) => service.db.prepare('SELECT version FROM sync_records WHERE user_id=? AND table_name=? AND record_key=?').get('u', table, key)?.version ?? 0;
  const push = (row, table, deviceId) => {
    const key = JSON.stringify([row.id]);
    return pushSync(service.db, 'u', {
      generation: boot.generation,
      operationId: `op${String(++n).padStart(16, '0')}`,
      records: [{table, key, baseVersion: version(table, key), row}],
    }, now, undefined, 'pc', 'writer-id', deviceId);
  };
  const stored = table => service.db.prepare('SELECT payload FROM sync_records WHERE user_id=? AND table_name=? AND payload IS NOT NULL').all('u', table).map(row => JSON.parse(row.payload));
  return {service, boot, now, push, stored, close: async () => { await service.close(); rmSync(directory, {recursive: true, force: true}); }};
}

const session = id => ({
  id, class_id: null, scheduled_at: stamp, actual_start: stamp, actual_end: null, status: 'completed', duration_minutes: 60,
  lesson_type: 'regular', notes: '', completion_snapshot: '{}', trial_kind: null, institution_id: null,
  pricing_order_key: `${stamp}|000000|${id}`, occurrence_timezone: 'Asia/Shanghai', occurrence_local_date: '2026-11-01',
  linked_schedule_id: null, occurrence_key: null, created_at: stamp, updated_at: stamp,
});

const ledger = (id, sessionId, amount, period = null) => ({
  id, source_type: 'session', source_id: sessionId, calculation_scope: 'institution', scope_id: 'inst', period_key: period,
  line_id: 'base', entry_kind: 'normal', amount_fen: amount, revision_id: null, status: 'confirmed', reverses_entry_id: null,
  reason: '', calculation_hash: '', output_hash: '', server_revision: null, confirmed_at: stamp, settled_at: null, created_at: stamp,
});

test('client authority stores the lesson without replaying salary, and only the primary device can write amounts', async () => {
  const a = account();
  try {
    const saved = a.push(session('s1'), 'tutoring_sessions', null);
    assert.equal(saved.salary.status, 'pending_primary');
    assert.equal(a.stored('tutoring_sessions').length, 1);
    assert.equal(a.stored('salary_ledger_entries').length, 0);
    const snapshot = JSON.parse(a.service.db.prepare('SELECT payload FROM snapshots WHERE user_id=?').get('u').payload);
    assert.equal(snapshot.tables.tutoring_sessions[0].id, 's1');

    const ignored = a.push(ledger('le-1', 's1', 9000), 'salary_ledger_entries', deviceB);
    assert.equal(ignored.payrollSkipped[0].reason, 'not_primary');
    assert.equal(a.stored('salary_ledger_entries').length, 0);

    assert.equal(claimPayrollDevice(a.service.db, 'u', deviceA, a.now).primary, true);
    assert.equal(claimPayrollDevice(a.service.db, 'u', deviceB, a.now).primary, false);
    const accepted = a.push(ledger('le-1', 's1', 9000), 'salary_ledger_entries', deviceA);
    assert.equal(accepted.records.length, 1);
    assert.equal(a.stored('salary_ledger_entries')[0].amount_fen, 9000);

    const late = a.push(ledger('le-2', 's1', 1), 'salary_ledger_entries', deviceB);
    assert.equal(late.payrollSkipped[0].reason, 'not_primary');
    assert.deepEqual(a.stored('salary_ledger_entries').map(row => row.amount_fen), [9000]);

    const missing = a.push(ledger('le-3', 'missing', 100), 'salary_ledger_entries', deviceA);
    assert.equal(missing.payrollSkipped[0].reason, 'source');
    assert.equal(a.stored('salary_ledger_entries').some(row => row.id === 'le-3'), false);

    const cursor = a.service.db.prepare('SELECT cursor FROM sync_accounts WHERE user_id=?').get('u').cursor;
    switchPayrollDevice(a.service.db, 'u', deviceB, cursor, a.now);
    const afterSwitch = a.push(ledger('le-4', 's1', 50), 'salary_ledger_entries', deviceA);
    assert.equal(afterSwitch.payrollSkipped[0].reason, 'not_primary');
    const moved = a.push(ledger('le-4', 's1', 50), 'salary_ledger_entries', deviceB);
    assert.equal(moved.records[0].row.amount_fen, 50);

    const done = completeLesson(a.service.db, 'u', {
      generation: a.boot.generation,
      operationId: 'lesson-complete-0001',
      record: {table: 'tutoring_sessions', key: JSON.stringify(['s2']), baseVersion: 0, row: session('s2')},
    }, a.now);
    assert.equal(done.salary.status, 'pending_primary');
    assert.equal(a.stored('tutoring_sessions').some(row => row.id === 's2'), true);
    assert.equal(a.stored('salary_ledger_entries').some(row => row.source_id === 's2'), false);
  } finally {
    await a.close();
  }
});

test('a sealed period amount cannot be replaced by a later primary write', async () => {
  const a = account();
  try {
    claimPayrollDevice(a.service.db, 'u', deviceA, a.now);
    a.push(session('s1'), 'tutoring_sessions', deviceA);
    const period = {
      id: 'pr:institution:inst:2026-11:base:settled', calculation_scope: 'institution', scope_id: 'inst', period_type: 'calendar_month',
      period_key: '2026-11', period_start: '2026-11-01', period_end: '2026-12-01', period_timezone: 'Asia/Shanghai', line_id: 'base',
      line_label: '月课酬', settlement: 'lock_on_period_end', amount_fen: 9000, revision_id: null, status: 'settled', snapshot: '{}',
      calculation_hash: '', locked_at: stamp, settled_at: stamp, created_at: stamp, updated_at: stamp,
    };
    a.push(period, 'salary_period_records', deviceA);
    const changed = {...period, amount_fen: 1};
    const rejected = a.push(changed, 'salary_period_records', deviceA);
    assert.equal(rejected.payrollSkipped[0].reason, 'sealed');
    assert.equal(a.stored('salary_period_records')[0].amount_fen, 9000);
    const intoSealed = a.push(ledger('le-sealed', 's1', 100, '2026-11'), 'salary_ledger_entries', deviceA);
    assert.equal(intoSealed.payrollSkipped[0].reason, 'sealed');
  } finally {
    await a.close();
  }
});

test('two devices cannot keep two completed records for the same occurrence', async () => {
  const a = account();
  try {
    const first = {...session('s-a'), occurrence_key: 'sched-1:2026-11-01'};
    const second = {...session('s-b'), occurrence_key: 'sched-1:2026-11-01',
      pricing_order_key: `${stamp}|000000|s-b`};
    assert.equal(a.push(first, 'tutoring_sessions', deviceA).records.length, 1);
    const duplicate = a.push(second, 'tutoring_sessions', deviceB);
    assert.equal(duplicate.conflicts[0].code, 'E_OCCURRENCE_TAKEN');
    assert.deepEqual(a.stored('tutoring_sessions').map(row => row.id), ['s-a']);

    const moved = {...first, scheduled_at: '2026-12-02T01:00:00.000Z', actual_start: '2026-12-02T01:00:00.000Z',
      occurrence_local_date: '2026-12-02'};
    const locked = a.push(moved, 'tutoring_sessions', deviceA);
    assert.equal(locked.conflicts[0].code, 'E_COMPLETED_LOCKED');
    assert.equal(a.stored('tutoring_sessions')[0].scheduled_at, stamp);

    const noted = {...first, notes: '课后备注'};
    assert.equal(a.push(noted, 'tutoring_sessions', deviceA).records[0].row.notes, '课后备注');

    const undone = {...noted, status: 'scheduled', actual_start: null, actual_end: null, completion_snapshot: null};
    assert.equal(a.push(undone, 'tutoring_sessions', deviceA).records[0].row.status, 'scheduled');
    assert.equal(a.push(second, 'tutoring_sessions', deviceB).records[0].row.id, 's-b');
  } finally {
    await a.close();
  }
});

test('switching before the new device has caught up is refused', async () => {
  const a = account();
  try {
    claimPayrollDevice(a.service.db, 'u', deviceA, a.now);
    const saved = a.push(session('s1'), 'tutoring_sessions', deviceA);
    assert.throws(() => switchPayrollDevice(a.service.db, 'u', deviceB, saved.cursor - 1, a.now), error => error.status === 409);
    assert.equal(switchPayrollDevice(a.service.db, 'u', deviceB, saved.cursor, a.now).deviceId, deviceB);
  } finally {
    await a.close();
  }
});
