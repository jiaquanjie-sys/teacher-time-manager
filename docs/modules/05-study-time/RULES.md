# 05 - 学习时间模块 · 业务规则

## 1. 项目与任务规则

| 规则编号 | 规则描述 |
|----------|----------|
| ST-001 | `title` 非空；`category` 默认 `other` |
| ST-002 | `estimatedTotalMinutes` 默认按 category：备课 90、科研 120、考证 60（可改） |
| ST-003 | `spentMinutes` 不得超过 `estimatedTotalMinutes × 1.5` 无提醒上限（超出 150% 时警告） |
| ST-004 | 所有 `StudyTask` 完成且 `spentMinutes ≥ estimated` 时，可提示将项目标为 `completed` |
| ST-005 | `priority = urgent` 且设了 `deadline` 的任务，07 须优先排入近 3 天空档 |

## 2. 学习时段规则

| 规则编号 | 规则描述 |
|----------|----------|
| ST-010 | 单次 `StudySession` 建议 25–120 分钟；< 15 分钟不计入有效学习（防刷时长） |
| ST-011 | 不得与 02、03 硬块重叠 |
| ST-012 | 连续学习块之间建议休息 ≥ 10 分钟（07 软约束） |
| ST-013 | `source = engine` 的 session 用户删除时，任务回到「待排程」池 |

## 3. 备课类特殊规则（高职场景）

| 规则编号 | 规则描述 |
|----------|----------|
| ST-020 | `lesson_prep` 可关联 `courseId`（02 模块），上课前 48h 自动升优先级 |
| ST-021 | 同一课程下周有课且无备课记录时，08 可提醒「建议安排备课」 |

## 4. 进度计算

| 规则编号 | 规则描述 |
|----------|----------|
| ST-030 | 项目进度 = `spentMinutes / estimatedTotalMinutes`，上限显示 100% |
| ST-031 | 有子任务时，可选进度 = 已完成子任务数 / 子任务总数（双指标展示） |
| ST-032 | 周学习时长 = 该周内所有 `StudySession.durationMinutes` 之和（completed） |

## 5. 与统计模块约定

- 按 `category` 分组汇总时长
- 支持导出：项目名、计划时长、实际时长、截止日期、完成状态
