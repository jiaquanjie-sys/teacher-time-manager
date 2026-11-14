# 05 - 学习时间模块 · 架构设计

## 1. 模块定位

管理备课、科研、考证、技能提升等非授课类学习活动，支持项目化跟踪、时间块预约与进度统计，并与任务导入、排程引擎联动。

## 2. 职责边界

### 负责

- 学习项目（含子任务、截止日期、预估总时长）
- 学习时间块的预约与完成记录
- 项目进度与本周学习时长统计
- 向排程引擎提供带截止日期的可变任务块

### 不负责

- 学校正式课表（→ 02）
- 原始任务文本解析（→ 06-task-import）

## 3. 核心实体

```
StudyProject
├── id, userId
├── title: string
├── category: "lesson_prep" | "research" | "certification" | "skill" | "other"
├── description: string
├── deadline: date              // 可选
├── estimatedTotalMinutes: int
├── spentMinutes: int           // 累计已学
├── priority: "low" | "medium" | "high" | "urgent"
├── status: "active" | "paused" | "completed" | "archived"
└── createdAt, updatedAt

StudyTask                         // 项目下可拆分子任务
├── id, projectId
├── title: string
├── estimatedMinutes: int
├── spentMinutes: int
├── isDone: boolean
└── order: int

StudySession                      // 一次学习记录
├── id, projectId, taskId
├── scheduledStart, scheduledEnd: datetime
├── actualStart, actualEnd: datetime
├── durationMinutes: int
├── source: "manual" | "engine" | "imported"
└── notes: string
```

## 4. 对外接口（概念层）

| 接口 | 说明 | 消费者 |
|------|------|--------|
| `getActiveProjects()` | 待学习项目 | 07, UI |
| `getSchedulableTasks()` | 含剩余时长与截止日的任务列表 | 07 |
| `scheduleSession(session)` | 写入计划块 | 07 |
| `completeSession(id, actual)` | 完成并更新 spentMinutes | 09 |
| `getWeeklyStudyMinutes(week)` | 周学习时长 | 09, 08 |

## 5. 与 06 任务导入的衔接

```
06 解析出 type=study 的任务
        │
        ▼
创建 StudyProject 或 StudyTask（待用户确认）
        │
        ▼
进入 getSchedulableTasks() 供 07 排程
```

## 6. 目录结构（建议实现时）

```
docs/modules/05-study-time/
├── ARCHITECTURE.md
├── RULES.md
├── src/
│   ├── models/
│   ├── services/
│   └── api/
└── tests/
```
