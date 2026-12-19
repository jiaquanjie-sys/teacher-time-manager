import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mergeStampedFields } from '../src/record-sync.mjs';

test('a newer field wins and an equal time lets the PC beat the phone', () => {
  const phone = mergeStampedFields(null, { name: '甲', start: '1', end: '2' }, null, {
    name: { updatedAt: 10, writerId: 'spoofed' },
    start: { updatedAt: 10 },
    end: { updatedAt: 10 },
  }, 'phone', 'phone-session');
  const merged = mergeStampedFields(phone.row, { name: '乙', start: '9', end: '9' }, JSON.stringify(phone.stamps), {
    name: { updatedAt: 10, writerId: 'also-spoofed' },
    start: { updatedAt: 11 },
    end: { updatedAt: 11 },
  }, 'pc', 'pc-session');
  assert.equal(merged.row.name, '乙');
  assert.equal(merged.row.start, '9');
  assert.equal(merged.row.end, '9');
  assert.equal(merged.stamps.name.writerId, 'pc-session');
});

test('two phones with the same field time are rejected', () => {
  const first = mergeStampedFields(null, { name: '甲' }, null, {
    name: { updatedAt: 10 },
  }, 'phone', 'phone-a');
  assert.throws(() => mergeStampedFields(first.row, { name: '乙' }, JSON.stringify(first.stamps), {
    name: { updatedAt: 10, writerId: 'phone-a' },
  }, 'phone', 'phone-b'), error => error.code === 'E_FIELD_TIE');
});

test('start and end cannot be taken from different writers', () => {
  const stored = mergeStampedFields(null, { start: '1', end: '2' }, null, {
    start: { updatedAt: 10 },
    end: { updatedAt: 10 },
  }, 'phone', 'phone-session');
  assert.throws(() => mergeStampedFields(stored.row, { start: '8' }, JSON.stringify(stored.stamps), {
    start: { updatedAt: 12, writerId: 'phone-session' },
  }, 'pc', 'pc-session'), error => error.code === 'E_FIELD_GROUP');
});

test('a later edit of only one lesson time is rejected', () => {
  const stored = mergeStampedFields(null, {
    scheduled_at: '1', actual_start: '1', actual_end: '2',
  }, null, {
    scheduled_at: { updatedAt: 10 },
    actual_start: { updatedAt: 10 },
    actual_end: { updatedAt: 10 },
  }, 'phone', 'phone-session');
  assert.throws(() => mergeStampedFields(stored.row, { actual_start: '8' }, JSON.stringify(stored.stamps), {
    actual_start: { updatedAt: 12 },
  }, 'pc', 'pc-session'), error => error.code === 'E_FIELD_GROUP');
});

test('equal_value_equal_stamp_is_compatible', () => {
  const first = mergeStampedFields(null, { name: '甲' }, null, {
    name: { updatedAt: 10 },
  }, 'phone', 'phone-a');
  const merged = mergeStampedFields(first.row, { name: '甲' }, JSON.stringify(first.stamps), {
    name: { updatedAt: 10 },
  }, 'phone', 'phone-b');
  assert.equal(merged.row.name, '甲');
  assert.equal(merged.stamps.name.updatedAt, 10);
});

test('schedule_single_end_edit_with_matching_base_is_accepted', () => {
  const stored = mergeStampedFields(null, { start: '1', end: '2' }, null, {
    start: { updatedAt: 10 },
    end: { updatedAt: 10 },
  }, 'pc', 'session-a');
  const merged = mergeStampedFields(stored.row, { start: '1', end: '3' }, JSON.stringify(stored.stamps), {
    end: { updatedAt: 20 },
  }, 'pc', 'session-b', true);
  assert.equal(merged.row.start, '1');
  assert.equal(merged.row.end, '3');
  assert.equal(merged.stamps.start.writerId, 'session-b');
  assert.equal(merged.stamps.end.writerId, 'session-b');
  assert.equal(merged.changes.some(change => change.field === 'start'), false);
});

test('untouched_group_value_mismatch_still_rejected', () => {
  const stored = mergeStampedFields(null, {
    scheduled_at: '1', actual_start: null, actual_end: null, status: 'scheduled',
  }, null, {
    scheduled_at: { updatedAt: 10 },
    status: { updatedAt: 10 },
  }, 'pc', 'session-a');
  assert.throws(() => mergeStampedFields(stored.row, {
    scheduled_at: '9', actual_start: '2', actual_end: '3', status: 'completed',
  }, JSON.stringify(stored.stamps), {
    actual_start: { updatedAt: 20 },
    actual_end: { updatedAt: 20 },
    status: { updatedAt: 20 },
  }, 'pc', 'session-b', true), error => error.code === 'E_FIELD_GROUP');
});
