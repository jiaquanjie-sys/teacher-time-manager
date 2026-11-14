# 任务 01：计薪规则框架 · 现状盘点报告

| 项 | 内容 |
|---|---|
| 日期 | 2026-11-03 |
| 依据 | `docs/salary-rule-framework-design-2026-11-02.md`（第七版，已确认） |
| 性质 | 只读盘点：未改代码、未改数据库、未动服务器 |
| 路径约定 | 客户端路径以 `app_flutter/lib/` 为前缀；行号为约数 |

---

## 一、结论摘要

1. **软件正在使用的实库不是项目规则里写的那个文件。** 规则写的是 `Documents\TeacherTimeManager\data.db`，但当前登录账号实际读写的是 `Documents\TeacherTimeManager\accounts\da0091…\8cef77ca-ffa3-498e-bff0-39a7728ce92a\data.db`（今天 15:40 仍在写入）。根目录的 `data.db` 没有学生和课次。后续任务落实库之前必须先明确目标库（见第八节问题 1）。
2. **迁移条件非常有利**：实库 393 条薪资记录**全部未结算**，也没有任何“调整金额”。按 2026-11-01 切换时，不存在需要冲销的已结算记录。2026-11（北京时间）目前只有 5 节课、合计 580 元。
3. **所有计薪规则都写死在客户端 Dart 代码里，服务端没有任何计薪逻辑。** 业务状态分散在三处：课次备注里的中文标记（如 `转化→`、`奖励待:`、`奖励已发`）、`completion_snapshot` JSON 和 `salary_records`。
4. **方案第九节第三部分列出的三个同步问题全部属实**，位置已定位（第五节）。另外发现两点方案需要补充落实：一是安卓端走整包快照接口（不走逐条同步），任务 02 的“按版本裁剪”必须同时覆盖快照接口；二是旧版 0.2.34 不发送任何版本请求头，D28 的“无请求头按最老结构写入”与第十五节“拒绝低于最低版本的推送”需要统一口径（第八节问题 3）。
5. **旧代码存在若干口径不一致和缺陷**（第三节），会影响“新旧结果逐笔一致”的对账标准，需要你决定新规则包是“照搬旧行为”还是“按正确口径”（第八节问题 2）。
6. 现有每一条计薪规则都能用方案的规则语言表达，没有发现需要写机构专用代码的情况。

---

## 二、实库快照（只读）

数据库：`accounts\da0091…\8cef77ca…\data.db`，`schema_version = 49`，同步触发器 87 个，同步队列与冲突为空。

### 2.1 机构与配置

| 机构 ID | 名称 | 规则类型 | 关键配置 |
|---|---|---|---|
| `inst-default` | 文小星 | `parttime_fulltime` | 超课时奖励**已启用**：月配额 50 小时，超出部分每小时 +10（`excess_only`）；全职规则存在但**未启用** |
| `inst-ruixue` | 睿学 | `student_hour_bonus` | 累计加价规则 JSON 存在；`complex_salary_rule_json` 为**空字符串**（不是合法 JSON，转换器必须容错） |
| `inst-1781430125464-0` | 私课 | `grade_hourly` | 仅年级时薪；全职规则存在但未启用 |

年级价格（元/小时，试听价，转化奖励课时）：

- **文小星**：初二 75 / 26.67 / 1.67（年级代号为自定义 `grade-1782527741739-1`，计费归并到 `junior_high`）、初三 75 / 26.67 / 1.67、高一 90 / 30 / 1.67、高二 95 / 31.67 / 1.67、高三 100 / 33.33 / 1.67。
- **睿学**：初二 80、初三 85、高一 90、高二 95、高三 100（代号 `custom_1`～`custom_5`），试听价与奖励课时均为 0（试听走一口价）。
- **私课**：初中 80 / 26.67、高一 135 / 45、高二 95 / 31.67、高三 130 / 33.33，无转化奖励。

### 2.2 学生、课次与薪资

| 项目 | 数量 |
|---|---|
| 学生 | 文小星 33（在读 19）、睿学 2（在读 0）、私课 2；**没有自定义时薪学生**；没有未归属机构的学生 |
| 已完成课次 | 正式课 373、试听 20（另有已取消 321）；时间范围 2026-06-01 ～ 2026-11-01 |
| 课次所属机构（按学生当前机构） | 文小星 387、私课 5、睿学 1（1 节试听） |
| 鸽子课 | 0 |
| 转化奖励课 | 已完成 8、已取消 2；**待发奖励 2 笔** |
| 试听类型 | 新签 1、扩科 4、**未标记 15**（旧代码按新签处理） |
| 累计加价价格快照（`salaryPricing`） | 0（睿学目前只有 1 节试听，没有正式课） |
| 同一学生同一时刻的多节正式课 | 6 组，全部在文小星 |
| 时间格式 | 全部为 `…T..:..:..000Z`（UTC），格式统一 |
| 跨 UTC/北京时间月份边界的课次 | 0 |

薪资记录 393 条，**已结算 0、有调整金额 0**，合计 36,677.17 元：

| 月份 | 记录数 | 金额（元） |
|---|---|---|
| 2026-06 | 43 | 3,722.18 |
| 2026-07 | 96 | 8,360.83 |
| 2026-08 | 146 | 13,550.00 |
| 2026-09 | 40 | 3,552.50 |
| 2026-10 | 63 | 6,911.66 |
| 2026-11 | 5 | 580.00 |

补充：文小星 10 月正式课 70.17 小时，超课时奖励在查看时按 (70.17 − 50) × 10 实时计算，不入库。旧表 `salary_rules` 仍有 5 行，已不参与计算。

### 2.3 对迁移的直接含义

- 没有已结算记录，第十五节的“已结算差异”“部分回退”在你的账号上不会出现，但功能仍要按方案实现（其他账号可能有）。
- 现有课次都能按学生当前机构确定所属机构；由于没有机构变更历史表，**无法证明历史上是否换过机构**。按方案第十五节第三部分第 4 步，这类课次应进入人工确认清单（见第八节问题 5）。
- 2 笔待发奖励需要迁移为延迟权益（见第八节问题 4）。

---

## 三、旧计薪规则清单与规则包对应

### 3.1 单节课与试听

| 规则 | 位置 | 现行行为 | 规则包表达 |
|---|---|---|---|
| 兜底时薪 | `domain/services/grade_salary.dart` 第 4–9 行 | 初中 80、高一 90、高二 95、高三 100；试听 40 分钟 | 通用包的参数默认值；框架不再保留写死价格 |
| 时薪优先级 | `grade_salary.dart` `resolveHourlyRate` 第 43–55 行 | 学生自定义时薪（≥0，含 0）→ 机构年级价（≥0）→ 兜底表 → 0 | `if` + `is_empty` + `lookup` |
| 正式课金额 | `calculateSessionSalary` 第 57–102 行 | 时薪 × 分钟/60，再取整到分 | `session.regular` |
| 试听金额 | 同上 第 69–87 行 | 睿学一口价 → 机构试听价（≥0，含 0）→ 时薪/3；与时长无关 | `case` + `lookup` |
| 睿学试听一口价 | `student_hour_bonus.dart` 第 172–186 行 | 新签已转化 80、新签未转化 30、扩科已转化 50、扩科未转化 30；未标记类型按新签；**不要求累计档位可用** | `case(trial.kind, trial.converted)` |
| 鸽子课 | `session_salary_sync.dart` `calculateAmountForSession` 第 167–212 行 | 先按全价算（睿学含累计加价）并取整，再 ×50% 取整；结果冻结到快照 `noShowAmount` | `session.noShow` 使用 `regularAmount` |
| 取整 | `grade_salary.dart` `roundMoney` 第 22 行 | `(value*100).round()/100`，作用在二进制浮点上 | 引擎精确十进制，远离零舍入（D35） |

### 3.2 转化奖励

| 规则 | 位置 | 现行行为 | 规则包表达 |
|---|---|---|---|
| 产生待发奖励 | `tutoring_service.dart` `convertTrialToStudent` 第 442–457 行 | 仅新签且未禁用；课时取新学生机构年级的 `conversion_reward_hours`；状态写进试听课备注 `｜转化→<classId>｜奖励待:<课时>`；扩科不发 | `obligation` 创建条件与权益值 |
| 兑现 | `conversion_reward_service.dart` `grantOnePendingConversionReward` 第 13–90 行 | 每节正式、非鸽子课兑现**一笔**；按 `scheduled_at` 取第一笔待发；新建一节奖励课，时长 = 课时×60 **取整到分钟**，金额按**兑现时**时薪计算，**不带累计加价** | `next_regular`，`pricingVersion` 见问题 4 |
| 扩科撤销 | 同文件 `reconcileExpandConversionRewards` 第 156–208 行 | 扩科试听上的待发标记删除；来源全是扩科的未结算奖励课取消 | 权益的取消条件 |
| 补发修复 | 同文件 `repairMissingConversionRewards` 第 93–153 行 | 在**读取首页看板时**自动补发或补标记 | 迁移时一次性转换，之后不再有读时写 |
| 展示兜底 | `tutoring_dashboard_metrics.dart` 第 306–336 行 | 从备注解析课时，必要时重新计算奖励金额 | 由账本确认金额替代 |

### 3.3 睿学：学生累计课时加价

| 规则 | 位置 | 现行行为 |
|---|---|---|
| 档位 | `student_hour_bonus.dart` 第 27–41、128–137 行 | 累计 ≥20 小时 +15，≥40 小时再 +5；比较用 `>=` |
| 跨门槛拆段 | 同文件 `calculateStudentHourBonusSalary` 第 140–170 行 | 只在严格落在课内的门槛处拆段，各段单价不同，最后取整一次 |
| 计入累计的课 | `data/repositories/agenda_repository.dart` 第 825–854 行等 | 同一学生、已完成、正式、非鸽子、非奖励课，开始时间严格早于本课；终身累计，不分月、不分机构 |
| 同一时刻的课 | 三处实现：`agenda_repository.dart` 第 825 行（时间比较）、`session_salary_sync.dart` 第 94–129 行（同时刻分组）、`week_agenda_aggregator.dart` 第 127–150 行（**字符串比较**） | 彼此不计入对方的“之前课时” |
| 价格快照与重算 | `session_salary_sync.dart` `_captureBonusPricing` 第 17–60 行、`_recalculateBonusPricing` 第 62–91 行 | 从已入账金额**反推**基础时薪写进快照；每次写操作重算全库带快照的课；已结算课金额会变时整笔回滚 |

规则包表达：`segmented` + `student.priorRegularHours`；同一时刻按方案 D30 改为稳定全序逐条累计——**这是有意改变旧行为**（方案已确认），对账时同一时刻跨门槛的课会出现差异，应在预检报告中单独归类。你的实库中睿学没有正式课，目前不受影响。

### 3.4 文小星兼职：超课时奖励

- 位置：`domain/services/institution_salary.dart` 第 744–824 行。
- 计入：已完成、非鸽子、非试听、非奖励课，且**不是自定义时薪学生**；按机构汇总小时数。
- 公式：课时**严格超过**配额才发；`excess_only` 为 (课时 − 配额) × 每小时加价，`all_hours` 为课时 × 每小时加价；取整。
- 全职规则可用时，超课时奖励不计算。
- 只在查看时计算，不入库、不能结算。
- 规则包表达：`period`（`calendar_month`）+ `sum` + `tiered`，结算方式 `realtime`。

### 3.5 文小星全职：底薪 + 阶梯

- 位置：`institution_salary.dart` 第 65–642 行。
- 默认：任务课时 50；高中占比 [0, 0.3) 底薪 3500、[0.3, 1] 底薪 4000（最后一档上界闭合）；阶梯区间 50–80、80–100、100+；各年级超额单价见代码第 65–111 行。
- 未达任务课时也发底薪；总课时为 0 时底薪为 0。
- 任务课时按“客单价”从低到高优先抵扣，同价按代号字典序；超额课时按区间与年级单价计算。
- **区间之间的空隙课时不计费**（例如任务课时 40、阶梯从 50 起，40–50 小时不发钱）。
- 替代按课计薪：首页看板跳过这些正式课的单节金额，改加月度总额；**但单节薪资记录仍然写入，并可被单独标记结算**。
- 规则包表达：`period` + `allocate` + `tier_pick` + 替代模式。

### 3.6 结算、锁定与调整

- 结算：`agenda_repository.dart` `settleSalaryRecord` 第 1492–1510 行，只改 `is_settled`、`settled_at`；**没有取消结算功能**。入口在 `modules/tutoring/ui/tutoring_page.dart` `_MonthSummaryCard` 第 1640–1686 行（逐条标记，最多显示 30 条）。
- 锁定：`upsertUnsettledSalaryRecord`（第 860–883 行）遇到已结算记录**静默不改**；取消、删除、改时间、改试听类型等操作遇到已结算会报错；累计加价重算会改变已结算金额时整笔回滚。
- **调整金额：表里有 `adjusted_amount`、`adjustment_reason` 两列，所有读取都按“调整值优先”，但全库没有任何写入入口。** 方案中原写“沿用现有调整金额字段”的地方，已由第七版的不可变账本替代，不依赖这两列。
- 月度全职与超课时金额不能结算，始终是实时值。

### 3.7 规则类型与界面

- 三种类型：`grade_hourly`、`parttime_fulltime`（旧值 `fulltime` 也归入）、`student_hour_bonus`，定义在 `institution_salary_rule_kind.dart`，能力表第 77–113 行，保存前整理第 145–215 行。
- 内置机构：`builtin_institutions.dart`，`inst-default`=文小星、`inst-ruixue`=睿学，不可删除、不可改名；数据包导入后强制改名（`data_pack_service.dart` 第 232–235 行），替换模式下保留这两条（第 401 行）。
- 界面：`modules/tutoring/ui/institution_salary_panel.dart`。累计加价档位与一口价**界面无法编辑**，只显示摘要；全职开关点击即保存。

---

## 四、旧代码的口径不一致与缺陷

这些问题会影响“新旧逐笔一致”的判断标准：

| 编号 | 问题 | 位置 | 对你的实库是否有影响 |
|---|---|---|---|
| L1 | 年视图下超课时奖励用**全年课时**与**月配额**比较 | `tutoring_dashboard_metrics.dart` `_calculatePeriodSalary` | 仅影响查看年视图时的显示 |
| L2 | 辅导页“本月汇总”`loadMonthSummary` 没有接入全职规则，与首页口径不同 | `tutoring_service.dart` 第 791–983 行 | 全职未启用，暂无影响 |
| L3 | 自定义时薪学生的机构为空时被归到文小星，开启全职后会被并入全职课时 | `_classUsesComplexSalary` 等 | 实库没有自定义时薪学生 |
| L4 | 试听计入课时的口径三处不一致（有一口价时首页记 0 小时，本月汇总不判断） | `trial_helpers.dart`、`tutoring_dashboard_metrics.dart`、`stats_report_service.dart` | 影响课时统计显示，不影响金额 |
| L5 | 全职阶梯区间空隙课时不计费 | `computeComplexSalaryLadderSteps` 第 527–588 行 | 全职未启用 |
| L6 | 全职模式下单节记录仍可被单独结算，可能与月度金额重复发放 | `tutoring_page.dart` 结算入口 | 全职未启用 |
| L7 | 浮点取整：`1.005` 一类金额可能舍成 1.00；累计课时、超课时比较用浮点 | `roundMoney`、`hours > quota` | 新引擎用精确十进制，个别分位可能与旧记录差 0.01 |
| L8 | 同一时刻多节课互不计入累计（方案 D30 已决定改为稳定顺序） | 三处 prior 实现 | 睿学暂无正式课 |
| L9 | 修改游离课时间、试听时间、跳过课次、删除学生、导入数据包等路径**没有**触发累计重算 | `tutoring_commands.dart` 第 626、672 行等 | 后续改为服务器权威重算后自然消除 |
| L10 | 读取首页看板时会写库（自动补发奖励） | `buildTutoringDashboardMetrics` | 迁移后取消读时写 |
| L11 | 奖励课兑现时按**当时**时薪计价，且课时先取整到分钟 | `grantOnePendingConversionReward` | 有 8 笔已发、2 笔待发 |
| L12 | 定价用学生**当前**年级，不是课次快照里的年级 | `syncSessionSalaryRecord` | 学生升年级后重算会改变旧课金额（仅未结算课） |

---

## 五、同步现状与方案第九节第三部分的定位

### 5.1 三个已知问题

| 方案所述问题 | 代码事实 | 位置 |
|---|---|---|
| 服务端遇到未知列拒绝整条记录 | 每次推送都对**整个数据包**做完整校验，任一未知列使整批推送失败（400），客户端反复重发同一批 | `server/src/data-transfers.mjs` `validatePack` 第 14–70 行（第 34 行报“数据包包含不支持的字段”）；`record-sync.mjs` `pushSync` 第 84–143 行 |
| 旧客户端拉到新列会卡住 | 桌面端逐条拉取时 SQLite 报“no column”，整次拉取回滚、游标不前进；安卓端和整包恢复报“数据包包含不支持的字段”（DP-001）；服务端新增同步表时旧客户端启动即报 `Unsupported schema` | `record_sync_store.dart` `_write` 第 214–227 行、`install` 第 67 行；`data_pack_service.dart` 第 547–549 行 |
| 触发器不会重建 | `CREATE TRIGGER IF NOT EXISTS`，全库没有 `DROP TRIGGER`；加列后新列不进入同步日志，只改新列的更新完全不会被记录 | `record_sync_store.dart` 第 50–82 行（第 73 行） |

### 5.2 其他相关事实

- **合并方式**：整行同步、按记录乐观并发（`version` 与 `baseVersion`）；一批中任一记录冲突则整批不应用，交给冲突向导逐条选择。没有字段级合并。
- **旧版推送会抹掉新列**：服务端整行替换存储，旧客户端推送不含新列的行时，云端新列值丢失。
- **删除**：墓碑（`payload IS NULL`）永久保留，`sync_changes`、`sync_receipts` 从不清理。
- **请求头**：只有 `Authorization` 和 `Content-Type`（`data/remote/cloud_client.dart` 第 60 行），**没有应用版本或结构版本**。
- **安卓端**：不使用逐条同步，按 `/v1/mobile/state` 的 revision 判断后下载 `/v1/snapshot` 整包，用数据包导入写入本地（`mobile/mobile_store.dart` 第 147–227 行）。逐条同步账号的云端快照 `schemaVersion` 停留在最后一次整包上传时的值，版本门槛挡不住新列。
- **服务端同步表白名单**：由 `data-pack-tables.json` 自动生成，新表写进该文件即进入同步。
- **数据包结构生成**：`tools/generate_cloud_pack_schema.py` 拼接迁移 SQL，**`schemaVersion` 在脚本里写死为 49**，加迁移时必须同步修改。
- **软件更新**：发布清单字段为 `format、platform、build、version、notes、files`，没有强制安装或最低版本字段；客户端校验会忽略多余字段，所以旧版不会执行新增的强制标记（与方案第十五节一致，需服务端兜底）。客户端登录后启动时检查，之后每 30 分钟检查一次，仅 Windows（`modules/settings/ui/app_update_panel.dart` 第 42–62 行）。当前版本 0.2.34（build 35）。

### 5.3 服务端现状

- 存储：Node 内置 `node:sqlite`，文件 `DATA_DIR/cloud.sqlite`；用户资料以 JSON 存在 `snapshots` 与 `sync_records`。
- 服务端自己的表由各模块 `install*()` 用 `CREATE TABLE IF NOT EXISTS` 建立（`server.mjs` 第 26–45 行），没有迁移框架；`reviews.mjs` 用自建版本表做过重建。`data-pack-schema.sql` 只用于校验，不是服务端自己的表。
- **评价目录写死机构名**：`reviews.mjs` 第 4 行 `('文小星','睿学','睿学教育')`，启动时自动插入；评价机构表 `review_institutions` 按名称关联，**与客户端机构 ID 无关**；“睿学”与“睿学教育”视为同一家。
- 后台可复用：`admin-web.mjs` 的登录会话、CSRF 校验、来源检查、`audit()` 操作日志与 `BEGIN IMMEDIATE … audit … COMMIT` 写法；前端 `admin.html` + `admin-app.js`（CSP 不允许内联脚本）。
- **服务端没有任何计薪代码**（搜索 `salary|wage|hourly|工资|薪资` 无结果）。
- 测试：`server/test/*.test.mjs`，`npm test` 运行。

---

## 六、计薪数据流

| 步骤 | 入口 | 读写 |
|---|---|---|
| 记课 | `recordSession`、`markOccurrenceCompleted`、`markTrialCompleted`、`recordOrphanCompleted` | 写 `tutoring_sessions`（状态、时间、时长、课型、备注、试听类型、`completion_snapshot`）；完成状态保留已有快照，非完成状态清空快照 |
| 计薪 | `syncSessionSalaryRecord` → `calculateAmountForSession` | 读学生（年级、自定义时薪、机构）、机构配置、年级价、该生全部课次；写 `salary_records`（金额、未结算） |
| 快照追加 | 计薪过程 | 直接更新 `completion_snapshot`，追加 `noShowAmount`、`salaryPricing` |
| 转化奖励 | 转化、兑现、撤销 | 读写试听课备注标记；新建或取消奖励课；写、删薪资记录 |
| 结算 | `settleSalary` | 写 `salary_records.is_settled`、`settled_at` |
| 重算 | `withSalaryConsistency` 包住写操作：快照 → 动作 → 扩科撤销 → 补发 → 重算 | 重算全库带价格快照的未结算课 |
| 展示 | 首页看板、本月汇总、周/月视图、统计报表、薪资 CSV | 实时计算超课时、全职、预估金额 |
| 同步与数据包 | 触发器 → 同步日志 → 推送；数据包导入导出 | 整行传输 |

---

## 七、后续任务影响面

| 任务 | 主要改动文件 | 相关测试 |
|---|---|---|
| 02 同步协商 | `domain/services/record_sync_store.dart`（`install`、`prepare`、`accept`、`_write`）；`data/remote/cloud_client.dart`（请求头）；`app/cloud_gate.dart`（`start`、`syncRecords`、`restore`）；`domain/services/data_pack_service.dart`（`insertRows`）；`server/src/record-sync.mjs`、`data-transfers.mjs`、`server.mjs`（`/v2/sync/*`、`/v1/snapshot`、`/v1/mobile/state`）、`updates.mjs`（最低版本） | `test/record_sync_store_test.dart`、`test/cloud_client_test.dart`、`test/cloud_workspace_test.dart`；`server/test/record-sync.test.mjs`、`data-transfers.test.mjs`、`service.test.mjs` |
| 03 规则引擎 | 新建 `packages/salary_rules/`、`rule-packs/` | 引擎内 `dart test` |
| 04 服务端引擎 | 新建 `server/src/` 引擎加载模块；`server/package.json`；`server/Dockerfile`、`server/deploy/` 构建说明 | 新增 `server/test/` 一致性测试 |
| 05 格式与把关 | `packages/salary_rules/`（校验器）；服务端引擎封装 | 引擎测试 + 服务端测试 |
| 06 数据库 | 新迁移 `migrations/050_*` 起、`migrations/manifest.json`、`app_flutter/assets/project_root/migrations/`；`tools/generate_cloud_pack_schema.py`（写死的 49）；`server/src/data-pack-tables.json`、`data-pack-schema.sql`、`data-pack-relations.json`；`data_pack_service.dart`（导入顺序、内置机构改名与保留）；服务端新模块的 `install*()`；`updates.mjs` 的发布记录字段 | `test/migration_runner_test.dart`、`test/data_integrity_cleaner_test.dart`、`test/p6_data_pack_test.dart`、`test/data_pack_merge_relations_test.dart`；`server/test/data-transfers.test.mjs` |
| 07 权威复算与账本 | `domain/services/session_salary_sync.dart`、`conversion_reward_service.dart`、`grade_salary.dart`；`data/repositories/agenda_repository.dart`（第 825、860、1492 行一带）；`tutoring_service.dart`（记课、结算、`loadMonthSummary`）；`tutoring_commands.dart`；`tutoring_dashboard_metrics.dart`、`week_agenda_aggregator.dart`、`stats_report_service.dart`、`tutoring_salary_csv.dart`；服务端新计算模块并接入 `record-sync.mjs` | `test/tutoring_service_test.dart`、`tutoring_dashboard_metrics_test.dart`、`tutoring_commands_test.dart`、`audit_boundaries_test.dart`、`audit_regressions_test.dart`、`no_show_lesson_test.dart`、`agenda_day_stats_test.dart`、`p6_stats_test.dart` |
| 08 官方规则包与预检 | 新建 `rule-packs/official/`；参数转换器；`server/tool/` 下新增预检脚本 | 以 `student_hour_bonus_test.dart`、`institution_complex_salary_test.dart`、`institution_salary_rule_kind_test.dart` 的用例作为对照 |
| 09 目录与后台 | `server/src/reviews.mjs`、`admin-web.mjs`、`admin-app.js`、`admin.html`、`admin-style.css`、`server.mjs`；新建规则目录模块 | `server/test/reviews.test.mjs`、`admin.test.mjs`、`social.test.mjs` |
| 10 客户端规则与加入机构 | `modules/tutoring/ui/institution_salary_panel.dart`；`domain/services/builtin_institutions.dart`、`institution_salary_rule_kind.dart`；`tutoring_service.dart` `upsertInstitution`（第 538–657 行）；`core/paths/account_paths.dart`（规则缓存目录）；`cloud_client.dart` | `test/institution_salary_rule_kind_test.dart`、`tutoring_service_test.dart` |
| 11 强制安装与迁移助手 | `modules/settings/ui/app_update_panel.dart`、`domain/services/app_update.dart`、`update_version.dart`；`server/src/updates.mjs`、`server/tool/update-release.mjs`、`admin-updates.js`；`app/cloud_gate.dart`（备份 `VACUUM INTO` 第 770 行）；新建迁移助手界面 | `test/app_update_test.dart`；`server/test/updates.test.mjs`、`update-package.test.mjs` |
| 12 回退与兼容期 | 同任务 11 及任务 07 的计算模块 | 同上 |
| 13 字段、计薪组、归类 | `modules/tutoring/ui/student_profile_fields.dart`、`tutoring_page.dart`；`tutoring_service.dart` `upsertStudent`（第 117 行）；机构面板 | `test/tutoring_service_test.dart` |
| 14 官方文档与 AI | 新建 `docs/salary-rules/`；`domain/services/openai_compatible_client.dart`（可选的软件内生成） | 文档范例测试 |
| 15 在线分享 | 服务端新分享模块、后台分享管理；客户端导入界面 | 新增服务端与客户端测试 |
| 16 投稿与移除旧算法 | 第三节列出的全部旧计薪文件与专用界面 | 全量测试 |

---

## 八、需要你确认的问题

> 确认结果（2026-11-03）：
> - 问题 1：选 A，实库改为当前正在使用的账号工作区库，已更新 `.cursor/rules/apply-db-migrations-live.mdc` 与提示词 `00-common-rules.md`；根目录旧单机库不再修改。
> - 问题 2～6：按建议确认，写入方案 D36～D39 与审查项 R56～R61，并补进任务 02、06、07、08、11 的提示词。

### 问题 1：实库到底是哪一个（阻断任务 06）

项目规则 `apply-db-migrations-live` 指定 `Documents\TeacherTimeManager\data.db`，但软件现在按账号使用 `accounts\<账号>\<工作区>\data.db`。本机共有 5 份账号工作区库（另有一批 `recovery` 备份），正在使用的是 `accounts\da0091…\8cef77ca…\data.db`。

- **建议**：把项目规则改为“对当前正在使用的账号工作区库执行迁移”，并把这份库的路径写进规则；根目录 `data.db` 不再作为实库。其他非活动账号库由软件启动时的迁移程序自动处理。
- 需要你确认后，我再修改规则文件。

### 问题 2：旧代码缺陷，新规则包照搬还是改正

方案要求“服务器预检差额为零，或差异逐条经你确认”。第四节 L1～L12 中，有些是旧代码缺陷。

- **建议**：单节课金额（已经写进薪资记录的部分）**照搬旧行为**，保证你已有的 393 条记录逐笔一致；按方案已决定改变的行为（L7 精确取整、L8 同一时刻排序）在预检报告中单独归类；纯显示口径问题（L1、L2、L4）和全职模式问题（L3、L5、L6）**按正确口径**写进新规则，并在预检报告中列为“旧代码缺陷”，由你逐条确认。

### 问题 3：0.2.34 没有版本请求头，强制更新如何识别

D28 规定“没有版本请求头的请求按最老结构处理，写请求只接受旧结构字段”；第十五节规定“服务端拒绝低于最低可同步版本的推送”。0.2.34 恰好不发送任何版本请求头，两条规则对它的处理不同。

- **建议**：框架版本发布后，**没有版本请求头的推送一律拒绝**，并返回“请更新软件后再保存到云端”（本机待提交队列保留）；没有版本请求头的**拉取**和安卓端的快照读取，按最老结构裁剪后下发。这样既满足强制更新，又不影响已安装的安卓版。

### 问题 4：2 笔待发转化奖励按什么价格兑现

旧代码按**兑现当时**的时薪计价（相当于 `current`），方案已决定官方规则包采用 `origin`（按转化时的规则）。实库有 2 笔奖励在迁移时尚未兑现，原转化时的规则快照并不存在。

- **建议**：迁移时把这 2 笔转为延迟权益，用 **2026-11-01 生效的规则修订和参数**作为它们的 `origin` 快照；以后新产生的奖励按方案正常执行。

### 问题 5：无法证明历史归属的课次是否逐条人工确认

数据库没有学生换机构的历史记录，所有课次只能按学生“当前机构”推断归属。按方案，无法证明的课次应进入人工确认清单。你的 393 节已完成课次都属于这种情况。

- **建议**：迁移助手把“按学生当前机构推断”作为默认值，**按学生批量确认**（每个学生确认一次，而不是逐节课确认），确认结果和依据写进迁移报告。若你确认学生从未换过机构，也可以选择“全部按当前机构”一键确认。

### 问题 6：方案和提示词的小幅补充（不改变产品决策）

以下内容是盘点后发现应补进方案和任务提示词的技术细节，确认后我一并补上：

1. 任务 02 增加：安卓端 `/v1/snapshot`、`/v1/mobile/state` 也要按结构版本裁剪；服务端新增同步表时，旧客户端不得因 `Unsupported schema` 卡在启动阶段。
2. 任务 06 增加：同步修改 `tools/generate_cloud_pack_schema.py` 中写死的 `schemaVersion`；转换器容错 `complex_salary_rule_json` 为空字符串的情况；未标记试听类型统一按新签迁移。
3. 任务 07 增加：取消“读取首页时自动补发奖励”的读时写；业务状态从备注标记迁移为结构化的权益记录。
4. 任务 11 增加：迁移助手把试听课备注中的 `转化→`、`奖励待:`、`奖励已发`、`奖励禁用` 标记转换为权益记录，并保留原备注不删。
