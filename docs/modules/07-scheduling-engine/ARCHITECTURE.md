# 07 - 智能排程引擎模块 · 架构设计

## 1. 模块定位

系统「大脑」：汇总学校课、辅导、学习、健身、导入任务与作息偏好，估算时长、解决冲突，生成日/周计划；支持一键规划与局部重排。

## 2. 职责边界

### 负责

- 统一时间块模型（硬块 / 软块 / 可变块）
- 从各模块拉取约束与待排任务
- 排程算法与冲突解决
- 生成 `SchedulePlan` 供 UI 展示与用户调整
- 在用户确认后写回各业务模块（若 01 开启自动排程）

### 不负责

- 各业务数据的 CRUD（→ 02–06）
- 推送提醒（→ 08，读取生成后的计划）

## 3. 时间块统一模型

```
TimeBlock
├── id, sourceModule: string
├── sourceEntityId: string
├── type: "hard" | "soft" | "flexible"
├── category: "school" | "tutoring" | "study" | "fitness" | "break" | "buffer"
├── start, end: datetime
├── isLocked: boolean
├── priority: int               // 越大越难挪动
└── metadata: object
```

## 4. 排程输入聚合

```
01 UserPreferences     → 可用时段、午休
02 getHardBlocks       → 学校课
03 getTutoringBlocks   → 辅导
04 getSoftConstraints  → 运动目标
05 getSchedulableTasks → 学习任务 + deadline + 剩余分钟
06 待办池              → 未分类任务
```

## 5. 核心实体

```
SchedulePlan
├── id, userId
├── scope: "day" | "week"
├── startDate, endDate
├── blocks: TimeBlock[]
├── status: "draft" | "applied" | "stale"
├── generatedAt
└── version: int

SchedulingRequest
├── userId
├── scope, startDate, endDate
├── options: {
│     respectLocked: true,
│     minBreakMinutes: 10,
│     maxContinuousStudyMinutes: 120,
│     preferMorningForStudy: boolean
│   }
└── taskIds: string[]           // 可选：仅排部分任务
```

## 6. 算法流程（概念）

```
1. 收集 hard blocks，标记不可占用区间
2. 在 01 作息内生成 candidate slots（扣除午休、睡眠缓冲）
3. 按优先级排序 flexible 任务：
   deadline 近 > urgent > 辅导备课关联 > 普通学习 > 健身
4. 贪心 / 区间调度：填入 slots，保证 minBreak
5. 检查 04 周运动次数，不足则在剩余 slot 插入 fitness
6. 输出 draft SchedulePlan
7. 用户确认 → applied，写回 04/05 的 plan/session
```

## 7. 对外接口（概念层）

| 接口 | 说明 | 消费者 |
|------|------|--------|
| `generatePlan(request)` | 生成草稿计划 | UI |
| `applyPlan(planId)` | 应用计划 | 04, 05 |
| `replan(fromDate, changedBlocks)` | 局部重排 | UI |
| `explainBlock(blockId)` | 解释为何排在此（可选） | UI |

## 8. 目录结构（建议实现时）

```
docs/modules/07-scheduling-engine/
├── ARCHITECTURE.md
├── RULES.md
├── src/
│   ├── models/
│   ├── collectors/           // 从各模块拉数据
│   ├── algorithms/
│   │   ├── slot-generator.ts
│   │   └── priority-sorter.ts
│   └── appliers/             // 写回各模块
└── tests/
```
