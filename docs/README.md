# 开发文档索引

本目录存放教师时间管理系统的规格与样例文档。

- **当前实现**：`app_flutter/`（Flutter Desktop）
- **业务规格**：`docs/modules/`（RULES 仍为权威）
- **数据库迁移**：`migrations/manifest.json` + `src/modules/*/migrations/`（历史路径）+ `app_flutter/assets` 同步副本

## 快速入口

| 文档 | 说明 |
|------|------|
| [计薪规则框架化（规则包）设计方案](salary-rule-framework-design-2026-11-02.md) | 2026-11-02；所有机构规则改为规则包、用户自制规则、官方文档与 AI 制作；**待确认** |
| [Codex 阶段工作归档（2026-09～11）](agent-work/2026-11-01-codex-period-archive.md) | 联网/同步/服务端等阶段性汇总；回归后总览入口 |
| [同步、编辑保护与运行诊断改造方案](sync-editing-redesign-2026-10-29.md) | 2026-10-29 方案；含已确认决策、前后端改造、迁移与验收清单；实现见归档与 release notes |
| [技术栈](tech-stack.md) | Flutter Desktop + Dart + SQLite |
| [Windows 安装包](../app_flutter/installer/README.md) | 打包与数据目录 |
| [旧栈说明](LEGACY.md) | 源码已备份移出；迁移路径仍保留 |
| [本地优先策略（历史单机阶段）](LOCAL-FIRST.md) | 历史方案；联网同步改造请参见上方新方案 |
| [故障排查备忘录](troubleshooting.md) | 课时/薪资核对 |

## 目录结构

```
docs/
├── README.md
├── tech-stack.md
├── LEGACY.md
├── LOCAL-FIRST.md
├── troubleshooting.md
├── modules/          # 各模块 RULES + ARCHITECTURE
└── samples/          # 课表导入样例与格式说明
```

## 模块规格（`docs/modules/`）

详见 [`modules/README.md`](modules/README.md)。

**规则优先级**：`RULES.md` > `ARCHITECTURE.md` > 实现代码。新功能写在 `app_flutter/`。

## 样例数据（`docs/samples/`）

| 文件 | 说明 |
|------|------|
| [school-schedule-xls-format.md](samples/school-schedule-xls-format.md) | 教务 Excel 课表矩阵格式 |
| [school-period-times.md](samples/school-period-times.md) | 本校节次时间 |

## 维护说明

- 业务规则变更先改对应模块 `RULES.md`，再改 Flutter 代码。
- 新增 SQL：写入清单路径、同步 `app_flutter/assets`，并对实库执行（见 `.cursor/rules/apply-db-migrations-live.mdc`）。
