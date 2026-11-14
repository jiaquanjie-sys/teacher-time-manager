# 09 - 统计与报表模块 · 业务规则

## 1. 统计周期

| 规则编号 | 规则描述 |
|----------|----------|
| R-001 | `day`：自然日 00:00–23:59（用户时区） |
| R-002 | `week`：默认按教学周（01 `getTeachingWeek`），可切换自然周 |
| R-003 | `month`：自然月 |
| R-004 | `semester`：当前 `isActive` 学期的 `[startDate, endDate]` |

## 2. 时间分布计算

| 规则编号 | 规则描述 |
|----------|----------|
| R-010 | 学校教学：`02` 有效 entry 时长之和（停课除外） |
| R-011 | 辅导：`03` completed session 的 `durationMinutes` |
| R-012 | 学习：`05` completed session 的 `durationMinutes` |
| R-013 | 健身：`04` 有效 `FitnessLog` 时长之和 |
| R-014 | 同一时段多类重叠时，按优先级只计入一类：school > tutoring > study > fitness |
| R-015 | `other` = 24h×天数 - 已分类（可选展示，避免重复计时） |

## 3. 辅导薪资报表

| 规则编号 | 规则描述 |
|----------|----------|
| R-020 | `calculatedSalary` = 各 session `calculatedAmount` 之和 |
| R-021 | `adjustedSalary` = 各 session 实际结算额（adjusted 或 calculated） |
| R-022 | `settled` / `unsettled` 按 `SalaryRecord.isSettled` 分组 |
| R-023 | 报表须可下钻到 session 明细行 |
| R-024 | 辅导薪资统计（本月总量、月已上薪资、明细报表、CSV 导出）固定按自然月（用户时区）计算，不受仪表盘周期选择器影响 |

## 4. 学习与运动报表

| 规则编号 | 规则描述 |
|----------|----------|
| R-030 | 学习按 `StudyProject.category` 分组 |
| R-031 | `projectsOverdue` = deadline < today 且 status ≠ completed |
| R-032 | 运动 `achievementRate` = 有效 session / 周目标 session（周报表） |
| R-033 | 学期报表中健身按周平均达成率展示 |

## 5. 缓存与刷新

| 规则编号 | 规则描述 |
|----------|----------|
| R-040 | 仪表盘数据缓存 TTL 默认 5 分钟 |
| R-041 | 03 session 完成、05 学习打卡后立即失效相关缓存 |
| R-042 | 导出时强制实时计算，不走缓存 |

## 6. 导出规则

| 规则编号 | 规则描述 |
|----------|----------|
| R-050 | CSV 编码 UTF-8 with BOM（兼容 Excel 中文） |
| R-051 | 薪资导出列：日期、班级、时长、计算金额、调整金额、是否结算、备注 |
| R-052 | 导出文件命名：`{报表类型}_{周期}_{yyyyMMdd}.csv` |
| R-053 | 不在导出中包含用户密码、token 等敏感字段 |

## 7. 仪表盘默认卡片（MVP）

1. 顶栏「下一任务」合并学校/辅导/健身/学习最近待办（R-060）
2. 辅导课时 + 预计/已上薪资（来自 03）
3. 本周学习时长 / 运动达成（来自 05、04）
4. 待排程任务数（来自 06 + 07）

## 8. 周视图与下一任务（增量）

| 规则编号 | 规则描述 |
|----------|----------|
| R-060 | `getNextAgendaTask` 仅聚合各模块 export；合并按 `startAt` 最早一条 |
| R-061 | 周视图 `teachingWeek` 参数须来自 M01 学期，不得本地推算周次 |
| R-062 | **下一任务**须与时间视图一致：含学校课、辅导 occurrence（未记课/未单次取消）、未来试听课、健身/学习计划；已过去项不计 |
| R-063 | **周视图**须展示 M04 `fitness_plans`（非 skipped）与 M05 `study_sessions`（非 cancelled 且已排时）；`source=engine` 的自动排程块与手动块同等展示，待完成/已完成样式区分 |
