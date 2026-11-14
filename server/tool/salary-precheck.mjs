import {copyFileSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {basename, join, resolve} from 'node:path';
import {buildReport, localDate, precheckAccount, readCloudSnapshots, readSqliteTables, renderMarkdown, tablesFromPack} from './salary-precheck-lib.mjs';
import {crossCheckLegacyReference} from './salary-precheck-reference.mjs';

// 计薪规则框架 · 旧金额预检（只读）。用法（在 server/ 下）：
//   node tool/salary-precheck.mjs --db <账号库>[=标签] [--db …] [--pack <数据包.json>[=标签]] [--cloud <cloud.sqlite>]
//        --out <报告目录> [--as-of YYYY-MM-DD] [--reference <标签>=<旧代码导出结果.json>]
// 账号库与 cloud.sqlite 先复制到临时目录再以只读方式打开，原文件不会被打开或写入。
const args = process.argv.slice(2);
const take = flag => args.flatMap((a, i) => (a === flag ? [args[i + 1]] : []));
const labelled = value => { const i = value.lastIndexOf('='); return i > 2 ? [value.slice(0, i), value.slice(i + 1)] : [value, null]; };
const out = take('--out')[0];
if (!out) throw new Error('缺少 --out <报告目录>');
const asOfDate = take('--as-of')[0] ?? localDate(Date.now(), 480);
const references = new Map(take('--reference').map(v => { const i = v.indexOf('='); return [v.slice(0, i), v.slice(i + 1)]; }));

const temp = mkdtempSync(join(tmpdir(), 'ttm-precheck-'));
const accounts = [];
try {
  for (const value of take('--db')) {
    const [file, label] = labelled(value);
    const copy = join(temp, `${accounts.length}.db`);
    copyFileSync(resolve(file), copy);
    const source = readSqliteTables(copy);
    const name = label ?? basename(file);
    const result = precheckAccount(source, {asOfDate});
    if (references.has(name)) result.legacyReference = crossCheckLegacyReference(source, JSON.parse(readFileSync(references.get(name), 'utf8')), {asOfDate});
    accounts.push({label: name, source: 'sqlite（副本）', result});
  }
  for (const value of take('--pack')) {
    const [file, label] = labelled(value);
    accounts.push({label: label ?? basename(file), source: '数据包', result: precheckAccount(tablesFromPack(JSON.parse(readFileSync(resolve(file), 'utf8'))), {asOfDate})});
  }
  for (const file of take('--cloud')) {
    const copy = join(temp, 'cloud.sqlite');
    copyFileSync(resolve(file), copy);
    for (const snapshot of readCloudSnapshots(copy)) {
      accounts.push({label: snapshot.label, source: `云端快照（修订 ${snapshot.revision}）`, result: precheckAccount(snapshot, {asOfDate})});
    }
  }
} finally {
  rmSync(temp, {recursive: true, force: true});
}
const report = buildReport(accounts, {asOfDate});
mkdirSync(out, {recursive: true});
writeFileSync(join(out, 'precheck-report.json'), `${JSON.stringify(report, null, 2)}\n`);
writeFileSync(join(out, 'precheck-report.md'), renderMarkdown(report));
const t = report.totals;
console.log(`已检查 ${accounts.length} 个账号；应一致 ${t['应一致']} 条、方案有意改变 ${t['方案有意改变']} 条、旧代码缺陷 ${t['旧代码缺陷']} 条；报告写入 ${out}`);
if (t['应一致'] > 0) process.exitCode = 2;
