# 03 - 课外辅导班模块 · 架构设计

## 1. 模块定位

管理教师自办的课外辅导业务：排课、实际上课记录、课时量统计与薪资计算。时间块在学校课表之外，可与 02 做冲突校验。

## 2. 职责边界

### 负责

- 辅导班/班级/学员（可选）档案
- 辅导固定排课与单次补课
- 每次上课的签到、请假、调课记录
- 课时量汇总（日/周/月/学期）
- 薪资规则配置与应发金额计算

### 不负责

- 学校课表（→ 02）
- 自动寻找空档排课（→ 07，本模块提供待排事件与时长）

## 3. 核心实体

```
TutoringClass
├── id, userId
├── name: string              // 辅导班名称
├── subject: string
├── studentCount: int         // 可选
├── defaultDurationMinutes: int
├── defaultLocation: string
└── isActive: boolean

TutoringSchedule              // 周期性排课
├── id, classId
├── dayOfWeek: int
├── startTime, endTime: time
├── effectiveFrom, effectiveTo: date
└── recurrence: "weekly" | "biweekly" | "once"

TutoringSession               // 单次实际上课记录
├── id, classId
├── scheduledAt: datetime
├── actualStart, actualEnd: datetime
├── status: "scheduled" | "completed" | "cancelled" | "rescheduled"
├── durationMinutes: int      // 实际计费课时，可手改
├── notes: string
└── linkedScheduleId: string  // 可选

SalaryRule
├── id, userId, classId       // classId 空表示全局默认
├── type: "per_hour" | "per_session" | "monthly_fixed" | "tiered"
├── unitPrice: decimal        // 元/课时 或 元/次
├── tiers: { minHours, price }[]  // 阶梯价
├── monthlyFixed: decimal
└── currency: "CNY"

SalaryRecord
├── id, sessionId
├── calculatedAmount: decimal
├── adjustedAmount: decimal   // 手动调整后
├── adjustmentReason: string
├── isSettled: boolean
└── settledAt: date
```

## 4. 对外接口（概念层）

| 接口 | 说明 | 消费者 |
|------|------|--------|
| `getTutoringBlocks(weekRange)` | 辅导硬/软时间块 | 07, 08 |
| `recordSession(session)` | 记一次课 | UI |
| `getHoursSummary(period)` | 课时量统计 | 09 |
| `calculateSalary(period)` | 薪资汇总 | 09 |
| `checkConflict(datetime, duration)` | 与学校课、其他辅导冲突 | 02, 07 |

## 5. 薪资计算流程

```
TutoringSession (completed)
        │
        ▼
  匹配 SalaryRule（班级规则 > 全局规则）
        │
        ▼
  calculatedAmount = f(duration, type, tiers)
        │
        ▼
  用户可 adjustedAmount + 备注
        │
        ▼
  SalaryRecord → 09-statistics 导出
```

## 6. 目录结构（建议实现时）

```
docs/modules/03-tutoring/
├── ARCHITECTURE.md
├── RULES.md
├── src/
│   ├── models/
│   ├── services/
│   │   ├── session-service.ts
│   │   ├── hours-aggregator.ts
│   │   └── salary-calculator.ts
│   └── api/
└── tests/
```
