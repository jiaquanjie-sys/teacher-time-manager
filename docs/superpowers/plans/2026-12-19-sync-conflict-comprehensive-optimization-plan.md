# 云端同步冲突：完整运行逻辑、场景模拟与优化实施方案

> **For agentic workers:** REQUIRED SUB-SKILL: 获得代码实施授权后，使用 `superpowers:executing-plans` 逐项执行；用户另行选择并行代理工作流时才采用相应方式。本文是调查与方案，不是修改代码、提交、发布或操作真实数据的授权。

**Goal:** 消除可重复的无效同步循环，准确区分数据冲突、业务拒绝、权限问题和传输失败，在不丢失本地修改、不破坏事务与薪资保护的前提下恢复可靠同步。

**Architecture:** 保持公共框架与 `official` 层边界。统一同步调度、持久操作身份及错误分类；用业务字段组的原子校验替代“历史字段必须同一登录来源”的判断；按业务事务隔离问题，并保留服务端最终校验。

**Tech Stack:** Flutter/Dart、SQLite、Node.js 24、`node:sqlite`、HTTP JSON。

**Spec:** 本文第 1—10 节为调查、运行模型与目标约束；第 11—15 节为实施、验证与交付规范。项目持久约定以 `AGENTS.md` 为准。

**日期与证据范围:** 2026-12-19；时间均为 Asia/Shanghai。真实状态只读采样截至 21:27:17。服务端行为基于本地源码及隔离模拟，不等于已检查线上部署源码和服务器数据库。

## Global Constraints

- 本次仅新增方案文档；未修复产品代码、未提交、未推送、未发布、未重启实际应用、未点击真实账号“安全重试”。
- 真实数据库使用只读连接；模拟使用内存数据或系统临时目录中的合成账号。不得把真实账号、学生资料、凭据、完整业务载荷写入本方案或提交仓库。
- 修复和功能调整必须合并到当前最新版，沿用正式联网配置及现有启动路径。
- 保持公共框架与 `official` 依赖边界；不得用 `main_public.dart` 替换正式入口。
- 不删除待同步队列、不修改真实课次或金额来消除告警，不解除已封账、删除保护、会员权限等业务规则。
- 后续版本默认非强制更新；不得擅自设置最低同步版本来变相强制升级。
- “发布新版”“上传更新”默认只发布软件内更新包；官网完整安装包需要单独授权。
- 代码修改、提交、推送、集成、实际运行验证、发布分别授权和报告。本文中的实施复选框均未执行。

## Review Focus

1. 同一电脑重新登录后，旧课次仍能正确记课；登录会话变更不应成为业务冲突。
2. 服务端已提交但客户端丢失回执时，不重复记课、不改操作内容、不错误提示“没有保存”。
3. 已确认云端副本替换本地后，旧 generation 的暂停不能污染新基准；未确认操作不能被顺便丢弃。
4. 非主设备薪资等待、业务字段冲突只阻塞相关业务事务；不得把全局上传长久停掉。
5. 旧客户端、新客户端、重启、只读状态和主设备切换均遵守同一状态规则；不得通过放宽资金或权限校验实现兼容。

---

## 1. 结论与证据等级

### 1.1 已确认的真实现象

| 项目 | 只读调查结果 |
|---|---|
| 工作分支 | `codex/fix-payroll-cache-projection`，无上游跟踪显示 |
| HEAD | `b0c3734713c891afc4a229c0270c34a952a444cc` |
| 工作区 | 存在多项既有已跟踪修改和未跟踪文件；不能只凭 HEAD 代表全部被调查源码 |
| 远端确认 | 本次文档调查未 fetch；不声称已确认远端最新版本 |
| 实际进程路径 | `D:\teacher-time-manager\app_flutter\build\windows\x64\runner\Release\teacher_time_manager.exe` |
| 启动路径 | 项目根目录 `启动桌面测试版.vbs` 指向上述 Release 程序 |
| 版本标记 | EXE `0.2.51+67`；相关运行日志 `build=67` |
| 构建一致性限制 | EXE 修改时间 14:19:18，`data/app.so` 修改时间 21:07:31；期间工作区/构建产物有其他工作产生的变化，不能认定运行进程等于当前全部源码 |
| 暂停状态 | `paused=1`，`reason=no_progress` |
| 最近暂停时间 | 21:10:31.635 |
| 计数 | `consecutive=5`、`batch_retries=5`、`window_count=5` |
| 队列 | 259 条 journal，涉及 208 条不同记录；这是待同步量，不是冲突记录数 |
| 人工冲突 | `sync_conflicts` 为 0 条 |
| 在途批次 | 前次采样 `sync_pending` 为空，符合拒绝后重新入队的路径 |

21:10:19、22、25、28、31 秒，连续 5 次发送规模为 208 条的批次，均记录 `sync.conflict`；第 5 次附带 `no_progress`。暂停后仍有 `sync.applied(count=0)`，表明拉取请求仍得到响应。

保留日志中这轮反复冲突最早出现在 12 月 15 日 15:42:33。历史还存在 401、429；它们不是本次暂停计数的直接证据。不能把全部历史冲突归到同一条记录或同一种原因。

本机最新两条重新合并入队的课次，对应 12 月 19 日 10:00、14:00：本地为 completed，保存的云端基线分别为 scheduled、rescheduled。它们是重点核对对象；本地基线不是实时云端数据库。

### 1.2 已确认的问题与尚未确认的根因

- **已确认真实循环：** 上传遭拒 → 客户端认为可合并 → 重新入队 → 再次遭拒 → 预算耗尽。
- **已通过函数模拟复现：** 同一设备换登录会话后，正常记课也可遇到 `E_FIELD_GROUP`，重试不消失。
- **已通过模拟复现：** 相同时间、相同值、相同 writer 的字段仍可被判 `E_FIELD_TIE`。
- **已通过模拟复现：** `/v2/lessons/complete` 成功后，同 operationId 改走 `/v2/sync/push` 返回“重复操作内容不一致”。
- **尚未确认本次线上具体冲突码：** 运行日志未保存冲突码、冲突记录标识、字段组与云端 stamps；没有读取线上对应记录。上述复现不能替代线上定因。

### 1.3 本文“所有场景”的边界

覆盖已发现的桌面同步入口、状态转换、服务端接收/拒绝分支、记课、薪资主设备、基准恢复，以及兼容与传输边界。以第 5 节清单定义覆盖面，不声称穷举所有并发排列、平台故障和线上历史数据。

证据标记：**T**＝本次执行现有测试；**M**＝本次额外调用真实函数模拟；**P**＝依据源码的状态机/算术模型；**S**＝源码分支核对；**O**＝真实只读观察；**待验收**＝优化后必须补充的测试，不能算已通过。

## 2. 当前完整运行逻辑

### 2.1 数据与操作的持久层

| 数据结构 | 当前职责 | 必须保留的性质 |
|---|---|---|
| 业务表 | 课次、排课、机构、规则、薪资等实际数据 | 本地提交与 journal 原子写入 |
| `sync_meta` | generation、cursor、capture、本机 writer_id、payroll_primary | 不跨账号混用；capture 关闭期间不生成回声修改 |
| `sync_base` | 已知云端记录版本与载荷 | 旧响应不得倒退版本 |
| `sync_journal` | 每次本地变化、batch_id、edited_at | 已封批数据与后来修改不能混淆 |
| `sync_pending` | operationId、不可变请求体、max_seq、blocked | 未知是否提交的操作必须原样重试或查询 |
| `sync_conflicts` | 不能三方合并、需要人工选择的记录 | 有冲突记录的本地写入触发器会拒绝继续修改 |
| `sync_pause` | 全局暂停、原因、指纹、计数、generation | 当前跨重启保存；恢复必须有依据 |
| 服务端 `sync_records` | 版本、载荷、字段 stamps、删除墓碑 | 云端最终版本及业务规则有效 |
| 服务端 `sync_receipts` | operationId、请求摘要、处理结果 | 防重复记课和同 ID 换内容 |
| 服务端 `sync_changes` | 按 cursor 的原子变更组 | 拉取分页不能截断一个变更组 |
| 服务端 `snapshots` / history | 完整投影和有限历史快照 | 与已提交逐条数据同步维护 |

本地触发器只捕获服务端声明支持的表/列；UPDATE 载荷没有变化时不入队。当前编辑时间是 `strftime('%s','now') * 1000`，实际只有秒级精度。同一秒内两次修改可能时间相同。

### 2.2 启动、重连与身份

1. 按正式地址和账号选择数据目录，打开数据库，读取本地缓存及同步状态。
2. 初始化会员/会话/版本状态，未完成核对前保持相应只读状态；已有缓存可先展示。
3. 无逐条基准时执行 bootstrap；首次版本不匹配、generation 变化进入恢复流程，不能静默覆盖本地。
4. 有基准时增量拉取；首个响应更新支持的 schema、keys、columns 和捕获触发器。
5. 依 cursor 拉取全部分页，每页至多 30 个原子变更组；逐组应用并更新 cursor。
6. 在会员、版本和快照替换确认允许时，启动路径尝试上传；目前该路径检查人工冲突，但缺少与后台相同的 `uploadPaused` 检查。
7. 恢复业务访问状态，建立 3 秒定时调度；另有路径采用 15 秒定时器。前台恢复、手动刷新、会员重新验证也会请求同步。
8. 查询/登记薪资主设备；如果本机是主设备，调度本地薪资计算。取得主设备资格目前没有直接解除 `waiting_primary` 的统一状态迁移。

**身份区别：** 本机 `sync_meta.writer_id` 是稳定工作区 ID，并作为设备头使用；服务端字段合并使用的是认证会话的 `sessions.writer_id`。每次登录 `issue()` 都生成新的会话 writer；服务端没有直接相信请求载荷中自称的 writer。两个 ID 不可混为一谈。

当前会话有效期为 24 小时；新的 PC 登录撤销旧 PC 会话，手机会话可以保留。因而来源变化不只发生在换设备，也会发生在重新登录。

### 2.3 后台同步调度

进入 `syncRecords()` 前检查：store 存在、非 busy/starting、快照替换已确认、非 importing/resolvingConflicts、组件仍挂载、无需重新登录。

- 普通请求遵守 `retryAt`；`force=true` 绕过时间退避，但后台路径不会直接绕过 `uploadPaused` 和人工冲突。
- 是否可上传由会员/只读条件、`sync_conflicts.isEmpty`、`!uploadPaused` 决定。
- 普通拉取约每 30 秒允许一次，3 秒调度使实际间隔常见约 33 秒；编辑器活跃时可推迟拉取。强制、忽略编辑器的受控路径例外。
- 可配置先拉后推；默认路径可先推后拉。一次调用中的 `mayPush` 在拉取之前计算，因此拉取改变状态后缺少立即重新评估门禁的统一机制。
- 上传外层最多 3 次循环，主要用于特定 422 关联修复；普通 receipt 处理后即 break，下一次定时器再尝试。
- 成功接收到冲突 receipt 仍走普通返回路径，`failures` 被清零、`retryAt` 被清零；冲突不是 HTTP 异常，所以不会使用网络错误退避。
- busy 在 finally 恢复；有表面状态改变才通知 UI。

### 2.4 封批、上传与本地确认

1. `prepare()` 优先返回未 blocked 的旧 pending，原样保持 operationId 和载荷。
2. 没有旧 pending 时，选择每条记录尚未封批的最后一次修改，排除已有在途旧批和人工冲突记录。
3. 与基线完全一致的冗余 journal 可清除；其余按当前逻辑一次组为大批次，未保存原业务事务 ID。
4. 请求携带 generation、operationId、records；记录含 table、key、baseVersion、row、变化字段 stamps。
5. `prepare()`、`sealRecord()` 自身不校验全局暂停；依赖上层调用者决定是否允许发送。
6. 正常确认清除对应已封批 journal/pending，更新基线；同一记录更晚的本地修改保留。
7. 拉取自己的已提交 operationId 也可确认丢失的 ACK，避免误生冲突。
8. 部分薪资 skipped 时只移除已确认部分，被跳过记录重新待提交，并设置全局暂停。

### 2.5 服务端请求门禁与业务接收顺序

HTTP 层先检查请求体大小/格式、登录、协议、平台一致性、设备时钟/服务器对时状态、限流、schema/版本可写性、会员等。不同接口门禁不同：pull 无会员写入要求，但它是 POST，仍走时钟核对；bootstrap 还有可写版本限制。

`pushSync()` 核心顺序：

1. 校验 operationId、records 非空且不超过 10000 条。
2. 开启事务，核对账号 generation。
3. 查已存在 receipt：摘要相同直接返回旧结果，不再写入；同 ID 不同内容返回 409。
4. 每条校验表、键、版本、重复项；协商视图不支持但服务器认识的表可忽略，完全未知表拒绝。
5. 非薪资主设备提交受保护薪资表时进入 skipped，原因 `not_primary`。
6. 使用服务端保存的 stamps 与传入变化字段合并：时间较新者优先；同时间 PC 优先于 phone；仍并列则 `E_FIELD_TIE`。
7. 检查时间字段组 `['start','end']`、`['scheduled_at','actual_start','actual_end']` 的保存来源是否一致，否则 `E_FIELD_GROUP`。
8. 检查删除墓碑、baseVersion、旧薪资分组限制，生成 conflicts。
9. 检查薪资合法性/封账、机构锁定与旧模式回退限制。
10. **有任意 conflicts，整批不提交**；客户端收到结构化冲突列表。相关 HTTP 响应通常是成功状态，不能只看 HTTP 码判断业务提交成功。
11. 无 conflicts 时，构造投影，检查字段及试听/奖励/课次和其他关联约束；关联不完整可抛 422，事务回滚。
12. 写 records、stamps、审计、snapshot、cursor、change group；按配置处理薪资；写 receipt 后提交。

当前默认薪资 authority 为 `client`，正常课次保存可返回 `pending_primary`。只有 `authority=server` 的分支才执行服务端规则复算和相关 `E_LESSON_UNPRICED` 校验；部分现有测试显式使用 server 模式。不能把这些测试分支直接当成线上当前配置。

### 2.6 冲突三方合并与循环

```mermaid
flowchart TD
  A[发送不可变操作] --> B{服务端结果}
  B -->|已提交| C[确认旧 journal 保留较新编辑]
  B -->|冲突列表| D{base local remote 能否三方合并}
  D -->|不能| E[记录人工冲突 封批 blocked]
  D -->|能| F[更新基线 写回合并值 重新入队]
  F --> G[记录一次无进展]
  E --> G
  G --> H{预算耗尽}
  H -->|否| A
  H -->|是| I[持久暂停上传 继续允许受控拉取]
  B -->|部分薪资跳过| J[保留跳过记录 并暂停]
  B -->|传输异常| K[保留未确认操作 等待恢复]
```

三方合并要求 base/local/remote 均非 null。某字段本地未改用 remote；远端未改或双方同值用 local；双方不同修改返回不能合并。

当前合并流程不按 `item.code` 分流。`_rebaseKeepingBatch()` 更新基线、删除该记录旧 journal、重新写入合并值，但没有保留原 `edited_at`；后续生成 stamps 时使用当前时间回填。这不是用户新编辑，却可能被赋予更新的优先级。

人工选择保留本地/远端会更新基线、重组原被拒批次；所有人工冲突清空后恢复上传。删除冲突不允许通过简单“保留本地”直接复活墓碑数据。

### 2.7 暂停预算、恢复与提示

| 条件 | 当前行为 |
|---|---|
| 同指纹连续无进展 5 次 | `no_progress` 暂停 |
| 指纹可变化，但无成功提交累计 8 次 | `no_progress` 暂停；并非按 operationId 单独计数 |
| 60 秒内计数 20 次 | 代码中存在该阈值，但普通路径下通常先触发 5/8 次；成功又会重置窗口，不能把它当作有效独立总请求限流 |
| 成功上传且未暂停 | 清连续/累计/窗口计数，再将窗口计数记为 1 |
| 已暂停再调用 noteAttempt | 直接返回，不处理“成功”重置 |
| 普通 pull | 不重置无进展预算，当前也不主动执行完整恢复判定 |
| 用户点安全重试 | `userResolved=true` 清暂停与计数，再调用上传；未实际检查问题是否解决 |
| 非主设备薪资被跳过 | `waiting_primary`；其他 skipped 为 `payroll_skipped` |
| 显示文案 | 只有 waiting_primary 有专用提示；其他暂停都可能显示“同步冲突反复出现” |

指纹取整个 journal 内容及人工冲突表的版本，不包含所有可自动合并记录的 `sync_base.version`、服务端具体错误码、时间组 stamps；同时包含可能无关的载荷变化。不能可靠代表“阻塞原因是否真正改变”。

恢复入口主要是人工解决、手动重试、成功非 pull 的 accept。仅远端相关版本变化、本地有效修改、取得主设备资格的事件没有完整连接恢复路径。普通刷新不是解决业务拒绝。

`discardUnsyncedLocalChanges()` 和部分基准清理路径清空四张同步表但未同时清理/换代 `sync_pause`；旧暂停有污染新基准的风险。

### 2.8 记课专用链路与未知提交状态

`LessonServerCommit.confirm()` → 单记录 `sealRecord()` → `/v2/lessons/complete`；404/405 才回退普通 push。

- 本地 pending 保存的是 `records:[...]` 格式，complete 实际发的是 `record:{...}` 格式。
- 两个服务端入口共用 receipt 表，却分别对各自完整输入计算摘要。
- complete 已成功而回执丢失后，后台 `prepare()` 返回原 pending，再走 push，可出现同 operationId 不同摘要的 409。先成功拉到自己的 ACK 时可以避开，但不是所有调度顺序都保证先拉。
- CloudClient 将网络超时转换为 `CloudFailure(status=0)`；上层另行捕获 `TimeoutException` 的提示不能覆盖所有实际超时路径。
- 某些 status=0 且包含“无法连接”的错误会让上层释放已封批操作。连接失败发生在发送前还是发送后，需要类型化区分；仅靠中文消息不能证明服务端未提交。

### 2.9 传输、错误、限流和只读

- 每次请求声明协议/平台/本地时间，按配置发送版本、schema、设备 ID；写请求在服务器时间凭据超过 4 分钟时先尝试 `/health`。
- 连接超时 8 秒，总请求超时 20 秒；客户端响应上限约 21 MiB，服务端普通请求上限 20 MiB。
- 401 要求重新登录；403 会撤回写入资格并刷新会员。当前把机构等业务级 403 与会员拒绝分开表达的能力不足，需看 code，而非只看状态码。
- status 0、408、429、5xx 视为暂时失败，退避约 2、4、8、16、32、60 秒；没有结构化 Retry-After 处理。前台恢复等 force 路径可能提前重新请求。
- 当前用户通用限流是 15 分钟 300 次，多个接口共享。若持续 3 秒一次 push，单 push 即约 300 次，叠加约 27 次 pull 和其他调用就超过预算。
- HTTP 异常只把 message/status 转成 CloudFailure，服务端 `code` 丢失；后续依赖字符串识别原因。
- 非法 JSON、断流、超限、断网各有传输处理，不应与业务 conflicts 共用恢复操作。
- 只读资格、允许本地编辑的短期离线状态、上传暂停不是同一状态；优化不能把暂停变成会员授权或绕过只读。

### 2.10 手机与外围流程边界

本次核对的 `mobile_store.dart` 主要从 `/v1/mobile/state`、`/v1/snapshot` 拉取并投影，注册通知 token；它不是与桌面完全相同的 journal 上传实现。因此，多设备写入是服务端能力与兼容场景，不代表当前手机界面一定可执行所有桌面编辑。

迁移、快照替换、退出账号、账号切换、机构删除、主设备切换会影响同步状态，必须作为状态机事件处理；本文不重写薪资算法、会员系统、全量备份格式或通知功能。

## 3. 不合理之处与保留项

| ID / 优先级 | 问题与证据 | 影响 | 优化方向 |
|---|---|---|---|
| F01 / P0 | 历史字段组要求同登录会话 writer；重新登录就换 writer（M02/M03） | 正常记课长期不能上传 | 以业务字段组原子修改及组版本校验，不以登录会话相等替代一致性 |
| F02 / P0 | complete 与 push 同操作不同外壳摘要（M07/M08） | 已保存却报拒绝、队列卡住；若错误重建 ID 还可能重复业务动作 | 固定 operationKind/目标接口；统一规范化操作定义，兼容旧 receipt |
| F03 / P0 | 未区分已拒绝与提交结果未知，中文消息决定释放操作（S） | 断线后可能错误提示未保存或改变幂等身份 | 类型化提交结果，未知状态保持原操作并查回执 |
| F04 / P1 | 只按值三方合并，不识别服务端 code（S/O） | 永久业务拒绝被当成可重试冲突 | 先分类再决定合并/等待/隔离/人工处理 |
| F05 / P1 | 秒级时间戳；同值同时间也拒绝（M05/M06/S） | 无效冲突、同秒编辑易碰撞 | 同值兼容；保留原编辑因果信息及操作内顺序，不能只改成当前毫秒 |
| F06 / P1 | rebase 丢 edited_at，发送时回填现在（S/O） | 旧修改被伪装成新修改，干扰多端优先级 | 原始意图、时间与合并元数据分离保存 |
| F07 / P1 | 全 journal 拼成大批，缺少业务事务边界（T/S/O） | 少数记录拖住大量无关修改 | 先建立事务/依赖分组，再隔离问题组；不任意拆课次薪资事务 |
| F08 / P1 | 全局 paused 与人工冲突门禁（S） | 非主设备薪资或一条人工冲突阻塞其他上传 | 按操作/业务组挂起，全局仅用于账户级门禁或系统性异常 |
| F09 / P1 | 恢复事件未接通；启动、prepare、后台门禁不同（S） | 不该恢复时能发送，该恢复时长期停住 | 一个调度入口、一个准入判定，拉取后重新计算 |
| F10 / P1 | 基准重置未清旧 pause，generation 仅记录未完整用于隔离（S） | 新基准继承旧暂停 | 事务性换代，状态绑定账号和 generation |
| F11 / P1 | 5/8 预算按全局状态，不跟踪具体原因；20 次窗口近乎冗余（T/P/S） | 误解进展、无关编辑影响预算 | 以阻塞操作/原因签名计数，单独设请求预算 |
| F12 / P1 | 冲突路径不退避，3 秒调度与共享 300/15 分钟额度不协调（P/S/O） | 冲突风暴继发 429，影响其他接口 | 有界重试、抖动退避、Retry-After、共享调度预算 |
| F13 / P1 | “安全重试”直接声明 userResolved（S） | 可反复清计数并制造下一轮失败 | 改为检查恢复条件/有限一次探测，不伪装已解决 |
| F14 / P1 | reason/code/冲突数量丢失，跳过薪资被错写为冲突（S/O） | 用户误判；无法对线上根因定案 | 保留结构化原因、操作级状态与脱敏证据 |
| F15 / P2 | 启动 pull 更新 schema，普通 pull 路径未同样应用声明（S） | 长会话可能继续旧捕获视图 | 安全边界统一刷新声明，在途封批保持原样 |
| F16 / P2 | 只发 cleanup 的空 records 操作与 push 非空约束不一致（S/M14） | 特定清理待办可稳定 400 | 明确独立维护操作契约；不能把空业务 push 当清理成功 |
| F17 / P2 | complete 路由向核心传默认视图，push 传协商 view（S） | 不同接口的兼容行为可能不一致 | 两入口使用同一协商契约，新增兼容测试 |

应保留：封账保护、非主设备不能写资金、墓碑不能隐式复活、关联完整性、同 ID 不允许改内容、账号/权限校验、事务原子性、人工确认云端替换、旧 schema 不覆盖未知列。这些拒绝本身合理；问题通常在错误分类、恢复和阻塞范围。

## 4. 已执行验证与可复现输入

### 4.1 现有测试

本次服务端 **46 项通过**，Flutter **86 项通过**。这是当前行为验证，不等于 F01—F17 已修复；部分测试恰好规定了有缺陷的字段组行为。

```powershell
# 工作目录 D:/teacher-time-manager
node --test --test-reporter=spec server/test/field-merge.test.mjs server/test/protocol-session.test.mjs server/test/protocol-routes.test.mjs server/test/record-sync.test.mjs server/test/payroll-device.test.mjs server/test/sync-schema.test.mjs server/test/trial-session-sync.test.mjs server/test/institution-deletion.test.mjs server/test/salary-ledger.test.mjs

# 工作目录 D:/teacher-time-manager/app_flutter
& 'D:/flutter/bin/flutter.bat' test --no-pub --reporter expanded test/sync_progress_guard_test.dart test/record_sync_store_test.dart test/sync_capture_safety_test.dart test/sync_conflict_guide_test.dart test/cloud_client_test.dart test/cloud_membership_test.dart test/cloud_workspace_test.dart
```

Flutter 首次在 SDK 缓存锁访问阶段没有输出，结束该次尝试后，通过执行环境授权运行同一测试命令成功。未改 SDK、未删除锁、未终止其他测试进程。

### 4.2 额外真实函数模拟 M01—M18

在命令进程中调用实际导出函数，未创建产品/测试源码文件。服务实例仅使用独立临时目录中的合成账号，关闭后确认路径在临时目录内并清理。

时间组公共输入：scheduled_at 有值，actual_start/actual_end 初始 null，三项保存 stamp 时间 100、PC、writer=session-A。记课只为 actual_start、actual_end、status 提供时间 200 的 stamp；排课时间值不变。

| ID | 输入变化 | 实测结果 |
|---|---|---|
| M01 | writer 仍为 session-A | 接受记课字段合并 |
| M02 | 同一业务输入，writer 换 session-B | `E_FIELD_GROUP` |
| M03 | session-B 重试 5 次，时间逐次增大 | 5 次都 `E_FIELD_GROUP` |
| M04 | 合成输入连 scheduled_at 也提供同一新 stamp | 接受；只证明分支，**不是允许给真实旧字段强行改时间** |
| M05 | 同 writer、同时间、同值 | `E_FIELD_TIE` |
| M06 | 同 writer、同时间、不同值 | `E_FIELD_TIE` |
| M07 | complete 成功后同接口同 ID 同内容重试 | 返回相同 receipt |
| M08 | M07 后同 ID 改走 records 外壳的 push | 409，重复操作内容不一致 |
| M09 | 非主设备写薪资 | skipped=`not_primary` |
| M10 | 主设备 amount_fen 为 1.5 | skipped=`amount` |
| M11 | 主设备账本引用不存在课次 | skipped=`source` |
| M12 | 删除受保护账本行 | skipped=`append_only` |
| M13 | 修改 settled 行金额 | skipped=`sealed` |
| M14 | 空 records | 400 |
| M15 | 10001 条 records | 400 |
| M16 | 同批重复键 | 400 |
| M17 | 错误 generation | 409 |
| M18 | 完全未知表 | 400 |

M07—M18 使用 `createService`、`bootstrapSync`、`claimPayrollDevice`、`completeLesson`、`pushSync`；为隔离同步行为关闭服务端薪资复算。该模拟不证明真实薪资计算正确。

### 4.3 状态模型 P01—P09

这 9 项用源码对应的计数模型或请求预算模型验证，不冒充 Dart/HTTP 端到端执行。

| ID | 场景 | 结果 |
|---|---|---|
| P01 | 同指纹失败 5 次 | 暂停 |
| P02 | 指纹交替失败 8 次 | 暂停，连续计数可仍为 1 |
| P03 | 每两分钟失败一次、指纹每次变化，累计 8 次 | 仍暂停，时间流逝不清累计预算 |
| P04 | 4 次失败后成功 | 连续/累计归零，窗口计数为 1 |
| P05 | 极短时间连续成功 100 次 | 窗口反复归为 1，20 次阈值不构成总限流 |
| P06 | 三轮“清计数→原样重试 5 次” | 三轮均再次暂停 |
| P07 | 已暂停后只调用 noteAttempt(success) | 不自动解除暂停 |
| P08 | 207 条可接受 + 1 条冲突 | 按当前整批策略，提交 0 条 |
| P09 | 15 分钟持续 3 秒 push + 33 秒 pull | 约 327 次，已超过共享 300 次额度，尚未计其他接口 |

## 5. 场景覆盖清单：当前结果与优化验收

除注明待验收外，当前结果均有前述证据；T 为对应既有测试集合，不表示每行都有独立同名测试。

| 编号 | 场景 | 当前结果/证据 | 优化后要求 |
|---|---|---|---|
| C01 | 普通本地新建/修改，云端未变化 | 正常提交，T | 一个业务动作一次确认 |
| C02 | 本地业务事务回滚 | journal 一并回滚，T | 不产生幽灵待同步项 |
| C03 | 旧 ACK 到达前又有本地新编辑 | 新编辑保留，T | 只确认旧操作覆盖的 seq |
| C04 | push 已保存、回执丢失，同 push 重试 | receipt 幂等，T | 不重复写业务或金额 |
| C05 | 拉取到自己的 operationId | 清对应 pending，T | 保留较新编辑 |
| C06 | complete 回执丢失后后台 push | 409 摘要不一致，M08 | 固定路由恢复，结果一致 |
| C07 | 两端修改不同普通字段 | 三方合并重排队，T | 有界重试、保留原编辑意图 |
| C08 | 两端同字段不同值 | 人工冲突，T | 展示差异，仅暂停相关业务组 |
| C09 | 一个批次同时含可合并和人工冲突 | 整批不提交并保持关联，T | 不丢合法行为，按事务边界隔离 |
| C10 | 云端删除、本地修改 | 墓碑冲突，T | 人工处理，不能暗中复活 |
| C11 | 接受墓碑版本后再上传非空记录 | 仍冲突，T | 保持保护；恢复必须是明确业务操作 |
| C12 | 缺 base 的同键新建 | 不能普通三方合并，S/T | 明确 ID 冲突，不能无限自动重试 |
| C13 | 同会话正常记课 | 可接受时间组，M01 | 保持 |
| C14 | 同设备重新登录后记课 | 可能时间组拒绝，M02 | 会话变化不改变业务一致性 |
| C15 | 换设备只修改时间组一部分 | E_FIELD_GROUP，T/M | 按原子业务意图比较整组，不简单用 writer 历史判断 |
| C16 | 同时间同值同来源 | E_FIELD_TIE，M05 | 视为兼容，不反复拒绝 |
| C17 | 同秒同设备两次不同编辑 | 秒级 stamp 易并列，S/M06 | 有确定的设备内次序；真正跨源并发显式解决 |
| C18 | PC/phone 同时间不同值 | 当前 PC 胜出，T | 兼容既有规则；改策略需业务批准 |
| C19 | 永久分组拒绝反复重试 | 无进展，M03 | 首次分类后停止该组自动重传 |
| C20 | 自动 rebase 原时间丢失 | 本机有 edited_at=null，O/S | 不把旧动作重标为现在 |
| C21 | 同指纹 5 次、变化指纹 8 次 | 暂停，T/P | 操作级预算与原因有关 |
| C22 | 相隔很久但一直无成功 | 预算仍累计，P03 | 明确衰减/相关变化规则，不靠重启重置 |
| C23 | 普通 pull 或无关刷新 | 不解除暂停，T/S | 保持；只有相关事件能触发恢复评估 |
| C24 | 相关远端记录变化 | 当前恢复入口不完整，S | 重新取证、重算原因，再允许有界尝试 |
| C25 | 无关记录本地修改 | 全 journal 指纹会变，S | 不应释放不相关阻塞组 |
| C26 | 点击安全重试但问题未变 | 可再暂停，P06/O | 显示原因；最多一次探测，冷却内合并重复点击 |
| C27 | 重启已有暂停 | 数据库保留暂停，T；启动门禁不统一，S | 启动与后台统一；不靠重启绕过 |
| C28 | 人工保留本地或远端 | 更新基线、重组批次，T | 相关组恢复；只读保护恢复原状态 |
| C29 | 选择云端副本重建基准 | 四表重置未含 pause，S | 备份与确认后原子换代；不遗留旧暂停 |
| C30 | 非主设备上传薪资 | not_primary，T/M09 | 等待薪资通道，独立业务组仍可同步 |
| C31 | 后来取得主设备资格 | 调度计算但无统一恢复，S | 核验 epoch/资格后恢复该等待原因 |
| C32 | 主设备切换时 cursor 落后 | 409，T | 先同步完整资料，再切换；不清除队列 |
| C33 | 金额非整数分或来源缺失 | amount/source，M10/M11 | 明确业务错误，保留修改供修复 |
| C34 | 删除账本/改已结算金额 | append_only/sealed，T/M12/M13 | 保留保护，走冲正/调整流程 |
| C35 | 混合 accepted 与 payrollSkipped | 局部确认 + 全局暂停，S/T | 明确各组结果，不能标整批失败/成功 |
| C36 | 正常课次保存、等待主设备算薪 | pending_primary，T | “课次已保存，金额待核算”，不冒充失败 |
| C37 | 服务端计薪模式无法定价 | 回滚记课、E_LESSON_UNPRICED，T | 维持业务原子性；区分 authority |
| C38 | 新建/加入已禁用旧分组 | E_GROUP_CLOSED，T | 迁移/业务引导，不自动重试 |
| C39 | 向锁定机构新增/转入课次 | E_INSTITUTION_LOCKED，T/S | 解释锁定，允许规则明确授权的冻结旧课次 |
| C40 | 规则机构改回旧算法、已退出机构复活 | E_LEGACY_INSTITUTION，S | 保持拒绝并给可行入口 |
| C41 | 删除排课但未清课次关联 | 422 整批回滚，T | 在同业务事务补齐关联，不删课次/工资 |
| C42 | 试听、奖励等引用不合法 | 数据校验拒绝，T | 定位关联记录，保证稳定 ID |
| C43 | 无效 operationId/key/版本/重复记录 | 400，S/M16 | 客户端预检，服务器仍做最终校验 |
| C44 | 空操作、10001 条、超 20 MiB | 400/413，S/M14/M15 | 受控组批；单大事务有专门处理，不能直接切碎 |
| C45 | 同 operationId 内容不同 | 409，T/M08 | 保留防护，不用新 ID 掩盖未知状态 |
| C46 | generation 错、cursor 越界 | 409 恢复基准，T/M17 | 先备份并核对，不自动 reset |
| C47 | 新 schema/旧客户端未知列 | 视图保护，T | 未知列不得覆盖；两接口同视图 |
| C48 | 客户端完全未知表 | 400，M18 | 不发不支持表；不要与旧视图忽略混淆 |
| C49 | 长会话服务端 schema 改变 | 普通 pull 声明刷新不完整，S | 在安全点更新捕获；不改变在途请求 |
| C50 | 无登录、过期、另一个 PC 登录 | 401/只读，T | 引导登录；保留未知提交操作 |
| C51 | 会员失效/明确禁止写入 | 403/只读，T | 不借重试恢复权限 |
| C52 | 旧协议/不支持版本 | 426，T | 明确兼容状态；不新增强制升级门槛 |
| C53 | 时差正好 5 分钟/超 5 分钟 | 边界允许/拒绝，T | 对时与业务冲突分开 |
| C54 | 对时信息过期或缺失 | E_CLOCK_STALE，T | 先刷新时间，仍不改业务操作 |
| C55 | 发出后连接断开/超时 | 可能提交未知，T/S | 保留同 ID 同内容同接口；查询回执 |
| C56 | 确认请求尚未发送即失败 | 传输失败，T | 可重试，不能混成业务冲突 |
| C57 | 408/5xx | 暂时失败，S | 指数退避；未知结果先幂等确认 |
| C58 | 429/多个接口共享限流 | 退避但不识别 Retry-After，S/P09 | 账号级调度冷却；读写预算协调 |
| C59 | 非 JSON、断流、超大响应 | CloudFailure，S | 保留 pending；不能当成服务器确认拒绝 |
| C60 | 正在编辑/导入/人工解决/前台恢复 | 多处门禁，T/S | 统一准入，前台恢复不绕过限流与业务暂停 |
| C61 | 两次同步入口同时进入、记课与后台重叠 | busy 只覆盖部分入口，S | 统一操作队列、每操作 single-flight；待新增组合验收 |
| C62 | 崩溃于封批、发送、提交、清理各阶段 | 当前有部分幂等覆盖，T/S | 四处故障注入，恢复后不丢不重；待验收 |
| C63 | 附件格式、仅本地设置、用户壁纸误上传 | 服务端相关校验，S | 本地预检及专用错误，不通过删用户资料解决 |
| C64 | 手机拉取与通知注册 | 独立投影链路，S | 读版本正确；不假定手机已实现桌面上传队列 |

## 6. 优化后的统一状态模型

### 6.1 分开三个维度

- **访问资格：** 可写、会员只读、认证失效、协议不兼容、基准恢复中。
- **传输状态：** idle、sending、commitUnknown、backoff、offline。
- **业务操作状态：** queued、confirmed、waitingRemote、waitingPrimary、needsResolution、rejectedPermanent。

不能用一个 `blocked/paused/status` 字符串同时承载三者。登录成功只恢复访问资格，不自动认定资金或字段冲突已解决。

```mermaid
stateDiagram-v2
  [*] --> queued
  queued --> sending: 准入通过且预算允许
  sending --> confirmed: 有效提交回执
  sending --> commitUnknown: 发送后断线或响应不可信
  commitUnknown --> confirmed: 同操作回执或自己的变更组
  commitUnknown --> sending: 原接口原操作幂等重试
  sending --> waitingRemote: 可恢复版本变化
  waitingRemote --> queued: 相关远端变化并合并成功
  sending --> waitingPrimary: 薪资资格不满足
  waitingPrimary --> queued: 核验新主设备资格
  sending --> needsResolution: 同字段或业务组冲突
  sending --> rejectedPermanent: 业务规则不允许
  needsResolution --> queued: 用户完成具体解决
  rejectedPermanent --> queued: 业务条件实质改变
  sending --> backoff: 明确可重试的暂时失败
  backoff --> queued: 到达允许时间
```

### 6.2 唯一准入判定

拟新增纯接口 `SyncDecision evaluateSync(SyncContext context, SyncOperation operation, DateTime now)`；结果为 send、pullOnly、waitUntil、needsUser、queryReceipt 之一，并附稳定 reason。

所有入口调用同一判定：启动、定时器、前台恢复、手动刷新、记课确认、迁移前同步、主设备切换、故障恢复。发送前再次检查账号/generation/资格；pull 应用后重新计算，不沿用旧 mayPush。

未知提交操作只能查回执或原样重试，不允许先合并改内容再重发。只读时允许保存内部诊断/确认状态的受控事务，不允许借此开放业务表写入。

## 7. 操作、字段组、时间与兼容契约

### 7.1 持久操作身份

拟定义 `SyncOperation`：operationId、operationKind、route、generation、transactionGroupId、schema、sealedBody、createdAt、state、attemptCount、nextEligibleAt。

- operationKind 至少区分普通同步和记课；已有 pending 必须迁移为可判定的 legacy 类型，不能无依据猜已发送接口。
- 未发送 queued 可以重新封装；已发送或 commitUnknown 的 sealedBody 不可变。
- 优先将旧 pending 的重试固定到原入口；新协议按业务操作规范化请求而非按 HTTP 外壳区分身份。
- 已存在 receipt 保留原摘要校验；兼容层必须能识别旧 complete/push 外壳，并在业务内容完全相同且已验证归属时返回相同结果。内容不同仍拒绝。
- 拟新增只读操作状态查询，使用当前账号和 operationId；必须明确 unknown、committed、definitelyRejected，查询不存在不能在并发提交期间直接解释为永远未提交。
- 服务端查询及客户端重试必须考虑并发正在执行的事务；不以“查不到”立即生成新 ID。

### 7.2 用业务原子组替代会话来源相等

拟定义组：排课范围（开始/结束）、实际授课范围（实际开始/结束/状态）；`scheduled_at` 与实际授课范围的关联按业务规则验证，不再把三项历史 writer 全相等当作唯一合法条件。

新客户端提交 `fieldGroupChanges`，每组含 groupName、baseGroupVersion、完整组值、用户动作 ID。服务器验证组版本和完整业务约束；组版本匹配时作为一次原子动作应用。跨组关系通过业务验证，不通过伪造相同来源满足。

并发策略：

1. 同值视为兼容，不产生 E_FIELD_TIE。
2. 同设备明确的后续操作用持久动作顺序区分；不能仅凭同秒时间判断无法合并。
3. 不同设备真正并发且值不同，保持明确冲突；不偷偷用随机 ID 大小决定用户数据。
4. 对普通非金额字段，保持现有可兼容的字段合并规则；资金、封账、删除使用专门业务规则。
5. 登录会话只承担认证审计；稳定 actor 必须由服务端认证关联，不能直接信任客户端自报设备头来取得权限。
6. 原始 editedAt/动作顺序永不因 rebase 改成现在；合并时间、发送时间单独记录。

旧客户端兼容：服务端对旧格式执行明确的三方/业务组检查。仅在能确认基准与未修改字段兼容时补足组语义；有真实并发时返回可解释冲突。不能无条件给全部组字段盖新时间，也不能简单去掉时间组校验。

### 7.3 能力协商

通过 bootstrap/pull 的可选能力字段声明 groupedFields、typedErrors、operationStatus、transactionGroups；旧客户端忽略新增字段仍能按已有路径工作。两种记课/同步接口使用相同协商视图。

不能提高最低同步版本来代替兼容设计。已有协议不兼容处理保持，但本方案不新增强制升级。

## 8. 重试、隔离、预算与恢复规则

### 8.1 错误分类表

| 分类 | 例子 | 自动动作 | 用户动作 |
|---|---|---|---|
| commitUnknown | 发送后超时、回执不完整 | 原操作查询/幂等重试，保持身份 | 查看确认进度，禁止重复记课误导 |
| transient | 明确临时不可用、429 | 退避和账号冷却 | 可查看原因，不能无限点穿冷却 |
| versionConflict | 普通记录版本变化 | 先拉相关信息，安全合并一次后重评估 | 真正同字段冲突再选择 |
| groupConflict | E_FIELD_GROUP、新组版本冲突 | 停相关组，不盲目重写 stamps | 展示排课/实际上课差异 |
| permanentBusiness | sealed、append_only、E_GROUP_CLOSED、锁定机构 | 停相关操作，保留本地 | 调整/冲正/迁移等合法入口 |
| waitingPrimary | not_primary/pending_primary | 等待资格或主设备结果 | 显示主设备状态，不默认抢主设备 |
| authentication/access | 401、会员资格拒绝 | 停写，保留队列 | 登录/恢复资格 |
| baseline/schema | generation/cursor/协议问题 | 保留数据，进入专门恢复 | 备份后确认，不能泛化为冲突选择 |
| invalidRequest | 400、413、非法关联 | 停问题组，诊断预检 | 修正输入或由软件修复组批 |

### 8.2 建议预算：明确为待实施参数

- 正常编辑采用 500ms 合并调度，优先事件触发；空队列不进行无意义 push。
- 同操作可恢复冲突最多自动重试 3 次，每次必须重新验证原因；永久业务拒绝自动重试 0 次。
- 传输退避 2、4、8、16、32、60 秒并加入 0—20% 抖动；有 Retry-After 时不得早于该时间。
- 客户端账号预算暂定最多 240 次/15 分钟，给服务器 300 次总额度留余量；所有会话内相关接口由统一调度协调。多设备仍由服务端最终限流，不能认为每端各 240 次一定安全。
- 无变化 pull 维持约 30 秒，429 后服从账号冷却；有需要的前台拉取受预算约束。
- 同一阻塞原因签名不变时，手动探测最多一次/60 秒；不得重置长期失败历史。新有效编辑属于新的业务意图，但不能解除无关操作阻塞。
- 参数以压力模拟验证后调整；不得仅通过提高上限消除提示。

### 8.3 隔离必须尊重事务边界

记录本地业务 transactionGroupId 和依赖关系后，才可把互不依赖的组分别提交。课次及必须同次保存的关联数据不可任意拆分，薪资账本保护不可绕过。

旧队列无法可靠恢复原事务边界时，保持保守整组处理，先诊断；不能为了尽快“同步成功”按行二分盲试或丢弃错误行。

### 8.4 恢复事件

相关远端组版本变化、用户真正修改冲突字段、完成冲突选择、主设备资格经服务器确认、权限恢复、限流期满、基准换代，都调用统一恢复评估。

每次评估记录旧原因、新证据、是否准入。普通刷新、无关数据变化、重启、登录成功本身不能清掉业务阻塞。

旧 generation 的 pause 在获授权的基准替换事务中转为历史诊断，不继续控制新基准。账号切换不共用状态；取消替换必须完整保留旧状态。

## 9. 用户界面与诊断

### 9.1 用户看到的状态

| 状态 | 建议文案/动作 |
|---|---|
| 少数业务组冲突 | “有 2 项修改需要处理，其余修改继续同步。”仅在隔离机制确实生效后显示 |
| 整批仍受保护 | “本批修改暂未同步，包含 2 项待处理问题。”显示实际批次大小和问题数 |
| 等待主设备 | “课次已保存，部分薪资等待主设备核算。”分别显示已保存与未确认部分 |
| 未知提交结果 | “正在确认是否已保存，请勿重复记课。” |
| 限流 | “同步请求较多，将于 HH:mm:ss 后继续。” |
| 封账/锁定 | 显示具体业务原因及合法操作入口，不显示泛化“安全重试” |
| 无法自动归类 | “上传暂缓，本地修改已保留。”附脱敏诊断编号 |

“安全重试”改为“检查并重试”，先查询相关状态；如果原因没变，说明为什么不能继续。不要把用户点击等同于 `userResolved=true`。

### 9.2 最小诊断契约

事件字段：event、timeUtc、appVersion、buildId/sourceRevision、operationKind、脱敏 operationCorrelation、generationCorrelation、batchRecordCount、conflictRecordCount、acceptedCount、skippedCount、reasonCode、tableName、字段组名、attempt、nextEligibleAt、stateBefore/stateAfter、trigger。

记录原始业务值、学生姓名、金额明细、token、完整账号 ID 均不属于默认诊断。记录标识使用不可反查的本地相关编号；对外导出按最小必要字段生成。

重大状态迁移不被高频采样吞掉；普通空 pull 可聚合。保留当前限长/轮换能力，同时记录因采样丢弃的事件数。诊断写入失败不能阻断业务。

### 9.3 本次真实根因闭环所缺证据

只读核对两条重点课次的云端 version、时间字段组 stamps、当前会话/历史 writer 关联，以及拒绝结果中的 code；输出只需差异类别和相关编号。若无法从历史服务日志取得，后续经授权增加脱敏诊断并在隔离副本复现，不能为了抓包直接反复上传真实队列。

不要在缺证据时把“可能 E_FIELD_GROUP”升级为“已经确定线上就是它”；同样不要因为本机人工冲突表为空就说没有冲突。

## 10. 故障注入与优化后验收矩阵

下列为待执行验收；当前 132 项通过不能替代它们。

| 注入点 | 必须验证的结果 |
|---|---|
| 业务提交后、封批前崩溃 | journal 完整，恢复后只上传一次 |
| 封批后、发送前崩溃 | 恢复原 operationKind/route/body |
| 服务端事务提交前断开 | 原操作可重试，无半提交 |
| 服务端已提交、ACK 丢失 | 同接口和后台恢复都返回同结果，无重复金额 |
| ACK 收到、本地确认中崩溃 | accept 本地原子回滚/重放正确 |
| 网络响应延迟且用户又编辑 | 旧 ACK 不覆盖新编辑；组版本更新正确 |
| 记课与后台并发 | 一操作仅一个实际发送；其他操作按依赖有序 |
| 登录会话变化但设备未变 | 不产生时间组来源假冲突 |
| 主设备资格在发送前后改变 | 云端资格为准，受影响账本等待，课次结果不被误判 |
| partial skipped + later own pull | 只清确认项，被跳过项保留且分类准确 |
| 10001 条队列和单事务超限 | 能分的按事务分；不能分的明确受阻，不无限 400/413 |
| 连续 429、前台恢复、连续点击重试 | 不提前于冷却截止发请求，不请求风暴 |
| 已暂停后远端真正解决/无关编辑 | 前者有证据恢复，后者不恢复 |
| 旧 pause + 新 generation | 受控换代后不污染；取消恢复不丢原状态 |
| 新旧客户端/服务端交叉 | 无强制升级要求；未知列不丢，操作回执一致 |
| 只读/会员过期/登录失效 | 不出现通过诊断或恢复动作写业务数据的旁路 |

## 11. 文件职责与拟定接口

以下为实施时的文件清单，**本次没有创建这些产品/测试文件**。

| 文件 | 责任 |
|---|---|
| `app_flutter/lib/domain/services/sync_operation.dart`（拟新增） | SyncOperation、SyncIssue、结果/状态等纯模型 |
| `app_flutter/lib/domain/services/sync_policy.dart`（拟新增） | evaluateSync、classifyIssue、恢复与预算纯规则 |
| `app_flutter/lib/domain/services/record_sync_store.dart` | 持久操作、业务事务组、原始编辑元数据、接受回执/换代原子性 |
| `app_flutter/lib/domain/services/sync_progress_guard.dart` | 从全局盲计数迁移到操作/原因预算；兼容现有表 |
| `app_flutter/lib/data/remote/cloud_client.dart` | 保留 code、Retry-After、发送阶段/提交未知信息，不把业务失败变成文本猜测 |
| `app_flutter/lib/domain/services/lesson_server_commit.dart` | 记课持久路由、未知提交状态、同操作确认 |
| `app_flutter/lib/official/cloud_workspace.dart` | 正式调度接线、权限/生命周期/恢复事件、状态 UI；不在公共层加入正式云服务依赖 |
| `app_flutter/lib/domain/services/workspace_diagnostics.dart` | 脱敏诊断契约及状态迁移日志 |
| `server/src/protocol-session.mjs` | 相同值兼容、会话与业务 actor 分工，不削弱认证 |
| `server/src/record-sync.mjs` | 操作规范化、字段组版本、结构化问题、幂等与原子写入 |
| `server/src/server.mjs` | 能力协商、操作查询路由、typed error、限流响应、两入口视图一致 |
| `server/src/payroll-device.mjs` | 主设备资格/epoch 的恢复信号；不放宽账本权限 |
| `server/src/sync-schema.mjs` | 增量能力和旧视图兼容，避免最低版本强制门槛 |

接口约定（在实施前固定，不允许各模块各造一套）：

- `SyncDecision evaluateSync(SyncContext context, SyncOperation operation, DateTime now)`：只返回决策，无网络/数据库副作用。
- `SyncIssue classifyIssue(SyncResponse response)`：保留 code、scope、提交结果、可重试条件，不靠中文字符串。
- `Future<SyncOutcome> dispatchOperation(SyncOperation operation)`：统一发送入口，按持久 route/body 执行，single-flight。
- `void applyOutcome(SyncOperation operation, SyncOutcome outcome)`：本地原子持久化确认/等待/失败，不能删除较新 journal。
- `void reevaluateBlocked(SyncRecoveryEvent event)`：仅评估事件影响的操作；事件须包含账号/generation 及相关组版本或资格证据。
- 服务端 `normalizeOperation(input, kind)` 与 `lookupOperation(userId, operationId)`：规范化不绕过旧 receipt 校验，查询不泄露其他账号操作。

`SyncResponse` 包含 HTTP 状态、服务端 code、业务 receipt、传输阶段、retryAfter；`SyncOutcome` 至少区分 committed、partiallyCommitted、definitelyRejected、commitUnknown、deferred。模型名称可按项目现有类型调整，但字段语义不可丢失。

为避免实现时产生第二套含义，输入模型还须包含：

- `SyncContext`：当前账号相关编号、generation、访问资格、schema/能力、主设备资格及 epoch、编辑/导入/恢复占用状态、在途 operationId 集合、账号限流截止时间。
- `SyncIssue`：code、scope（账号/操作/业务组/记录）、相关组编号、服务端版本或资格证据、retryable、requiredAction；不能把中文文案当作唯一持久标识。
- `SyncRecoveryEvent`：事件类型、账号/generation、受影响组、相关版本或资格前后值、发生时间。没有证据的“刷新”不得构造“用户已解决”事件。
- `SyncDecision`：动作、reasonCode、最早允许时间、需要查询的 operationId 或相关组。只读决策函数不直接清队列或发请求。
- `SyncOutcome`：操作 ID、结果类别、已确认记录、跳过记录及原因、远端版本、是否还有未知提交部分。更新本地状态必须验证响应属于当前操作及 generation。

## 12. 分阶段实施任务

每项均按“失败回归 → 最小修复 → 定向通过 → 集成验证”执行。提交/合并仅在授权允许时进行，不因本节出现“实施”字样获得授权。

### Task 1：诊断与错误分类（F04、F14）

**Files:** 修改 CloudClient、workspace_diagnostics、cloud_workspace；新增 sync_operation/sync_policy 和对应测试。

**Interfaces:** 消费原响应；产出 SyncResponse、classifyIssue、稳定 reasonCode。

- [ ] 新增 `preserves_server_code_and_retry_after`：HTTP code/message/status/Retry-After 完整保留。
- [ ] 新增 `reports_batch_and_conflict_counts_separately`：208 条中 2 条冲突时两个计数分别为 208/2。
- [ ] 新增 `payroll_skip_is_not_version_conflict`：sealed/source/not_primary 各有准确状态和文案。
- [ ] 新增 `diagnostics_redacts_business_payload`：日志不出现姓名、令牌、原始记录值。
- [ ] 实现分类和诊断，不改变已有提交规则；运行 cloud_client、record_sync_store 和新增诊断测试。

### Task 2：持久操作与未知回执（F02、F03）

**Files:** record_sync_store、lesson_server_commit、CloudClient、server/record-sync、server/server；对应客户端和服务端测试。

**Interfaces:** 使用 Task 1 结果；产出持久 SyncOperation、dispatchOperation、applyOutcome、lookupOperation。

- [ ] 把 M07/M08 变成跨客户端/服务端失败回归：complete 已提交、ACK 丢失、后台恢复必须确认同一操作。
- [ ] 新增 `timeout_after_commit_keeps_sealed_operation`：不删除 body，不换 ID，不提示“没有保存”。
- [ ] 新增 `same_id_different_business_content_still_rejected`：修复外壳兼容不能放过真实换内容。
- [ ] 新增 `pending_operation_migration_is_restart_safe`：旧 pending 转换和重启均保留可恢复信息。
- [ ] 实现持久路由/类型和只读状态查询；完整执行故障注入的发送/提交/ACK 四阶段。

### Task 3：字段组与因果信息（F01、F05、F06）

**Files:** protocol-session、record-sync、record_sync_store、新增字段组测试。

**Interfaces:** 使用 SyncOperation；产出 fieldGroupChanges/baseGroupVersion 和兼容解码。

- [ ] 新增 `same_device_relogin_can_complete_unchanged_schedule`，复现 M02 并要求成功。
- [ ] 新增 `equal_value_equal_stamp_is_compatible`，复现 M05 并要求不产生冲突。
- [ ] 新增 `same_second_local_edits_keep_order`、`rebase_keeps_original_edit_time`。
- [ ] 新增 `concurrent_group_edit_is_not_silently_overwritten`，真实两端冲突仍需解决。
- [ ] 新增 `legacy_partial_group_preserves_untouched_remote_values`，禁止给未知旧值盲目重盖时间。
- [ ] 实现业务原子组规则，保留资金/墓碑校验；执行 field-merge、protocol、record-sync 及客户端组测试。

### Task 4：统一调度、暂停与恢复（F09、F10、F11、F13）

**Files:** sync_policy、sync_progress_guard、record_sync_store、cloud_workspace、lesson_server_commit。

**Interfaces:** 消费上述持久操作；实现 evaluateSync、reevaluateBlocked；所有调用源只触发统一调度。

- [ ] 新增 `startup_respects_existing_pause`、`pull_recomputes_push_admission`、`manual_retry_does_not_claim_resolution`。
- [ ] 新增 `relevant_remote_change_rechecks_only_affected_group`，无关修改不得解除阻塞。
- [ ] 新增 `confirmed_generation_replace_retires_old_pause`，备份失败/取消时旧状态完整保留。
- [ ] 新增 `readonly_recovery_does_not_unlock_business_tables`，验证 query_only 的恢复和异常路径。
- [ ] 新增 `lesson_and_background_share_single_flight`，防并发操作身份分叉。
- [ ] 实现状态持久化与统一门禁，跑 workspace 和状态机 tests，不删除全局保护后裸奔。

### Task 5：事务分组与薪资等待隔离（F07、F08）

**Files:** record_sync_store、本地业务事务入口、cloud_workspace、payroll-device、相关迁移和测试。

**Interfaces:** 产出 transactionGroupId/依赖组；消费操作级状态和主设备资格事件。

- [ ] 新增 `unrelated_group_uploads_while_one_group_conflicts`，同时证明依赖组不被拆散。
- [ ] 新增 `non_primary_payroll_wait_does_not_block_independent_course_edit`。
- [ ] 新增 `primary_claim_rechecks_waiting_primary`，确认资格后恢复，不主动抢占设备。
- [ ] 新增 `legacy_queue_without_boundaries_remains_conservative`。
- [ ] 新增 `partial_receipt_confirms_only_accepted_records` 和跨主设备 epoch 变化测试。
- [ ] 实现分组与隔离，保留课次/账本事务性；运行 payroll-device、record-sync、salary 相关回归。

### Task 6：限流、批量边界、兼容与清理（F12、F15、F16、F17）

**Files:** CloudClient、sync_policy、cloud_workspace、server/server、record-sync、sync-schema。

**Interfaces:** 消费 typed error 与调度状态；产出 Retry-After、能力声明、显式维护操作契约。

- [ ] 新增 `shared_account_budget_survives_foreground_resume`、`manual_retry_respects_retry_after`。
- [ ] 新增 10001 条和 20 MiB 边界测试，证明只在可拆事务边界分批。
- [ ] 新增 `cleanup_only_has_explicit_supported_operation`，不能空 records 无限 400。
- [ ] 新增 `regular_pull_refreshes_schema_without_mutating_pending_body`。
- [ ] 新增 `complete_and_push_use_same_negotiated_view` 和四种新旧端组合测试。
- [ ] 实现协调预算和兼容入口，不提高最低同步版本，不默认启用服务端薪资 authority。

### Task 7：UI 与线上证据闭环

**Files:** cloud_workspace、同步冲突 UI、workspace_diagnostics、测试。

**Interfaces:** 仅消费结构化状态，不自行生成第二套恢复逻辑。

- [ ] 根据第 9 节实现可操作文案；已保存、未保存、待核算、结果未知必须不同。
- [ ] 状态列表能定位问题业务组，显示批次数/冲突数，不向用户展示内部凭据或无关技术细节。
- [ ] 用脱敏副本或经授权只读云端证据核对本次两条课次；记录实际 code，关闭或修正 E_FIELD_GROUP 假设。
- [ ] 已修复记录恢复后确认其他积压组真实提交，而非仅隐藏 banner 或清空计数。

### Task 8：正式集成、运行路径与发布验收

**Files:** 本次已只读确认 `app_flutter/tool/build-updatable.ps1` 默认 CloudUrl 为 `https://api.teacherdesk.top`，执行 `flutter build windows --release --no-pub` 并传入 `TTM_CLOUD_URL`，未指定其他 target，使用默认 `lib/main.dart`；生成 updater 和 update-version 元数据，不自行发布。实施前仍须重新确认届时脚本、入口和正式联网配置，不能把本文当成永久固定构建基线。

- [ ] 获代码授权后、修改前 fetch origin，比较最新主线/上游；保留其他工作，不盲目 pull 或覆盖未提交修改。
- [ ] 全部受影响单元/组件/服务端契约测试通过；静态分析无新增问题。
- [ ] 按正式入口构建，记录最终提交、工作区差异状态、版本、独立 buildId、app.so/运行产物标识。
- [ ] 若仍用当前测试启动器，验收同一启动器和真实进程；若改用安装目录，验收安装目录，不能用另一副本代替。
- [ ] 用合成账号执行登录切换、旧 pending 恢复、字段组并发、薪资等待、429、重启和基准恢复场景。
- [ ] 得到相应授权后才提交/推送/集成/发布，分别报告结果。软件内更新默认非强制，官网安装包不在默认范围。

## 13. 数据迁移、部署顺序与回退

1. 先增加诊断和兼容读取能力，不修改历史业务数据。
2. 服务端先支持新能力和旧客户端兼容，保留旧 receipt；随后发布能选择新能力的客户端。
3. 本地新增状态/字段使用可重入事务迁移；为旧 paused 记录保留原 reason、时间和计数，转换为可解释 legacy 阻塞，不能默认当作已解决。
4. 未知提交旧 pending 优先查原操作；无法判定 route 的记录进入人工诊断，不能换 ID 猜试。
5. 事务分组只对可确认边界的数据生效，旧大批先保守处理；不为消除积压重算/改写历史金额。
6. 回退必须继续理解新操作状态，或在新队列完全确认后才切回旧客户端；不能恢复旧数据库副本覆盖刚提交的业务。
7. capability 可逐项关闭，但已生效的幂等与组版本规则不能通过关闭开关丢弃。任何暂停都给出保留数据的退出路径。

## 14. 完成标准

- [ ] 本次真实拒绝类型有直接证据；假设与证据不符时已更新结论。
- [ ] F01—F17 每项有修复或有依据的“不适用/延期”记录，不以测试总数代替问题闭环。
- [ ] C01—C64 覆盖清单与第 10 节故障注入有可复核结果；未测平台明确写明。
- [ ] 正常同设备重新登录记课成功；真正跨源并发保持正确冲突。
- [ ] complete/push/回执查询在网络异常下保持一个业务结果，不重复、不丢失。
- [ ] 问题业务组不无故阻塞独立事务；依赖组不被拆坏。
- [ ] 用户无需反复点击重试；相关条件改变才恢复，冷却与限流有效。
- [ ] 只读、资金封账、主设备、墓碑、关联完整性保护全部保留。
- [ ] 原始编辑时间不在合并中漂移；字段版本与操作因果关系可解释。
- [ ] 实际运行程序验证完成，提交/构建/运行/发布状态分别报告。

## 15. 本次交付状态与限制

| 工作 | 状态 |
|---|---|
| 综合前述调查、运行流程与拒绝分支 | 完成 |
| 真实账号本机只读状态复核 | 完成；21:27:17 仍为 5 次 no_progress，208 条不同记录待同步 |
| 现有服务端/Flutter 相关测试 | 46 + 86 = 132 项通过 |
| 额外实际函数模拟 | M01—M18 全部得到预期当前行为 |
| 状态机/预算模型 | P01—P09 全部得到预期当前行为；不等于真实端到端 |
| 线上具体冲突码、线上字段 stamps、部署源码核对 | 未取得；本次线上根因仍需第 9.3 节证据闭环 |
| 新协议、新状态机、新事务分组验收 | 尚未实现，全部为待验收要求 |
| 产品代码修复、正式构建/替换、提交/推送/发布 | 本次均未执行 |

### 主要源码索引

- `app_flutter/lib/domain/services/record_sync_store.dart`：install/触发器、prepare、sealRecord、accept、_rebaseKeepingBatch、choose、discardUnsyncedLocalChanges。
- `app_flutter/lib/domain/services/sync_progress_guard.dart`：5/8/20 预算、持久暂停和 resumeIfProgress。
- `app_flutter/lib/official/cloud_workspace.dart`：启动同步、syncRecords、_refreshPayroll、switchPayrollDevice、提示与安全重试。
- `app_flutter/lib/domain/services/lesson_server_commit.dart`：记课接口、回退、提交结果解释。
- `app_flutter/lib/data/remote/cloud_client.dart`：请求声明、对时、超时、异常转换。
- `app_flutter/lib/domain/services/workspace_diagnostics.dart`：运行日志采样、字段、轮换。
- `server/src/record-sync.mjs`：bootstrap/pull/push/complete、字段合并、业务拒绝、事务、receipt。
- `server/src/protocol-session.mjs`：协议、时间、登录类别、字段优先级。
- `server/src/server.mjs`：会话 writer、路由门禁、请求限制、通用限流。
- `server/src/payroll-device.mjs`：主设备资格和切换。
- `server/src/institution-deletion.mjs`：锁定机构、旧模式回退、冻结课次例外。
- `server/src/sync-schema.mjs`：协商视图与已有版本规则。

本文不保存真实记录 ID、账号路径和完整原始日志。需要追踪本次证据时，在授权环境中按时间、操作类型和脱敏相关编号查询。
