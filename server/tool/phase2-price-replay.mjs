import assert from 'node:assert/strict';
import {precheckAccount} from './salary-precheck-lib.mjs';

// 脱敏复现 2026-11-07 全量预检中的一条历史价格差异；不读写任何用户数据库。
function replay(trialRate) {
  return precheckAccount({schemaVersion: 49, tables: {
    salary_institutions: [{id: 'inst-price-replay', name: '价格变更复现', salary_rule_kind: 'grade_hourly'}],
    salary_institution_grade_rates: [{institution_id: 'inst-price-replay', grade_level: 'junior_high',
      grade_label: '初中', hourly_rate: 75, trial_rate: trialRate, conversion_reward_hours: 1.667}],
    tutoring_classes: [{id: 'student-replay', institution_id: 'inst-price-replay', grade_level: 'junior_high'}],
    tutoring_sessions: [{id: 'lesson-replay', class_id: 'student-replay', status: 'completed',
      lesson_type: 'trial', trial_kind: 'new_sign', duration_minutes: 40,
      scheduled_at: '2026-11-01T09:50:00.000Z', actual_start: '2026-11-01T09:50:00.000Z',
      completion_snapshot: JSON.stringify({gradeLevel: 'junior_high'})}],
    salary_records: [{id: 'salary-replay', session_id: 'lesson-replay', calculated_amount: 24.75,
      adjusted_amount: null, is_settled: 0}],
  }}, {asOfDate: '2026-11-07'});
}
const original = replay(24.75);
assert.equal(original.institutions[0].matched, 1);
assert.equal(original.items.length, 0);
const current = replay(24.975);
assert.equal(current.items.length, 1);
assert.equal(current.items[0].code, 'STALE_EFFECTIVE');
assert.equal(current.items[0].old, '24.75');
assert.equal(current.items[0].new, '24.98');
assert.equal(current.items[0].legacyRecompute, '24.98');
console.log('历史试听价 24.75：新旧一致；当前试听价 24.975：新旧重算均 24.98，已入账差额 0.23。');
