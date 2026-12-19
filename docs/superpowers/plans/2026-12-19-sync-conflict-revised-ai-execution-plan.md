# 云端同步冲突修订方案（热修优先、分阶段实施）与 AI 执行提示词

项目：`D:\teacher-time-manager`｜目标：Flutter Windows 桌面正式联网版及其云端服务｜修订日期：2026-12-19（北京时间）

本文修订 `docs/superpowers/plans/2026-12-19-sync-conflict-comprehensive-optimization-plan.md`（下称“原方案”）。原方案第 1—10 节的调查、证据编号（M01—M18、P01—P09、C01—C64、F01—F17）继续有效，本文只写修订后的判断、阶段划分、实施规格和执行提示词。两者不一致时以本文为准。

## 0. 文档性质与授权

本文是方案与提示词，**不是**修改代码、部署服务端、构建替换程序、操作真实账号、提交、推送、合并或发布的授权。以下动作必须分别取得用户明确授权，并分别报告状态：

| 动作 | 说明 |
|---|---|
| 修改产品代码 | 按阶段授权；阶段 0A、0B、1、2、3、4 互不代授 |
| 部署服务端 | 影响全部用户；须单独授权，并先只读核对线上源码 |
| 正式构建并验证客户端 | 按 `AGENTS.md` 与 `.cursor/rules/compile-test-build.mdc` |
| 对真实账号执行“安全重试” | 会真实上传积压修改；须单独授权，先备份实库 |
| 提交 / 推送 / 合并 / 发布更新包 | 分别授权；发布默认非强制、仅软件内更新包 |

项目约定以根目录 `AGENTS.md` 为准；用户本次明确指示优先。

## 1. 相对原方案的修订要点

| 修订项 | 原方案 | 修订后 |
|---|---|---|
| 主因定性 | E_FIELD_GROUP “可能遇到”，线上定因待查 | **高概率主因**：排课与记课不在同一登录会话即稳定触发；仍以线上冲突 `code` 最终确认 |
| 修复方式 | 新增 `fieldGroupChanges`/`baseGroupVersion` 协议与能力协商（原 7.2） | 先做服务端热修：**同一版本上的整组确认**（第 4.1 节），不改客户端协议；新协议延后到阶段 4 再评估是否需要 |
| 阶段顺序 | 8 个任务，主因修复排在第 3 个 | 阶段 0A 服务端热修（解除当前卡死）→ 0B 客户端热修 → 1 操作身份 → 2 调度与暂停 → 3 事务隔离 → 4 按需项 |
| 遗漏问题 | 无 | 新增 F18（启动 409 误判为基准恢复，可诱导丢弃积压）、F19（已发出操作被追加 `cleanup`）、F20（记课被拒链路）、F21（并发改期与记课的组级合并） |
| 服务端部署 | 未列授权与验收步骤 | 单列授权、线上源码核对、部署后验证与回退 |
| 改动基线 | 仅提示工作区有修改 | **用户已决定：先分组提交现有未提交改动，再开始本方案改动**（第 5.1 节） |
| 并发改期与记课 | 未单列 | **已定方案**（第 4.2 节）：沿用现有 `updated_at` + 版本检查转人工冲突，补回归测试与防御层，不做字段拼接 |
| 积压恢复 | 未给路径 | 第 8 节：备份 → 一次受控重试 → 核对；不改业务数据 |
| 优先级 | F05、F12、F15、F17 与 P0 并列推进 | 降为阶段 1/4；P09 的 327 次请求在暂停机制存在时被高估，仅用于解释历史 429 |

## 2. 主因证据链

### 2.1 触发机制（源码已核实）

1. 客户端 `_fieldStamps()`（`record_sync_store.dart`）只给相对基线**值有变化**的字段盖时间戳，writer 为本机工作区 ID；服务端不信任该 writer，改用当前登录会话的 `sessions.writer_id`。
2. 每次登录 `issue()` 都生成新的会话 writer，会话有效期 24 小时（`server.mjs`）。
3. 新建课次时，`scheduled_at` 有值并盖上会话 A 的戳；`actual_start`、`actual_end` 为空，与空基线相同，不盖戳。
4. 在会话 B 中记课时，`actual_start`、`actual_end` 盖会话 B 的戳。
5. `mergeStampedFields()` 对组 `['scheduled_at','actual_start','actual_end']` 比较合并后各字段已保存的 writer，A 与 B 不同即抛 `E_FIELD_GROUP`（`record-sync.mjs` 第 264—270 行），整批不提交。

结论：**只要排课与记课不在同一登录会话，记课上传就会被拒**。日程的 `['start','end']` 组在只改一端时也有同样问题。

### 2.2 时间线

- 按会话分配 writer 由提交 `9bc8d42`（2026-12-13，0.2.47）引入；`fieldGroups` 规则更早就存在。
- 保留日志中这轮反复冲突最早出现在 2026-12-15 15:42:33。
- 两者相符：12 月 13—14 日排好的课，15 日在新会话中记课即触发。

### 2.3 为什么不会自行收敛

服务端返回的冲突项带有 `code: 'E_FIELD_GROUP'` 和云端行；云端行等于本地基线，客户端 `_merge()` 判定可合并 → `_rebaseKeepingBatch()` 更新基线、重新入队 → 下次原样发送 → 同样被拒。原始 `edited_at` 在重排时丢失、发送时回填当前时间，但时间更新不改变 writer 不同的事实。连续 5 次后 `no_progress` 暂停，与 21:10:19—21:10:31 每 3 秒一次、共 5 次的观测一致。

### 2.4 记课链路（F20）

`/v2/lessons/complete` 遇到同样的组拒绝时抛出 `E_LESSON_CONFLICT`（不带冲突明细）→ `LessonServerCommit` 按消息文本调用 `recoverRejectedOperation()` 解封 → 提示“本次记课没有保存”，但本地课次已是 completed → 该记录进入后台大批次 → 落入 2.3 的循环。12 月 19 日 10:00、14:00 两条“本地 completed、基线 scheduled/rescheduled”的课次很可能由此形成。

### 2.5 仍需确认

- 线上服务端源码是否与仓库 `record-sync.mjs` 一致（`fieldGroups`、writer 规则）。
- 本次被拒批次的实际 `code`。客户端日志当前未记录，阶段 0B 补上后，下一次重试即可取得；也可在授权后只读查询服务端这两条记录的 `field_stamps`。

## 3. 修订后的问题清单

| ID | 优先级 | 阶段 | 问题 | 处理 |
|---|---|---|---|---|
| F01 | P0 | 0A | 字段组按会话 writer 判定，换会话即永久拒绝 | 第 4.1 节“同一版本整组确认” |
| F18 | P0 | 0B | 启动上传路径把所有非记课 409 当作基准变化，提示“请备份后选择恢复方式”；用户选云端副本会清空全部积压 | 按错误码分类，仅 generation/cursor 进入基准恢复 |
| F19 | P0 | 0B | 后台把当前 `pendingCleanup` 追加到 `prepare()` 返回的旧操作上；服务端对整个请求体（含 `cleanup`）计算摘要，同 ID 内容变化导致 409 | 首次发送前把 `cleanup` 固化进 `sync_pending.body`，之后原样发送 |
| F14 | P0 | 0B | 冲突 `code`、冲突条数未入日志，无法线上定因 | 诊断记录 `code` 分布、批次条数、冲突条数（脱敏） |
| F04 | P1 | 0B | 带服务端拒绝码的冲突仍按值三方合并并自动重排 | 带 `E_FIELD_GROUP`/`E_FIELD_TIE` 的冲突不自动重排，暂停并给出专用原因 |
| F21 | P2 | 0B | 客户端 `_merge()` 只按字段比较；“远端改期 + 本机记课”目前依靠双方都改了 `updated_at` 才转人工，缺少不依赖该列的保护 | 第 4.2 节：补回归测试锁定现有行为，加组级判定作防御层 |
| F20 | P1 | 0B/1 | 记课被拒后提示“没有保存”，本地却保持 completed 并进入后台队列 | 0B 修正提示与日志；1 中随操作身份一并收口 |
| F02 | P1 | 1 | complete 与 push 外壳不同、摘要不同 | 持久化操作路由；服务端兼容识别单记录外壳 |
| F03 | P1 | 1 | 发出后的错误被改写成“无法连接”，进而释放已封批操作；`on TimeoutException` 分支实际不可达 | 类型化发送阶段，未知结果保持原操作 |
| F05 | P2 | 1 | 同值同时间也判 `E_FIELD_TIE` | 同值视为兼容 |
| F06 | P1 | 1 | 重排丢失原始 `edited_at` | 保留原编辑时间 |
| F09、F10、F11、F13 | P1 | 2 | 门禁不统一、换代不清暂停、预算按全局、“安全重试”声明已解决 | 见原方案第 6、8 节 |
| F07、F08 | P1 | 3 | 大批次无事务边界、全局暂停阻塞无关修改 | 见原方案第 8.3 节 |
| F12、F15、F16、F17 | P2 | 4 | 限流协调、普通 pull 不刷新声明、空 records 清理、两入口视图不一致 | 按需 |

## 4. 关键设计决策

### 4.1 D1：字段组规则改为“同一版本上的整组确认”（阶段 0A）

**不变的不变量：** 一个时间组的各字段戳仍须来自同一来源，现有测试 `start and end cannot be taken from different writers`、`a later edit of only one lesson time is rejected` 保持通过。

**新增的确认规则：** 在 `mergeStampedFields()` 做组检查之前，对本次请求触及的每个组，若同时满足：

1. 该记录的 `item.baseVersion` 等于服务端当前版本（客户端看到的就是云端最新状态）；
2. 组内每个**未触及**字段，在请求行 `sent` 中存在且值与云端已存值完全相同（按服务端现有 `encode` 比较）；

则视为本次来源在当前版本上**整组确认**：为这些未触及字段写入本次会话的 writer 与 deviceClass，时间取 `max(本组本次最大 updatedAt, 原戳 updatedAt)`。字段值不变，审计 `changes` 不新增条目。任一条件不满足时维持现有判定。

**安全性论证：**

- 并发修改由版本检查兜底：版本不一致且合并结果不同于云端时，第 336 行已产生冲突，确认规则不会触发。
- 只为“值未变”的字段补戳，不改变任何业务值；不接受客户端自报的 writer。
- 现有两条测试传入的是部分行（缺少未触及字段），条件 2 不满足，仍被拒绝。
- `completeLesson` 与 `pushSync` 共用 `acceptRecords`，两入口同时修复。

**对当前积压的效果：** 积压记录在重排时已把基线更新到云端版本，重试时 `baseVersion` 等于云端版本，满足条件，可以提交。服务端热修部署后，旧客户端（当前 0.2.51+67）点一次“安全重试”即可验证，不依赖客户端发版。

**实现要点：** `acceptRecords` 在调用前已计算 `version`（第 309 行），向 `mergeStampedFields` 增加一个可选参数（例如 `confirmedVersion: boolean`），默认 `false`，以保持其他调用方（如迁移提交）行为不变；是否对迁移路径启用由实施者核对后在报告中说明。

### 4.2 D2：并发“远端改期 + 本机记课”的处理（已定方案）

**现状核实（源码）：**

- 改期与记课都经 `agenda_repository.dart` 的课次保存路径（第 1143、1194 行附近），同一条 `UPDATE` 同时写 `scheduled_at/actual_start/actual_end/status/duration_minutes/completion_snapshot` 和 `updated_at = now`。
- `updated_at` 属于同步列（服务端 `syncColumns` 取表全部列）。两台设备各自保存同一课次后，双方的 `updated_at` 都相对基线变化且互不相同，客户端 `_merge()`（`record_sync_store.dart` 第 205—215 行）判为不可合并 → 写入 `sync_conflicts` → 人工处理。
- 服务端在 `baseVersion` 落后时产生版本冲突；第 4.1 节的确认规则只在版本一致时生效，不会放行并发修改。
- 现有人工冲突选择 `choose(keepLocal:)` 采用整行，不存在字段拼接。

结论：该场景在新旧客户端上**都已经转为人工冲突**，阶段 0A 热修不改变这一点。原修订稿中“旧客户端会字段级拼合”的判断不成立，已删除；不需要服务端额外拒绝，也不需要用户在新旧客户端之间取舍。

**方案：**

1. **锁定现有行为（0B，必做）：** 新增回归测试 `concurrent_reschedule_and_completion_needs_resolution`：基线为 scheduled；远端改期（`scheduled_at`、`status=rescheduled`、`updated_at` 变化）；本机记课（`actual_*`、`status=completed`、`updated_at` 变化）；断言进入 `sync_conflicts`，业务表保持本机值，未自动重排。再在服务端测试中断言同一场景在 `baseVersion` 落后时返回冲突，且确认规则未生效。
2. **防御层（0B，低成本）：** 在 `_merge()` 中增加组级判定：同一组（`scheduled_at/actual_start/actual_end`；日程 `start/end`，按表核对字段归属）中，本机与远端都改动了组内字段且结果不同，即判为不可合并。它不依赖 `updated_at`，防止今后某个写入路径不更新 `updated_at` 时退化成字段拼接。配套测试 `group_guard_without_updated_at_change` 与 `disjoint_group_edits_still_merge`（如只改备注与只改时间，仍可自动合并）。
3. **人工处理界面（0B，只调整文案）：** 先核实冲突指引 `sync_conflict_guide.dart` 已并排显示“排课时间、开始时间、结束时间、状态”；两个选项的说明改为：
   - “保留本机记课”：采用本机整行（含已完成状态与实际时间），提交时由服务端按当前版本整组确认；
   - “采用云端改期”：采用云端整行，本机这次记课撤回，提示“请按新时间重新记课”。
   不新增“拼合两边”的选项。
4. **薪资核对点（0B，测试先行，结论以测试为准）：** 新增 `choose_remote_after_completion_reverts_lesson_payroll`，验证选择云端后，本机为这次记课产生的待核算或账本条目随课次状态撤回或重新核算，且不触碰已封账记录。若测试表明现有流程未处理，停下报告，作为单独问题另行确认，不在热修中扩大改动。
5. **旧客户端：** 行为与现在相同（人工冲突），无需额外处理。

### 4.3 D3：409 分类（阶段 0A 服务端加码、0B 客户端消费）

| 服务端情形 | 现状 | 热修后 `code` | 客户端处理 |
|---|---|---|---|
| generation 不一致 | 无 code | `E_GENERATION` | 基准恢复流程（保持现状） |
| cursor 越界 | 无 code | `E_CURSOR` | 基准恢复流程（保持现状） |
| 同 operationId 内容不同 | 无 code | `E_OPERATION_REUSED` | **不得**进入基准恢复；保留原操作，暂停上传，原因 `operation_reused`，记录诊断 |
| 记课冲突 / 待定价 | `E_LESSON_CONFLICT` / `E_LESSON_UNPRICED` | 不变 | 不变 |

服务端只新增 `code`，`message` 一字不改，旧客户端的文本判断继续可用。客户端优先按 `code` 判断；服务端未返回 `code` 时，回退到现有文本判断，但“重复操作内容不一致”一律不按基准恢复处理。

### 4.4 D4：已发出操作不可变（阶段 0B 先收口 `cleanup`）

首次发送某个 operationId 前，若需要附带 `cleanup`，先在同一事务内把它写入 `sync_pending.body`，之后无论 `pendingCleanup` 如何变化都原样发送；新的清理内容等下一个新操作携带。已经存在、且无法确认首发是否携带 `cleanup` 的旧操作：保持原样，若收到 `E_OPERATION_REUSED` 或同文本 409，按 D3 暂停并记录，**不得**换 ID 重发。

### 4.5 D5：积压恢复不改业务数据

不删除队列、不改课次或金额、不手工改 `sync_pause`。热修部署后，经授权对真实账号执行一次受控重试，按第 8 节核对；失败即停止并取证。

### 4.6 D6：原方案 7.2 的新协议延后

阶段 0—3 完成后，若仍有版本检查无法覆盖的组级并发问题，再评估 `fieldGroupChanges`/`baseGroupVersion` 与能力协商；不预先实施。

## 5. 开工前置（所有阶段）

- [ ] 读取 `AGENTS.md` 与 `.cursor/rules/` 下全部适用规则。
- [ ] 只读核对工作区、分支、HEAD、上游、已跟踪修改和未跟踪文件：

```powershell
Set-Location D:\teacher-time-manager
git --no-optional-locks status --porcelain=v2 --branch --untracked-files=all
git branch -vv
git rev-parse HEAD
git log --oneline -5
```

- [ ] **基线决定（用户已定）：先提交现有未提交改动，再开始本方案改动。** 按第 5.1 节分组提交；提交完成并核对后，才能进入阶段 0A。
- [ ] 获得代码修改授权后、动手前，网络可用时 `git fetch origin` 并比较主线与上游；离线时如实说明。
- [ ] 服务端相关阶段：经授权后只读核对线上部署源码与仓库差异，至少比对 `server/src/record-sync.mjs`、`protocol-session.mjs`、`server.mjs`。部署方式以 `server/deploy/` 中最近一次实际使用的发布脚本为准，先只读确认，不自行编写新部署流程。

### 5.1 第一步：分组提交现有未提交改动（阶段 0A 之前）

**目的：** 把其他会话已完成的工作固定为可追溯的提交，使本方案的改动有干净基线，可单独审查与回退。本步骤只提交，不修改任何文件内容，不推送、不合并（推送、合并须另行授权）。

**2026-12-19 21:47 时点的快照（执行时必须重新核对，以实际 `git status` 为准）：** 分支 `codex/fix-payroll-cache-projection`，HEAD `b0c3734`，无上游跟踪；27 个已跟踪文件有修改（+2748/−272），另有 30 余个未跟踪文件。

**建议分组（每组一个提交，按顺序）：**

| 组 | 内容 | 文件（以实际状态为准） |
|---|---|---|
| 1 规则 | 项目执行约定 | `AGENTS.md`、`.cursor/rules/compile-test-build.mdc`、`.cursor/rules/project-delivery-guardrails.mdc` |
| 2 同步暂停 | 无进展预算与持久暂停、薪资跳过处理、相关诊断 | `sync_progress_guard.dart`、`record_sync_store.dart`、`cloud_workspace.dart`、`workspace_diagnostics.dart`、`sync_progress_guard_test.dart`、`record_sync_store_test.dart` |
| 3 薪资与待核算 | 薪资缓存与投影、待核算估算、首页与统计显示 | `app_flutter/lib/domain/salary_framework/*`、`pending_rules_salary.dart`、`institution_salary.dart`、`agenda_day_stats.dart`、`tutoring_dashboard_metrics.dart`、`tutoring_service.dart`、`week_agenda_layout.dart`、`home_page.dart`、`home_quick_add_dialog.dart`、`tutoring_stats_card.dart`、`tutoring_page.dart`、`official_salary_operations.dart`、`server/src/salary-ledger-core.mjs`，以及 `pending_estimate_*`、`home_estimate_retry_test.dart`、`idle_hang_isolation_test.dart`、`custom_hourly_priority_test.dart`、`custom_pricing_grade_options_test.dart`、`new_student_rules_and_task_salary_test.dart`、`salary_pipeline_regression_test.dart`、`server/test/custom-hourly-priority.test.mjs` |
| 4 文档 | 方案与提示词 | `docs/superpowers/plans/2026-12-1*.md`、`docs/superpowers/prompts/*.md`（含本文） |
| 5 部署脚本 | 历史发布脚本与验收工具 | `server/deploy/completion-0.2.4*`、`payroll-0.2.50-*`、`institution-redesign-force-on.sh`、`server/tool/acceptance-force-login-smoke.mjs` |

**提交前检查（任一不通过即停止并报告，不得“先提交再说”）：**

1. 逐文件查看差异，确认归属。`cloud_workspace.dart`、`workspace_diagnostics.dart`、`home_page.dart` 可能同时含两类改动：能按块清晰拆分时用 `git add -p` 拆到对应组；拆不清时整体放入主要归属组，并在提交说明中写明夹带内容，不为拆分而改文件。
2. **凭据扫描：** 第 5 组及所有未跟踪文件检查是否含密码、令牌、私钥、服务器口令、真实账号 ID 或真实学生资料；含有则不提交该文件，列出并询问用户。
3. 不提交构建产物、数据库文件、日志、`build/` 目录内容；不处理行尾（CRLF 警告保持原样，不做全局规范化）。
4. 运行受影响测试，结果写进报告：组 2、3 的 Flutter 测试（至少原方案第 4.1 节集合、`salary_pipeline_regression_test.dart`、`pending_estimate_*` 等新增测试）与服务端测试（原方案第 4.1 节集合加 `custom-hourly-priority.test.mjs`、`salary-ledger` 相关）。测试失败时**不阻止提交**（目的是保存现场），但在提交说明和报告里如实写明失败项；不得为让测试通过而改代码。
5. 只显式 `git add <文件>`，禁止 `git add .`/`-A`；不 `reset --hard`、不 `clean`、不改写历史。

**提交说明：** 每组一句英文或中文概括，与仓库现有风格一致（近期提交为英文单句）；测试失败时在正文写明。

**提交之后：**

1. `git status` 确认工作区只剩用户明确不提交的文件；记录各提交哈希。
2. 网络可用时 `git fetch origin`，比较 `origin/main`（或实际主线）与当前分支；报告领先/落后数。合并进主线须另行授权。
3. 本方案的改动从这些提交之上新开分支 `codex/sync-conflict-hotfix`（若主线已集成上述提交，则从最新主线开）。

## 6. 阶段 0A：服务端热修（解除当前卡死）

**范围：** F01、D3 服务端部分。只改 `server/src/record-sync.mjs` 及其测试；不改客户端协议、不改薪资逻辑、不改限流。

- [ ] 先写失败回归（`server/test/field-merge.test.mjs` 或 `record-sync.test.mjs`）：
  - `relogin_completion_with_matching_base_is_accepted`：会话 A 创建课次（`scheduled_at` 有戳），会话 B 以完整行、匹配 `baseVersion` 提交 `actual_start/actual_end/status` → 接受，三项戳均为会话 B，`scheduled_at` 值不变。
  - `relogin_completion_via_complete_endpoint_is_accepted`：同上走 `completeLesson`。
  - `schedule_single_end_edit_with_matching_base_is_accepted`：日程 `start/end` 只改一端、完整行、版本匹配 → 接受。
  - `stale_base_group_edit_still_conflicts`：`baseVersion` 落后且云端改过 `scheduled_at` → 仍产生冲突，不被确认规则放行。
  - `untouched_group_value_mismatch_still_rejected`：请求行中未触及字段的值与云端不同 → 维持 `E_FIELD_GROUP`。
  - 现有 `start and end cannot be taken from different writers`、`a later edit of only one lesson time is rejected` 不改、继续通过。
  - `duplicate_operation_has_code`：同 ID 不同内容返回 409 且 `code === 'E_OPERATION_REUSED'`，`message` 不变；generation、cursor 分别为 `E_GENERATION`、`E_CURSOR`。
- [ ] 最小实现第 4.1 节规则与第 4.3 节服务端加码。确认 `server.mjs` 错误处理会透传符合 `/^E_[A-Z_]+$/` 的 `code`。
- [ ] 运行原方案第 4.1 节列出的服务端测试集合，全部通过；记录通过数。
- [ ] 用合成账号在本地服务实例上复现 M02/M03，确认修复后接受；复跑 M05—M18，确认其他拒绝分支不变。
- [ ] **部署（单独授权）：** 按第 5 节确认的现有部署方式部署；部署前备份线上服务端代码，记录回退命令；部署后核对线上文件摘要与仓库一致、健康检查正常。
- [ ] 部署后的真实账号恢复见第 8 节（单独授权）。

**通过条件：** 新旧测试全部通过；线上源码与提交一致；合成账号跨会话记课被接受；其他业务拒绝行为不变。

## 7. 阶段 0B：客户端热修

**范围：** F18、F19、F14、F04、F21（D2 已定方案）、F20（提示部分）。涉及 `cloud_client.dart`、`cloud_workspace.dart`、`record_sync_store.dart`、`sync_progress_guard.dart`、`lesson_server_commit.dart`、`workspace_diagnostics.dart` 及对应测试。不改字段戳生成规则，不改服务端。

- [ ] `CloudFailure` 增加可选 `code` 字段，HTTP 错误响应体中的 `code` 原样保留；`cloud_client_test.dart` 增加 `preserves_server_code`。
- [ ] 409 分类（启动上传路径第 785—793 行附近、后台路径第 1550—1567 行附近、启动拉取路径第 745 行附近）：按 D3 处理；新增 `startup_operation_reused_does_not_offer_baseline_recovery` 与 `generation_mismatch_still_offers_baseline_recovery`。
- [ ] `cleanup` 固化：按 D4 实现；新增 `pending_operation_body_is_immutable_after_first_dispatch`（模拟首发后 `pendingCleanup` 变化，重试请求体与首发逐字节一致）。
- [ ] 诊断：`sync.conflict` 事件增加冲突条数与 `code` 分布（如 `E_FIELD_GROUP:2`）、批次条数；不记录记录键、业务值、姓名、金额或令牌。新增 `conflict_diagnostics_include_codes_and_are_redacted`。
- [ ] 带拒绝码的冲突：`accept()` 中冲突项带 `E_FIELD_GROUP` 或 `E_FIELD_TIE` 时不走 `_rebaseKeepingBatch()` 自动重排；保留原操作，暂停原因 `rejected_field_group` / `rejected_field_tie`，界面显示“有修改被云端规则拒绝，本地修改已保留”，不显示“同步冲突反复出现”。新增 `field_group_rejection_is_not_auto_rebased`。
- [ ] 并发改期与记课（第 4.2 节，已定方案）：先加 `concurrent_reschedule_and_completion_needs_resolution` 锁定现有“转人工”行为；再在 `_merge()` 加组级防御判定（`group_guard_without_updated_at_change`、`disjoint_group_edits_still_merge`）；冲突指引只改两个选项的说明文案；加 `choose_remote_after_completion_reverts_lesson_payroll`，若失败则停下报告，不扩大改动。
- [ ] 记课提示：`E_LESSON_CONFLICT` 时提示文案说明“本机已记为完成，云端尚未接受，修改已保留并等待处理”，不再单称“没有保存”；行为上仍按现有逻辑解封，完整收口放到阶段 1。
- [ ] 运行原方案第 4.1 节 Flutter 测试集合及新增测试；`flutter analyze` 无新增问题。
- [ ] 正式构建与验收（按 `compile-test-build.mdc`）：在 `app_flutter` 执行 `tool/build-updatable.ps1`，保持默认云端 `https://api.teacherdesk.top` 与默认入口 `lib/main.dart`；确认实际使用入口（当前为根目录 `启动桌面测试版.vbs` → `app_flutter\build\windows\x64\runner\Release\teacher_time_manager.exe`）；替换前确认目标进程与授权，保护未保存工作；记录进程路径、版本号、构建标识、`data/app.so` 时间与提交。

**通过条件：** 新增测试先红后绿；启动遇到 `E_OPERATION_REUSED` 不出现基准恢复提示；日志可见冲突 `code`；实际入口运行的是新构建。

## 8. 真实账号积压恢复（单独授权）

前提：阶段 0A 已部署并验证；阶段 0B 可选（旧客户端也可完成本节）。

1. 只读记录当前状态：`sync_pause`、`sync_journal` 条数与不同记录数、`sync_pending`、`sync_conflicts`。
2. 按 `.cursor/rules/apply-db-migrations-live.mdc` 确认当前登录账号的实库路径，**复制备份**实库文件（不修改原文件）。
3. 用户在软件中点击一次“安全重试”（或经授权由执行者代为操作），不连续点击。
4. 观察日志：应出现 `sync.ack`，`sync_journal` 降为 0 或仅剩之后的新编辑，`sync_pause.paused=0`。
5. 只读核对 12 月 19 日 10:00、14:00 两条课次本地与云端状态一致；核对薪资是否进入正常核算或明确的“等待主设备”。
6. 若仍被拒：立即停止，不再重试；记录日志中的冲突 `code`（0B 已部署时）或经授权只读查询服务端对应记录的 `version` 与 `field_stamps`，回到第 2.5 节定因。

禁止：删除队列、手工改 `sync_pause`、改课次或金额、选择“使用云端副本”来消除提示。

## 9. 后续阶段概要

每阶段单独授权，均按“失败回归 → 最小修复 → 定向通过 → 集成验证 → 正式构建验收”执行；详细测试名沿用原方案第 12 节对应任务。

| 阶段 | 内容 | 对应原方案 |
|---|---|---|
| 1 操作身份与提交未知 | 持久化 `operationKind/route`；服务端对单记录 complete/push 外壳做兼容摘要；发送阶段类型化，发出后错误不再释放操作；同值同时间兼容；重排保留 `edited_at` | Task 2，Task 3 中 F05/F06 部分，第 7.1 节 |
| 2 统一调度与暂停 | 唯一准入判定；启动路径遵守暂停；pull 后重算 `mayPush`；换代时让旧暂停失效；“检查并重试”不再声明已解决；按原因计数 | Task 4，第 6、8 节 |
| 3 事务分组与薪资隔离 | 记录业务事务组；问题组隔离；非主设备薪资等待不阻塞独立课次 | Task 5，第 8.3 节 |
| 4 按需项 | Retry-After 与账号级请求预算；普通 pull 刷新声明；清理操作契约；两入口视图一致；评估是否仍需新组协议（D6） | Task 6，第 7.2—7.3 节 |
| UI 与诊断 | 随各阶段增量完成，不单独成阶段 | Task 7，第 9 节 |

## 10. 阶段 0 验收矩阵

| 场景（原方案编号） | 期望 |
|---|---|
| 同设备重新登录后记课（C14） | 接受，不再 `E_FIELD_GROUP` |
| 换设备只改时间组一部分（C15） | 版本匹配且完整行时接受；版本落后时按版本冲突处理 |
| 同会话正常记课（C13） | 保持接受 |
| 远端改期 + 本机记课并发（新增） | 新旧客户端都转人工冲突；整行二选一，无字段拼接；选云端后本次记课的薪资随之撤回或重算 |
| 永久分组拒绝反复重试（C19） | 新客户端不自动重排，暂停原因准确 |
| complete 回执丢失后后台 push（C06） | 阶段 0 不修，但启动时不得出现基准恢复提示；阶段 1 修 |
| 同 operationId 内容不同（C45） | 返回 `E_OPERATION_REUSED`；客户端保留原操作，不换 ID |
| generation 错 / cursor 越界（C46） | 仍进入基准恢复，先备份再选择 |
| 薪资、封账、墓碑、关联、锁定机构（C30—C42） | 行为不变 |
| 真实积压（第 8 节） | 一次受控重试后清空，或停止并取得 `code` |

## 11. 部署顺序与回退

1. 先部署服务端 0A：只放宽“版本匹配且值未变”的情形并新增错误码，对旧客户端向后兼容。
2. 用旧客户端完成第 8 节恢复验证。
3. 再交付客户端 0B（构建验收；发布须另行授权，默认非强制、仅软件内更新包）。
4. 回退：服务端保留部署前代码备份，可整体回退；回退后已用新规则提交的记录只是戳的 writer 不同、值不变，不需要数据修复。客户端回退前须确认 `sync_pending` 已清空或旧版能原样读取新的 `body`（D4 只是把 `cleanup` 放进 `body`，旧版会原样发送）。

## 12. 交付报告模板

```text
阶段：0A / 0B / 1 / …
基线：分支、基线提交、最终提交、工作区差异
改动文件：
测试：命令、通过/失败数、新增回归名
服务端部署：是否授权、是否执行、线上文件摘要、健康检查、回退方式
客户端构建：版本号、构建标识、app.so 时间、实际进程路径、启动入口
真实账号：是否授权、备份路径（不含账号ID可写相对说明）、重试结果、journal 前后条数、冲突 code
未完成与风险：
提交/推送/合并/发布：各自状态
```

## 13. AI 执行提示词

以下提示词可直接复制给执行 AI。每次只发与当前授权对应的一段；方括号内为需按实际授权填写的内容。

### 13.0 提示词 0：分组提交现有未提交改动（第一步，不改代码）

```text
你在 D:\teacher-time-manager 工作。先完整阅读根目录 AGENTS.md、.cursor/rules/ 下全部规则，以及
docs/superpowers/plans/2026-12-19-sync-conflict-revised-ai-execution-plan.md（修订方案）第 5.1 节。

授权范围：仅在当前分支上分组提交现有未提交改动。禁止修改任何文件内容；禁止推送、合并、
切换或新建分支（提交完成后的新分支另行授权）；禁止 git add . / -A、reset --hard、clean、改写历史；
禁止构建、重启程序、操作真实数据库。

步骤：
1. 运行 git --no-optional-locks status --porcelain=v2 --branch --untracked-files=all、git branch -vv、
   git log --oneline -5，与修订方案第 5.1 节快照对比，差异先报告。
2. 逐文件查看差异，按第 5.1 节五组归类，输出“文件 → 组”清单；混合文件能按块拆就用 git add -p，
   拆不清就整体归入主要组并在提交说明中注明。
3. 凭据扫描：部署脚本、工具脚本及所有未跟踪文件中如有密码、令牌、私钥、服务器口令、真实账号 ID、
   真实学生资料，该文件不提交，列出后询问用户。不提交 build/、数据库、日志。
4. 运行第 5.1 节列出的 Flutter 与服务端测试，记录通过/失败。失败不阻止提交，但不得改代码修测试，
   失败项写入对应提交正文和报告。
5. 按组顺序显式 git add <文件> 并提交，提交说明风格与近期提交一致。
6. 提交后 git status 确认剩余文件；网络可用时 git fetch origin，报告当前分支与 origin/main 的
   领先/落后数。不合并。

输出中文报告：每组提交哈希与文件数、未提交文件及原因、测试结果、与 origin/main 的差距、下一步建议。
```

### 13.1 提示词 A：只读取证（不改任何东西）

```text
你在 D:\teacher-time-manager 工作。先完整阅读根目录 AGENTS.md、.cursor/rules/ 下全部规则，以及
docs/superpowers/plans/2026-12-19-sync-conflict-revised-ai-execution-plan.md（下称“修订方案”）。

本次只做只读取证，禁止修改任何文件、禁止构建、禁止重启程序、禁止点击“安全重试”、禁止写真实数据库。

任务：
1. 核对 git 工作区、分支、HEAD、未跟踪文件，报告与修订方案第 5 节描述是否一致。
2. 只读打开当前登录账号的实库（路径按 apply-db-migrations-live.mdc 确认，使用只读连接），报告
   sync_pause、sync_journal 条数与不同记录数、sync_pending、sync_conflicts 条数。
3. 对照源码确认修订方案第 2.1—2.4 节的每一条论断，逐条标注“已核实 / 不符（附位置）”。
4. [若用户已授权访问线上服务器] 只读比对线上 server/src/record-sync.mjs、protocol-session.mjs、
   server.mjs 与仓库的差异，并只读查询两条重点课次的 version 与 field_stamps，输出差异类别，
   不输出学生姓名、金额、令牌或完整账号 ID。
5. 给出结论：E_FIELD_GROUP 是否为本次主因（已证实 / 高概率 / 被否定），以及依据。

输出中文报告；不确定的写“未证实”，不要推测成事实。
```

### 13.2 提示词 B：阶段 0A 服务端热修

```text
你在 D:\teacher-time-manager 工作。先完整阅读 AGENTS.md、.cursor/rules/ 全部规则和
docs/superpowers/plans/2026-12-19-sync-conflict-revised-ai-execution-plan.md（修订方案）。

授权范围：[仅修改服务端代码与测试 / 另授权部署服务端 / 另授权真实账号重试]。未列出的动作一律不做。

执行修订方案第 5 节前置检查与第 6 节阶段 0A：
1. 报告 git 状态；确认第 5.1 节的分组提交已完成且工作区无与本任务相关的未提交改动（未完成则停下报告）。
   git fetch origin 并比较后，在已提交基线之上新建或切到 codex/sync-conflict-hotfix。
2. 先写第 6 节列出的失败回归测试并确认失败，再按第 4.1 节“同一版本上的整组确认”和第 4.3 节
   服务端错误码做最小实现。只改 server/src/record-sync.mjs 及测试，message 文本一字不改。
3. 现有两条字段组测试不得修改，必须继续通过。若你认为必须修改，先停下说明理由并等待确认。
4. 运行原方案第 4.1 节服务端测试集合；用合成账号在本地实例复现 M02/M03（修复后应接受）和
   M05—M18（行为应不变）。不得使用真实账号。
5. [若授权部署] 先只读确认 server/deploy/ 中最近实际使用的部署方式与线上源码差异，备份线上代码，
   部署，核对线上文件摘要与提交一致、健康检查正常，写明回退命令。
6. [若授权真实账号重试] 按修订方案第 8 节执行，失败即停止取证，禁止任何数据修补。

遇到需要偏离修订方案、改变协议、扩大范围的情况，先停下说明差异并等待确认。
最后按修订方案第 12 节模板输出中文报告，提交/推送/部署/重试各自如实报告是否执行。
```

### 13.3 提示词 C：阶段 0B 客户端热修

```text
你在 D:\teacher-time-manager 工作。先完整阅读 AGENTS.md、.cursor/rules/ 全部规则和
docs/superpowers/plans/2026-12-19-sync-conflict-revised-ai-execution-plan.md（修订方案）。
产品只改 Flutter（app_flutter/），保持公共框架与 official 边界，不使用 main_public.dart。

授权范围：[修改客户端代码与测试 / 正式构建并验证实际入口 / 提交 / 推送 / 合并]。发布不在本次范围。
并发改期与记课按修订方案第 4.2 节“已定方案”执行，不要改成字段拼接，也不要新增服务端拒绝。

执行修订方案第 5 节前置检查与第 7 节阶段 0B：
1. 报告 git 状态；确认第 5.1 节分组提交与阶段 0A 已在当前基线上（未完成则停下报告）。
   动手前 git fetch origin 并比较，在 codex/sync-conflict-hotfix 上工作。保留他人改动，只显式暂存相关文件。
2. 每一项先写第 7 节列出的失败测试并确认失败，再最小实现：CloudFailure.code、409 按 D3 分类
   （启动拉取、启动上传、后台上传三处）、cleanup 按 D4 固化、冲突诊断记录 code 分布（脱敏）、
   带 E_FIELD_GROUP/E_FIELD_TIE 的冲突不自动重排并给专用暂停原因与文案、_merge 组级合并、
   记课冲突提示文案，以及第 4.2 节的回归测试、组级防御判定和冲突选项文案。
   不要顺手做阶段 1—4 的内容。
3. 运行原方案第 4.1 节 Flutter 测试集合与新增测试，flutter analyze 无新增问题。
4. [若授权构建] 按 compile-test-build.mdc：在 app_flutter 执行 tool/build-updatable.ps1，
   不改云端地址与入口；先确认实际使用入口和进程，替换前确认目标与授权、保护未保存工作；
   启动后记录进程路径、版本号、构建标识、data/app.so 时间与提交。
5. 不修改真实业务数据；不对真实账号点“安全重试”，除非另有授权并按修订方案第 8 节执行。

需要偏离修订方案时先停下确认。最后按第 12 节模板输出中文报告。
```

### 13.4 提示词 D：后续阶段（1—4，每次只做一个阶段）

```text
你在 D:\teacher-time-manager 工作。先完整阅读 AGENTS.md、.cursor/rules/ 全部规则、
docs/superpowers/plans/2026-12-19-sync-conflict-revised-ai-execution-plan.md（修订方案）和
docs/superpowers/plans/2026-12-19-sync-conflict-comprehensive-optimization-plan.md（原方案）。

本次只实施修订方案第 9 节中的【阶段 N：名称】，对应原方案【Task X】。
授权范围：[修改代码 / 服务端部署 / 正式构建验证 / 提交 / 推送 / 合并]。

要求：
1. 先核对阶段 0A、0B 是否已合入当前基线；未合入时停下报告，不要重复实现或绕开。
2. 开工前置同修订方案第 5 节；动手前 git fetch origin 并比较。
3. 使用原方案对应 Task 的测试名作为回归清单，逐项“失败回归 → 最小修复 → 定向通过”；
   不为通过测试而放宽封账、主设备、墓碑、关联完整性、只读与会员校验。
4. 涉及持久化结构变更时，按 apply-db-migrations-live.mdc 同步 migrations 与 assets，
   实库变更须先备份并另行授权。
5. 涉及服务端协议的改动必须向后兼容旧客户端，不得提高最低同步版本或变相强制升级。
6. 完成后按 compile-test-build.mdc 构建并验证实际入口（若已授权），按修订方案第 12 节报告。

范围外的问题只记录，不顺手修。需要偏离方案时先停下确认。
```
