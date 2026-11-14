# 08 - 提醒与通知模块 · 架构设计

## 1. 模块定位

统一提醒调度中心：课前提示、辅导提醒、任务截止、健身/学习到点通知，以及计划陈旧、运动不足等智能提醒。遵守 01 的全局通知开关。

## 2. 职责边界

### 负责

- 提醒规则配置（继承 01 默认值 + 按类型覆盖）
- 定时扫描与触发队列
- 通知渠道适配（应用内、系统通知；邮件/微信后期扩展）
- 提醒历史与免打扰时段

### 不负责

- 课表、任务数据来源（只读各模块 API）
- 业务数据修改

## 3. 核心实体

```
NotificationRule
├── id, userId
├── eventType: "class_before" | "tutoring_before" | "task_deadline" |
│               "fitness_before" | "study_before" | "weekly_plan" | "custom"
├── leadMinutes: int            // 提前量
├── enabled: boolean
├── channel: "in_app" | "system" | "email"
└── scopeFilter: object         // 如特定课程、班级

NotificationJob
├── id
├── ruleId
├── fireAt: datetime
├── payload: {
│     title, body, deepLink,
│     sourceModule, sourceEntityId
│   }
├── status: "pending" | "sent" | "cancelled" | "failed"
└── sentAt: datetime

QuietHours
├── userId
├── startTime, endTime: time    // 如 22:00–07:00
└── exceptEventTypes: string[]  // 课前提醒是否例外
```

## 4. 触发源映射

| eventType | 数据来源 | 扫描逻辑 |
|-----------|----------|----------|
| class_before | 02 `getNextClass` | 每 1 分钟或注册 exact alarm |
| tutoring_before | 03 `getTutoringBlocks` | 同上 |
| task_deadline | 05 projects, 06 待办 | 截止日当天 09:00 + 提前 1 天 |
| fitness_before | 04 `FitnessPlan` | 开始前 leadMinutes |
| study_before | 05 `StudySession` planned | 同上 |
| weekly_plan | 07 stale plan | 周日 20:00 |

## 5. 对外接口（概念层）

| 接口 | 说明 | 消费者 |
|------|------|--------|
| `scheduleJobs(from, to)` | 重建时间段内任务 | 内部 cron |
| `cancelJobsForEntity(module, id)` | 实体变更时取消 | 02–07 |
| `sendTestNotification()` | 测试渠道 | UI |
| `getNotificationHistory(limit)` | 历史记录 | UI |

## 6. 目录结构（建议实现时）

```
docs/modules/08-notifications/
├── ARCHITECTURE.md
├── RULES.md
├── src/
│   ├── schedulers/
│   ├── channels/
│   └── api/
└── tests/
```
