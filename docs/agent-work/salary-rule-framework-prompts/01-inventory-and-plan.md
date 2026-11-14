# 任务 01：现状盘点与实施细化（只读）

> 使用方式：把 `00-common-rules.md` 和本文件一起发给 AI。本任务**只读**，不改任何代码、数据库或服务器。

## 目标

在动手实现之前，把方案和现有代码逐项对上，产出一份可执行的实施清单，避免后续任务改错位置或遗漏旧逻辑。

## 必读

- 方案全文，重点：第三节（写死规则的位置）、第九节（存储与同步）、第十五节（迁移）、第十六节（实施顺序）。
- `app_flutter/lib/domain/services/` 下的 `grade_salary.dart`、`institution_salary.dart`、`institution_salary_rule_kind.dart`、`session_salary_sync.dart`、`conversion_reward_service.dart`、`builtin_institutions.dart`、`record_sync_store.dart`。
- `app_flutter/lib/modules/tutoring/ui/institution_salary_panel.dart`。
- `server/src/record-sync.mjs`、`server/src/reviews.mjs`、`server/src/data-transfers.mjs`、`server/src/data-pack-tables.json`、`server/src/data-pack-schema.sql`。
- 迁移 `012`、`044`、`045`、`046`、`048`、`049`。

## 要做的事

1. **旧算法清单**：列出所有计薪逻辑（单节课、试听、转化奖励、鸽子课、累计加价、超课时、全职底薪阶梯、结算、重算），写明文件、函数和当前行为，标出与方案第三节不一致的地方。
2. **数据流清单**：记课 → 写薪资 → 快照 → 结算 → 同步 → 数据包导入导出的完整链路，以及每一步读写的表和列。
3. **同步现状**：服务端如何校验列、如何合并冲突、触发器如何创建；客户端和安卓端当前发送哪些请求头。确认方案第九节第三部分列出的三个问题在代码中的位置。
4. **影响面**：列出后续每个任务（02～17）需要改动的具体文件和测试文件。
5. **实库快照**：只读查询实库，统计机构、学生、课次、薪资记录、已结算记录的数量；列出每个机构的规则类型；指出无法从现有数据可靠推断课次所属机构的情况。
6. **风险与疑问**：列出方案在代码层面难以落实或存在歧义之处。

## 不在本任务范围

- 任何代码、迁移、实库或服务器改动。

## 验收标准

- 每条旧计薪规则都能对应到方案中的某个规则包能力；对应不上的单独列出。
- 后续任务的文件清单具体到路径。

## 交付

在 `docs/agent-work/salary-framework-01-inventory.md` 写出盘点报告，并按 `00` 第六部分回复。疑问需用户确认的，列在报告最后。
