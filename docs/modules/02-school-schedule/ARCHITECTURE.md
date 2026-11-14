# 02 - 学校课程与周次课表模块 · 架构设计

## 1. 模块定位

管理高职教师在学校内的授课安排，支持**按教学周变化**的课表，并为课前提醒、排程引擎提供**不可挪动**的硬时间块。

## 2. 职责边界

### 负责

- 课程库（课程名、班级、教室、节次/时长）
- 按「第 N 教学周」维护课表
- 课表模板（单双周、隔周等模式复用）
- 与辅导、个人事项的冲突检测
- 输出「下一节课」查询供提醒模块使用

### 不负责

- 教学周计算（→ 01-user-settings）
- 推送通知（→ 08-notifications）

## 3. 核心实体

```
Course
├── id, userId
├── name: string              // 课程名称
├── className: string         // 班级
├── location: string          // 教室
├── durationMinutes: int      // 单节时长，默认 45 或 90
└── color: string             // 日历展示色

PeriodSlot                        // 可选：按节次
├── id, userId
├── label: string             // 如 "第1-2节"
├── startTime, endTime: time
└── dayOfWeek: int

WeeklySchedule                    // 某教学周的课表
├── id, userId
├── teachingWeek: int         // 第 N 周
├── entries: ScheduleEntry[]
└── source: "manual" | "template"

ScheduleEntry
├── id
├── courseId: string
├── dayOfWeek: int            // 1=周一 … 7=周日
├── startTime, endTime: time  // 或 periodSlotId
├── isCancelled: boolean      // 停课标记
└── notes: string

ScheduleTemplate                  // 周次模式模板
├── id, name: string
├── applyToWeeks: int[] | "odd" | "even" | "all"
└── entries: ScheduleEntry[]
```

## 4. 对外接口（概念层）

| 接口 | 说明 | 消费者 |
|------|------|--------|
| `getScheduleForWeek(n)` | 第 n 周完整课表 | 07, 09, UI |
| `getScheduleForDate(date)` | 结合 01 算周次后返回当日课表 | 08, UI |
| `getNextClass(fromDateTime)` | 下一节未开始课程 | 08 |
| `getHardBlocks(weekRange)` | 不可排程时间块列表 | 07 |
| `checkConflict(datetime, duration)` | 是否与上课冲突 | 03, 07 |

## 5. 数据流

```
ScheduleTemplate ──复制──► WeeklySchedule (按周)
                                │
                                ▼
                         ScheduleEntry + Course
                                │
              ┌─────────────────┼─────────────────┐
              ▼                 ▼                 ▼
         08 课前提醒        07 硬约束          09 教学课时
```

## 6. 目录结构（建议实现时）

```
docs/modules/02-school-schedule/
├── ARCHITECTURE.md
├── RULES.md
├── src/
│   ├── models/
│   ├── services/
│   │   ├── week-resolver.ts    // 依赖 01 的 getTeachingWeek
│   │   ├── template-applier.ts
│   │   └── conflict-checker.ts
│   └── api/
└── tests/
```
