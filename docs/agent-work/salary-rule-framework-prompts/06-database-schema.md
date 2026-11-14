# 任务 06：数据库结构（客户端迁移 + 服务端表）

> 使用方式：把 `00-common-rules.md` 和本文件一起发给 AI。前置：任务 02 完成。**本任务必须严格执行 `00` 第三部分的数据库规则。**

## 目标

一次性建立框架需要的全部数据结构，并同步到仓库根迁移、assets、实库和服务端。

## 必读

- 方案第九节第一、二部分（客户端与服务端表）、第五部分（新账号与旧种子机构）。
- 决策 D25、D27、D29、D31～D34。

## 客户端新增（按方案第九节第一部分）

- `user_rule_packages`：`(package_id, version)` 唯一，内容不可原地修改。
- `salary_institutions` 新增：`official_institution_id`、`calculation_group_id`、`calc_mode`（`rules`/`legacy`）、用户可见状态（用于隐藏无引用种子机构）。
- `institution_rule_revisions`：不可变规则修订与参数快照。
- `institution_rule_effective_events`：追加式生效事件（按阶段），含 `supersedes_event_id`。
- `salary_calculation_groups` 及组级规则修订、机构加入/移出计薪组的历史。
- `tutoring_sessions` 新增：`institution_id`、`pricing_order_key`、发生时区、本地日期快照。
- `salary_obligations` 及兑现事件表。
- `salary_ledger_entries`：不可变薪资账本（冲销引用原记录）。
- `salary_period_records`：以 `line_id` 而非显示名称作为关联键。
- `custom_field_definitions`、`custom_field_values`（学生、课次、机构、期间四种归属）。
- `rule_migration_state`、`rule_migration_backup`。

## 服务端新增（按方案第九节第二部分）

`official_institutions`、`rule_packages`（含摘要、签名、密钥 ID）、`shared_rule_packages`、`rule_migration_reports`、`account_rule_assignments`、`migration_backup_refs`，以及更新发布记录的「强制安装」和「最低可同步版本」字段。

## 要做的事

1. 编写迁移 `050` 起的 SQL；外键、唯一约束和索引齐全。已确认账本、已发布规则版本用触发器或约束阻止原地更新和删除。
   - 同步修改 `tools/generate_cloud_pack_schema.py` 中写死的 `schemaVersion`（当前为 49），重新生成 `server/src/data-pack-schema.sql`。
   - 客户端加列后必须重建对应的 `sync_*` 触发器（现有触发器用 `CREATE TRIGGER IF NOT EXISTS` 创建，不会自动更新），否则新列不会被同步。
2. 同步 assets，备份实库后对实库执行，写入 `schema_version`，逐表逐列核对。
3. 更新同步白名单与按版本裁剪规则（接任务 02），新表新列只下发给支持的客户端：
   - 在 `server/src/sync-schema.json` 的 `additions` 中按新结构版本登记新增的表和列，并在 `apps` 中登记新应用版本对应的结构版本；漏登记时服务端测试会失败；
   - 只能新增表或列，新列必须可空或带默认值；不得改名、删列或改类型；
   - 发布顺序：先部署服务器，再发布客户端。
4. 更新数据包：`data-pack-tables.json`、`data-pack-schema.sql`、`data-pack-relations.json` 及客户端导入导出包含新表；旧数据包导入时机构按 `legacy` 处理。
5. **种子机构（D25）**：新账号的文小星、睿学种子行在没有任何学生、课次、薪资、评价引用时标为隐藏；已有引用的保持显示；不得破坏现有外键。
6. 本任务**只建结构**，不改变任何现有计薪行为；旧代码仍按原逻辑运行。

## 验收标准

- 实库 `PRAGMA table_info` 与 `schema_version` 核对全部通过，并贴出结果。
- 新库从零迁移、旧库升级迁移两种情况测试通过。
- 账本与已发布版本的更新、删除被数据库拒绝。
- 旧客户端同步不受新表影响；数据包往返测试包含新表。
- 现有全部测试通过，软件实际运行行为与改动前一致。

## 交付

按 `00` 第六部分回复，并写工作记录（附实库核对输出）。
