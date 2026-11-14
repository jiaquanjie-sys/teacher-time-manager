# 任务 07：服务器权威复算与不可变薪资账本 · 工作记录

| 项 | 内容 |
|---|---|
| 日期 | 2026-11-05 |
| 依据 | 方案（第七版）第五节 5.3～5.4、第六节、第九节 9.1/9.4、第十二节全文；决策 D16、D20、D26～D33、D35、D36、D41～D48；任务 01～06 工作记录 |
| 范围 | 规则模式（`calc_mode='rules'`）机构的新计算链路：客户端 `app_flutter/`、服务端 `server/src/record-sync.mjs` 与新模块 |
| 未改动 | 旧算法计算逻辑与金额；实库（第二轮新增迁移 051，实库执行待协调方在软件退出后进行，见第十三节）；`packages/salary_rules/`、`rule-packs/`、`server/src/vendor/`；任务 09 的 `server.mjs`、后台文件、`reviews.mjs`、`rule-catalog-store.mjs`、`rule-signing.mjs`；`docs/agent-work/README.md` 与方案文档；未打包、未发布、未部署 |

---

## 一、结果摘要

1. **一份规格、两端实现的计算核心**：服务端 `server/src/salary-ledger-core.mjs` 与客户端 `app_flutter/lib/domain/salary_framework/salary_ledger_core.dart` 逐项对应，输入都是账号资料各表的行（列名相同），都通过引擎的 JSON 接口计算。共享样例 `server/test/fixtures/salary-ledger/scenarios.json` 的 3 个场景，两端的结果哈希、每节课输出哈希、期间与权益结果**逐字相同**。
2. **服务器权威复算**：推送被接收后，在同一个服务端事务里（保存点隔离）复算该账号，账本、期间记录、延迟权益以「服务器来源」的同步变更写回，所有设备拉取；推送回执带 `salary: {status, revision, resultHash}`。客户端推送到这四张表的行一律不保存，只记诊断。
3. **不可变账本**：未结算且所在期间未锁定的明细，源数据变化后自动「等额冲销 + 重记」；已结算或已锁定的明细不改，只生成待确认调整建议，用户确认后追加冲销与重记（或期间调整），原记录不变。
4. **结算与锁定**：`lock_on_settle` 由用户发起、服务器复算后结算；`lock_on_period_end` 在期末加 `closeDelayDays` 后由服务器锁定（同步时惰性执行，另有可选的定时清扫函数）；锁定后迟到的离线修改只形成调整建议。
5. **客户端**：规则模式课次写入时冻结机构、时区、本地日期并生成全序计价键；本机预览标「待同步确认」，与服务器账本一致后显示「已确认」；规则内容缺失或校验失败时禁止编辑、只显示已确认金额；任何课型可记鸽子课；转化改为结构化记录，按创建时快照计价。
6. **旧算法不变**：实库副本上旧算法的全部输出（393 条薪资记录、合计 36,677.17 元，7 个月的首页看板与本月汇总、课次状态与备注）改动前后**逐字节相同**。

---

## 二、范围解释（需要协调方知悉）

所有机构当前都是 `legacy`（实库也是）。旧算法是任务 08/11/12 迁移对比和回退的基准，因此：

- **任务第 13 项「消除旧代码的隐患」和第 6 项「任何课型都可以是鸽子课」只作用于新链路（规则模式机构）**。旧算法机构仍然：读首页看板时补发奖励、靠备注中文标记判断转化奖励、三套「之前课时」实现、只有正式课可以记鸽子课。新链路中这些隐患都不存在（第六节）。
- 旧代码的写库路径只在「跳过规则模式课次」这一点上改动：没有规则模式机构时，跳过集合为空，执行路径与原来逐字相同（第十二节回归结果）。

---

## 三、架构

```
客户端（本机预览）                                       服务器（权威确认）
──────────────────────                                  ─────────────────────────────
记课 / 改课（AgendaRepository.upsertSession）            POST /v2/sync/push（record-sync.mjs）
  ├─ 规则可用性检查（不可用 → 拒绝编辑）                    ├─ 源数据按原协议接收（冲突、字段级合并不变）
  └─ 冻结机构/时区/本地日期，生成计价键                     ├─ 客户端提交的账本类行：丢弃，记诊断
                                                         ├─ 同一事务的保存点内：
本机资料（SQLite 各表的行）                                │    loadSalaryAccount（sync_records）
  └─ salary_ledger_core.dart ── 引擎 JSON 接口 ──┐        │    computeSalaryState（salary-ledger-core.mjs）── 引擎 JSON 接口
                                                 │        │    planLedger（冲销/重记、建议、期间锁定、权益事件）
     期望派生状态 + resultHash  ◄── 同一规格 ──► │        │    写入服务器来源的同步变更（新游标、新资料修订号）
                                                 │        └─ 回执带 salary.revision / salary.resultHash
  RulesFramework.sessionSalaries()                         POST /v2/sync/pull：到期锁定、待复算惰性执行
    预览 vs 已拉取的账本 → 待同步确认 / 已确认 /              settle / corrections/confirm / status（导出函数，待接线）
    已结算 / 需确认调整 / 规则版本不可用 / 生效日前
```

客户端金额只作预览；服务器写入的账本、期间记录、权益是唯一的确认来源。

---

## 四、计算核心规格（两端相同）

### 4.1 输入

| 键 | 来源表 | 使用的列 |
|---|---|---|
| `preferences` | `user_preferences` | `timezone`（账号时区，缺失或无效用 `Asia/Shanghai`） |
| `institutions` | `salary_institutions` | `id`、`calc_mode`、`calculation_group_id` |
| `students` | `tutoring_classes` | `id`、`institution_id`、`grade_level`、`custom_hourly_rate` |
| `gradeRates` | `salary_institution_grade_rates` | `institution_id`、`grade_level`、`grade_label` |
| `sessions` | `tutoring_sessions` | `id`、`class_id`、`scheduled_at`、`actual_start`、`status`、`duration_minutes`、`lesson_type`、`notes`、`completion_snapshot`、`trial_kind`、`institution_id`、`pricing_order_key`、`occurrence_timezone`、`occurrence_local_date` |
| `revisions` / `events` | `institution_rule_revisions` / `institution_rule_effective_events` | 全部列 |
| `fieldValues` | `custom_field_values` | 只取字段 ID 以修订的包 ID 开头的值 |
| `obligations` | `salary_obligations` | 已有权益（沿用其创建时修订与计价资料） |

规则内容由调用方提供并先校验：客户端取 `user_rule_packages`（自制/导入）或 `officialRuleCache`（官方缓存，任务 10 接入下载与验签）；服务端取 `rule_packages` 中已发布或已下架的版本，或账号同步的 `user_rule_packages`。两端都用引擎 `canonical` 核对内容摘要、包 ID、版本与修订一致，不一致视为不可用。

### 4.2 课次归属、课型与冻结字段

- 所属机构：`tutoring_sessions.institution_id`，为空时取学生当前机构。机构 `calc_mode='rules'` 才进入新链路。
- 课型：`lesson_type='trial'` → 试听；备注为「试听转化奖励｜h」的旧奖励课行 → `conversion_reward`（只用于识别迁移来的旧行，不用于状态判断）；其余为正式课。
- 鸽子课：`completion_snapshot.attendance='no_show'`，**不限课型**。
- 年级：完成时快照 `completion_snapshot.gradeLevel`，没有时取学生当前年级。
- 试听：`{kind: trial_kind 或 new_sign, converted: 快照中是否有结构化 conversion}`。

### 4.3 全序计价键（D30）

- 格式：`<UTC 毫秒精度 ISO>|<逻辑时钟 6 位补零>|<课次 ID>`，例如 `2026-11-03T02:00:00.000Z|000001|<uuid>`。
- UTC 取 `actual_start`（为空取 `scheduled_at`），只接受带 `Z` 或 `±hh:mm` 的 ISO 时间，统一成毫秒精度。
- 逻辑时钟：客户端写入时，同一 UTC 时刻已有键的最大时钟加一（没有则 0）。排序按 UTC → 时钟 → 课次 ID，同一时刻也是严格全序。
- **服务器确认方式**：保存的键与当前时间、课次 ID 一致才沿用其时钟；不一致（例如 0.2.34 改了时间但看不到这几列）时两端都按「时钟 0」推导新键，并按冻结时区重算本地日期。键随计算输入进入每节课的计算哈希，服务器以此确认顺序，不回写源记录（避免与设备上的编辑产生冲突）。

### 4.4 时区与本地日期（第十二节第 11 条）

- 时区：`occurrence_timezone`（首次写入时冻结为账号时区）；本地日期：`occurrence_local_date`。账号以后改时区不改变已冻结课次的时区与日期（测试已覆盖）。
- 本地开始时间（`lesson.startTime`）由 UTC 与冻结时区推导：客户端用 `timezone` 包，服务端用 `Intl`。

### 4.5 生效修订解析（D27）

- 被任何事件 `supersedes_event_id` 引用的事件失效。
- 某机构某阶段在日期 d 的修订 = 生效日不晚于 d 的有效事件中生效日最大的一个；同一阶段同一生效日有两个有效事件 → `E_REVISION_CONFLICT`，不猜测；`kind='stop'` → 不计算（回退用）；没有事件 → 生效日前，课次冻结为旧金额（`frozen`）。
- **期间阶段**：先取课次日期生效的修订 R 及其期间窗口 W；若 W 的起点早于 R 的生效日（修订在期间中途生效），本期间沿用 W 起点时生效的修订（D20、第十二节第 5/7 条「固定期间对齐下一完整边界」）。期间时区取期间生效事件的 `effective_timezone`。

### 4.6 各阶段计算

- **单节课**：按修订分组调用引擎 `sessions`；该组学生的其他已完成正式课（任何机构、任何修订、生效日前）以 `price:false` 参与累计，`priorRegularHours / Here / Group` 由引擎按计价键依次累计。
- **期间**：按（机构、修订、期间键）分组调用 `period`，课次带本次算出的单节明细 `lines`；被期间「替代」的单节明细标记 `replaced`，不入账、不能单独结算（第十二节第 10 条）。
- **延迟权益**：每次从业务事件重放：`trial_converted`（试听课快照中的结构化 `conversion`）与 `lesson_completed`（规则计价的课次）。已有权益的来源事件沿用其创建时的修订与 `pricing_context`（D42），所以学生之后升年级、改时薪不影响 `origin` 计价。兑现金额按引擎给出的 `pricingRevisionId` 与 `pricingContext` 调用 `session` 计算；`unit='money'` 直接按数值入账。
- **结果哈希**：`resultHash = SHA-256(规范 JSON({core:'ttm-salary-ledger@1', sessions, redemptions, periods, obligations, blocked}))`，只含金额、修订、输出哈希等确定内容，不含时间戳。

---

## 五、服务端流程（`server/src/salary-ledger.mjs`、`record-sync.mjs`）

1. `pushSync` 照旧校验与接收源数据；`salary_ledger_entries`、`salary_period_records`、`salary_obligations`、`salary_obligation_events` 的客户端行丢弃（D33），记入 `salary_ledger_diagnostics`。
2. 写入推送变更后，在保存点内 `recomputeSalary`：
   - 账号没有规则模式机构、也没有服务器账本数据时直接跳过（一次索引查询）；
   - 按账号限流（`createCalculationLimiter`，成本 = 1 + 课次数/200）；超限只记 `pending=1`，**源数据照常接收**；
   - 复算失败回滚到保存点、记 `pending` 与诊断，推送本身不失败。
3. `planLedger` 生成写入，`serverCommit` 以 `server-salary-<uuid>` 写成一个变更组（新游标、资料修订号 +1，账本记录的 `server_revision` 即该修订号），变更组带 `salary.resultHash`。
4. `pullSync` 开头惰性执行：有 `pending` 或到了 `next_lock_due`（按账号时区的当天日期）时先复算再返回变更。任何设备在看到或推送某期间之前都要先同步，所以锁定不会被跳过。
5. 服务器自建的表（`installRecordSync` 时创建，不进入资料包）：`salary_ledger_state`（待复算、下次锁定日、最近确认修订与哈希）、`salary_ledger_suggestions`（调整建议）、`salary_ledger_diagnostics`（诊断）。

### 5.1 账本对账规则

| 情况 | 未结算且期间未锁定 | 已结算，或所在期间已锁定 |
|---|---|---|
| 新出现的明细 | 追加 `normal`（或 `deduction`/`adjustment`）记录 | 只生成「补记」建议 |
| 金额、修订或输出哈希变化 | 追加等额 `reversal`（引用原记录）+ 新记录 | 金额变化才生成「替换」建议；原记录不变 |
| 明细不再存在（课次删除、取消、被替代） | 追加 `reversal` | 生成「冲销」建议 |
| 课次因规则不可用、修订冲突被阻止计算 | 不动 | 不动 |

- 「有效记录」= 不是冲销、也没有被冲销的记录；记录 ID 为 `le:<来源类型>:<来源ID>:<lineId>:<序号>`。
- 只自动管理 `session` 与 `obligation` 来源；`period`（锁定时写入）、`adjustment`（确认建议时写入）、`migration`（任务 11）不自动冲销。
- 确认建议（`confirmSalaryCorrection`）：服务器先复算；建议已过时（资料又变）则拒绝；单节/权益明细追加「冲销原记录 + 按正确金额重记」，原因写「确认调整：…」；期间明细追加一条 `adjustment`（差额），锁定记录不变，之后的比较按「锁定金额 + 已确认调整」计算。

### 5.2 结算与锁定

| 结算方式 | 行为 |
|---|---|
| `realtime` | 只有 `preview` 期间记录，随源数据更新；不能结算 |
| `lock_on_settle` | 用户发起 `settleSalary({kind:'period',…})`：服务器复算后写 `settled` 期间记录与 `settled` 账本记录；不接受客户端金额 |
| `lock_on_period_end` | 当天（账号时区）≥ `lockOnOrAfter`（期末 + `closeDelayDays`）时写 `locked` 期间记录与账本记录；拒绝用户手动结算 |
| 单节课 | `settleSalary({kind:'session', sessionId})`：要求账本已与最新复算一致（否则 409 `E_STALE`），把有效记录 `confirmed → settled`；被期间替代的课拒绝（`E_REPLACED`） |

- 只有服务器写入的记录能让客户端显示「已锁定/已结算」。
- **锁定的执行方式选择惰性执行（同步时）+ 可选定时清扫**：惰性执行保证正确性（锁定一定先于任何设备看到或推送该期间），且不需要常驻任务；`runDueSalaryWork(db, now)` 可由协调方挂在定时器上，便于后台账本查看。

---

## 六、客户端流程

| 位置 | 行为（只对规则模式机构） |
|---|---|
| `AgendaRepository.upsertSession` | 写入前：涉及已完成状态时检查该日期的单节课修订是否可用（不可用、校验失败或修订冲突 → `AppException`「规则版本未下载或校验失败，暂不能修改其课次…」）；写入后：冻结机构、时区、本地日期，生成计价键。所有改时间、改状态的写入路径都经过这里（含游离课改时、试听改时、跳过课次） |
| `deleteSessionPermanently` | 删除已完成课次前同样检查 |
| `RulesFramework.preview()` | 本机预览（与服务器同核心），按 `total_changes()` 缓存 |
| `RulesFramework.sessionSalaries()` | 预览 vs 已拉取账本：待同步确认 / 已确认 / 已结算 / 需确认调整 / 已由期间计算替代 / 规则版本不可用（显示已确认金额）/ 生效日前（旧算法） |
| `withRulesRecords`、本月汇总、首页看板、周/月视图、统计报表 | 规则计价课次改用确认或预览金额；旧算法的超课时、全职底薪不再计入规则计价课次；规则期间明细与权益兑现计入已上薪资；规则学生的未上课预估不再用旧价格估算 |
| 本月汇总卡片 | 规则课次显示状态；只有「已确认」的课可点「标记结算」，经 `RulesSettlementClient` 请求服务器 |
| 任何课型的鸽子课 | `recordSession`、`recordOrphanCompleted`、`markTrialCompleted(noShow:)` 对规则模式放开；课表色块弹窗对规则模式机构的试听课也显示「鸽子课」 |
| 试听转化 | 写结构化 `completion_snapshot.conversion = {toClassId, at, localDate, timezone, rewardEnabled?}`；备注只保留「转化→」显示标记，不再写「奖励待」；不生成奖励课行；取消转化时一并去掉结构化记录 |
| 旧算法代码 | `withSalaryConsistency` 的捕获/重算、`syncSessionSalaryRecord`、转化奖励的发放/补发/扩科撤销都跳过规则模式学生与课次，所以首页看板读取不会为规则模式机构写库 |
| `applyRuleRevision` | 生效日期（D16、D20）：本月 1 日 / 今天 / 必须更新的服务器生效月；单节课与权益阶段用该日，期间阶段对齐该日起第一个完整期间边界；同一阶段同一生效日已有事件时以 `supersedes_event_id` 取代 |

---

## 七、兼容性

- **新客户端 + 旧服务器**：旧服务器不声明框架表和新列，任务 06 的捕获机制保证客户端不推送它们；规则链路照常本机预览，状态一直是「待同步确认」；结算请求遇到 404 提示「云端服务器尚未支持规则计薪的结算」（测试已覆盖）。旧算法机构完全不受影响。
- **旧客户端（0.2.34）+ 新服务器**：旧客户端看不到框架表；它修改规则模式课次的时间时，服务器保留它看不到的列，复算时按 4.3 节推导新的计价键与本地日期（测试已覆盖）。
- **服务器来源的变更**：对旧视图裁剪后可能是空变更组，游标照常前进。

---

## 八、需要协调方在 `server.mjs` 接线（本任务未改该文件；协调方已于 2026-11-05 完成，见 13.1）

```js
import { installRecordSync, bootstrapSync, pullSync, pushSync, configureSalaryLedger,
  settleSalaryRecord, confirmSalaryAdjustment, salaryLedgerStatus, runDueSalaryWork } from './record-sync.mjs';

// createService 中 installRecordSync(db) 之后：让拉取时的惰性锁定使用服务的时钟
configureSalaryLedger(db, { clock });
// 可选：每 10 分钟清扫一次到期锁定与待复算（close() 中 clearInterval）
const salarySweep = setInterval(() => runDueSalaryWork(db, clock()), 10 * 60000); salarySweep.unref();

// 路由（放在 '/v2/sync/push' 分支之后）
if (path === '/v2/salary/settle' && req.method === 'POST') { const input = await authenticatedBody(req, 4096); schemas.requireWritable(client); requireMembership(db, id, clock()); return send(200, settleSalaryRecord(db, id, input, clock())); }
if (path === '/v2/salary/corrections/confirm' && req.method === 'POST') { const input = await authenticatedBody(req, 4096); schemas.requireWritable(client); requireMembership(db, id, clock()); return send(200, confirmSalaryAdjustment(db, id, input, clock())); }
if (path === '/v2/salary/status' && req.method === 'GET') return send(200, salaryLedgerStatus(db, id));
```

不接线时：推送后的复算、账本写入与拉取时的惰性锁定已经生效（它们在 `record-sync.mjs` 内）；结算与确认调整的接口返回 404，客户端给出明确提示。

---

## 九、改动文件

| 文件 | 改动 |
|---|---|
| `server/src/salary-ledger-core.mjs`（新） | 计算核心（JS） |
| `server/src/salary-ledger.mjs`（新） | 账号资料读取、规则内容校验、账本对账、期间锁定、权益写入、结算与确认调整 |
| `server/src/record-sync.mjs` | 安装服务器账本表；推送后复算（保存点）；丢弃客户端账本类行；拉取时惰性执行；提取 `writeChange` 供服务器来源变更复用；导出结算、确认调整、状态、清扫函数 |
| `server/tool/salary-ledger-fixtures.mjs`（新） | 生成共享样例 `scenarios.json` |
| `server/test/salary-ledger.test.mjs`（新） | 6 项测试 |
| `server/test/fixtures/salary-ledger/`（新） | `cumulative.ttmrule`、`current-pricing.ttmrule`（测试用规则包）、`scenarios.json` |
| `app_flutter/pubspec.yaml`、`pubspec.lock` | 新增路径依赖 `salary_rules: ../packages/salary_rules`（lock 只多这一项） |
| `app_flutter/lib/domain/salary_framework/salary_ledger_core.dart`（新） | 计算核心（Dart） |
| `app_flutter/lib/domain/salary_framework/rules_framework.dart`（新） | 受管范围、规则内容校验、预览缓存、课次状态、编辑拦截、计价键与冻结字段、生效事件写入、结构化转化 |
| `app_flutter/lib/domain/salary_framework/rules_settlement.dart`（新） | 结算、确认调整、状态请求 |
| `app_flutter/lib/data/repositories/agenda_repository.dart` | `upsertSession` 与 `deleteSessionPermanently` 的规则检查与冻结写入；`listSalaryInstitutions` 读 `calc_mode` |
| `app_flutter/lib/domain/models/tutoring.dart`、`agenda.dart` | `SalaryInstitution.calcMode`；`AgendaBlockMeta.noShowAnyType` |
| `app_flutter/lib/domain/services/session_salary_sync.dart`、`conversion_reward_service.dart` | 旧算法跳过规则模式学生与课次 |
| `app_flutter/lib/domain/services/tutoring_service.dart`、`tutoring_commands.dart` | 规则模式鸽子课、结构化转化、结算路由、本月汇总并入规则金额 |
| `app_flutter/lib/domain/services/tutoring_dashboard_metrics.dart`、`home_dashboard_service.dart`、`stats_report_service.dart`、`week_agenda_aggregator.dart` | 读取路径并入规则金额（没有规则模式机构时不变） |
| `app_flutter/lib/modules/home/ui/home_page.dart`、`week_agenda_panel.dart`、`modules/tutoring/ui/tutoring_page.dart` | 规则模式试听鸽子课入口；本月汇总状态与服务器结算 |
| `app_flutter/test/salary_ledger_core_test.dart`、`rules_pipeline_test.dart`、`legacy_salary_regression_test.dart`（新） | 见第十节 |

---

## 十、验证

```
server> npm test                          → tests 73, pass 73, fail 0（含本任务 6 项；其余为现有及任务 08/09 并行新增）
app_flutter> flutter analyze              → 145 issues（全部为原有 info，与基线相同，本任务新增 0 条）
app_flutter> flutter test                 → +420 ~4: All tests passed!（基线 411/3；新增 9 + 2 项通过，1 项实库回归默认跳过）
app_flutter> flutter build windows --release --dart-define=TTM_CLOUD_URL=https://api.teacherdesk.top
                                          → √ Built build\windows\x64\runner\Release\teacher_time_manager.exe
```

实库副本回归（`TTM_LEGACY_REGRESSION_DB=<副本>`）：用 SQLite 备份接口只读复制实库到临时目录，测试再复制一份运行；改动前生成基线，改动后两次比对：

```
改动前：393 条薪资记录，合计 36,677.17 元；10 月已上 7,113.33 元
legacy-before.json SHA-256 3A260289…C759D165
legacy-after.json  SHA-256 3A260289…C759D165（逐字节相同）
```

覆盖：旧算法持久化与重算（`withSalaryConsistency` 全量执行）、首页看板 2026-06～12 每月与 2026 全年（总额、按机构按年级明细、超课时）、本月汇总、全部薪资记录、全部课次状态/备注/完成快照。原实库文件未被写入。

专项测试：

| 要求 | 测试 |
|---|---|
| 预览与服务器确认的结果哈希一致 | Node 与 Dart 跑同一 `scenarios.json`，3 个场景逐字相同；集成测试中推送回执的 `resultHash` 等于对同一资料的预览哈希，账本每条记录的 `output_hash` 等于预览输出哈希 |
| 同一时刻多节课跨累计门槛 | 累计 19.5 小时后同一时刻两节课：按逻辑时钟依次为 97.50（0.5×90+0.5×105）与 105.00，两节都计入；客户端写入同一时刻的两节课时钟分别为 0、1 |
| 已结算账本不可改写 + 冲销链 | 未结算改时长 → `normal / reversal(引用原记录) / normal`；结算后再改 → 账本不变、生成建议；伪造的客户端账本推送被丢弃并记诊断；确认后追加 `reversal + normal`（原因「确认调整」），原已结算记录不变；数据库触发器拒绝改金额 |
| 锁定后迟到的离线修改 | 北京时间 12-04 零点前不锁定、零点后同步时锁定 11 月；迟到修改后锁定记录逐字不变，产生期间、单节课、补记共 4 条建议；确认后追加期间 `adjustment` 2000 分 |
| 「今天生效」不混用版本 | 11-10「今天」改参数：11-05 的课按旧修订 90，11-12 的课按新修订 120；11 月期间仍用旧修订，新修订期间阶段生效日对齐为 12-01，12 月期间用新修订 |
| 按创建时与兑现时计价 | 转化时高一、旧修订；兑现前学生升高二且新修订提价：`origin` 180 元（旧修订、高一），`current` 260 元（新修订、高二）；服务端两次推送场景另有验证；撤销转化后兑现金额自动冲销、权益追加取消与撤销事件 |
| 任何课型鸽子课 | 规则模式试听鸽子课 15 元（试听价 30 × 50%）、正式课鸽子课 45 元；规则未声明鸽子课时没有薪资（空明细）；旧算法机构的试听课仍拒绝鸽子课 |
| 规则缺失时禁止编辑 | 规则包缺失、内容被篡改（摘要不符）都拒绝记课与改课；生效日前的课不受影响；已确认金额仍显示（状态「规则版本不可用」）；服务器上规则不可用时不冲销已确认记录、不作废期间预览 |
| 新客户端 + 旧服务器 | 没有服务器账本时状态为「待同步确认」；结算请求 404 时给出明确提示 |
| 其他 | 限流时推送回执为 `deferred`、源数据照收，下一次拉取完成复算；旧版客户端改时间后服务器推导新计价键并重新计价（19×90+0.5×105 = 1762.50） |

**运行验证**：第一次构建时用户正在运行测试版（PID 2748，16:00 启动），按要求没有结束进程；构建成功，`data\app.so` 更新为新代码，`teacher_time_manager.exe` 未变。最后一次小改动后于 16:46 重新构建成功，此时测试版已不在运行。为避免与其他任务（例如需要软件关闭才能操作实库的步骤）冲突，**没有自行启动测试版**；请用户通过 `启动桌面测试版.vbs` 打开新版确认。由于所有机构都是 `legacy`，界面与金额应与之前完全相同。

---

## 十一、偏离与实现约定

1. **调整建议存在服务器表里，不新增客户端表**：账本表没有「待确认」状态，客户端也没有建议表。服务器把建议存在 `salary_ledger_suggestions`，通过 `/v2/salary/status` 返回；客户端用「已结算/已锁定金额 vs 本机预览」自行显示「需确认调整」。若希望建议随同步下发，需要新增同步表（需按实库流程迁移），本次没有做。
2. **预览不写入源记录**：方案 9.1 提到 `completion_snapshot.ruleSnapshot` 保存服务器确认版本。为避免两台设备各自写预览造成同一字段冲突（R13），预览只在内存计算并缓存，确认信息以服务器账本为准；客户端也没有在推送中附带预览哈希（服务器对客户端提交的派生行只做诊断）。
3. **计价键由服务器「确认」但不回写**：见 4.3 节；回写会与设备上的编辑产生冲突。
4. **来源删除只支持「取消」**：转化来源消失时，权益取消、未结算的兑现金额自动冲销、已结算的形成建议。规则包声明 `onSourceDeleted: keep` 时也按取消处理；`student_moved`、`rule_upgrade` 事件本次没有生成（学生归类是任务 13、升级是任务 08/11/12）。
5. **按时间到期**：权益到期只在下一次业务事件时推进（没有传 `asOf`），避免客户端与服务器按各自的「今天」得到不同结果。
6. **锁定的范围**：期间有任何已锁定/已结算记录时，该期间内的单节课与权益记录也视为冻结，迟到修改只形成建议。
7. **结算入口**：本月汇总只对「已确认」的规则课次显示「标记结算」；期间明细的结算、确认调整只提供了客户端接口与服务端函数，界面入口留给任务 10/11。
8. **任务文件中的 D55**：方案只到 D48，按第十二节第 5、7 条「固定期间对齐下一完整边界」理解。
9. **测试用规则包放在 `server/test/fixtures/salary-ledger/`**：没有放 `rule-packs/`（任务 08 负责），Dart 测试从仓库根读取同一文件。
10. `rule-framework-schema.test.mjs` 中「新客户端推送账本记录后拉取能看到账本」一项仍通过，原因是服务器复算写入了自己的账本记录；客户端推送的那一行已被丢弃（不再保存），其断言含义与 D33 一致，未修改该测试。

---

## 十二、待确认问题与遗留风险

1. ~~调整建议的跨设备显示~~、~~`onSourceDeleted: keep` 与时间到期~~、~~时区数据版本~~：用户 2026-11-05 答复后已实施，见第十三节（偏离 1、4、5 与原问题 3 不再成立）。
2. **引擎产物与共享样例**：任务 08 重建了 `server/src/vendor/salary-rules.js`；本任务的共享样例在当前产物与当前 Dart 源码上两端一致。以后引擎语义变化导致哈希变化时，在 `server/` 运行 `node tool/salary-ledger-fixtures.mjs` 重新生成，再跑两端测试。
3. **限流初值**：每账号每分钟成本 120，单次复算成本 1 + 课次数/200；`MAX_BODY` 外没有单独的课次数量上限。
4. **部署提醒**：`salary-ledger.mjs`、`salary-ledger-core.mjs` 是新文件，`server/deploy/` 中按文件名列清单的旧脚本不会带上（`Dockerfile` 复制整个 `src/` 会带上）。
5. 未在 `docs/agent-work/README.md` 登记（按本次指令）。

---

## 十三、第二轮（2026-11-05，按用户答复实施）

### 13.1 用户决定

| # | 问题 | 决定 | 落实 |
|---|---|---|---|
| 1 | 调整建议跨设备显示 | 新增同步表 | 迁移 051 的 `salary_adjustment_suggestions`，服务器来源记录 |
| 2 | 冻结本地开始时间 | 新增列 | 迁移 051 的 `tutoring_sessions.occurrence_local_time` |
| 3 | `onSourceDeleted: keep` | 规则声明时保留，不再按取消处理 | 见 13.4 |
| 4 | 按时间到期 | 服务器在定时清扫中按日期处理，不只等下一次业务事件 | 见 13.4 |
| 5 | 任务 08 的发现 | (a) 课次按完成时冻结的年级计价；(b)「奖励禁用」的转化不产生转化事件 | 见 13.5 |

路由接线（第八节）已由协调方在 `server.mjs` 完成（`/v2/salary/settle`、`/v2/salary/corrections/confirm`、`/v2/salary/status`，`configureSalaryLedger({clock})`，每 10 分钟的 `runDueSalaryWork`，关闭时清除）。本轮没有改 `server.mjs`，也不需要新的接线。

### 13.2 迁移 051（`migrations/051_salary_adjustments_local_time.sql`）

- 新表 `salary_adjustment_suggestions(id, source_type, source_id, scope_id, period_key, line_id, entry_id, current_fen, expected_fen, reason, status, server_revision, created_at, updated_at)`：`status` 为 `open / applied / superseded`，可空或带默认值；索引 `(source_type, source_id, status)`。不加不可变触发器（建议状态会推进），客户端推送的行服务器一律丢弃（与账本同为服务器专属表）。
- 新列 `tutoring_sessions.occurrence_local_time TEXT`（可空）：规则模式课次记课时写入冻结时区的本地开始时间（HH:mm）；旧算法机构的课次不写。
- 已登记 `migrations/manifest.json`，同名 SQL 与 manifest 已同步到 `app_flutter/assets/project_root/migrations/`（哈希一致）。
- 同步登记（只新增）：`server/src/sync-schema.json` 增加 `additions["51"] = {tables: [salary_adjustment_suggestions], columns: {tutoring_sessions: [occurrence_local_time]}}` 与 `apps["0.2.36"] = 51`；`tools/generate_cloud_pack_schema.py` 重新生成 `data-pack-tables.json`（`schemaVersion` 51）、`data-pack-schema.sql` 与客户端 `sync_schema_contract.dart`；`DataPackService.importTableOrder` 与 `salaryFrameworkTables` 加入新表；新表与旧业务表没有外键关联，`data-pack-relations.json` 不需要改。捕获机制不变：客户端只为服务器声明的列建同步触发器，旧服务器（只声明到 50）不会收到新表和新列。
- **版本号改为 0.2.36+37（必要）**：服务器按「应用版本 → 最大结构」白名单协商。若沿用 0.2.35，新客户端会被压到结构 50，新表和新列在推送与拉取中都被裁掉；而且实库迁移到 51 之后，仍在运行的 0.2.35 测试版会声明结构 51，只有让 0.2.35 继续对应 50，它才不会收到它不认识的表。服务端测试也要求当前桌面版本能协商到服务端当前结构。只改了版本号（`pubspec.yaml`、`update_version.dart`），没有打包或发布。发布顺序仍是先部署服务器、再发布客户端。
- **实库状态：待执行**。实库当前结构 50；测试版正在运行（PID 2748），按要求没有执行实库脚本，也没有结束进程。用户完全退出软件后，由协调方运行：

  ```powershell
  cd D:\teacher-time-manager
  python tools\apply_051_live.py
  ```

  脚本行为：实库上软件在运行时拒绝执行；要求当前结构为 50（49 时提示先运行 `apply_050_live.py`）；先用 SQLite 备份到同目录 `data.db.before051-<时间>.sqlite`；一个事务内逐句执行 051 并写入 `schema_version` 51；随后打印两张表的 `PRAGMA table_info`、`schema_version`、薪资记录条数与合计、机构计算模式、外键与完整性检查。重复运行只核对。

- 实库副本演练（副本由 SQLite 备份接口只读复制）：
  - `apply_051_live.py --db <050 副本>`：执行、核对通过，薪资记录仍为 393 条、合计 36,677.17 元，三个机构仍为 `legacy`，外键与完整性检查通过；再运行一次只核对；对 049 副本拒绝执行并给出提示。
  - Flutter 升级测试（`TTM_TEST_UPGRADE_DB`）：049 副本（`data.db.before050-20261105-135627.sqlite` 的副本）经 050、051 升到 51，050 副本升到 51，都通过（记录数与合计不变、新表为空、新列存在、外键与完整性检查通过）。

### 13.3 调整建议随同步下发

- 服务器复算时把待确认建议写成 `salary_adjustment_suggestions` 的服务器来源记录（与账本在同一个变更组）：新出现的为 `open`，不再成立的改为 `superseded`，确认后改为 `applied`，`server_revision` 为写入它的资料修订号。原来的服务器私有表 `salary_ledger_suggestions` 不再使用（未部署过，直接去掉）。`/v2/salary/status` 改为读同步记录。
- 客户端 `RulesFramework.openSuggestions()` 读本地表；课次有 `open` 建议时状态显示「需确认调整」，即使本机预览与账本一致（另一台设备的迟到修改也能看到）。结构 50 的设备看不到这张表（测试已覆盖）。

### 13.4 延迟权益：来源删除后保留与按日期到期

- 权益快照 `salary_obligations.snapshot` 改为 `{state: 引擎权益状态, source: 创建它的业务事件}`。来源事件不再存在时：规则声明 `onSourceDeleted: keep` 就用保存的来源事件继续重放，权益照常兑现，追加 `retained` 事件（原因「来源事件已删除，规则声明保留」），已兑现金额不冲销；声明 `cancel` 时仍按原逻辑取消并冲销或形成建议。
- 计算核心新增 `asOf`（账号时区的当天日期），传给引擎推进到期。服务器复算、结算与确认都用当天日期；客户端预览也用本机当天日期（按账号时区），同一天两端结果相同。服务器把最早的权益到期日并入「下次处理日」（`salary_ledger_state.next_lock_due`，原只记期间锁定日），`runDueSalaryWork` 与拉取时的惰性执行都会在到期日处理，不需要等下一节课。

### 13.5 任务 08 的两项发现

- (a) 冻结年级：核对实现，单节课、期间与权益事件的年级一直取 `completion_snapshot.gradeLevel`（没有时才用学生当前年级）。新增测试：学生升到高二后，已完成的课仍按高一价格计；共享场景 4 的 `g1` 同样验证（学生当前高二，按 90 元而不是 100 元）。
- (b) 奖励禁用：用户选择「不发奖励」写结构化 `rewardEnabled: false`，计算核心本来就跳过；本轮在两端核心中再加一道检查：试听课备注含「奖励禁用」（迁移来的旧标记）时同样不产生 `trial_converted` 事件。这只用来挡住奖励，不用于判断其他状态。

### 13.6 改动文件（本轮）

| 文件 | 改动 |
|---|---|
| `migrations/051_salary_adjustments_local_time.sql`（新）、`migrations/manifest.json` 及 assets 下同名文件 | 迁移 051 |
| `tools/apply_051_live.py`（新） | 实库执行与核对脚本 |
| `server/src/sync-schema.json`、`data-pack-tables.json`、`data-pack-schema.sql`（生成）、`app_flutter/lib/domain/services/sync_schema_contract.dart`（生成） | 结构 51 登记 |
| `app_flutter/pubspec.yaml`、`lib/domain/services/update_version.dart` | 0.2.36+37 |
| `app_flutter/lib/domain/services/data_pack_service.dart` | 新表加入导入顺序与框架表清单 |
| `server/src/salary-ledger-core.mjs`、`app_flutter/lib/domain/salary_framework/salary_ledger_core.dart` | 冻结本地开始时间、`asOf`、来源删除后保留、「奖励禁用」检查 |
| `server/src/salary-ledger.mjs`、`server/src/record-sync.mjs` | 建议改为同步记录、到期日并入下次处理日、结算与确认使用当天日期 |
| `app_flutter/lib/domain/salary_framework/rules_framework.dart` | 写入本地开始时间；读取同步建议；预览带当天日期 |
| `server/test/fixtures/salary-ledger/obligations.ttmrule`（新）、`scenarios.json`、`server/tool/salary-ledger-fixtures.mjs` | 共享场景 4；场景 1 增加冻结本地时间 |
| `server/test/salary-ledger.test.mjs`、`app_flutter/test/salary_ledger_core_test.dart`、`rules_pipeline_test.dart`、`salary_framework_schema_test.dart` | 新增与更新测试（`salary_framework_schema_test.dart` 中写死结构 50 的三处改为 51 并补一条建议样例，属于迁移带来的预期变化） |

### 13.7 验证（本轮）

```
server> npm test                → tests 78, pass 71, fail 7
        失败全部在 salary-engine.test.mjs（产物新鲜度 2 项）与 salary-official.test.mjs（5 项）：任务 08 正在给引擎加
        「explain」字段并重建产物（报错「规则包中有不认识的字段 explain」「引擎源码已变化」），与本任务无关。
        排除这两个文件：tests 62, pass 62, fail 0（含 salary-ledger 7 项、salary-routes、sync-schema、rule-framework-schema）
app_flutter> flutter analyze    → 145 issues（全部为原有 info，新增 0）
app_flutter> flutter test       → +421 ~4: All tests passed!
实库副本：旧算法回归逐字节相同（393 条、36,677.17 元）；049→051、050→051 升级测试通过；apply_051_live.py 演练通过
app_flutter> flutter build windows --release
        → 失败：LNK1104 无法打开 build\windows\x64\runner\Release\teacher_time_manager.exe
```

构建失败原因：版本号变为 0.2.36+37 后原生程序的版本信息变了，需要重新链接 `teacher_time_manager.exe`，而它正被运行中的测试版（PID 2748）占用。按要求没有结束进程。Dart 代码已通过分析与全部测试；用户退出测试版后重新执行 `flutter build windows --release --dart-define=TTM_CLOUD_URL=https://api.teacherdesk.top` 即可。**注意顺序**：新构建的 0.2.36 启动时会自动执行迁移 051；若先执行了 `apply_051_live.py`，启动时只是跳过已存在的迁移。

共享场景 4（Node 与 Dart 结果哈希相同）：来源试听删除后规则声明保留，兑现 180 元不变并有 `retained` 事件；10 天未兑现的权益在 `asOf` 当天作废（剩余 2 小时）；备注含「奖励禁用」的转化不产生权益；学生当前高二、课次快照高一，按 90 元计。服务端集成测试：删除来源后兑现记录不冲销；到期日前一分钟定时清扫不处理，到期日零点后清扫作废，下次处理日随之清空。
