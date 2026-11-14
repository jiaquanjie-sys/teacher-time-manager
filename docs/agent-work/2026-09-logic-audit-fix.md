# Agent 工作文档：辅导课次 / 薪资 / 数据包逻辑全量修复

| 项 | 内容 |
|----|------|
| 状态 | **已实现**（2026-09-19；全量自动测试通过，界面手测待确认） |
| 产品 | 仅 `app_flutter/`（Flutter Desktop），禁止恢复 Vue/Tauri |
| 实库 | `C:\Users\Administrator\Documents\TeacherTimeManager\data.db`（改库须同步 migrations + assets + 落库） |
| 前置审计 | 2026-09 全局逻辑审计；近期已修「调课 occurrence_key / 显示日」记课不刷新问题 |

---

## 0. 用户已拍板的产品决策

| ID | 决策 | Agent 约束 |
|----|------|------------|
| **2.5 转化奖励** | **每次正式课记课只兑现一笔奖励**；业务上不存在「多笔奖励待」要一次发清的情况 | 只把首页记课接到现有 `tryGrantPendingConversionReward`（保持「取一笔」行为）。**不要**改成一次发清；**不要**为此扩展多笔循环发放 |
| **3.1 周合计 vs 看板** | **保持现状**，不加说明文案，也不改周课表合计公式去贴看板 | **本任务跳过批次 3.1**；不要改 `agenda_day_stats` 展示策略、不要加「估算说明」 |

其余按下方批次 **全量执行**（原方案 C，已按上表裁剪）。

---

## 1. 总原则（执行时必须遵守）

1. **单一真源**：记课 / 取消 / 删除 / 改时尽量走 `TutoringCommands`；与 `TutoringService.recordSession` 的「完成后副作用」对齐时，抽共用函数，禁止只修一处。
2. **occurrence 约定**：
   - `occurrenceKey` = `scheduleId:模板日`（调课后仍保留模板日）
   - `occurrenceDate`（块 meta）= **显示日**
   - 周视图 / 月视图 / 焦点 / 命令层必须同一约定
3. **结算门闩统一**：已结算 → 禁止取消记课、禁止改时长带动薪资；未结算作废 → 同步清薪资行。
4. **改动前**：本文件即已确认方案；按批次改，**不要**擅自扩大到 UI 大改或周看板公式统一。
5. **每批结束**：相关单元测试 + 手测清单勾选；数据库变更须 migrations + assets + 实库（本任务预计无新迁移，若有则严格执行仓库规则）。

---

## 2. 近期已完成（勿重复造轮、可作对照）

- 周视图：完成态优先、`resolveOccurrenceKeyToStore`、记课去重 pending、取消记课按模板日/显示日恢复 `rescheduled`/`scheduled`
- `occurrence_helpers.dart`：`resolveCompletedSession` / `hasCompletedSiblingSession` / `isOccurrenceCompleted` 等
- 偏好：起床/睡觉 = 首页课表时段

对照文件：

- `app_flutter/lib/domain/services/occurrence_helpers.dart`
- `app_flutter/lib/domain/services/tutoring_commands.dart`
- `app_flutter/lib/domain/services/week_agenda_aggregator.dart`

---

## 3. 批次 1：课表 meta / 焦点 / 删除脏数据

**目标**：月/周操作一致；调课后「下一项」不丢；删周循环课不产生双 cancelled。

### 1.1 月视图第二遍 session meta 对齐周视图

- **文件**：`app_flutter/lib/domain/services/month_agenda_aggregator.dart`
- **问题**：第二遍挂上的块有 `scheduleId`+`sessionId`，缺 `occurrenceDate` / `occurrenceKey`（及 ideally `salarySettled` / `rescheduledSession` / `orphanSession`）
- **后果**：首页按「有 scheduleId+occurrenceDate → occurrence 路径」分支失败，走 orphan；`canCancelComplete` / `canDeleteLesson` 为 false → 能记不能取消/删
- **做法**：对齐 `week_agenda_aggregator.dart` 的 `_appendTutoringSessionBlock` meta 字段；rendered 去重逻辑与周侧一致

### 1.2 真孤儿课纳入月视图

- **文件**：同上
- **问题**：`linkedScheduleId == null` 直接 `continue`
- **做法**：第二遍纳入孤儿，meta 设 `orphanSession: true`，可记/可取消路径与周一致

### 1.3 「下一项」补调课 / 孤儿正式课

- **文件**：`app_flutter/lib/domain/services/next_agenda_task.dart`
- **问题**：只扫 `tutoringBlocks` + 试听 + 自定义；调走后的 regular session 不在模板块里
- **做法**：对未覆盖的 active regular session（scheduled/rescheduled/completed 中仍应出现在焦点的）按周第二遍同口径补候选；注意跳过 skip / 已取消 / 转化奖励课

### 1.4 周循环删除：禁止双 cancelled

- **文件**：`app_flutter/lib/domain/services/tutoring_commands.dart` → `deleteAgendaOccurrence`
- **问题**：先 `cancelTutoringSessionRecord`（无 skip note），再 `skipTutoringOccurrence` 又建一条带「单次取消」的 cancelled
- **做法**：weekly/biweekly 有 pending session 时 **只走 skip**（复用同 id、写 `occurrenceSkipNote`），不要先裸 cancel

### 1.5 `scheduleMissing` 门控

- **文件**：`tutoring_commands.dart`（`canMarkComplete` / `canCancelComplete` 等）
- **问题**：排课已删仍挂 scheduleId 时，UI 放行 occurrence 记课 → 「排课不存在」
- **做法**：与 `_saveBlockTime` 一致：`scheduleMissing == true` 时走 orphan/`sessionId` 路径

### 1.6 记课 toast 仅真实成功时提示

- **文件**：`app_flutter/lib/modules/home/ui/home_page.dart` → `_handleBlockAction` `BlockAction.complete`
- **问题**：各分支都未匹配仍 `_toast = '已记课完成'`
- **做法**：仅实际执行了 custom/trial/occurrence/orphan 之一后才设成功 toast；否则抛明确错误

### 1.7 试听缺省时长统一

- **文件**：`next_agenda_task.dart`
- **问题**：焦点 fallback 60，别处 `trialDurationMinutes`（40）
- **做法**：统一用 `trialDurationMinutes`

### 批次 1 验收

- [ ] 月视图：调课课可记课、可取消记课、可删（与周一致）
- [ ] 月视图：真孤儿课可见且可操作
- [ ] 调课后首页「下一项/当前」仍能指到该正式课
- [ ] 删除周循环未完成课：库中同 occurrence 仅一条 cancelled，且 notes 含「单次取消」
- [ ] 无匹配记课分支时不出现假「已记课完成」

### 批次 1 建议测试

- 扩展或新增：月聚合 meta 相关（若现有测试难造全链路，至少 commands 层 skip 单记录）
- `flutter test`：`occurrence_helpers_test`、`tutoring_commands_test`、相关 aggregator 测试

---

## 4. 批次 2：薪资 / 结算 / 转化奖励

**目标**：资金安全；首页与辅导页「正式课完成后」副作用一致。

### 2.1 首页记课触发转化奖励（单笔）

- **文件**：`tutoring_commands.dart`；必要时小幅抽公共到可被 `TutoringService.recordSession` 复用的位置
- **问题**：仅 `TutoringService.recordSession` 调 `tryGrantPendingConversionReward`；`markOccurrenceCompleted` / `recordOrphanCompleted` 不调
- **做法**：上述两处成功记课正式课后调用同一发放逻辑；**保持现有「每次只发一笔」**（用户确认不存在多笔发清需求）
- **禁止**：实现「一次发清所有奖励待」

### 2.2 取消记课拦截已结算

- **策略（已定）**：已结算 → **拒绝取消记课**，不删薪资行
- **文件**：`canCancelComplete`；`cancelOccurrenceCompleted` / `cancelTrialCompleted` / `cancelOrphanCompleted`
- **做法**：`salarySettled` / `isSettled` 为真则 UI 不显示或点了抛 `AppException`；命令层双保险

### 2.3 作废路径清未结算薪资

- **文件**：`cancelTutoringSessionRecord`、`deleteTrialSession`
- **做法**：对未结算的 completed：改 cancelled 同时 `deleteSalaryRecordForSession`；已结算：拒绝

### 2.4 试听已完成改时加结算门闩

- **文件**：`updateTrialTime`
- **做法**：对齐 `updateOccurrenceTime` / `updateOrphanSessionTime`：settled 则拒绝

### 2.5（已定稿，勿扩 scope）

- 不实现多笔一次发清；不写「多笔奖励待」新产品规则。

### 批次 2 验收

- [ ] 首页正式课记课后，若有一笔「奖励待」，会发放（与辅导页 `recordSession` 同行为）
- [ ] 已结算课：不能取消记课；命令层也拒绝
- [ ] 删除/作废未结算已上课时：薪资行清除；已结算拒绝
- [ ] 已结算试听：不能改时改时长

---

## 5. 批次 3：统计口径（裁剪后）

| 原项 | 状态 |
|------|------|
| 3.1 周合计加说明 / 贴看板 | **取消**（用户：保持现有即可） |
| 3.2 试听课时报表全时长 vs 半课时 | **仍要做** |

### 3.2 试听课时口径统一为半课时

- **文件**：`tutoring_service.dart`（如 `loadMonthSummary`）、`stats_report_service.dart`（薪资/课时汇总）
- **做法**：试听 completed 课时用 `trialCountedHours`（与课表/看板 earned 一致），勿用全时长分钟
- **验收**：月汇总/报表试听课时与课表「已上」半课时口径一致

---

## 6. 批次 4：数据包与代码卫生

### 4.1 无历史 + replace 不冲掉已上课时

- **文件**：`data_pack_service.dart`（及导入 UI 若需提示）
- **做法**：`includeHistory=false` 且 replace 时：禁止清空目标库 completed sessions，或强制 merge 并明确提示用户
- **验收**：无历史包 replace 后，目标库已记课仍在

### 4.2 反馈导出与 session 过滤一致

- **文件**：同上
- **做法**：`lesson_feedback_records` 仅导出「包内会带上的 session」对应行，避免死链

### 4.3 `_syncSalary` 误导注释

- **文件**：`tutoring_commands.dart`
- **做法**：删掉/改写「像短路实则仍 upsert」的空 if 注释，逻辑保持

### 4.4 `resolveCompletedLike`

- **做法**：改为直接调用 `resolveCompletedSession`，或改名消除「更宽匹配」假象

### 批次 4 验收

- [ ] 无历史 replace 安全
- [ ] 反馈不指向未导出 session

---

## 7. 批次 5：测试与手测

### 自动化

- `occurrence_helpers_test.dart`：保持并通过
- `tutoring_commands_test.dart`：skip 单记录、settled 取消拒绝、（可测）记课后奖励钩子若可注入
- 视情况补 month aggregator / next_agenda_task 测试

### 手测清单

1. 周循环课调到另一天 → 周/月均可记课、取消、颜色为完成色  
2. 真孤儿课月视图可见  
3. 调课后看「下一项」  
4. 删未完成周循环课 → DB 一条 skip cancelled  
5. 试听转化后首页记一节正式课 → 奖励发一笔  
6. 已结算课无法取消记课  
7. 无历史数据包 replace（用测试库）不丢已记课  

---

## 8. 明确不做

- 恢复 Vue / 改 `src/` 业务（仅允许 migrations SQL 若必须）
- 周课表合计改成完整看板公式；不加「估算说明」文案（3.1）
- 转化奖励一次发清多笔（2.5 B）
- 无关 UI 视觉重构
- 未要求时不 git commit / 不 push

---

## 9. 建议执行顺序

```
批次 1 → 批次 2 → 批次 5（抽测）→ 批次 3.2 → 批次 4 → 批次 5（全量）
```

每批合并前用本文件验收表勾选；若必须偏离本文，**先停下来与用户确认**（见 `.cursor/rules/propose-before-change.mdc`）。

---

## 10. Agent 开工检查清单

开始改代码前确认：

- [ ] 已读本文 §0 决策与 §8 不做项
- [ ] 只改 `app_flutter/`（+ 如有 migrations 双端同步）
- [ ] 批次 1 完成前不开始大批 UI
- [ ] 2.1 只接线单笔奖励，不改发放语义为「发清」
- [ ] 跳过 3.1

开工口令示例（用户可对 Agent 说）：

> 按 `docs/agent-work/2026-09-logic-audit-fix.md` 从批次 1 开始执行。

---

## 11. 关键路径速查

| 领域 | 路径 |
|------|------|
| occurrence 工具 | `app_flutter/lib/domain/services/occurrence_helpers.dart` |
| 命令 | `app_flutter/lib/domain/services/tutoring_commands.dart` |
| 周/月聚合 | `week_agenda_aggregator.dart` / `month_agenda_aggregator.dart` |
| 焦点 | `next_agenda_task.dart` |
| 首页动作 | `modules/home/ui/home_page.dart` |
| 辅导服务/奖励 | `tutoring_service.dart`（`tryGrantPendingConversionReward`） |
| 试听课时 | `trial_helpers.dart`（`trialCountedHours`） |
| 日合计 | `agenda_day_stats.dart`（3.1 勿动展示策略） |
| 数据包 | `data_pack_service.dart` |
| 报表 | `stats_report_service.dart` |

---

## 12. 执行结果（2026-09-19）

- 已完成批次 1、批次 2、批次 3.2、批次 4；按约定跳过 3.1。
- 转化奖励保持“每次正式课只发一笔”，未实现循环发清。
- 未新增数据库字段或迁移，无需改动实库。
- 新增月视图、下一项、结算门闩、单条 skip、首页奖励、试听半课时及数据包安全测试。
- `flutter test` 全量 **203 项通过**。
- `flutter analyze` 无 error；本次新增的 2 个未使用 import 警告已清理，存量 info 未扩大处理。
- §7 手测清单仍建议在当前桌面运行实例中逐项确认。
