# 试听显示、薪资与机构删除补完 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use `- [ ]` for tracking.

**Goal:** 解决周视图作息时间外试听不可发现、独立试听和规则课程预估漏项，以及保留历史课程与薪资后无法删除机构的问题；补齐旧总方案尚未落地的同步、计薪和删除安全边界。

**Architecture:** 服务端以账号内不可复用的机构实例 ID、课次来源 ID 和明细 ID 裁决写入与金额。客户端只展示经服务端确认的事实；周视图作息时间只裁剪格子，不裁剪课程或薪资数据。机构删除经锁定、待办、逐笔核验、可恢复转换和最终切换，保留已核实的历史课程与收益。

**Tech Stack:** Flutter / Dart、SQLite、Node.js、现有记录同步与数据包协议。

**Spec:** `docs/superpowers/plans/2026-12-06-institution-salary-course-redesign.md`。同名 `prompts/` 文件是历史任务材料，不是本次改代码或处理真实账号的授权。

## Global Constraints

- 本轮交付只有方案。代码修改、生产服务部署、真实账号迁移或删除、软件发布各需相应明确授权；真实删除和自动清理开关保持关闭。
- 后续实施基于当前最新版、正式联网配置和现有启动路径，保留工作区原有改动，不交付独立修复版。
- 服务器已接收的数据是业务权威。缺价格、缺来源、身份或金额不可信时显示原因并阻断对应转换；真实 0 元必须与未知金额区分。
- 已确认的本次不兼容旧客户端升级特例只覆盖确属不兼容的客户端；未来版本默认非强制更新，不得擅设最低同步版本变相扩大强制范围。旧设备覆盖本机前须验证完整服务器数据，并提示未上传资料将丢失。
- 已开始的跨机构共同计薪周期按旧规则结束，下一周期再分别计薪；历史组级总额只保留一次，无法可靠分摊时不分摊。
- 旧预置机构须按账号、实例和规则来源判别；复用旧编号但已改用新规则的实例保留。删除目标为账号内实例，不是共享官方目录，也不能仅凭“启学”名称操作。
- 自由备注不得静默改写；不能声称历史快照、用户备份或服务器从未收到的数据已被全部清除或核验。

## Review Focus

以下五类风险须在所属任务中有专项测试：

1. 试听在作息网格之外或跨午夜时，用户仍能发现课次；课次只出现一次，统计不受网格裁剪影响。见任务 4。
2. 无班级试听有明确机构、年级、类型和价格来源；显式 0 元为 0，缺价格为“待核算”，不悄悄加 0。见任务 5。
3. 规则模式待上正式课、周期 `preview`、奖励与已完成课不得重复计入“已得/预计”。见任务 5、6。
4. 停用试听池班级及其历史 24.75 元记录不能因删除机构而丢失；同名自建机构不能被误操作。见任务 0、7。
5. 删除切换时遇到旧包重放、并发写入或中途崩溃，不能复活机构、重复入账或误报完成。见任务 2、7。

## 已核对的现状与缺口

| 范围 | 已有能力 | 尚缺内容与证据 |
| --- | --- | --- |
| 昨晚试听 | 首页读取整周试听并建立课表块；新试听在领域调用中传空 `classId`，SQLite `tutoring_sessions.class_id` 实存 `NULL` | `week_agenda_layout.dart:129` 将作息范围外的块直接跳过；快捷新增后只有通用“排课已保存”提示。跨午夜结束时间只按时分换算，也需专项验证。 |
| 预计薪资 | 周、月和辅导页已有各自汇总；周视图金额取完整 `day.blocks`，不是已布局网格 | `week_agenda_aggregator.dart:82` 的无班级试听返回未知，`agenda_day_stats.dart:76` 把未知金额当 0；`tutoring_service.dart:1077` 跳过待上独立试听，`:1023` 跳过规则模式待上正式课而该汇总未补投影。不能把薪资缺项全归因于作息范围。 |
| 试听入口与跨端数据 | 新试听有 `trial_lessons` 明细，删除旧虚拟班级的方向已开始 | 辅导页仍按选中班级取课次；`trial_lessons`、`salary_rewards` 不在服务端数据包表清单，旧试听和奖励缺可靠回填。 |
| 机构删除 | 服务端已有默认关闭的任务框架；离线只读、单 PC、设备时间校验和主要记课失败回滚已有部分实现 | 页面仍调用旧本地删除，停用班级也计作阻碍；服务端待办、金额核验、冻结、事务恢复、全入口锁定、同步通知和防复活尚不完整。 |
| 计薪与在线写入 | 有账本、操作 ID、部分冲销结构 | 普通课服务端明细仍可能为 `confirmed` 且 `settled_at=null`；受控撤销与已结算锁未闭环。部分在线编辑先本地成功后上传，新建机构仍有本地编号路径，字段时间戳可选。 |

本机只读快照显示，截图所指的“启学”实例关联一条停用的旧试听池班级、一节已完成试听及 **24.75 元、当前未结算**的薪资记录。该证据尚未与服务端核对。实施时以服务端最新实例 ID 和记录 ID 复核，不能把本机 ID 硬编码为删除目标；截图下方名称相近的自建规则机构必须隔离。

## 依赖与文件边界

| 顺序 | 交付 | 主要文件 |
| --- | --- | --- |
| 0 | 账号与现有实现基线、需求追踪矩阵 | 本文、旧总方案、只读诊断记录 |
| 1 | 试听/奖励同步合同 | `server/src/data-pack-tables.json`、`server/src/data-pack-schema.sql`、`server/src/sync-schema.{mjs,json}`、`app_flutter/lib/domain/services/{sync_schema_contract,data_pack_service,record_sync_store}.dart`、新顺序迁移及资产镜像 |
| 2 | 服务端权威写入、实例身份与兼容屏障 | `server/src/{record-sync,institution-codes,server}.mjs`、`app_flutter/lib/domain/salary_framework/rules_institutions.dart`、`app_flutter/lib/data/repositories/agenda_repository.dart`、`record_sync_store.dart` |
| 3 | 旧试听与奖励的可靠迁移 | `migrations/059_institution_codes_and_rewards.sql`、`060_trial_without_class.sql` 的后继迁移、`tutoring_service.dart`、`conversion_reward_service.dart` |
| 4 | 周视图可发现性和辅导页独立试听 | `week_agenda_layout.dart`、`week_agenda_panel.dart`、`home_quick_add_dialog.dart`、`tutoring_page.dart` |
| 5 | 一致的预计金额 | `week_agenda_aggregator.dart`、`month_agenda_aggregator.dart`、`agenda_day_stats.dart`、`tutoring_dashboard_metrics.dart`、`tutoring_service.dart` |
| 6 | 记课结算、更正、周期与组级历史 | `server/src/{record-sync,salary-ledger,salary-ledger-core}.mjs`、`tutoring_commands.dart`、`session_salary_sync.dart`、规则框架 |
| 7 | 机构删除与 UI | `server/src/institution-deletion.mjs`、`app_flutter/lib/domain/services/institution_deletion.dart`、`institution_salary_panel.dart` |
| 8 | 跨端验收与正式路径构建 | 上述模块的专项测试、项目构建脚本 |

共享的 schema、迁移清单、`record-sync.mjs` 和账本接口按依赖顺序由单一文件负责人集成；并行工作只分配不重叠文件。每项验收后做独立差异审查，最后再做跨模块审查。

### Task 0：建立可复核基线

**Files:** 不修改业务文件；在实施记录中保存需求追踪矩阵和合成复现场景，不提交真实账号内容。

**Interface:** 输入为当前服务器账号快照、客户端设置和旧总方案；输出为按实例 ID、课次 ID、薪资明细 ID 关联的只读核对表及阻断项。

- [ ] 只读核对昨晚试听的服务端课次、机构、年级、时段、状态、`trial_lessons` 明细，以及周视图起止时间；区分“保存成功但格子裁掉”和“服务器未收到”。
- [ ] 分别复核周顶部、月视图、辅导页本月投影；记录同一课次在各口径的存在性和金额，不以周格可见性推断计薪结果。
- [ ] 按实例 ID 核对官方“启学”、停用班级、历史试听、24.75 元明细、规则来源及同名自建机构；服务端与本机不一致时以服务器为准并列出差异。
- [ ] 为旧总方案每条决定记录现状、实现任务、迁移和测试证据；保留当前未提交改动清单。阶段 0 不对真实账号写入。

### Task 1：补齐试听与奖励同步合同

**Files:** `server/src/data-pack-tables.json`、`server/src/data-pack-schema.sql`、`server/src/sync-schema.mjs`、`server/src/sync-schema.json`、`app_flutter/lib/domain/services/{sync_schema_contract,data_pack_service,record_sync_store}.dart`、新迁移及 `app_flutter/assets/project_root/migrations/` 镜像、两处 manifest；`server/test/{trial-session-sync,sync-schema}.test.mjs`、`app_flutter/test/record_sync_store_test.dart`。

**Interface:** `trial_lessons` 以 `session_id` 关联真实试听，`salary_rewards` 以稳定源课次/奖励 ID 关联独立收益；均进入账号作用域数据包、增量同步、快照恢复与版本合同。课次事实与其明细不得出现跨端半套数据。

- [ ] 先写跨设备往返测试：设备 A 新建试听及明细、奖励后，设备 B 拉取的数据能按稳定 ID 关联；重复拉取无副本；旧包缺表时按兼容规则处理。旧客户端协商视图不能看到其不认识的新表。
- [ ] 将两表及必要列纳入服务端 schema、数据包与客户端同步合同；在 `sync-schema.json` 登记新结构版本、应用版本及 `additions`，确保旧视图隐藏新表。当前迁移清单以 `062` 结束，新迁移从 `063` 起，源迁移、资产镜像和 manifest 保持一致。
- [ ] 给缺失明细、孤儿明细、同一课次重复明细和旧快照恢复设可见异常与阻断规则；同步不能凭姓名或金额猜关联。
- [ ] 跑服务端同步、数据包及 Flutter 同步专项测试；检查两台客户端与服务端的 ID、状态、金额逐项相等。

### Task 2：收紧在线权威、编号和旧客户端入口

**Files:** `server/src/{record-sync,institution-codes,server}.mjs`、`app_flutter/lib/domain/salary_framework/rules_institutions.dart`、`app_flutter/lib/data/repositories/agenda_repository.dart`、`app_flutter/lib/domain/services/record_sync_store.dart`、`app_flutter/lib/modules/tutoring/ui/institution_salary_panel.dart`；`server/test/{record-sync,institution-codes}.test.mjs` 及对应 Flutter 测试。

**Interface:** 所有业务写入都以服务器 `operationId` 的确认结果为准；机构以账号内实例 ID 关联，公开编号由服务器原子分配并永久不复用；字段时间戳、设备类别、版本和冲突结果为同一协议。

- [ ] 先测试断网、响应丢失、重复请求和字段并发：客户端不能先报成功；同字段时间戳相同 PC 胜出，开始/结束等耦合字段须整体有效。
- [ ] 收敛本地先写后传的编辑路径与本地 UUID 新机构入口；服务端失败时本机不能产生已确认的机构或业务事实。
- [ ] 核对登录、重连、同步、旧写接口、导入及旧包恢复的本次不兼容客户端屏障；仅在旧总方案明确的兼容范围内使用升级门槛，不扩大以后版本的强更。
- [ ] 测试跨账号同号历史隔离、并发编号唯一、旧包未知同号阻断、单 PC 与手机并发、离线只读及服务器时间偏差。其他在线设备须自动刷新且保留未提交输入；未归属学生不能新排课或记课，空机构不能回退默认机构。已实现且测试通过的能力保留，不重复重写。

### Task 3：迁移旧试听与虚拟奖励课

**Files:** `migrations/059_institution_codes_and_rewards.sql`、`060_trial_without_class.sql` 的后继迁移与资产镜像，`app_flutter/lib/domain/services/{tutoring_service,conversion_reward_service,trial_helpers}.dart`；相应迁移、服务与服务端同步测试。

**Interface:** 每条旧真实试听映射到一个独立试听明细；每条已取得的虚拟奖励映射到一个独立奖励；旧来源 ID、金额、期间、试听人、年级、类型、机构、转化关系和有效薪资可追溯。异常逐条阻断，不猜测。

- [ ] 用合成旧库先写迁移测试：正常、异常备注/快照、重复运行、奖励已发与待发、已完成 24.75 元、跨设备恢复；迁移前后逐明细及期间净额一致。
- [ ] 回填可靠旧试听，保留原课次 ID 和金额；停止旧虚拟奖励课及补偿逻辑再次生成。已取得奖励保留，未兑现权益维持原条件。
- [ ] 不再以隐藏试听池班级作为新试听或新奖励的身份；历史班级只在其课次和金额完成独立保留与核验后脱钩。
- [ ] 运行本地迁移、服务端同步及合成旧包往返测试；异常记录列出来源和原因，不能宣称整账号已迁完。

### Task 4：让作息范围外课程可发现

**Files:** `app_flutter/lib/domain/services/week_agenda_layout.dart`、`app_flutter/lib/modules/home/ui/{week_agenda_panel,home_quick_add_dialog}.dart`、`app_flutter/lib/modules/tutoring/ui/tutoring_page.dart`；`app_flutter/test/{week_agenda_layout,tutoring_service}.test.dart` 及界面测试。

**Interface:** 周视图保留用户设置的作息时段；网格外课次仍可从对应日期查看。辅导页提供按真实试听课次 ID 的独立入口，不依赖选中班级。

- [ ] 先测试 06:00 前、23:00 后、恰在边界、23:50 到次日 00:30、切周返回和保存后刷新：同一课次恰好一条，完整时间与状态可打开。
- [ ] 修正跨午夜时间换算；按用户已选方案，在每日日期栏等固定可见区保留“范围外课程 N 节”提示，数量取完整日课次减网格内课次，并遵守当前学生筛选。点击弹层列出具体课次并可打开详情。保持用户设置的作息网格，不自动扩展时间轴或改写设置。
- [ ] 新增试听保存反馈包含日期、时段和范围外原因，并定位到对应日期；辅导页可直接查看无班级试听、完成记课或更正。
- [ ] 验证周格视觉裁剪不会改变完整周课次集合、月视图和薪资输入集合。

### Task 5：统一周、月和辅导页预计薪资

**Files:** `app_flutter/lib/domain/services/{week_agenda_aggregator,month_agenda_aggregator,agenda_day_stats,tutoring_dashboard_metrics,tutoring_service}.dart`，必要时新增单一计价适配器；`app_flutter/test/{week_agenda_aggregator,month_agenda_aggregator,tutoring_dashboard_metrics,tutoring_service}.test.dart`。

**Interface:** 每个来源课次或计划 occurrence 返回稳定来源键、已知金额（按分）或待核算原因；显式 0 元是已知金额。已得只取有效完成账目，预计包含已得与待上已知金额，并单列未知项，不用 `null ?? 0` 掩盖缺价。

- [ ] 先测试同月含旧算法正式课、规则模式待上正式课、无班级试听、已完成试听、显式 0 元和缺价试听：每一来源只计一次；缺价有原因和数量。
- [ ] 试听计价从课次机构与 `trial_lessons` 年级、类型、时长和有效规则取值，不以 `class_id` 必有班级为前提；完成后优先保留可信原账金额。
- [ ] 把规则模式待上正式课的规则投影接入辅导页本月汇总；区分周期 `preview`、已确认、已结算及已替代明细，避免规则投影与旧算法双计。
- [ ] 周顶部、月格、辅导页和首页细分共用相同来源去重及未知金额语义；按所选期间和学生筛选展示一致的已知小计与待核算提示。作息网格裁剪不得改金额。
- [ ] 跑所有相关统计专项测试，覆盖跨月、取消、改期、完成状态切换、同名学生和无机构/无年级异常。

### Task 6：完成记课结算、撤销和历史周期口径

**Files:** `server/src/{record-sync,salary-ledger,salary-ledger-core}.mjs`、`app_flutter/lib/domain/services/{tutoring_commands,session_salary_sync}.dart`、规则框架和历史统计；`server/test/{salary-ledger,record-sync}.test.mjs`、`app_flutter/test/{tutoring_commands,salary_ledger_core}.test.dart`。

**Interface:** 普通课记课成功即同事务保存完成事实和已结算有效金额；周期替代型只保存待周期处理的单课参考，最终周期总额独立结算。撤销、重记和更正通过稳定操作 ID、来源明细 ID 与可追溯冲销/差额生效。

- [ ] 先测试真实 0 元、负向调整、用户手动金额、缺规则、服务器计算失败及响应丢失：普通课不能“已完成但未可靠计薪”；同一操作只入账一次。
- [ ] 修改普通课结算的同时完成受控撤销/冲销，否则现有已结算保护会挡住合法撤销；改期恢复原状态，奖励及受影响周期重新核对。
- [ ] 区分周期 `preview` 与“已得”；按来源及明细 ID 核实替代、额外奖金、调整和冲销。较早课程更正影响累计档位时记录差额，不静默覆盖手动金额。
- [ ] 完成跨机构共同计薪过渡：已开始周期沿旧规则算完，下一周期分别计薪；历史组总额只保留一次，部分周期和单机构筛选提示不可分摊。
- [ ] 跑规则包、服务端账本及客户端金额专项测试，按分对齐原始记录、有效明细、期间净额与 UI 汇总。

### Task 7：把“删除机构”接到完整的服务器流程

**Files:** `server/src/institution-deletion.mjs`、`server/src/record-sync.mjs`、`app_flutter/lib/domain/services/institution_deletion.dart`、`app_flutter/lib/modules/tutoring/ui/institution_salary_panel.dart`；`server/test/institution-deletion.test.mjs`、`app_flutter/test/institution_redesign_test.dart`。

**Interface:** 以账号内实例 ID 启动删除任务，返回状态、待办、异常、核对版本和可跳转来源；锁定、核验、转换、完成都由服务端裁决。取消只在最终切换前允许。完成后最小永久编号占用标记防重用，历史仅展示“已删除机构”。

- [ ] 先测试截图对应的合成场景：停用试听池班级、已完成试听及 24.75 元未结算记录同时存在；删除待办指出真实阻碍，转换后课程和金额原样可查，不误删同名自建机构。删除动作本身不得擅自把该历史账目改为已结算；若另经可信结算，保留原状态及变更依据。
- [ ] 扩充待办：待上试听/正式课、改期、未物化周期课、有限或无终止模板、例外、最后奖金周期、金额或身份异常。冻结模板版本和原 occurrence 身份，只准处理锁定前计划；用户逐项处理，不能伪造记课。
- [ ] 服务端所有创建、编辑、导入、旧同步及恢复入口执行锁定和已删除屏障；最终转换先重核版本，事务性写入独立课程薪资、周期、奖励及冲销，逐明细对账。失败可重试但不能显示完成。
- [ ] 转换后发布增量同步变更并阻挡旧包复活；移除目标实例的规则和机构引用，学生保留为未归属，历史不调用旧规则，编号只留最小永久占用标记。自由备注保持原样。
- [ ] 页面按实例 ID 展示编号、名称、待办及跳转入口，并调用服务器任务接口；确认文案须准确说明历史保留与规则解绑。旧本地 `deleteSalaryInstitution` 不再作为用户删除路径。完成清理的账号再去除薪资明细“（新规则）”后缀，不扩及“（旧算法）”或规则生效说明。
- [ ] 完成 2027-01-01 00:00 Asia/Shanghai 起按账号发现旧预置目标的机制，并区分已复用旧编号的新规则实例；真实删除和自动清理开关仍默认关闭，不能因为代码就绪而启动生产清理。
- [ ] 测试用户取消、手动与自动并发、重启中断、旧设备重连、同号跨账号、同名实例、未兑现与已兑现奖励、快照及导入重放；多次执行净额不变。

### Task 8：综合验收与正式路径运行

**Files:** 专项测试、需求追踪矩阵、构建和运行报告；不改发布配置。

- [ ] 用合成账号覆盖任务 1–7，记录每条旧总方案决定的实现、迁移、测试结果和未核验项；独立审查任务差异及整体跨模块不变量。
- [ ] 运行 `server` 的 `npm test`、`packages/salary_rules` 的 `dart test`、`app_flutter` 的 `flutter analyze` 与 `flutter test`；有基线失败时单列，不伪称通过。
- [ ] 未来代码实施获授权后，按 `.cursor/rules/compile-test-build.mdc` 在当前最新版用 `app_flutter/tool/build-updatable.ps1` 构建正式联网桌面测试版，再由根目录 `启动桌面测试版.vbs` 启动并核对实际进程路径、版本和关键流程。
- [ ] 正式服务部署、当前账号真实迁移/删除、启用自动清理和软件内更新发布分别由用户授权后执行并单独核验；本地测试版通过不等于云端已生效。

## 交付门槛

试听在作息范围外有稳定查看入口；周、月和辅导页金额来源一致且缺价显式提示；旧试听和奖励跨端可还原；普通课结算与撤销闭环；删除流程能在合成的“停用试听池班级 + 24.75 元历史薪资”场景中保留课次和净额，并通过旧包、并发及中断测试。任一金额、身份或迁移异常未排除时，对应机构删除保持关闭。
