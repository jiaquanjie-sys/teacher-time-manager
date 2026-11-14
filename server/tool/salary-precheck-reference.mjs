import {legacyInstitutionOf, legacyModel, legacyOvertime, toFen} from './salary-precheck-legacy.mjs';
import {localDate} from './salary-precheck-lib.mjs';

// 用真实旧代码导出的结果核对预检工具里的旧算法移植。导出方法：在 app_flutter/ 下设置
// TTM_LEGACY_REGRESSION_DB=<账号库副本>、TTM_LEGACY_REGRESSION_OUT=<输出 JSON>，运行
// flutter test test/legacy_salary_regression_test.dart（测试再复制一份副本，原副本不被写入）。
export function crossCheckLegacyReference(source, reference, {offsetMinutes = 480} = {}) {
  const model = legacyModel(source.tables);
  const completed = model.sessions.filter(s => s.status === 'completed' && s.durationMinutes != null && Number.isFinite(s.anchorMs));
  for (const s of completed) s.date = s.localDate ?? localDate(s.anchorMs, offsetMinutes);
  const result = {records: {compared: 0, different: []}, overtime: {compared: 0, different: []}, earnedSalary: {compared: 0, different: []}};

  for (const [sessionId, calculated, adjusted] of reference.salaryRecords ?? []) {
    const record = model.records.get(sessionId);
    result.records.compared++;
    const mine = record ? toFen(record.adjustedAmount ?? record.calculatedAmount) : null;
    const theirs = toFen(adjusted ?? calculated);
    if (mine !== theirs) result.records.different.push({sessionId, database: mine, legacy: theirs});
  }
  const ids = new Set(model.institutions.keys());
  for (const [period, metrics] of Object.entries(reference.dashboard ?? {})) {
    const inPeriod = s => s.date.startsWith(period);
    const sessions = completed.filter(inPeriod);
    const port = legacyOvertime(model, sessions);
    for (const group of metrics.earnedByInstitution ?? []) {
      if (!ids.has(group.institution)) continue;
      result.overtime.compared++;
      const mine = port.get(group.institution) ? toFen(port.get(group.institution).bonus) : 0;
      const theirs = toFen(group.overtime ?? 0);
      if (mine !== theirs) result.overtime.different.push({period, institutionId: group.institution, port: mine, legacy: theirs});
    }
    if (period.length !== 7) continue;
    let recordsFen = 0;
    for (const s of sessions) {
      const r = model.records.get(s.id);
      if (!r) continue;
      const inst = model.institutions.get(legacyInstitutionOf(model, s));
      if (inst?.complex?.usable && s.lessonType === 'regular' && !s.isNoShow && !s.isReward) continue;
      recordsFen += toFen(r.adjustedAmount ?? r.calculatedAmount);
    }
    const overtimeFen = [...port.values()].reduce((sum, o) => sum + toFen(o.bonus), 0);
    result.earnedSalary.compared++;
    const theirs = toFen(metrics.earnedSalary ?? 0);
    if (recordsFen + overtimeFen !== theirs) result.earnedSalary.different.push({period, port: recordsFen + overtimeFen, legacy: theirs});
  }
  return result;
}
