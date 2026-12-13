import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  PROTOCOL,
  SKEW_LIMIT_MS,
  assertClockSkew,
  assertPlatform,
  assertProtocol,
  assertSessionPlatform,
  compareField,
  mergeTimeRange,
  sessionsAfterLogin,
} from '../src/protocol-session.mjs';

const headers = (extra) => ({ 'x-ttm-protocol': PROTOCOL, 'x-ttm-platform': 'windows', ...extra });

test('a client without the protocol generation is told to update', () => {
  assert.throws(() => assertProtocol({}), (error) => error.status === 426 && error.code === 'E_PROTOCOL');
  assert.throws(() => assertProtocol({ 'X-TTM-Protocol': '0.2.46' }), (error) => error.status === 426);
  assert.doesNotThrow(() => assertProtocol(headers()));
});

test('windows and macos are one PC class and phones are not', () => {
  assert.deepEqual(assertPlatform(headers()), { platform: 'windows', deviceClass: 'pc' });
  assert.equal(assertPlatform(headers({ 'x-ttm-platform': 'macos' })).deviceClass, 'pc');
  assert.equal(assertPlatform(headers({ 'x-ttm-platform': 'android' })).deviceClass, 'phone');
  assert.equal(assertPlatform(headers({ 'x-ttm-platform': 'ios' })).deviceClass, 'phone');
  assert.throws(() => assertPlatform(headers({ 'x-ttm-platform': 'pc' })), (error) => error.code === 'E_DEVICE_CLASS');
});

test('a session cannot change the platform it logged in with', () => {
  const session = { platform: 'windows', deviceClass: 'pc' };
  assert.equal(assertSessionPlatform(session, headers()).platform, 'windows');
  assert.throws(() => assertSessionPlatform(session, headers({ 'x-ttm-platform': 'android' })), (error) => error.status === 401);
});

test('a new PC login removes the previous PC session and keeps the phone', () => {
  const phone = { id: 'phone', deviceClass: 'phone' };
  const oldPc = { id: 'old', deviceClass: 'pc' };
  const next = { id: 'new', deviceClass: 'pc' };
  assert.deepEqual(sessionsAfterLogin([phone, oldPc], next).map(item => item.id), ['phone', 'new']);
  assert.deepEqual(sessionsAfterLogin([oldPc], phone).map(item => item.id), ['old', 'phone']);
});

test('clock skew allows exactly five minutes and rejects anything greater', () => {
  const serverNow = 1_700_000_000_000;
  assert.doesNotThrow(() => assertClockSkew(serverNow + SKEW_LIMIT_MS, serverNow));
  assert.doesNotThrow(() => assertClockSkew(serverNow - SKEW_LIMIT_MS, serverNow));
  assert.throws(() => assertClockSkew(serverNow + SKEW_LIMIT_MS + 1, serverNow), (error) => error.code === 'E_CLOCK_SKEW');
  assert.throws(() => assertClockSkew(Number.NaN, serverNow), (error) => error.code === 'E_CLOCK');
});

test('field merge takes the newer stamp and lets PC win an equal stamp', () => {
  const phone = { writerId: 'phone', deviceClass: 'phone', updatedAt: 10, value: 'a' };
  const pc = { writerId: 'pc', deviceClass: 'pc', updatedAt: 10, value: 'b' };
  assert.equal(compareField({ ...phone, updatedAt: 11 }, pc).writerId, 'phone');
  assert.equal(compareField(phone, pc).writerId, 'pc');
  assert.throws(() => compareField(phone, { ...phone, writerId: 'other', value: 'c' }), (error) => error.code === 'E_FIELD_TIE');
  assert.throws(() => compareField(pc, { ...pc, writerId: 'other-pc', value: 'd' }), (error) => error.code === 'E_FIELD_TIE');
});

test('a time range is rejected when start and end come from different writers', () => {
  assert.throws(() => mergeTimeRange(
    { start: { writerId: 'pc', deviceClass: 'pc', updatedAt: 10 }, end: { writerId: 'pc', deviceClass: 'pc', updatedAt: 12 } },
    { start: { writerId: 'phone', deviceClass: 'phone', updatedAt: 11 }, end: { writerId: 'phone', deviceClass: 'phone', updatedAt: 9 } },
  ), (error) => error.code === 'E_FIELD_GROUP');
  const merged = mergeTimeRange(
    { start: { writerId: 'pc', deviceClass: 'pc', updatedAt: 10 }, end: { writerId: 'pc', deviceClass: 'pc', updatedAt: 10 } },
    { start: { writerId: 'phone', deviceClass: 'phone', updatedAt: 9 }, end: { writerId: 'phone', deviceClass: 'phone', updatedAt: 9 } },
  );
  assert.equal(merged.start.writerId, 'pc');
  assert.equal(merged.end.writerId, 'pc');
});
