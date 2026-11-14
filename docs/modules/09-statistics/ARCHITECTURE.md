# 09 - 统计与报表模块 · 架构设计

## 1. 模块定位

跨模块聚合数据，输出时间分布、教学/辅导课时、薪资汇总、学习健身达成率，支持日/周/月/学期视图与导出。

## 2. 职责边界

### 负责

- 从 02–05、07 只读拉取已发生与已计划数据
- 指标计算与缓存
- 报表 API 与导出（CSV/PDF 后期）
- 仪表盘数据结构

### 不负责

- 原始业务写入
- 实时提醒

## 3. 指标清单

```
TimeDistribution
├── schoolTeachingMinutes
├── tutoringMinutes
├── studyMinutes
├── fitnessMinutes
├── otherMinutes
└── period: day | week | month | semester

TutoringReport
├── totalSessions, totalHours
├── calculatedSalary, adjustedSalary, settledSalary, unsettledSalary
└── byClass: breakdown[]

StudyReport
├── totalMinutes, byCategory
├── projectsCompleted, projectsOverdue
└── averageDailyMinutes

FitnessReport
├── sessionsCompleted, targetSessions
├── totalMinutes
└── achievementRate

SemesterSummary
├── teachingWeeksCovered
├── totalSchoolHours, totalTutoringHours
├── totalStudyHours, totalFitnessHours
└── salaryYTD
```

## 4. 数据聚合架构

```
        02 ──学校课时──┐
        03 ──辅导薪资──┤
        04 ──运动──────┼──► Aggregator ──► Cache ──► Report API
        05 ──学习──────┤
        07 ──计划占比──┘
        01 ──学期边界──┘
```

## 5. 对外接口（概念层）

| 接口 | 说明 | 消费者 |
|------|------|--------|
| `getDashboard(period)` | 首页概览 | UI |
| `getTimeDistribution(period)` | 饼图/柱状图数据 | UI |
| `getTutoringSalaryReport(period)` | 辅导薪资表 | UI |
| `getStudyReport(period)` | 学习统计 | UI |
| `getFitnessReport(period)` | 运动达成 | UI |
| `exportReport(type, period, format)` | 导出 | UI |

## 6. 目录结构（建议实现时）

```
docs/modules/09-statistics/
├── ARCHITECTURE.md
├── RULES.md
├── src/
│   ├── aggregators/
│   ├── metrics/
│   ├── exporters/
│   └── api/
└── tests/
```
