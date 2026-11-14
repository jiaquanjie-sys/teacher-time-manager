# 06 - 任务导入与解析模块 · 架构设计

## 1. 模块定位

实现「一键导入」：从剪贴板、纯文本、表格等来源批量解析任务，识别标题、截止日、预估时长与类型，经用户确认后分发到 05（学习）、03（辅导相关）或其他模块。

## 2. 职责边界

### 负责

- 多格式导入入口与解析管道
- 自然语言/规则化字段提取
- 导入预览与批量编辑确认
- 解析结果路由到目标模块

### 不负责

- 导入后的排程（→ 07）
- 学习项目的长期进度管理（→ 05）

## 3. 核心实体

```
ImportBatch
├── id, userId
├── source: "clipboard" | "text" | "csv" | "excel" | "ical"
├── rawContent: string        // 或文件引用
├── status: "parsing" | "preview" | "confirmed" | "failed"
├── createdAt
└── items: ImportItem[]

ImportItem
├── id, batchId
├── rawLine: string
├── parsedTitle: string
├── parsedDeadline: date | null
├── parsedDurationMinutes: int | null
├── parsedType: "study" | "tutoring" | "fitness" | "general" | "unknown"
├── parsedPriority: string
├── confidence: float         // 0–1 解析置信度
├── userConfirmed: boolean
├── targetModule: string      // 路由目标
└── targetEntityId: string    // 确认后写入的实体 ID
```

## 4. 解析管道

```
Raw Input
    │
    ▼
Format Detector (csv / line / ical)
    │
    ▼
Field Extractor
    ├── 截止日期：明天、下周五、2025-06-15
    ├── 时长：2小时、90分钟、半天
    ├── 类型关键词：备课、辅导、跑步、论文
    └── 优先级：紧急、重要
    │
    ▼
ImportItem[] → 用户预览编辑
    │
    ▼
Router → 05 / 03 / 04 / 通用待办池
```

## 5. 对外接口（概念层）

| 接口 | 说明 | 消费者 |
|------|------|--------|
| `importFromClipboard()` | 读取剪贴板并解析 | UI |
| `importFromText(text)` | 粘贴文本 | UI |
| `importFromFile(file)` | CSV/Excel | UI |
| `previewBatch(id)` | 返回待确认 items | UI |
| `confirmBatch(id, edits)` | 确认并路由 | 05, 03, 04 |
| `getDefaultDuration(type)` | 类型默认时长 | 内部 |

## 6. 目录结构（建议实现时）

```
docs/modules/06-task-import/
├── ARCHITECTURE.md
├── RULES.md
├── src/
│   ├── parsers/
│   │   ├── date-parser.ts
│   │   ├── duration-parser.ts
│   │   └── type-classifier.ts
│   ├── routers/
│   └── api/
└── tests/
    └── fixtures/             // 样例导入文本
```
