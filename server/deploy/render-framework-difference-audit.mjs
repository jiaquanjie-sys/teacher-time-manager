import {readFileSync, writeFileSync} from 'node:fs';
const file = new URL('../../docs/agent-work/phase2-difference-audit.json', import.meta.url);
const data = JSON.parse(readFileSync(file, 'utf8'));
const decisions = JSON.parse(readFileSync(new URL('../../docs/agent-work/phase2-migration-decisions.json', import.meta.url), 'utf8'));
const rows = [
  '# 第二阶段：计薪差异定位与处理审查', '',
  '日期：2026-11-07（Asia/Shanghai）。本报告记录差异定位及处理决定；后续用户已授权正式发布，部署与首批账号验证结果见 [上线记录](salary-framework-20-golive.md)。差异定位阶段仅只读核查及脱敏复现。', '',
  '## 结论', '',
  '183 项差异已逐项列入本文。178 条课次位于 2026-11-01 前，现有迁移逻辑保留原金额；4 条是年视图汇总口径差异；唯一生效日后课次差异已由历史备份证实为试听价变更。', '',
  '工具把 STALE 归为“旧代码缺陷”，不能据此认定历史账金额错误。176 条 STALE 的逐条历史计价来源没有全部追溯查实；这里确认的是其生效日前冻结处理，不自动改为当前价格。', '',
  '## 0.23 元差额证据', '',
  '- 账号摘要 user-ce2f6a2c4cdb，课次 e4c33a07-d73f-4ba3-bd1b-1744c5dbe459；2026-11-01，初中试听，40 分钟，无议价、无手工调整、未结算。',
  '- 2026-11-01T09:52:14Z 创建薪资 24.75 元；北京时间为 11 月 1 日 17:52。',
  '- 11 月 1 日与 2 日备份：初中试听价 24.75，高一试听价 28.05；该课入账 24.75。',
  '- 11 月 3 日备份：初中试听价变为 24.975，高一变为 28.305；机构更新时间 2026-11-03T08:42:02Z（北京时间 16:42），原课次入账仍为 24.75。',
  '- 两组价分别等于时薪 × 0.33 与时薪 × 0.333；具体修改意图未从资料中推定。',
  '- 脱敏复现：使用历史试听价时，新引擎计算 24.75，与原账一致；使用当前试听价时，现行旧算法与新引擎均计算 24.98。故不是规则包或引擎计算差异。', '',
  '### 用户已确认的处理（2026-11-07）', '',
  '保留原入账 24.75 元；机构 75f57991-be5d-4d99-a629-f16585da77bf 首次迁移选择“暂时保留旧算法”，不进入本次规则转换。之后单独迁移时按 D26 从绑定当月 1 日生效，并重新副本试算和确认。不恢复旧机构价格，不把原账调为 24.98 元。',
  '该决定已保存于 [迁移决策清单](phase2-migration-decisions.json)，供上线和迁移执行核对；清单本身不会自动修改账号。后续正式发布已完成，该账号的指定机构仍保持旧算法，原账 24.75 元已在发布后复核。其他账号的首批迁移见上线记录。',
  '不能为了清零报告直接改写正式薪资、改动机构现价、篡改生效日或把差异从“应一致”移除。', '',
  '## 其余差异的处理', '',
  '| 分类 | 数量 | 结算状态 | 处理 |',
  '|---|---:|---|---|',
  '| STALE 历史记录与当前配置不同 | 176 | 1 条已结算，175 条未结算；无手工调整 | 均在生效日前，保留原金额并标记 legacy-v0；不重算 |',
  '| STALE_REWARD 历史奖励计价差异 | 2 | 均未结算，无手工调整 | 均在生效日前，同样冻结原金额 |',
  '| L1 年视图超课时显示 | 4 | 非课次账目 | 采用逐月超课时奖励之和；不改课次金额，需确认显示口径 |', '',
  '历史课次保留的是“原记录”，不是把下表的“重算金额”写回。表中汇总差额不代表需要补发或扣回。', '',
  '## 验证', '',
  '- `node server/tool/phase2-price-replay.mjs`：历史价与现价两条路径及差额断言全部通过。',
  '- `flutter --no-version-check test --no-pub test/rule_migration_test.dart`：5/5 通过，覆盖副本迁移、生效日前 legacy-v0 标记、原账保留与已结算记录结转。',
  '- 服务器 SQLite 以 readOnly 打开；当前库核查放在只读事务中，历史备份也只读打开。输出仅内部编号、金额、计价字段，不含姓名、电话或备注。', '',
  '## 逐条处理清单', '',
  '| # | 账号摘要 | 类型 | 课次 / 期间 | 日期 | 原金额 | 重算金额 | 已结算 | 处理 |',
  '|---:|---|---|---|---|---:|---:|---|---|',
];
for (const [index, x] of data.audit.entries()) {
  const key = x.sessionId ?? x.year ?? x.month ?? x.periodKey ?? x.kind;
  const decision = decisions.decisions.find(d => d.accountLabel === x.account && d.institutionId === x.institutionId);
  const disposition = decision?.action === 'keepLegacy' ? '用户已确认：本机构暂留旧算法，保留原金额；后续单独迁移' : x.disposition;
  rows.push(`| ${index + 1} | ${x.account} | ${x.code} | ${key} | ${x.date ?? '—'} | ${x.old ?? '—'} | ${x.new ?? '—'} | ${x.kind === 'session' ? x.settled ? '是' : '否' : '不适用'} | ${disposition} |`);
}
writeFileSync(new URL('../../docs/agent-work/salary-framework-19-difference-review.md', import.meta.url), rows.join('\n') + '\n');
console.log(`已生成 ${data.audit.length} 项逐条审查记录`);
