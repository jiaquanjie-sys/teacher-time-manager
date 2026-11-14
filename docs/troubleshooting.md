# 故障排查备忘录

面向开发与用户支持：遇到「数字对不上」「课时统计异常」「周视图缺课」时，**先核对界面显示与后台数据是否一致**，再怀疑统计公式或代码逻辑。

**当前客户端**：Flutter Desktop（`app_flutter/`，版本 0.2.x）。启动：`cd app_flutter` 后 `flutter run -d windows`。旧 Tauri WebView 白屏/黑屏补丁（`src/app/webviewRecovery.ts`）**已冻结，停止维护**；最小化/遮挡问题由 Flutter 自绘 + 生命周期补帧处理，见 [`LEGACY.md`](LEGACY.md)。

---

## 2026-06-27：课程未显示 — 根本原因

### 现象汇总

| 用户看到 | 后台实际 | 后果 |
|----------|----------|------|
| 周视图某天无辅导块 | `tutoring_sessions` 有 `scheduled` / `completed` | 以为空闲，冲突检测仍占时间 |
| 月总 − 已上 = 整数课时（如 1h） | 有未记课排课或孤立 session | 薪资差固定倍数 |
| 取消全部记课后「已上」仍有数 | 孤立 `completed` 无排课关联 | 与课表手算不符 |
| 某年级课时与手算不符 | 系统按**分钟折算**，非节数 | 如 8×90min = 12h |

### 根因（按优先级）

1. **周视图渲染路径过窄（主因）**  
   原先仅渲染：`getTutoringBlocks` 展开的**现存排课模板** + 试听课。  
   下列 session **不入块** 但仍在库中、仍参与统计与冲突检测：
   - 无 `linked_schedule_id` / `occurrence_key` 的孤立记课
   - 排课模板**已删除**但 session 仍为 `scheduled` / `completed`
   - 主循环已渲染过同 `sessionId` 但被 `skip` / `relocated` 逻辑跳过的重复路径遗漏

2. **展示层与统计层数据源不一致**  
   月总/已上走 `allSessions` + occurrence 匹配；周视图曾只用排课块，导致**数字含课、界面无块**。

3. **调课 / 跨日 occurrence 键不匹配**  
   `occurrenceKey` 指向模板日，`actualStart` 在另一天时，若只按 `scheduledAt` 匹配会漏显或重复计。

4. **次要：网格裁剪与深夜课时**  
   极晚时段（如 23:00）可能被 `gridEndHour` 裁切，需展开全天或调网格。

5. **测试数据污染**  
   冒烟脚本残留的 `completed` session 会被统计，周视图原先不显示。

### 已实施修复（2026-06-27）

- `weekAgendaAggregator.ts`：排课块 + 试听后增加**兜底 pass** — 本周凡 `scheduled` / `completed` / `rescheduled` 的正式课 session，若尚未出现在块上，一律 `appendTutoringSessionBlock`（标记 `orphanSession` / `scheduleMissing`）。
- `WeekAgendaPanel.vue`：游离块显示「待上·游离 / 已上·游离」，支持记课、取消记课、改时、删除。
- `findUnrenderedWeekTutoringSessions` + `scripts/smoke-week-agenda-sessions-visible.ts`：回归断言「有 session 必有块」。
- **不变式**：周视图某时段无块 ⇒ 该时段不应有隐形辅导占用；有 session 必可见。

---

## 标准排查顺序

### 第一步：界面 vs 课表（用户视角）

1. 打开**周视图**，切到出问题的自然周。
2. 逐日对照，重点看**月末、调课、单次课、排课已删**是否：
   - 有块但标签为「游离」
   - 完全缺失（修复后不应再出现）
   - 显示在别的日期（调课）
3. 记录：**日期、学生/班级、session_id、界面上状态**。

### 第二步：后台 session（数据视角）

数据文件（Windows 默认）：

```
%USERPROFILE%\Documents\TeacherTimeManager\data.db
```

| 界面预期 | 数据库应有 |
|----------|------------|
| 已记课 | `status = 'completed'`，有 `actual_start`、`duration_minutes` |
| 待上 | `status = 'scheduled'` 或 `rescheduled` |
| 单次取消 | `status = 'cancelled'` |
| 游离（排课已删） | `linked_schedule_id` 指向不存在的 schedule |

```powershell
npm run db:bridge paths
npx tsx scripts/query-june-earned.ts
npx tsx scripts/diagnose-grade-gap.ts
```

**游离课时 SQL 思路**：

```sql
SELECT s.id, s.status, s.scheduled_at, s.linked_schedule_id, s.occurrence_key
FROM tutoring_sessions s
LEFT JOIN tutoring_schedules sch ON sch.id = s.linked_schedule_id
WHERE s.status IN ('scheduled','completed','rescheduled')
  AND s.lesson_type != 'trial'
  AND (s.linked_schedule_id IS NULL OR sch.id IS NULL);
```

### 第三步：周视图是否漏渲染

```powershell
npx tsx scripts/smoke-week-agenda-sessions-visible.ts
```

若生产库仍缺块：Flutter 查 `app_flutter/lib/domain/services/week_agenda_aggregator.dart`；旧对照为 `weekAgendaAggregator` 兜底 pass 与 `ACTIVE_TUTORING_SESSION_STATUSES`。

### 第四步：再查统计逻辑

**仅当**界面与库一致后，才排查：

- `tutoringDashboardMetrics.ts`（月总 / 已上）
- `occurrenceHelpers.ts`（调课、`actualStart` 匹配）
- 试听课折算、转化奖励

---

## 快速对照表

| 症状 | 优先怀疑 |
|------|----------|
| 月总 − 已上 = 整数课时 | 未记课排课或**界面未显示的 session** |
| 周视图空但排课冲突 | 隐形 session；修复后应出现游离块 |
| 取消记课后仍有已上 | 孤立 `completed`；辅导页「本月课时记录」或周视图游离块 |
| 初三等年级与手算不符 | 分钟折算 vs 节数 |
| 调课后重复/缺失 | `occurrenceKey` vs `actual_start` |
| 已结算要改参数 | 先**取消记课**（T-026） |

### 游离课时处理建议

| 情况 | 操作 |
|------|------|
| 误记 / 测试残留 | 周视图游离块 → 取消记课 或 删除 |
| 排课已删的 `scheduled` | 删除游离块（删 session）或恢复排课 |
| 应保留的已上记录 | 保留；标签「已上·游离」 |

---

## 开发 / Agent 协作约定

1. **禁止**未定位具体 session 就改汇总公式。
2. **必须**先查 `session_id`、排课是否存在、周视图是否漏块。
3. 显示 bug 修聚合层（`weekAgendaAggregator`），不改数字掩盖。
4. 修复后在本文件记**日期 + 根因**。

### 测试数据污染正式库

部分早期冒烟脚本（如 `smoke:m03`、`smoke:m02`、`smoke:grade-change`）曾直接写入  
`%USERPROFILE%\Documents\TeacherTimeManager\data.db`，且**未清理**，会留下：

| 残留 id 前缀 | 典型表现 |
|--------------|----------|
| `smoke-m03-*` | 「周末数学班」孤立 completed 课时，周视图显示游离、统计异常 |
| `smoke-grade-*` | 「测试生」虚假记课 |
| `smoke-m02-*` | 虚假学期/课表条目 |

**清理**（先预览再删除）：

```powershell
npx tsx scripts/cleanup-smoke-residue.ts --dry-run
npm run cleanup:smoke
```

现行冒烟脚本已改为**仅使用系统临时目录**的隔离库，不再触碰正式 data.db。

---

## 相关文档

- 辅导规则：`docs/modules/03-tutoring/RULES.md`
- 统计模块：`docs/modules/09-statistics/`
- 当前交接：`docs/agents/HANDOFF-FLUTTER.md`
- 旧栈交接（冻结）：`docs/agents/HANDOFF.md`
- 旧栈政策：`docs/LEGACY.md`
