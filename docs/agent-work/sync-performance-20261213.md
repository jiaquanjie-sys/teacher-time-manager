# 同步性能调查（只读，未做受控写入）

```yaml
doc_type: investigation_report
topic: sync_performance
investigated_at: 2026-12-13T18:26+08:00
status: controlled_experiment_not_run
code_changed: false
migration_changed: false
config_changed: false
version_changed: false
built: false
published: false
test_rows_created: 0
test_rows_deleted: 0
intended_prefix: syncperf-20261213-
prefix_used: false
ui_driven: false
production_api_called_by_investigator: false
```

后续 AI 应把本文分成两类事实：`measured` 是从当前运行版本的诊断日志或代码读到的；`not_measured` 是原测试设计要求、但因没有独立测试账号而没有做的。不要把跨版本耗时差写成优化效果。不要把 `sync.dispatch` 到 `sync.ack` 当成完整同步，也不要当成 `/v2/lessons/complete` 的耗时。

## 结论

1. 受控试验没有执行。没有新建、编辑、删除、排课、记课、手动同步或批量导入的测试记录。
2. 当前版本在已登录账号上，普通单条 `/v2/sync/push` 的 `dispatch→ack` 为 10 次成功：平均 2790 ms，中位数 2772 ms，最小 2567 ms，最大 3167 ms。样本量小于 20，没有 P95。
3. 普通任务和排课在本地保存后可以继续操作。记课完成必须等到服务器确认。已有未回执批次时，记课会被提示拦住。
4. 单条推送约 2.6–3.2 秒。同一构建里把批次从 1 条加到几条或几百条，中位数只多零点几秒。固定成本更像服务端每次整包校验快照并重算薪资，但网络、服务端、本地回执的分段无法测得。
5. 账号总量约 100、1000、3000 的对照没有测。批次 1、10、100、1000 的受控重复没有测。1–5 MiB 载荷没有测。记课完成耗时无法测得。

## 环境

| 字段 | 值 |
|---|---|
| 操作系统 | Windows 10.0.26100 |
| 运行程序 | `D:\teacher-time-manager\app_flutter\build\windows\x64\runner\Release\teacher_time_manager.exe` |
| 进程 | PID 72276，启动于 2026-12-13 17:27:09 +08 |
| 文件版本 | 0.2.49+65 |
| 源码常量 | `app_flutter/lib/domain/services/update_version.dart`：`updateVersion=0.2.49`，`updateBuild=65` |
| 云端地址证据 | 该 Release 的 `data\app.so` 含 ASCII 字符串 `api.teacherdesk.top` |
| 构建脚本默认地址 | `app_flutter/tool/build-updatable.ps1` 默认 `https://api.teacherdesk.top` |
| 客户端请求超时 | `CloudClient._request` 45 秒，`app_flutter/lib/data/remote/cloud_client.dart` |
| 诊断文件 | `C:\Users\Administrator\Documents\TeacherTimeManager\accounts\da009163d04b000dff3814590b9af35771a5893619f46390237d16d6eff8eee1\8cef77ca-ffa3-498e-bff0-39a7728ce92a\diagnostics\runtime.jsonl` |
| 诊断字节 | 调查时 4333833 字节，51455 条事件，解析失败 0 |
| 诊断时间跨度 | 2026-10-31T10:13:58Z 至 2026-12-13T09:28:31.999483Z；其后又出现一条失败，见下文 |
| 实库 | 同上账号目录的 `data.db`。这是当前登录工作区，不是根目录旧单机库 |

匿名编号 **L1** = 账号 `8cef77ca-ffa3-498e-bff0-39a7728ce92a`。本文只读过这个库和它的诊断日志。

### L1 只读计数

调查前半段 `mode=ro` 成功读到。之后程序锁住了 `data.db`，复查没有完成。下列数字来自成功的那次读取，不是锁库之后。

| 对象 | 行数 |
|---|---:|
| schema_version 最大版本 | 63 |
| sync_meta.generation | `ef7672e2-42aa-4cce-a2f3-2c1d69b905ed` |
| sync_meta.cursor | 624 |
| sync_base | 3309 |
| sync_journal | 0 |
| sync_pending | 0 |
| sync_conflicts | 0 |
| tutoring_sessions | 847 |
| tutoring_schedules | 240 |
| custom_tasks | 62 |
| schedule_entries | 123 |
| courses | 11 |
| tutoring_classes | 42 |
| salary_records | 391 |
| salary_ledger_entries | 335 |
| lesson_prep | 5 |

`sync_base` 按表的前几名：`tutoring_sessions` 861，`lesson_feedback_vocab` 446，`salary_records` 417，`schedule_entries` 394，`salary_ledger_entries` 335，`tutoring_schedule_dates` 276，`tutoring_schedules` 253，`custom_tasks` 102。

单行载荷最大约 112788 字节，表为 `sync_resources`，1 行。没有观察到 1–5 MiB 的同步载荷。

### 为什么没有写入

同机云端工作区还有 7 个，同步基线约 242–3200 行，多数有上百条辅导课次。没有空的、可丢弃的独立测试账号。注册接口要求手机号和真实姓名（`server/src/server.mjs` 的 `/v1/register`）。调查者没有读取安全存储里的密码，没有切换正在运行的窗口，没有调用正式接口。主屏幕当时是 Cursor 和正在播放的视频；时间工作台不在这块屏幕上。

因此原设计全部为 `not_measured`：

- 新建、编辑、删除普通任务
- 排课
- 记课完成
- 手动同步的点击计时
- 批量导入
- 账号已有约 100、1000、3000 条时各重复至少 5 次
- 固定总量下每批 1、10、100、1000 条
- 单条上传和记课完成各至少 10 次的受控重复
- 同步进行中实际点击下一步
- 约 1–5 MiB 的有效载荷

预定前缀 `syncperf-20261213-` 未使用。创建数 0，删除数 0。

## 计时口径

`WorkspaceDiagnostics.event` 在调用时写入 `time`，最多约 1 秒后才刷到 `runtime.jsonl`。配对用的是事件里的 `time`，不是刷盘时间。

| 口径 | 日志是否覆盖 | 含义 |
|---|---|---|
| `sync.dispatch` 到 `sync.ack` | 覆盖普通 `/v2/sync/push` | 从准备好操作并打点，到 HTTP 返回且 `store.accept` 之后再打点。含网络、服务端、本地回执应用。不含其后的 pull |
| 点击到本地保存 | 无法测得 | 没有对应事件 |
| 点击到界面可继续 | 无法测得 | 没有对应事件。可否继续见代码，不是界面实测 |
| 记课完成到服务器确认 | 无法测得 | `LessonServerCommit` 直接请求 `/v2/lessons/complete`，不写 `sync.dispatch` / `sync.ack` |
| 请求字节数 | 无法测得 | `sync.dispatch` 没有传 `bytes` |
| 网络 / 服务端 / 本地回执分段 | 无法测得 | 本机没有服务端日志，客户端也没有分段事件 |

`sync.ack` 的打点在 `app_flutter/lib/app/cloud_gate.dart` 的 `syncRecords`：先 `sync.dispatch`，再 `POST /v2/sync/push`，再 `store.accept`，然后才 `sync.ack`。

## measured：构建 65 的 10 次单条推送

账号 L1，构建 65，每次 `count=1`，结果都是 `sync.ack`。时间是 UTC。这 10 次是用户当时的真实上传，不是本次试验造的数据。前 5 次发生在当前进程启动（17:27:09 +08）之前，来自同一版本的上一进程；后 5 次在当前进程内。两次都保留。

| dispatch_utc | ack_utc | duration_ms | count | result | operation_id |
|---|---|---:|---:|---|---|
| 2026-12-13T09:26:19.071762Z | 2026-12-13T09:26:22.238932Z | 3167 | 1 | sync.ack | c99a39e05136e8646d7f621b8e9412b5 |
| 2026-12-13T09:26:25.071752Z | 2026-12-13T09:26:27.875202Z | 2803 | 1 | sync.ack | d4ecbe5a4e4c4c267405a1050f8325ef |
| 2026-12-13T09:26:31.067004Z | 2026-12-13T09:26:33.847978Z | 2780 | 1 | sync.ack | 9c3e0b9f8215f4b4dd952be89efa38f4 |
| 2026-12-13T09:26:43.071250Z | 2026-12-13T09:26:45.901337Z | 2830 | 1 | sync.ack | 783ad23b0f0c3a8bd113a67f9430b00f |
| 2026-12-13T09:26:52.068457Z | 2026-12-13T09:26:55.136327Z | 3067 | 1 | sync.ack | 81d09b837e17e526dcd6e5370d1cc044 |
| 2026-12-13T09:28:14.357422Z | 2026-12-13T09:28:16.990251Z | 2632 | 1 | sync.ack | 2fbbd466032712b64a76df9c2dbbe5cc |
| 2026-12-13T09:28:17.555223Z | 2026-12-13T09:28:20.319565Z | 2764 | 1 | sync.ack | dea40decc3b5263f7e4f3dbbcf1925e3 |
| 2026-12-13T09:28:23.355724Z | 2026-12-13T09:28:26.008315Z | 2652 | 1 | sync.ack | e51ee4c6b84b3839248b1803e39437e2 |
| 2026-12-13T09:28:26.359945Z | 2026-12-13T09:28:28.927692Z | 2567 | 1 | sync.ack | d2a37ac522437c258b97ce22ffb7af08 |
| 2026-12-13T09:28:29.358538Z | 2026-12-13T09:28:31.999483Z | 2640 | 1 | sync.ack | 8a959e596e5a7adaeafea972fc98d67a |

统计：`n=10`，`mean=2790.2`，`median=2772`，`min=2567`，`max=3167`，`p95=null`（不足 20）。请求字节数 `null`。账号总记录数日志未记；读取时刻的 `sync_base` 是 3309，只能说明这 10 次发生在大约这个规模的账号上，不能当成精确的当时总数。

其中 3167 ms 和 2632 ms 分别是两次 `workspace.open` 之后、构建 65 的第一次成功推送。它们在上表中，没有剔除。

### 同构建的失败，不并入上面 10 次

```json
{"time":"2026-12-13T10:10:53.348109Z","build":65,"event":"sync.failure","status":0}
```

本地时间 18:10:53。没有 `operation` 字段，不能和某次 `dispatch` 配对。`status=0` 表示异常不是带 HTTP 状态的 `CloudFailure`（见 `cloud_gate.dart` 里 `sync.failure` 的打点）。这条出现在 10 次成功配对之后，写文档前从同一 `runtime.jsonl` 再读到。不要把它从历史里删掉，也不要把它算进上面的均值。

## measured：同一账号、更早构建的批次对照

这些仍是 L1 的历史日志，不是受控试验。账号总量在每个构建的生存期内都可能变过，日志没有记录每次推送时的 `sync_base` 行数。只能说明“同一次请求里的记录条数”，不能说明“账号总数据量”。跨构建的绝对耗时不要解释成版本优化或退步。

P95 只在 `n>=20` 时给出。

| build | count_bucket | n | mean_ms | median_ms | min_ms | max_ms | p95_ms |
|---:|---|---:|---:|---:|---:|---:|---:|
| 65 | 1 | 10 | 2790.2 | 2772 | 2567 | 3167 | null |
| 62 | 1 | 121 | 2631.3 | 2632 | 1899 | 3619 | 3047 |
| 62 | 2-10 | 37 | 2419.9 | 2334 | 1934 | 3464 | 3325 |
| 62 | 11-100 | 1 | 2798 | 2798 | 2798 | 2798 | null |
| 58 | 1 | 49 | 2113.0 | 2185 | 1327 | 2870 | 2568 |
| 58 | 2-10 | 18 | 2083.8 | 2236 | 1565 | 2496 | null |
| 58 | 101-1000 | 23 | 2663.7 | 2563 | 2246 | 4917 | 2874.8 |

构建 62 没有 `count>11` 的成组样本，除上表那 1 次。构建 65 的 10 次全部是 `count=1`。没有任何构建同时具备受控的 1000 条批次和固定账号总量。

读法：在构建 62，一次上传 2–10 条的中位数不高于 1 条。在构建 58，101–1000 条的中位数比 1 条约高 378 ms，最大值 4917 ms。批次大小不是那约 2 秒底数的主要来源。这个比较有混杂：大包可能出现在账号已经更大的时候。

### 全历史配对，仅作覆盖范围，不要拿去比版本

L1 的 `runtime.jsonl` 里，`sync.dispatch` 与 `sync.ack` 成功配对 518 次，负耗时 0，冲突回执 0。全部配对：`n=518`，`mean=2141.3`，`median=2246`，`min=528`，`max=4917`，`p95=2987.6`。这 518 次跨多个构建，不能当成当前版本的成绩。

另有 6 个操作 ID 发出后没有 ack，以及 47 次 `sync.failure`。失败状态计数：`0` 为 28，`409` 为 12，`401` 为 7。失败所在构建：35、38、44、54、58、59、60、61、62、63，加上后来单独读到的构建 65 那一条 `status=0`。写最初统计时，47 次失败的构建计数里还没有 65；65 的失败是 18:10:53 才出现的。

未配对操作（有 dispatch、无 ack）：

| build | time_utc | count | operation_id | dispatch_events |
|---:|---|---:|---|---:|
| 58 | 2026-11-14T08:07:36.898784Z | 1 | e4146d19b1ebf6723ea987e00449970a | 2 |
| 58 | 2026-11-14T08:07:41.384051Z | 1 | 5ee0a7e7eead73b49f75462b4fce7152 | 1 |
| 59 | 2026-11-21T10:17:01.268103Z | 1 | 5f26066989a3df488047a5de0a3d9431 | 1 |
| 60 | 2026-11-21T11:22:08.208791Z | 1 | 61f24d2539fea7b85ef6f9017e175f37 | 1 |
| 62 | 2026-12-12T07:55:16.924257Z | 1 | 14322159d966530952ac0ba7f1cd63cc | 1 |
| 63 | 2026-12-13T03:36:08.916186Z | 1 | b9cb02d6c2a378a7e99fc66077c469f8 | 1 |

邻近失败时间能对上其中一部分，例如 2026-12-12T07:55:17.906790Z 构建 62 `status=409`，以及 2026-12-13T03:36:10.129041Z 构建 63 `status=409`。没有把失败原因推断成某一类业务错误。

### 启动阶段，不是普通保存

这些事件带 `durationMs` 或 `bytes`，但是启动路径。`startup.incremental_push` 的中位数约 8 ms，且 `count` 样本多为 0、响应字节中位数 0，表示启动时往往没有待上传内容，不能当成推送耗时。

| event | n | duration 说明 | bytes 说明 |
|---|---:|---|---|
| startup.total | 114 | mean 1478.5，median 1153.5，min 47，max 19421，p95 1911.4 | 无 |
| startup.incremental_pull | 105 条有耗时，事件本身 210 | mean 177.0，median 142，min 128，max 621，p95 443.4 | n=105，mean 937.4，median 95，min 95，max 12240，p95 9625 |
| startup.snapshot | 3，其中 2 条有耗时 | 3470 与 3570 ms | 仅 1 条：1854851 |
| startup.bootstrap_download | 3，其中 2 条有耗时 | 12731 与 13374 ms | 仅 1 条：5621767，且该事件 count=3293 |

全量基准下载那次约 5.6 MiB、3293 条、十余秒，是启动对账，不是增量推送。

## 代码：谁必须等

下列行为来自阅读当前源码。调查没有在运行中的窗口里点击验证。源码版本常量与正在运行的 exe 同为 0.2.49+65，但是没有逐字节证明运行中的机器码等于这份源码。

### 可以在本地保存后继续

- 普通自定义任务的新建、编辑、删除，以及排课，写入本地 SQLite 后返回。状态栏文案是“本地已保存 · N 项待同步”或“本地已保存 · 云端已同步”，见 `cloud_gate.dart` 约 2424–2428 行。
- 连接成功后每 3 秒调用 `upload()`，约 922 行。`syncRecords` 若 `busy` 为真则立刻 return，约 1789–1798 行。进行中的上传不会挡住下一次本地编辑；下一次上传要等这一轮结束。
- `busy` 期间数据库的 `query_only` 只在 `store.accept` 前后短暂关闭再恢复。等待 HTTP 时，可写状态保持进入 `syncRecords` 之前的值。
- 首页刷新图标使用 `connectionBusy`，只改变图标。若此时 `busy`，`reconnectWithProgress` 打开对话框后 return，约 965–987 行。

### 必须等服务器，或会被挡住

| 操作 | 行为 | 位置 |
|---|---|---|
| 记课完成 | 若 `hasOpenBatch`，抛出“已有同步正在提交，请稍后再记课”，本地记课不发生 | `home_page.dart` 约 918–923 行；`tutoring_page.dart` 约 466–468 行 |
| 记课完成 | 本地记课之后 SnackBar“提交中…”，`await LessonServerCommit.confirm`。拒绝或无法连接时撤销本地记课 | `home_page.dart` 约 981–997 行；`lesson_server_commit.dart` 的 `confirm` 与 `_post` |
| 记课请求 | `POST /v2/lessons/complete`。仅当 404 或 405 才回退为 `POST /v2/sync/push` | `lesson_server_commit.dart` 63–76 行 |
| 立即保存 | 按钮在 `busy` 或导入中为 `null`，不可按。按下则 `upload(force: true)` | `cloud_gate.dart` 约 2433–2438 行 |
| 数据包导入 | `busy`、导入中、被挡住或不可写时抛出“请先完成云端同步并确认账号可写，再导入资料”。上传后摘要不一致则取消导入并保留原资料 | `cloud_gate.dart` 约 2191–2196 行 |
| 退出或切换账号 | 先 `upload()`。仍有未上传修改时对话框“本机还有未上传的资料” | `cloud_gate.dart` 的 `signOut` |
| 启动尚未完成 | `query_only=ON`，横幅“正在连接并同步，当前仅可查看。” | `cloud_gate.dart` 启动 `finally` 与约 2327 行 |

`hasOpenBatch` 的定义是 `sync_pending` 里存在 `blocked=0` 的行，`record_sync_store.dart` 约 244–245 行。`prepare()` 和记课的 `sealRecord()` 都会插入这种行，回执 `accept` 成功后删除。所以一次普通推送在等到 ack 之前，记课会被挡住。

`prepare()` 不按固定条数切批。它把当时所有未发送、且没有更早未完成批次的变更打成一个 `operationId`，见 `record_sync_store.dart` 约 291–321 行。服务端拒绝超过 10000 条的操作，`server/src/record-sync.mjs` 的 `pushSync`。

导入功能存在：`app_flutter/lib/modules/import_tasks/ui/import_page.dart`，文本导入与课表 Excel。`ImportTaskService.maxImportFileBytes` 为 5 MiB，这是导入源文件上限，不是单条同步载荷的测量。确认导入后写入本地业务表，再由 3 秒定时器上传。长导入可能被定时器拆成多次推送。本次没有执行导入。

手动同步在界面上就是“立即保存”，不是另一个接口。迁移助手的 `syncNow` 指向 `refreshFromServer`，会先空等 `busy`，再 `syncRecords(force: true, ignoreEditors: true, pullFirst: true)`。

## 变慢位置：证据与缺口

### 已测到的客户端墙钟

当前构建、约 3300 条同步基线的账号、单条推送：`dispatch→ack` 中位数 2772 ms。这是网络加服务端加本地回执应用的合计。

### 代码上每次推送都做的整账号工作

服务端 `writeChange`（`server/src/record-sync.mjs`）对每一次被接受的推送：

1. 读出该用户整份 `snapshots.payload`。
2. 把本次记录合并进整包。
3. `validatePack` 在内存 SQLite 里按整包重新插入并校验（`server/src/data-transfers.mjs`）。
4. 把整包 JSON 写回 `snapshots`。

因此一条记录也会重放整个账号的快照。

同一次事务里，`afterAccepted` 调用 `recomputeSalary`。`loadSalaryAccount` 加载该用户全部课次和账本相关表（`server/src/salary-ledger.mjs`）。限额成本为 `min(120, 1 + floor(课次数 / 200))`。超限且不是强制结算时，复算可以推迟；记课完成若遇到推迟或无法定价，服务端抛 409，客户端不把这次记课留为已保存。

这两处是“账号总数据量变大时，单条保存仍变慢”的代码位置。它们对墙钟的占比 `not_measured`。

### 明确无法测得

- 2.6–3.2 秒中，网络往返、服务端处理、本地 `store.accept` 各多少毫秒。
- 账号总量 100、1000、3000 时，客户端、网络、服务端各自增加多少。
- 点击到本地 SQLite 提交的毫秒数。
- 记课完成从点击到 `/v2/lessons/complete` 回执的毫秒数。
- 每批恰好 1、10、100、1000 条、且账号总量固定时的耗时。
- 1–5 MiB 附件或大文本。现有最大同步载荷约 110 KiB。

增量拉取不是这次长等待的来源：历史 `startup.incremental_pull` 中位数 142 ms；编辑器活动时 `syncRecords` 会跳过 pull；空闲时 pull 还受约 30 秒间隔限制。

## 优化建议（方案，未改代码）

排序同时看预期收益、实现成本和数据正确性风险。

1. 推送时不要整包重放并整包回写快照。收益最高，因为单条已经约 2.8 秒，而多送几条只多零点几秒。实现成本高。正确性风险高：云端恢复依赖这份快照。若改增量更新，应仍能用现有 `validatePack` 复查结果。
2. 与薪资无关的修改不要整账重算。自定义任务和普通排课可能不必重载全部课次。收益可能高，但薪资在那 2.8 秒里占多少无法测得。实现成本中等。正确性风险中高：漏算会让金额滞后。记课完成仍必须在同一事务里算完并确认。
3. 记课遇到正在上传时自动排在当前推送之后，而不是只提示“请稍后再记课”。收益是少一次被挡住，不缩短单次请求。成本低到中等。正确性风险低，前提是仍然一次只发一个推送。快照是读改写，两个推送并行有覆盖风险，不建议为了这点体验改成并行。
4. 不要把加大每批条数当作主要提速。构建 58 里，上百条相对单条的中位数只高约 0.4 秒，而且样本有混杂。大批导入仍应避开 45 秒客户端超时和 10000 条服务端上限。那是防失败，不是这 2.8 秒的主要解法。
5. 补诊断后再决定第 2 项是否值得做。建议增加：推送请求字节数、记课完成单独耗时、服务端快照校验与薪资重算的分段毫秒。成本低，不改变业务数据。没有这些数字，第 2 项的收益只能猜测。

## 调查动作边界

- 读了客户端同步、记课、诊断和导入相关源码，以及服务端 `pushSync`、`completeLesson`、`writeChange`、`validatePack`、`recomputeSalary`。
- 只读打开过 L1 的 `data.db` 和 `runtime.jsonl`。列出过其他工作区的行数，没有写它们。
- 在临时目录跑过只读统计脚本，脚本已删除。仓库里曾短暂出现 `tmp-sync-probe\`，已删除。
- 18:11 左右再次只读打开 `data.db` 时被运行中的程序锁住，该进程已结束，没有杀 `teacher_time_manager.exe`。
- 没有修改产品代码、迁移、配置、版本，没有编译，没有发布，没有调用正式写接口。
