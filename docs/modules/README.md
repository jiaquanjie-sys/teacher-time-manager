# 模块业务规格

各模块目录包含两份权威文档：

| 文件 | 说明 |
|------|------|
| `RULES.md` | 业务规则、编号约束、校验逻辑（**最高优先级**） |
| `ARCHITECTURE.md` | 数据模型、接口边界、表结构 |

当前实现位于 `app_flutter/lib/modules/`。旧 Vue 对照位于 `src/modules/{同名}/`（已冻结，见 [`../LEGACY.md`](../LEGACY.md)）。


| 编号 | 规格目录 | 代码目录 |
|------|----------|----------|
| 01 | [01-user-settings](01-user-settings/) | `src/modules/user-settings/` |
| 02 | [02-school-schedule](02-school-schedule/) | `src/modules/school-schedule/` |
| 03 | [03-tutoring](03-tutoring/) | `src/modules/tutoring/` |
| 04 | [04-fitness](04-fitness/) | `src/modules/fitness/` |
| 05 | [05-study-time](05-study-time/) | `src/modules/study-time/` |
| 06 | [06-task-import](06-task-import/) | `src/modules/task-import/` |
| 07 | [07-scheduling-engine](07-scheduling-engine/) | `src/modules/scheduling-engine/` |
| 08 | [08-notifications](08-notifications/) | `src/modules/notifications/` |
| 09 | [09-statistics](09-statistics/) | `src/modules/statistics/` |

Agent 任务卡与实现状态见 [`../agents/`](../agents/README.md)。
