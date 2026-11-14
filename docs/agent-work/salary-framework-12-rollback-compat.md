# 任务 12：回退、部分回退与旧算法兼容期 · 工作记录

| 项 | 内容 |
|---|---|
| 日期 | 2026-11-05 ～ 2026-11-06（上一位代理 11-05 晚实施，11-06 00:07 后中断；本次接续审计、补齐、演练与验证） |
| 依据 | 方案（第七版）15.4～15.7；决策 D14、D15、D17、D18、D19、D24、D26、D29、D45、D54、D55、D56、D61；任务 06、07、11、13 工作记录 |
| 范围 | 回退入口与范围（机构/计薪组、整组规则）；15.4 表格逐项回退；D18 两种选择；状态；幂等协议；换设备回退；再次切换；暂时保留旧算法与以后绑定；兼容期（结束日期、提醒、后台列表、到期回退关闭、强制切换、只读）；回退与兼容期报告；D55 |
| 未做 | 未改表结构（不需要）；未对实库写入（只用 SQLite 只读备份得到的临时副本，演练后已删除）；未打包、未发布、未部署；未改安卓；未改 `docs/agent-work/README.md` 与方案文档（按本次指令）；未在实际运行版本中走回退界面（见第十二节） |

---

## 一、结果摘要

1. **审计**：上一位代理已实现绝大部分内容；本次发现 3 处不完整并补齐：后台「仍使用旧算法的账号」只列有迁移状态的机构编号（未迁移账号只显示「尚未运行迁移助手」，隐藏种子机构会误列）；回退向导不能直接按计薪组勾选；端到端演练的切换没有像迁移助手那样把「旧代码已结算、金额相同」的课在新账本上沿用结算，也没有核对部分回退报告列出的保留项。
2. **实库副本端到端演练通过**（第十节）：切换 → 规则模式记课 → 结算一节 → 回退（改回旧算法）→ 回退期间按旧算法记课 → 再次切换 → 再结算 → 第二台电脑用服务器快照回退（保持原账 = 部分回退）→ 时钟拨到兼容期结束后强制切换。完全回退后生效日起 14 节 ¥1,660.00 与旧算法对照库逐节相同；部分回退时保留项以外 15 节 ¥1,755.00 与对照库相同，报告列出 2 个保留项；重复提交不重复记账；强制切换生效日 2027-02-01。
3. **验证**：服务端 `npm test` 99/99；`flutter analyze` 145（与基线相同）；`flutter test --timeout 120s` 506 通过 / 8 跳过；Windows Release 构建成功。

---

## 二、审计清单（任务项与方案条目 → 实现）

状态：✅ 已完成；🔧 本次补齐（原为部分完成）。

### 任务文件 1～8

| 项 | 状态 | 实现位置 |
|---|---|---|
| 1 回退入口（设置中，兼容期内可用；选一个或多个机构/计薪组；共享计薪组整组回退） | ✅ / 🔧 计薪组勾选 | `cloud_gate.dart`（设置「回退到旧算法」卡片、`openRollback`）；`rule_rollback_wizard.dart`（选择页，本次加计薪组行）；`RollbackScope.closeOver`（`rule_rollback.dart`） |
| 2 回退内容（15.4 表格逐项） | ✅ | 见下表 |
| 3 状态 `not_migrated / active / rolled_back / partial_rollback`，部分回退不称完全回退 | ✅ | `RuleRollbackService.finalize`；服务器 `planRollbackLedger` 强制校验；`institutionMigrationLabels`；向导与报告文案 |
| 4 幂等与同步（操作 ID、服务器先原子确认、客户端事务性应用；换设备用服务器快照） | ✅ | `rule-migration.mjs`（`begin/commit` kind=`rollback`、摘要重放）；`RuleRollbackService.fetchSnapshots`；`resumeMigrationCommit` 断线续传 |
| 5 再次切换（沿用原 D26 路径与原生效日；回退期间的旧算法课重算） | ✅ | `RuleMigrationService.analyze`（`previousStatus`、原 `effective_path/effective_from`）、`_supersedeStops`、`_restoreGroupRules`；服务器 `planReswitchLedger` |
| 6 暂时保留旧算法：标注「旧规则 · 待制作规则包」；以后绑定只走该机构、生效日为绑定当月 1 日 | ✅ | `institutionMigrationLabels` + `institution_salary_panel.dart`；`analyze` 的 `deferred_binding` 路径（kind=`rebind`）；`bindUserPackage` |
| 7 兼容期（后台结束日期、上线后 3 个月建议、提前 30 天提醒、后台列表；到期回退关闭、强制切换当月 1 日、无可用包只读） | ✅ / 🔧 后台列表 | `compatibilityState`、`frameworkLaunch`、`legacyAccounts`（本次改为逐机构列出）；`admin-app.js` 迁移报告页；`cloud_gate.dart` 提醒横幅；`assertLegacyRecordingOpen`；`analyze(forcedFrom)` |
| 8 回退与兼容期操作上传报告 | ✅ | `RuleRollbackService.buildReport`（`rolled_back` / `partial_rollback` 完整报告）；强制切换报告 `choice: forced_switch`；失败入本机队列重试 |

### 方案 15.4 表格

| 对象 | 状态 | 实现 |
|---|---|---|
| 生效月 1 日起所有课次用旧代码重算，与 `rule_migration_backup` 核对，不一致列入报告 | ✅ | `applyToCopy` 第 6、7 步：`syncSessionSalaryRecord` 重算；`RollbackCheck`（备份金额 vs 重算金额，区分「切换后改过」与「未改却不同」）；`_originals` 另把迁移备份与服务器快照互相核对 |
| 学生归类改动的课次所属机构按备份逐课恢复；切换后的归类追加反向事件 | ✅ | 第 1 步按 `student_institution_events` 倒序、同一 `operation_id` 一起追加 `kind='reverse'`（任务 13 第 4.5 节用法）；第 2 步按快照逐课恢复 `institution_id`；已结算/已锁定的课不改，列入 D18 |
| 未结算期间预览标记失效 | ✅ | 服务器复算：机构回到旧算法后不再输出期间预览，原 `preview` 记录写为 `void`（`planLedger`）；未结算单节/权益金额自动冲销，原因「回退到旧算法」 |
| 已结算/已锁定账本：改回 → 等额冲销 + 旧算法调整；保留 → 部分回退 | ✅ | 服务器 `planRollbackLedger`（与迁移记录同一变更组）；客户端 `frozenItems` 与服务器 `frozenRollbackItems` 规则相同 |
| 规则修订与生效事件：追加回退停用事件，历史保留 | ✅ | `_appendStops`（机构与计薪组，`kind='stop'` 逐个取代有效事件） |
| `legacy-v0` 与计价快照：未被账本引用的标记失效，被引用的保留 | ✅ | 生效日前的 `legacy-v0` 标记加 `invalidatedBy`；生效日起课次的计价快照都被账本（含冲销链）引用，保留 |
| 自定义字段值、自制规则包保留但不参与计算 | ✅ | 不删除；机构回到旧算法后不再进入规则计算；向导与报告列出数量 |
| 切换后新建、只绑定规则包的机构继续按规则包计算，回退前列出 | ✅ | `RollbackScope.rulesOnly`；向导选择页列出；在共享计薪组中时阻止该组回退并说明原因 |
| 切换后已结算的课、已锁定期间金额按 D18 列出新旧差额 | ✅ | 向导「已结算金额」页逐项显示新框架金额、旧算法金额、差额与选择 |
| 每个机构/计薪组独立状态；共享计薪组整组回退 | ✅ | `finalize` 写机构、计薪组与账号三级状态 |
| 回退后再次切换沿用原路径与原生效日，回退期间的旧算法课重算 | ✅ | 演练 `rollbackPeriodLessonPriced: true` |

### 15.5～15.7

| 条目 | 状态 | 实现 |
|---|---|---|
| 15.5 多台电脑：账号保存操作状态；另一台按操作 ID 拉取；并发只接受第一个 | ✅ | 任务 11 协议沿用；回退同样 compare-and-set（`E_MIGRATION_BUSY/STALE`） |
| 15.6 兼容期结束日期由后台设定、提前 30 天提醒、后台列出仍用旧算法的账号与机构 | ✅ / 🔧 | 见任务项 7 |
| 15.6 到期后回退入口关闭；未切换/回退/部分回退的机构必须绑定，从强制切换当月 1 日；无可用包只能查看 | ✅ | 服务器 `begin/commit` 拒绝 `rollback`（`E_COMPAT_ENDED`）；`forced_switch` 仅在到期后允许；客户端迁移助手 `forcedFrom`、不允许「保留旧算法」；`assertLegacyRecordingOpen` 阻止新增/修改/删除已完成课 |
| 15.7 暂时保留：标注、以后单独绑定（绑定当月 1 日） | ✅ | 见任务项 6 |

---

## 三、回退流程（逐屏文字说明）

入口：设置 → 云端账号区「计薪规则框架迁移助手」卡片下方的「回退到旧算法」（有由迁移切换的机构、服务器声明支持回退、兼容期未结束时可用；兼容期结束后显示「旧算法兼容期已于 X 结束，回退入口已关闭」且按钮不可用）。全屏对话框，左侧步骤列表，右上角「取消（真实资料不变）」（会放弃服务器上的准备中操作）。

1. **选择机构**：说明回退会做什么。先列出计薪组（「计薪组『X』」，副标题「整组回退：成员 A、B」，勾选即选中全部可回退成员），再逐个机构勾选（副标题「规则包框架（2026-11-01 起）」或「部分回退：把保留项也改回旧算法」；属于计薪组的注明「整组回退」，被同组带入的注明「因同组机构回退而一并回退」且不能单独取消）。下方列出「切换后新建、只绑定规则包的机构，回退后继续按规则包计算」。计薪组里有这类机构时显示原因并禁止继续。会员只读时提示不能回退。按钮「下一步：备份并在副本上回退」。
2. **备份与快照**：逐行显示：本机完整数据库已备份（目录）→ 服务器已登记回退操作（操作 ID）→ 已取回并解密 N 份迁移前快照（服务器保存，换电脑也能回退）→ 已复制独立副本 → 已在副本上恢复课次机构、追加反向记录与停用事件，并用旧代码重算生效日起 N 节课。出错显示原因与「重试」。
3. **已结算金额（D18）**：没有这类金额时跳过。逐项卡片「课次 日期（机构）：新框架 ¥X → 旧算法 ¥Y，差额 ¥Z」（权益兑现显示「旧算法另记为奖励课」，期间显示期间键），每项单选「改回旧算法 / 保持原账不变」，另有「全部改回旧算法」「全部保持原账」。
4. **旧算法重算核对**：「生效日起 N 节课用旧代码重新计算，合计 ¥X；其中切换后新记的课 M 节」；与迁移备份全部一致或列出不一致的课（备份 → 重算，原因）；恢复课次机构、反向记录、停用事件、`legacy-v0` 失效、补回旧备注转化标记的数量；保留但不再参与计算的自定义字段值、自制规则包、延迟权益数量；警告（例如切换后新增、没有旧价格的年级）。
5. **确认**：部分回退时醒目显示「这是部分回退，不是完全回退」并列出每个保留项；显示将上传的回退报告摘要原文与可选说明；按钮「确认部分回退」或「确认回退到旧算法」。
6. **完成**：完全回退：「已回退到旧算法：N 个机构从生效日起按旧代码计算；K 项已结算金额已追加等额冲销与旧算法调整记录（原账不变）；以后可以随时重新运行迁移助手再次切换（沿用原生效日）」；部分回退：「已部分回退……K 项按你的选择保持新框架原账不变（列在报告中）。这不是完全回退」；附报告上传结果。

机构列表标注（`institution_salary_panel.dart`）：「旧规则 · 待制作规则包」「已回退到旧算法」「部分回退（保留项仍按新框架已结算金额）」；兼容期结束后旧算法机构另加「兼容期已结束：须绑定规则包，暂停记课」。兼容期提醒横幅在工作台顶部（结束前 30 天起，只对仍有可见旧算法机构的账号显示，含剩余天数）。

---

## 四、D18 两种选择

| 选择 | 服务器写入（与回退的源数据在同一变更组） | 客户端 | 状态 |
|---|---|---|---|
| 改回旧算法 | 对该项每条有效账本记录追加等额 `reversal`（原因「回退到旧算法」）；课次与期间另追加 `source_type='migration'`、`line_id='legacy_rollback'`、`entry_kind='adjustment'` 的旧算法调整（金额 = 旧算法金额）；权益兑现只冲销（旧算法另记为奖励课） | 旧薪资记录标为已结算 | 无保留项的机构为 `rolled_back` |
| 保持原账不变 | 不写；服务器复算时对该项不冲销、不形成调整建议（`keptRollbackSessions`） | 旧薪资记录标为已结算；界面按保留的原账金额显示该课（`keptSessionAmounts`） | 该机构（以及保留了组级金额的计薪组成员）为 `partial_rollback`，保留项写入状态 `details.kept` |

- 服务器校验：选择必须与服务器账本中的已结算/已锁定项一一对应（否则 409 `E_ROLLBACK_STALE`）；课次的旧算法金额必须等于同一次提交的旧薪资记录（`E_ROLLBACK_AMOUNT`）；有保留项却标完全回退、或无保留项却标部分回退一律拒绝（`E_ROLLBACK_STATE`）。
- 权益历史（第十七节）：回退机构的权益原样保留、不取消，「已兑现」不撤销；保留的兑现追加 `retained` 回退事件，改回或被冲销的兑现追加 `reversed` 回退事件。
- 再次切换时：回退时追加的旧算法调整由服务器追加冲销（原因「再次切换到新框架」）；部分回退的保留项转记为 `keptFromRollback`，之后即使生效日更晚（强制切换）也不形成调整建议。

---

## 五、协议（与任务 11 相同的一套）

| 步骤 | 说明 |
|---|---|
| `GET /v2/rule-migration/status` | 新增 `rollback: true`（D55 判定依据）、`switches`（已确认的切换操作）、`compatibility {endsOn, remindFrom, today, reminding, ended, forcedEffectiveFrom}` |
| `POST /begin` kind=`rollback` | 账号必须已切换；兼容期已结束 → 409 `E_COMPAT_ENDED`；其余同任务 11（同一幂等键返回同一操作、一账号一个准备中操作、状态版本 compare-and-set）。操作表一次性重建以接受 `rollback / rebind / forced_switch` 并保留旧行 |
| `POST /commit` 带 `rollback {institutions, groups, decisions}` | 一个服务端事务：操作准备中 → 状态版本未变 → 兼容期未结束 → 记录只能是迁移表加 `salary_records` → 账号状态行属于本操作且 `operation_kind='rollback'` → 校验每个机构原为 `active/partial_rollback`、提交后不再是规则模式、状态与 D18 选择一致 → 接收记录 → 追加冲销与旧算法调整 → 复算（未结算金额冲销、预览作废）→ 保存回执（含 `rollback` 摘要）。同一内容重试返回同一回执（`replayed: true`），内容不同 409 |
| 客户端 | 提交前强制同步；把提交内容存 `pending-commit.json`；回执用 `RecordSyncStore.accept` 一个本地事务应用；工作台下次启动按同一操作续传 |

---

## 六、换设备回退

每次切换把加密的迁移前快照上传（任务 11），快照密钥按操作写入账号迁移状态 `details.snapshotKeys`（兼容旧的 `details.snapshot`），随同步到本账号其他电脑。回退时按各机构切换时的操作 ID 下载快照并解密（`fetchSnapshots`），以快照为准恢复机构配置与课次机构，同时与同步下来的 `rule_migration_backup` 互相核对。演练中第二台电脑是另一份全新的实库副本，资料全部取自服务器，回退成功（`snapshots: 1`、核对不一致 0）。

---

## 七、再次切换

- `analyze` 识别 `rolled_back / partial_rollback` 的机构，沿用状态中保存的原 `effective_path` 与 `effective_from`（首次迁移仍为 2026-11-01，主动延后或强制切换保持各自月份）；兼容期结束后的强制切换例外，按 D24 从强制切换当月 1 日。
- 新修订逐个取代回退时追加的、不早于新生效日的停用事件；回退中整组停用的计薪组规则恢复为停用前的修订。
- 回退期间按旧算法记的课落在生效范围内，随切换重新按规则计算（演练 `rollbackPeriodLessonPriced: true`）；旧代码已结算且金额相同的课在新账本上沿用结算（迁移助手 `settledCarry`）。
- 回退后选择「暂不再次切换」时保持回退状态与原生效路径。

---

## 八、暂时保留与以后绑定（D17、D26）

- 迁移助手选择「暂时保留旧算法」的机构状态为 `legacy_retained`，机构列表标注「旧规则 · 待制作规则包」。
- 以后重新运行迁移助手：这类机构路径为 `deferred_binding`、生效日为运行当月 1 日、操作类型 `rebind`；可以绑定官方包或「我的规则包」中的自制/导入包（`bindUserPackage`，参数按包默认值）。只有这一个机构进入副本转换与对比。单元测试覆盖 12 月绑定自制包 → 生效日 2026-12-01、修订来源 `user`。

---

## 九、兼容期

- **结束日期**：后台「迁移报告」页设定（任务 11 已有），结束日当天仍在兼容期内，次日起结束，按账号时区判断。页面显示框架上线日（第一次确认切换的日期）与「上线后 3 个月」建议值，并提供「按上线后 3 个月填入」按钮；未设定时软件不提醒、不强制（方案「由后台设定」）。
- **提醒**：结束前 30 天起工作台顶部横幅。
- **后台列表**（本次补齐）：逐个账号列出仍按旧算法计算的机构（名称、编号、状态：尚未迁移 / 旧规则 · 待制作规则包 / 已回退 / 部分回退）；隐藏且没有迁移状态的种子机构（D25）不列；全部切换的账号不列。
- **到期后**：服务器拒绝回退、允许 `forced_switch`；客户端迁移助手自动打开，所有旧算法机构走 `forced` 路径（强制切换当月 1 日，不追溯到 2026-11-01），不能选择保留旧算法；没有可用规则包的机构只能查看——已完成课次不能新增、修改、删除（`assertLegacyRecordingOpen`，在 `AgendaRepository` 的保存与删除入口）。

---

## 十、报告

- 回退：一律上传完整报告；`result` 为 `rolled_back` 或 `partial_rollback`（出错为 `error`）。摘要：选择、各机构生效日与路径与状态、计薪组、课次数、旧算法合计、与备份不一致条数、切换后新记课数、已结算项数、改回数、保留数、只按规则包计算的机构。明细：不一致的课、全部 D18 项、保留项、恢复/反向/停用/失效/补回标记数、保留的资料数、警告、用户说明。只含内部 ID。
- 强制切换：迁移报告 `choice: forced_switch`（一致时为成功摘要）。
- 上传失败入本机队列，联网自动补传（任务 11 机制）。

---

## 十一、D55 与开发测试路径

- 服务器没有声明规则框架同步结构、没有迁移接口（404）、或 `status` 不含 `rollback: true` 时：回退入口不出现、兼容期提醒与只读限制不生效（`legacyCompatibilityEnded` 只在读到服务器状态后设置），旧服务器上行为不变。
- 开发与测试：`server/tool/rule-migration-e2e-server.mjs`（临时数据目录 + 临时 Ed25519 测试签名密钥；本任务加了 `control.json` 拨动服务器时钟与设定兼容期结束日期、测试账号重新登录信息）+ `app_flutter/test/rule_rollback_e2e_test.dart`（`TTM_MIGRATION_E2E_CONFIG`、`TTM_MIGRATION_E2E_DB`，默认跳过）。

---

## 十二、实库副本端到端演练（2026-11-06）

方法：用 SQLite 只读备份接口复制实库（结构 52，薪资记录 396 条、¥36,957.17，三家机构均为 `legacy`）到临时目录；后台进程启动演练服务器（PID 记录在案，用 stop 文件停止，进程自行退出并删除临时目录）；`flutter test --timeout 120s test/rule_rollback_e2e_test.dart` 运行 19 秒通过。另一份同样的副本作为「对照库」，只按旧算法记同样的课。结束后副本、日志、上一位代理留下的演练结果文件全部删除。

| 步骤 | 结果 |
|---|---|
| 1 切换（设备 A） | 三家机构 2026-11-01 起；生效日起 8 节课 旧 ¥860.00 = 新 ¥860.00；应一致 / 有意改变 / 旧代码缺陷 0/0/0；成功摘要 |
| 2 规则模式记课 | 每家机构 1 名学生各记 11-05、11-06 两节（共 6 节），不写旧薪资记录；账本 14 条有效、¥1,660.00 |
| 3 结算一节 | 11-05 的一节 ¥95.00 服务器结算 |
| 4 回退（改回旧算法） | 取回快照 1 份；重算 14 节 ¥1,660.00，与迁移备份不一致 0；切换后新记 6 节；恢复课次机构 395 节；反向学生移动 1 条；停用事件 9 条；`legacy-v0` 失效 388 节；D18 1 项（新 ¥95.00 → 旧 ¥95.00）改回：回执中追加冲销 + 旧算法调整 9,500 分；未结算 14 条由复算冲销；**生效日起 14 节 ¥1,660.00 与对照库逐节相同**；状态全部 `rolled_back`；重复提交 `replayed`、账本条数不变；报告 `rolled_back`（完整） |
| 5 回退期间记课 | 11-07 按旧算法记 1 节（对照库同样） |
| 6 再次切换 | 三家机构沿用 `initial / 2026-11-01`；15 节 旧 ¥1,755.00 = 新 ¥1,755.00，差异 0/0/0；回执冲销回退调整（「再次切换到新框架」）；回退期间那节已按规则计价；旧代码已结算且金额相同的 1 节在新账本上沿用结算；服务器账本 15 节 ¥1,755.00 与试算一致 |
| 7 再结算一节 | 11-01 的一节 ¥135.00 |
| 8 第二台电脑回退（保持原账） | 全新副本只从服务器取资料；快照 1 份；重算 15 节 ¥1,755.00，不一致 0；D18 2 项全部保留（¥95.00、¥135.00）→ 文小星 `partial_rollback`，其余两家 `rolled_back`，账号 `partial_rollback`；**保留项以外的课与对照库逐节相同**；**报告 `partial_rollback`，明细 `kept` 列出这 2 项**；保留项界面按原账金额显示；设备 A 拉取后同样为部分回退；调整建议 0 |
| 9 兼容期结束 | 服务器时钟 2027-02-10、结束日 2027-01-31：`ended: true`、`forcedEffectiveFrom: 2027-02-01`；回退 `begin` → 409「旧算法兼容期已于 2027-01-31 结束，不能再回退到旧算法」；旧算法机构记课被拒绝（「……绑定前只能查看、不能记课」） |
| 10 强制切换 | 三家机构 `forced / 2027-02-01`（原状态 partial_rollback / rolled_back / rolled_back）；有效的单节课生效事件只有 2027-02-01（不追溯到 2026-11-01）；保留项仍为已结算原账、调整建议 0；切换后同一学生可以记课 |
| 服务器（停止时） | 操作 5 个全部 committed（switch ×2、rollback ×2、forced_switch ×1）；快照 3 份；报告 5 份（consistent ×3 摘要、rolled_back 与 partial_rollback 完整）；账本 58 条、有效 2 条 23,000 分（两项保留）；状态 4 行 `active / 2027-02-01`；诊断 0 |

**没有在实际运行版本中走回退界面**：正式服务器尚未部署迁移接口，按 D55 实际运行版本连正式服务器时回退入口不会出现；界面由组件测试逐屏走完，协议与金额由上面的演练验证。用户本机测试版本次未在运行，构建未被占用。

---

## 十三、本次改动的文件

上一位代理（11-05 晚）创建/修改，本次审计保留：

| 文件 | 内容 |
|---|---|
| `server/src/rule-migration.mjs` | 回退/再次绑定/强制切换操作类型（操作表一次性重建）、`planRollbackLedger`、`planReswitchLedger`、兼容期状态与上线日建议、`status` 新字段 |
| `server/src/salary-ledger.mjs` | 回退机构未结算金额冲销原因、已结算/已锁定不再形成建议、`keptRollbackSessions` |
| `server/src/admin-web.mjs`、`server/src/admin-app.js` | 兼容期阶段说明、上线后 3 个月建议、仍用旧算法账号列表 |
| `server/tool/rule-migration-e2e-server.mjs` | 时钟与兼容期控制文件、重新登录信息 |
| `server/test/rule-rollback.test.mjs`（新） | 操作表重建；D18 改回/保留、再次切换冲销调整、兼容期提醒/结束/强制切换 |
| `app_flutter/lib/domain/salary_framework/rule_rollback.dart`（新） | 回退服务：范围与整组、D18 项、副本上逐项回退、状态、报告 |
| `app_flutter/lib/domain/salary_framework/rule_migration.dart` | 再次切换/延后绑定/强制切换路径、停用事件取代、计薪组恢复、快照密钥按操作保存、`RuleMigrationNeed` 回退与兼容期字段、`rollbackableInstitutions`、`institutionMigrationLabels` |
| `app_flutter/lib/domain/salary_framework/rule_migration_api.dart` | `begin` 的 kind、`downloadBackup` 等 |
| `app_flutter/lib/domain/salary_framework/rules_framework.dart` | `legacyCompatibilityEnded`、`assertLegacyRecordingOpen`、`keptSessionAmounts` |
| `app_flutter/lib/data/repositories/agenda_repository.dart` | 保存/删除已完成课时调用兼容期检查 |
| `app_flutter/lib/modules/settings/ui/rule_rollback_wizard.dart`（新）、`rule_migration_wizard.dart` | 回退向导；迁移助手的再次切换、强制切换文案与限制 |
| `app_flutter/lib/modules/tutoring/ui/institution_salary_panel.dart` | 机构迁移状态标注 |
| `app_flutter/lib/app/cloud_gate.dart` | 回退入口、兼容期提醒、兼容期结束只读开关 |
| `app_flutter/test/rule_rollback_test.dart`（新，6 项）、`rule_rollback_wizard_test.dart`（新，1 项）、`rule_rollback_e2e_test.dart`（新，默认跳过） | 第十四节 |

本次修改：

| 文件 | 内容 |
|---|---|
| `server/src/rule-migration.mjs` | `legacyAccounts` 逐机构列出（名称、状态，没有状态的为 `not_migrated`），隐藏且无状态的种子机构不列 |
| `server/src/admin-app.js` | 列表显示「名称（编号）：状态」 |
| `server/test/rule-migration.test.mjs` | 未迁移账号逐机构列出、隐藏种子机构不列 |
| `app_flutter/lib/modules/settings/ui/rule_rollback_wizard.dart` | 选择页增加计薪组勾选行 |
| `app_flutter/test/rule_rollback_e2e_test.dart` | 切换后沿用结算（同迁移助手）；回退报告必须列出全部保留项、结果与保留项一致 |
| 本工作记录 | 新增 |

---

## 十四、测试与验证

| 文件 | 覆盖 |
|---|---|
| `server/test/rule-rollback.test.mjs` | 操作表重建保留旧行、一账号一个准备中操作；已结算项未选择 409、旧算法金额与旧薪资记录不符 400、保留却称完全回退 400；改回：回执含冲销 + 旧算法调整 9,500 分、未结算由复算冲销、原已结算记录不删、无建议；重放不重复记账；再次切换冲销回退调整；部分回退保留原账、无建议、后台列表；兼容期提醒（结束前 30 天）、未到期不能强制切换、到期后回退 409 `E_COMPAT_ENDED`、强制切换 2027-02-01 且保留项不形成建议；上线后 3 个月建议 |
| `server/test/rule-migration.test.mjs` | 本次加：后台列表逐机构列出、隐藏种子机构不列 |
| `app_flutter/test/rule_rollback_test.dart` | 完全回退金额等于旧算法、已结算项改回、再次切换保持 2026-11-01；部分回退保留原账与显示；计薪组整组与只按规则包机构阻止；兼容期结束只读；保留旧算法后 12 月绑定自制包从 2026-12-01；兼容期结束后强制切换从当月 1 日 |
| `app_flutter/test/rule_rollback_wizard_test.dart` | 逐屏：选择、服务器快照下载、D18 全部保留 → 「这不是完全回退」、提交选择、报告 `partial_rollback`、状态与计算模式、清除待续传 |

```
server> npm test -- --test-timeout=120000          → tests 99, pass 99, fail 0
app_flutter> flutter analyze                         → 145 issues（全部为原有 info，与基线相同，新增 0）
app_flutter> flutter test --timeout 120s             → +506 ~8: All tests passed!
app_flutter> flutter test --timeout 120s test/rule_rollback_e2e_test.dart（TTM_MIGRATION_E2E_*）→ +1: All tests passed!（第十二节）
app_flutter> flutter build windows --release --dart-define=TTM_CLOUD_URL=https://api.teacherdesk.top
                                                   → √ Built（data\app.so 2026-11-06 13:31 更新；本次没有原生代码改动，exe 无需重新链接）
```

注意：全量 `flutter test` 时 shell 里若还留着 `TTM_MIGRATION_E2E_*` 环境变量，两个端到端测试会按已删除的配置运行并失败（本次第一次全量运行即如此，清除变量后重跑全部通过）。

---

## 十五、上次中断的原因（就能确认的部分）

上一位代理的记录停在 11-06 00:07 的最后一次调用：`flutter analyze …; flutter test 2>&1 | Select-Object -Last 2`，等待上限 20 分钟，**`flutter test` 没有 `--timeout`**，输出经 `Select-Object -Last 2` 缓冲到结束才显示，此后没有任何返回。它之前的演练已通过（结果文件仍在临时目录，本次已删除），演练服务器的临时目录也已不在（服务器满 30 分钟自动退出并清理），本次开始时没有残留的 node / flutter_tester 进程。最可能是那次不带超时的全量测试（或其工具调用本身）没有返回；同一 shell 中还设置过 `TTM_MIGRATION_E2E_*` 变量，会使端到端测试参与全量运行。无法从现有记录进一步确认是哪一个测试卡住。本次所有命令都设了上限，测试带 `--timeout 120s`，服务器后台启动、记录 PID、用 stop 文件停止并核对退出。

---

## 十六、偏离、待确认问题与遗留风险

### 实现约定

1. **期间项的旧算法金额**只取旧代码的月度超课时奖励（旧代码唯一的期间金额）；其他期间明细的旧算法金额按 0。
2. **权益兑现的 D18「改回」只冲销**：旧算法通过补回的备注转化标记另记奖励课，不另加调整。
3. **兼容期只读限制依赖已读到的服务器状态**：离线启动或读不到状态时不限制（与 D55 一致的保守做法）；服务器不拦截旧薪资记录的推送。
4. **兼容期结束日期不会自动设定**：后台只给出「上线后 3 个月」建议与一键填入，需管理员保存（方案「由后台设定」）。

### 待确认问题

1. ~~保留的权益兑现会被追加「撤销」状态事件~~：用户 2026-11-06 选择 B，已实施，见第十七节。
2. 沿用任务 11 待确认 1（快照密钥随同步、服务器理论上可解密）——回退依赖它实现换设备回退。

### 遗留风险

- 正式服务器部署前，实际运行版本看不到回退入口（D55），GUI 只能在本机演练服务器或组件测试中验证。
- 演练账号生效日起课次较少（8 节、期间明细为 0）；超课时等期间项的 D18 路径只在单元测试中覆盖。

---

## 十七、补充：回退机构的权益历史与 D18 保持一致（2026-11-06，用户选择方案 B）

### 原因

机构回退后 `calc_mode` 变为 `legacy`，计算核心不再把转化来源交给规则包，于是把已存权益判为「来源事件已删除」改为 `cancelled`、不再输出它的事件；服务器 `planLedger` 看到已存的 `redeemed` 事件不在期望结果里，又追加 `revoked`（「兑现条件已不成立」）。账本金额不受影响，但权益历史同时与「保留原账」「来源仍在」两点不符。

### 采用的模型（两端计算核心同一规则）

所属机构存在且已不是规则模式的已存权益，视为**随机构冻结**：

1. 权益行原样保留（状态、剩余不变），不再取消；它已有的全部事件原样作为期望结果输出，因此服务器不会再追加撤销。
2. 机构迁移状态为 `rolled_back / partial_rollback` 时，每笔已兑现（且没有被撤销过）的事件追加**一条回退事件**，编号 `<兑现事件ID>:rollback:<回退操作ID>`（每次回退一条，可重复复算而不重复写入）：
   - 用户在 D18 选择**保留原账**的兑现（迁移状态 `details.kept` 中 `kind='obligation'`、`sourceId = 权益ID@触发事件ID`）→ `retained`，原因「回退到旧算法：按选择保留已结算的兑现」；
   - 其余兑现（D18 改回，或未结算、被复算冲销）→ `reversed`，原因「回退到旧算法」，与账本冲销记录的原因一致。
3. 事件类型都是迁移 050 已允许的取值，**不改表结构**；账本规划逻辑（`planLedger`）不改，账本金额不变。
4. 再次切换后权益照常由规则包重放（编号不变，不重复写入），之前的回退事件保留在历史中；下一次回退会追加新的回退事件。

这样「保留」在账本（有效记录不动）、迁移状态（`kept`）和权益历史（`retained`）三处表达一致；「改回」在账本（冲销）与权益历史（`reversed`）一致。之所以放在计算核心而不是只改服务器的 `planLedger`：核心输出的权益状态进入结果哈希，客户端预览与服务器确认必须用同一规则，才能保持哈希相同。

计算核心新增两项可选输入：`obligationEvents`（已存权益事件）与 `migrationStates`（迁移状态）。服务器 `loadSalaryAccount` 与客户端 `RulesFramework.loadState` 都已传入。核心版本号仍为 `ttm-salary-ledger@1`：框架尚未部署，现有 6 个共享样例的结果哈希逐字不变，只有含回退机构权益的账号结果不同。

### 改动文件

| 文件 | 内容 |
|---|---|
| `server/src/salary-ledger-core.mjs` | 回退机构权益冻结、事件原样输出、回退事件（`rollbackStates`） |
| `app_flutter/lib/domain/salary_framework/salary_ledger_core.dart` | 同一规则（`_rollbackStates`） |
| `server/src/salary-ledger.mjs`、`app_flutter/lib/domain/salary_framework/rules_framework.dart` | 计算核心输入加 `obligationEvents`、`migrationStates` |
| `server/tool/salary-ledger-fixtures.mjs` → `server/test/fixtures/salary-ledger/scenarios.json`（重新生成） | 新增第 7 个共享样例「回退到旧算法：权益与事件原样保留不撤销……」：3 条权益（2 笔已兑现、1 条未兑现），机构回到旧算法并部分回退，保留第 1 笔 |
| `server/test/salary-ledger.test.mjs`、`app_flutter/test/salary_ledger_core_test.dart` | 样例数 7；断言权益状态、回退事件的编号/类型/原因/触发事件两端逐字相同，没有 `cancelled`/`revoked`，不再产生兑现金额 |
| `server/test/rule-rollback.test.mjs` | 新增集成测试：经真实切换与回退协议，两笔转化奖励在 11 月兑现、期末锁定后部分回退（保留一笔、改回一笔）→ `retained` / `reversed`、无撤销与取消、权益状态不变、保留的兑现金额不变、改回的只有一次「回退到旧算法」冲销、无调整建议；之后再复算不新增任何事件或账本记录 |
| `app_flutter/test/rule_rollback_obligation_e2e_test.dart`（新，默认跳过） | 实库副本演练（见下） |

### 实库副本演练（2026-11-06）

方法同第十二节（实库只读备份到临时目录、演练服务器后台启动并用 stop 文件停止、结束后副本与日志全部删除）。官方规则包的期间明细都是「实时」，兑现又不能单独结算，所以用官方包时已兑现的奖励永远不会成为 D18 的保留项（回退时总是冲销，对应 `reversed`）。为了演练「保留已兑现的奖励」，测试把官方「年级时薪 + 超课时」包改成自制包（编号改为非官方、只把超课时明细改为「结算后锁定」，导入时分配 `user.*` 编号），绑定到待兑现奖励所在的机构（文小星，年级价格沿用自动转换结果，演练用月配额 1 小时）。

| 步骤 | 结果 |
|---|---|
| 切换 | 三家机构 2026-11-01 起；迁移种子 1 个，服务器生成权益 `conversion_reward:conv:0000019f…`（剩余 1.67 小时） |
| 兑现 | 目标学生 11-06 记一节正式课 → 兑现 ¥158.33（15,833 分），权益 `fulfilled / 0` |
| 冻结 | 结算文小星 11 月「超课时奖励」→ 11 月期间锁定，兑现成为保留候选 |
| 部分回退（全部保持原账） | D18 共 10 项（权益兑现 1、期间 1、课次 8）全部保留；文小星 `partial_rollback`，另两家 `rolled_back`，账号 `partial_rollback`；报告 `partial_rollback`，`kept` 列出该兑现 |
| 权益历史 | 回退前：created、redeemed；回退后：created、redeemed、`…:rollback:<回退操作ID>` **retained**（「回退到旧算法：按选择保留已结算的兑现」）；**没有 revoked / cancelled** |
| 权益与账本 | 权益仍为 `fulfilled / 0`；兑现金额前后都是 15,833 分；服务器有效账本 10 条、106,833 分（课次 82,500 + 兑现 15,833 + 期间 8,500）；诊断 0 |
| 哈希 | 本机预览结果哈希 = 服务器确认结果哈希（`6c43fa9a…4030`） |

另在新服务器上重跑了第十二节的完整演练（回归）：数字与第十二节完全相同（切换 8 节 ¥860.00 一致；完全回退 14 节 ¥1,660.00 = 对照库；再次切换 15 节 ¥1,755.00 一致、沿用结算 1 节；换电脑部分回退保留 2 项，其余 15 节 ¥1,755.00 = 对照库；强制切换 2027-02-01）。该账号的权益在全过程结束时为 `active / 1.67`（回退期间不再被取消）。

### 验证

```
server> npm test -- --test-timeout=120000          → tests 100, pass 100, fail 0
app_flutter> flutter analyze                         → 145 issues（与基线相同，新增 0）
app_flutter> flutter test --timeout 120s             → +506 ~9: All tests passed!（新增的演练文件默认跳过）
演练：rule_rollback_obligation_e2e_test.dart +1 通过；rule_rollback_e2e_test.dart +1 通过（回归）
app_flutter> flutter build windows --release --dart-define=TTM_CLOUD_URL=https://api.teacherdesk.top
                                                   → √ Built（data\app.so 2026-11-06 14:03）
```

构建时用户的测试版（PID 28460，13:59 启动）正在运行，没有结束它；`app.so` 已更新，测试版下次启动即为新版本。

### 说明

- 演练中前三次尝试分别因：示例规则包未通过 D48 测试覆盖检查、自制包仍带 `official.` 编号被拒（E_IMPERSONATION）、默认月配额 50 小时下 11 月没有超课时明细可结算而失败，都在几秒内失败，每次失败后用 stop 文件停止演练服务器并重新启动（服务器账号已进入逐条同步，不能重复整包上传）；都不是本次改动的缺陷。
- ~~发现：官方规则包下，转化奖励的兑现记录不能单独结算~~：用户 2026-11-06 决定由规则包声明，官方包默认单独结算，已实施，见第十八节。

---

## 十八、补充：延迟权益兑现的结算方式由规则包决定（2026-11-06，用户决定）

用户决定：转化奖励等延迟权益的兑现怎样结算由**规则包**决定；官方规则包默认「像普通课一样单独结算」，保持旧版每节奖励课单独一条薪资、可单独标记结算的习惯。

### 18.1 规则语言设计

权益模板（`obligations[*]`）与 `conversionReward` 简写新增可选字段 `settlement`：

| 取值 | 含义 |
|---|---|
| `per_lesson` | 这笔兑现像单节课一样由老师单独结算（服务器复算校验后标为已结算，之后不可变） |
| `with_period`（默认） | 不单独结算；兑现课所在期间被锁定或结算后随之不可变 |

- **默认 `with_period` 的理由**：这正是加入字段之前所有规则包的行为（兑现明细只能随期间锁定而冻结），不写就不改变既有规则包的语义；样例与黄金哈希（`golden-hashes.json`）逐字不变，共享账本样例原有 7 个结果哈希也不变。官方包显式写 `per_lesson`。
- **只设两个值**：单节课本身没有结算方式声明，「逐节结算」就是单节课的语义（D6 中由用户发起的结算 + 服务器复算），`per_lesson` 让兑现与之一致；`realtime` 与「没有可锁定期间时的 `with_period`」没有区别；`lock_on_period_end` 需要期间定义且与「随期间」重叠。两种取值都遵守 D29：已结算或所在期间已锁定的兑现不改原账，资料变化只形成冲销 / 调整建议。
- `settlement` 只决定能否单独结算，不改金额，也不影响 `onSettled`（已结算的兑现在来源删除时保留还是冲销）。与期间明细的 `settlement` 一样计入金额算法摘要（改它属于规则修订）。
- 引擎：解析与静态检查（取值不对报 `E_SCHEMA`，中文提示两个取值与默认值，位置 `/obligations/N/settlement` 或 `/conversionReward/settlement`）；`check` 操作输出 `obligationSettlement: {模板 ID: 结算方式}`；中文回译每项权益增加一句「兑现金额像单节课一样由老师单独结算（per_lesson）」或「兑现金额不单独结算，随所在期间锁定或结算（with_period）」；JSON Schema 新增 `$defs/redemptionSettlement`。服务器引擎产物重新构建（365,034 字节，SHA-256 `0aef47e4…0c0f`，共享请求 156 个 JS 与 Dart VM 逐字节一致）。
- 官方文档：3.3、3.4、新增 7.3（原 7.3～7.6 顺延）、4.5 取值表（生成）、第十章写作要求；见任务 14 工作记录第十二节。

### 18.2 计算核心（服务端与客户端同一规则）

- 每笔兑现输出 `settlement`：取**创建权益的规则修订**中该模板的声明（模板属于创建它的规则包），没有声明为 `with_period`。
- 结果哈希摘要中，兑现项只在不是默认值时加入 `settlement`：未声明的规则包哈希不变；声明 `per_lesson` 的账号哈希包含它，客户端预览与服务器确认保持一致。
- 共享样例：新增夹具规则包 `per-lesson.ttmrule`（与 `cumulative` 只差 `conversionReward.settlement`）和第 8 个场景「兑现金额结算方式：声明 per_lesson 的可单独结算，未声明的随期间结算，金额相同」（两家机构各一笔 ¥180，结算方式分别为 `per_lesson` / `with_period`）；摘要输出加 `settlement`。重新生成后原有 7 个场景结果哈希全部不变；两端逐字相同。

### 18.3 服务器结算接口

`POST /v2/salary/settle` 新增 `{kind: 'obligation', sourceId: '<权益ID>@<触发事件ID>'}`：服务器先复算；兑现不存在 → 409 `E_NOT_FOUND`；规则包没有声明 `per_lesson` → 409 `E_SETTLEMENT`「该规则包声明兑现金额随期间结算，不能单独结算」；账本与最新资料不一致 → 409 `E_STALE`；否则把该兑现的有效账本记录标为已结算（重复请求不重复写入）。已结算后资料变化（例如来源试听删除）原账不变，只形成待确认的冲销建议（D29）。

### 18.4 客户端

- `RulesSettlementClient.settleRedemption(sourceId)`。
- `RulesFramework.redemptionSalaries()`：每笔兑现的金额、结算方式与状态（与单节课相同的确认口径：账本有效记录齐全且输出哈希一致才是「已确认」；所在期间已锁定显示「已随期间锁定」）。`settleable` = 声明 `per_lesson`、已确认、未结算、未锁定。
- **本月汇总**：在课次行之后列出本月课次触发的兑现行「学生 · 转化奖励课 · ¥金额」，副标题为时间与状态；可单独结算的显示「标记结算」（联网由服务器复算后结算），已结算显示「已结算」，`with_period` 的显示「已确认（随期间结算）」且没有按钮。兑现金额原本就计入「月已上薪资」，不变。
- **部分回退保留的兑现**：`RulesFramework.keptRedemptions` / `keptRedemptionTotal`：机构回到旧算法后，保留的已结算兑现按原账计入本月已上薪资与首页统计，并在本月汇总显示为「部分回退保留（已结算原账）」（此前回退后这笔金额在旧算法界面中不显示）。

### 18.5 回退与再次切换（D18）

回退时，已兑现的转化奖励按旧算法的做法处理：
- `applyToCopy`：对回退机构中每笔有效的转化奖励兑现，旧算法在**触发课次**另记一节奖励课（沿用旧代码 `grantOnePendingConversionReward`，时长 = 奖励课时，金额按旧算法），试听备注标为「奖励已发」；D18 清单中兑现项的「旧算法金额」即这节奖励课的金额（此前显示为 0、只写「旧算法另记为奖励课」）。
- 向导在用户选择之前就在副本上回退，所以奖励课按选择在 `finalize` 中处理（可重复调用）：**保留原账** → 去掉这节奖励课（旧算法不重复发放，金额以保留的原账为准）；**改回** → 保留奖励课并标为已结算（与单节课「改回」时旧薪资记录标为已结算相同）；不在 D18 清单中的未结算兑现 → 保留奖励课、未结算（规则兑现由服务器复算冲销）。服务器对改回的兑现只追加等额冲销（旧算法金额体现在奖励课的薪资记录里），权益历史追加 `reversed`；保留的追加 `retained`（第十七节）。
- 修正一个原有缺陷：迁移时由旧备注「奖励待」转换来的奖励，回退时备注没有改，旧算法会在下一节课再发一次；现在一律标为「奖励已发」。
- **再次切换**：部分回退时保留的兑现，其试听备注虽为「奖励已发」，迁移助手仍保持该转化的奖励有效（状态 `details.kept/keptFromRollback` 中的权益兑现），原权益照常由规则包重放、保留的已结算兑现不变，不形成「来源已删除」的调整建议。之后若再回退并改回，按权益课时恢复待发并另记旧算法奖励课。

### 18.6 实库副本演练（官方规则包，2026-11-06）

方法同第十二节（只读备份副本、演练服务器后台启动、stop 文件停止、用后删除）。`rule_rollback_obligation_e2e_test.dart` 改为全程使用官方规则包：

| 步骤 | 结果 |
|---|---|
| 切换 | 三家机构官方包、2026-11-01 起；8 节 旧 ¥860.00 = 新 ¥860.00，差异 0/0/0 |
| 兑现 | 待兑现奖励（1.67 小时）的目标学生 11-06 记一节正式课 → 兑现 ¥158.33；状态「已确认」、可单独结算（官方包 `per_lesson`） |
| 单独结算 | `settleRedemption` → 服务器标为已结算（1 条），本机显示「已结算」、不可再结算 |
| 部分回退（保留） | D18 清单 1 项「奖励兑现 新 ¥158.33 → 旧算法奖励课 ¥158.33」选择保留；文小星 `partial_rollback`，其余 `rolled_back`；报告 `partial_rollback`；权益历史追加 `retained`；试听备注「奖励已发」；没有另记奖励课；保留金额 15,833 分；原账仍为已结算 |
| 再次切换 | 三家机构沿用 `initial / 2026-11-01`；9 节 旧 ¥955.00 = 新 ¥955.00，差异 0/0/0；兑现照常重放、仍为已结算 ¥158.33；权益 `fulfilled / 0`；**调整建议 0**；本机预览哈希 = 服务器确认哈希（`8676a425…e520`） |
| 再次回退（改回） | D18 清单 1 项改回；报告 `rolled_back`；兑现追加一次 −15,833 分「回退到旧算法」冲销；权益历史追加 `reversed`、没有 `revoked` / `cancelled`；旧算法在 11-06 另记奖励课 ¥158.33 并标为已结算 |
| 服务器（停止时） | 操作 4 个全部 committed；报告 2 份（完整）；诊断 0；权益 `fulfilled` |

另在新服务器上重跑第十二节完整演练（回归），数字完全相同（8 节 ¥860.00 一致；完全回退 14 节 ¥1,660.00 = 对照库；再次切换 15 节 ¥1,755.00 一致、沿用结算 1 节；换电脑部分回退保留 2 项、其余 = 对照库；强制切换 2027-02-01）。

### 18.7 预检（任务 08 工具，2026-11-06）

4 个本机账号库的只读备份副本 + 两个账号的旧代码导出：**应一致 0 条、方案有意改变 0 条、旧代码缺陷 5 条**（与之前相同）；旧算法移植核对 396 + 176 条记录、超课时 13 + 13 项、月度已赚 7 + 7 项全部一致；报告已重新生成，学生名检索 0 命中；副本已删除。结算方式不改金额，结果不变。

### 18.8 改动文件

| 文件 | 内容 |
|---|---|
| `packages/salary_rules/lib/src/obligation_template.dart` | `settlement` 字段、取值与默认值、静态检查、简写透传 |
| `packages/salary_rules/lib/src/api.dart`、`translate.dart` | `check` 输出 `obligationSettlement`；中文回译 |
| `packages/salary_rules/tool/rule_docs.dart` | 4.5 取值表新增一行（与引擎取值集合核对） |
| `packages/salary_rules/test/stages_test.dart` | 默认值、两种取值、错误码与位置、`check` 输出、回译、算法摘要、简写 |
| `rule-packs/schema/ttmrule.schema.json` | `$defs/redemptionSettlement`，权益模板与简写引用 |
| `rule-packs/official/*.ttmrule`（4 份） | `conversionReward.settlement: per_lesson` |
| `docs/salary-rules/v1/guide.md`、`schema.md`，`app_flutter/assets/salary_rules_docs/v1/`（生成） | 文档 |
| `server/src/vendor/salary-rules.js`、`salary-rules.manifest.json`、`server/test/fixtures/salary-engine-dart-responses.json` | 引擎产物重建 |
| `server/src/salary-ledger-core.mjs`、`app_flutter/lib/domain/salary_framework/salary_ledger_core.dart` | 兑现输出 `settlement`，非默认值计入结果摘要 |
| `server/tool/salary-ledger-fixtures.mjs`、`server/test/fixtures/salary-ledger/per-lesson.ttmrule`（新）、`scenarios.json`（重新生成） | 第 8 个共享场景 |
| `server/src/salary-ledger.mjs` | `settleSalary` 支持 `kind: 'obligation'` |
| `server/test/salary-ledger.test.mjs` | 共享场景 8 个；新增兑现结算集成测试（`per_lesson` 单独结算、重复不重写、`with_period` 409、不存在 409、结算后来源删除只形成建议、未结算的自动冲销） |
| `app_flutter/lib/domain/salary_framework/rules_settlement.dart`、`rules_framework.dart` | `settleRedemption`；`RulesRedemptionSalary`、`redemptionSalaries`、`keptRedemptions`、`keptRedemptionTotal` |
| `app_flutter/lib/domain/services/tutoring_service.dart`、`tutoring_dashboard_metrics.dart`、`app_flutter/lib/modules/tutoring/ui/tutoring_page.dart` | 本月汇总兑现行与「标记结算」；保留兑现计入本月与首页 |
| `app_flutter/lib/domain/salary_framework/rule_rollback.dart`、`app_flutter/lib/modules/settings/ui/rule_rollback_wizard.dart` | 回退时另记旧算法奖励课并按 D18 选择处理；向导文案 |
| `app_flutter/lib/domain/salary_framework/rule_migration.dart` | 再次切换时保留兑现对应的转化奖励保持有效 |
| `app_flutter/test/salary_ledger_core_test.dart` | 共享场景 8 个、摘要加 `settlement` |
| `app_flutter/test/rule_rollback_test.dart` | 新增：官方包兑现 `per_lesson`、本月汇总兑现行与结算状态、改回另记已结算奖励课、保留不另记且计入本月 |
| `app_flutter/test/rule_rollback_obligation_e2e_test.dart` | 改为官方包演练（18.6） |

### 18.9 验证

```
packages/salary_rules> dart analyze                → No issues found!
packages/salary_rules> dart test                   → +439: All tests passed!（黄金哈希不变；官方包官方模式四道把关、文档范例、文档新鲜度）
server> npm run build:salary-engine -- --dart …    → 产物 365,034 字节；共享请求 156 个 JS 与 Dart VM 逐字节一致
server> npm test -- --test-timeout=120000          → tests 101, pass 101, fail 0
app_flutter> flutter analyze                       → 145 issues（与基线相同，新增 0）
app_flutter> flutter test --timeout 120s           → +507 ~9: All tests passed!
演练：rule_rollback_obligation_e2e_test.dart +1；rule_rollback_e2e_test.dart +1（回归）
预检：应一致 0、方案有意改变 0、旧代码缺陷 5
app_flutter> flutter build windows --release --dart-define=TTM_CLOUD_URL=https://api.teacherdesk.top
                                                 → √ Built（data\app.so 2026-11-06 14:40）
```

构建时用户的测试版（PID 28460）正在运行，没有结束它；新版本下次启动生效。

### 18.10 遗留与说明

1. **官方规则包内容变了但版本号仍为 1.0.0**：官方包尚未发布，按发布前修订处理；正式发布前如已有服务器发布过 1.0.0，需要升版本号再发布。
2. **规则语言新增可选字段**：没有升规则语言版本（仍为 1）。旧版引擎（未部署）会拒绝带 `settlement` 的规则包；正式环境尚无规则框架客户端，影响为零。
3. ~~**改回后再次切换**：已存权益被记为「来源事件已删除」而取消~~：已修正，见第十九节。
4. 计算核心版本号仍为 `ttm-salary-ledger@1`：只有声明了 `per_lesson` 的账号结果哈希变化，框架尚未部署。
5. 回退向导的界面变化只由组件测试与演练覆盖；正式服务器尚无迁移接口（D55），实际运行版本中看不到回退入口。

---

## 十九、补充：改回旧算法后再次切换的权益模型（2026-11-06）

### 19.1 问题

回退时对已兑现的转化奖励选择「改回旧算法」，旧算法在触发课次另记一节奖励课 W，试听备注变为「奖励已发」。再次切换时迁移助手按备注把这次转化设为「不发奖励」，计算核心于是认为来源不在，把已存权益记为「来源事件已删除」而取消，服务器还会给原「已兑现」事件追加撤销。金额是对的（只有 W 按单节课计价），但权益状态和事件原因都不准确。

### 19.2 模型

- 这笔奖励在回退时**交给了旧算法奖励课 W**。结构化转化（试听课 `completion_snapshot.conversion`）记下 `legacyRewardSessionId = W`。回退选择「改回」或兑现未结算时写入；选择「保留原账」时不写（并清除）。
- 再次切换时，只要 W 仍是已完成的奖励课，迁移助手就保留这项交接；用户以后重新做转化会重建转化记录，交接随之消失。
- 计算核心（服务端与客户端同一规则）：转化带交接、且目标学生的机构按规则计薪时，视为**来源仍在、不再重放**。已存权益保持原状态（例如 `fulfilled`），已有事件原样保留，包括创建、兑现和回退时的 `reversed`；不取消、不撤销，也不再兑现。W 按单节课（`conversion_reward` 分支）计价，**奖励只付一次**。机构仍是旧算法时交接不起作用，回退时的冻结处理照旧（第十七节）。
- 顺带统一：「来源仍在但本次没有重放」的已存权益，现在连同已有事件一起原样输出（以前只输出权益本身，服务器可能给其「已兑现」事件追加撤销）。
- 用户把奖励改为「不发」（没有交接）的转化，照旧取消已存权益；这一行为不变。

### 19.3 共享样例与测试

- 第 9 个共享场景「回退改回后再次切换」：`t-w` 的权益保持 `fulfilled`，事件为创建、兑现、回退冲销，没有兑现输出；奖励课 `w-w` 按 `conversion_reward` 计 ¥180 一次。对照 `t-c`（用户改为不发奖励）照旧取消。原有 8 个场景结果不变；两端结果哈希逐字相同。
- 服务端集成测试（`rule-rollback.test.mjs` 第 4 项）：切换 → 下一节课兑现 ¥180 → 按 `per_lesson` 单独结算 → 回退改回（另记已结算奖励课 w1，记下交接）→ 再次切换。核对：
  - 有效账本只有 n1 正式课 ¥90 与 w1 奖励课 ¥180（已结算）；
  - 原兑现只有「已结算记录 + 回退冲销」，没有再次入账；
  - 权益 `fulfilled`，事件与回退后相同，没有取消或撤销；
  - 调整建议 0。
- 客户端：回退测试核对「改回」时写入交接、「保留」时没有交接。

### 19.4 实库副本演练（官方规则包）

在第 18.6 节的演练末尾增加第 7 步：改回之后再次切换。

| 项 | 结果 |
|---|---|
| 再次切换 | 10 节课 旧 ¥1,113.33 = 新 ¥1,113.33，差异 0/0/0（含旧算法奖励课 ¥158.33，只算一次） |
| 交接 | 转化保留 `legacyRewardSessionId` = 那节奖励课 |
| 奖励课 | 按 `conversion_reward` 计 15,833 分，迁移助手沿用旧算法的「已结算」 |
| 原兑现 | 不再入账；兑现行 0 条 |
| 权益 | `fulfilled / 0`；事件与切换前完全相同（创建、兑现、两次回退事件），没有取消或撤销 |
| 调整建议 | 0 |
| 哈希 | 本机预览 = 服务器确认 |
| 服务器（停止时） | 操作 5 个全部 committed；有效账本 10 条 111,333 分，全部为单节课，兑现 0；诊断 0 |

副本、日志均已删除；只停止了自己启动的演练服务器。

### 19.5 改动文件

| 文件 | 内容 |
|---|---|
| `server/src/salary-ledger-core.mjs`、`app_flutter/lib/domain/salary_framework/salary_ledger_core.dart` | 交接的转化视为来源仍在、不重放；来源仍在的已存权益连同事件原样输出 |
| `server/tool/salary-ledger-fixtures.mjs`、`server/test/fixtures/salary-ledger/scenarios.json` | 第 9 个共享场景 |
| `server/test/salary-ledger.test.mjs`、`app_flutter/test/salary_ledger_core_test.dart` | 场景数 9，新场景断言 |
| `server/test/rule-rollback.test.mjs` | 改回后再次切换的集成测试 |
| `app_flutter/lib/domain/salary_framework/rule_rollback.dart` | 回退按 D18 选择写入或清除交接 |
| `app_flutter/lib/domain/salary_framework/rule_migration.dart` | 再次切换时保留交接 |
| `app_flutter/test/rule_rollback_test.dart`、`rule_rollback_obligation_e2e_test.dart` | 交接断言；演练第 7 步 |

### 19.6 验证

```
server> npm test -- --test-timeout=120000          → tests 102, pass 102, fail 0
app_flutter> flutter analyze                       → 145 issues（与基线相同，新增 0）
app_flutter> flutter test --timeout 120s           → +507 ~9: All tests passed!
演练：rule_rollback_obligation_e2e_test.dart +1（含第 7 步）
app_flutter> flutter build windows --release --dart-define=TTM_CLOUD_URL=https://api.teacherdesk.top
                                                 → √ Built（data\app.so 2026-11-06 15:08）
```

规则引擎（`packages/salary_rules`）本次没有改动，不需要重跑 `dart test`。用户的测试版（PID 28460）正在运行，没有结束它。
