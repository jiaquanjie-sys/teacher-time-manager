# 01 - 用户与基础设置模块 · 架构设计

## 1. 模块定位

系统的基础配置层，为其他 8 个模块提供用户身份、学期校历、作息偏好与全局提醒策略。所有模块启动时需先读取本模块配置。

## 2. 职责边界

### 负责

- 用户档案与登录态（若有多端同步）
- 当前学期、教学周起止、总周数
- 工作日/休息日偏好
- 全局作息（起床、睡觉、午休）
- 默认提醒提前量
- 系统级开关（是否启用自动排程、是否推送通知）

### 不负责

- 具体课表内容（→ 02-school-schedule）
- 具体提醒触发逻辑（→ 08-notifications，仅提供配置源）

## 3. 核心实体

```
User
├── id: string
├── name: string
├── role: "vocational_teacher"
├── timezone: string
└── createdAt, updatedAt

Semester
├── id: string
├── userId: string
├── name: string              // 如 "2025-2026学年第一学期"
├── startDate: date
├── endDate: date
├── totalTeachingWeeks: int   // 教学周总数
├── week1StartDate: date      // 第1教学周周一（或学校规定起点）
└── isActive: boolean         // 当前学期标记

UserPreferences
├── userId: string
├── wakeTime: time            // 默认起床
├── sleepTime: time           // 默认睡觉
├── lunchStart, lunchEnd: time
├── workDays: int[]           // 0=周日 … 6=周六
├── defaultReminderMinutes: int  // 课前默认提前分钟数
├── enableAutoScheduling: boolean
└── enableNotifications: boolean
```

## 4. 对外接口（概念层）

| 接口 | 说明 | 消费者 |
|------|------|--------|
| `getActiveSemester()` | 返回当前学期及周次计算基准 | 02, 07, 09 |
| `getTeachingWeek(date)` | 给定日期 → 第 N 教学周 | 02, 08 |
| `getUserPreferences()` | 作息与工作日偏好 | 07, 08 |
| `getAvailableTimeSlots(date)` | 扣除作息后的可排程时段骨架 | 07 |

## 5. 目录结构（建议实现时）

```
docs/modules/01-user-settings/
├── ARCHITECTURE.md
├── RULES.md
├── src/
│   ├── models/
│   ├── services/
│   └── api/
└── tests/
```

## 6. 与其他模块的集成点

- **02-school-schedule**：依赖 `Semester` 与 `getTeachingWeek()`
- **07-scheduling-engine**：依赖 `UserPreferences` 计算可排程窗口
- **08-notifications**：读取 `defaultReminderMinutes`、`enableNotifications`
- **09-statistics**：按 `Semester` 聚合报表周期
