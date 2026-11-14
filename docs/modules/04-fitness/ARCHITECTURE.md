# 04 - 健身运动模块 · 架构设计

## 1. 模块定位

将健身运动纳入可规划的个人时间块，支持固定习惯与由排程引擎分配的灵活时段，并提供完成打卡与达成度统计。

## 2. 职责边界

### 负责

- 运动类型、频次、单次时长目标
- 固定时段预约或「待排程」运动意图
- 完成打卡与历史记录
- 向排程引擎提供软约束（每周最少几次）

### 不负责

- 具体运动课程内容或训练计划（非健身 APP）
- 自动找空档（→ 07-scheduling-engine）

## 3. 核心实体

```
FitnessGoal
├── id, userId
├── activityType: string      // 跑步、力量、瑜伽、游泳…
├── targetSessionsPerWeek: int
├── targetMinutesPerSession: int
├── preferredDays: int[]      // 偏好星期几
├── preferredTimeRange: { start, end }
├── schedulingMode: "fixed" | "flexible"
└── isActive: boolean

FitnessPlan                   // 已排入日历的计划
├── id, goalId
├── scheduledAt: datetime
├── durationMinutes: int
├── source: "manual" | "engine"
├── isLocked: boolean         // 引擎不可挪动
└── status: "planned" | "done" | "skipped"

FitnessLog                    // 实际完成记录
├── id, planId                // 可无 plan（临时运动）
├── activityType: string
├── startedAt, endedAt: datetime
├── durationMinutes: int
├── intensity: "low" | "medium" | "high"  // 可选
└── notes: string
```

## 4. 对外接口（概念层）

| 接口 | 说明 | 消费者 |
|------|------|--------|
| `getFitnessGoals()` | 活跃目标列表 | 07 |
| `getSoftConstraints(week)` | 本周还需几次/多少分钟 | 07 |
| `getPlannedBlocks(weekRange)` | 已排运动块 | 07, 08 |
| `logWorkout(log)` | 打卡 | 09 |
| `getWeeklyProgress(week)` | 达成率 | 09, 08 |

## 5. 与排程引擎协作

```
FitnessGoal (flexible)
        │
        ▼
07 读取 softConstraints + 空闲时段
        │
        ▼
生成 FitnessPlan (source=engine, isLocked=false)
        │
        ▼
用户可锁定或手动调整
```

## 6. 目录结构（建议实现时）

```
docs/modules/04-fitness/
├── ARCHITECTURE.md
├── RULES.md
├── src/
│   ├── models/
│   ├── services/
│   └── api/
└── tests/
```
