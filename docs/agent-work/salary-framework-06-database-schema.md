# 任务 06：数据库结构（客户端迁移 + 服务端表）· 工作记录

| 项 | 内容 |
|---|---|
| 日期 | 2026-11-04 |
| 依据 | 方案第九节 9.1～9.5、第五节 5.3/5.4、第六节 6.4/6.5、第十二节、第十五节；决策 D25、D27、D29～D34、D37～D43；任务 01～03 工作记录 |
| 范围 | 迁移 `050`、assets 同步、桌面端同步与数据包接线、服务端新表与同步登记、测试 |
| 未做 | **实库迁移尚未执行**（按用户选定的方案 A，由协调方在用户关闭 0.2.34 后执行，见第五节）；未改安卓、未打包、未发布、未部署；未改 `docs/agent-work/README.md` 与方案文档（按本次指令） |
| 修订 | 2026-11-04 按用户对第九节三个问题的答复修订：服务器对旧视图静默丢弃（第三节 3.4）、旧数据包识别与转换钩子（第四节 4.1） |
| 行为 | 只建结构。现有计薪、界面和旧算法不读取任何新表新列；只有同步、数据包、资料清理三处“搬运”逻辑接入了新结构 |

---

## 一、迁移清单

只新增一个迁移：`migrations/050_salary_rule_framework.sql`（结构版本 50），已登记 `migrations/manifest.json`，同名文件与 manifest 已同步到 `app_flutter/assets/project_root/migrations/`（哈希一致）。全部是新增表、新增列、索引和触发器；新列均可空或带默认值。

### 1.1 既有表新增列

| 表 | 新列 | 说明 |
|---|---|---|
| `salary_institutions` | `official_institution_id TEXT` | 官方机构身份（服务端 `official_institutions.id`） |
| | `calculation_group_id TEXT` | 当前所属计薪组（历史见成员事件表） |
| | `calc_mode TEXT NOT NULL DEFAULT 'legacy'` | `legacy` / `rules`，CHECK 约束 |
| | `user_visible INTEGER NOT NULL DEFAULT 1` | 用户可见状态（D25） |
| `tutoring_sessions` | `institution_id`、`pricing_order_key`、`occurrence_timezone`、`occurrence_local_date` | 均可空；`pricing_order_key` 非空时唯一（部分唯一索引） |

### 1.2 新增表（客户端，全部随账号同步）

| 表 | 主键 | 要点 |
|---|---|---|
| `user_rule_packages` | `(package_id, version)` | 内容、摘要、来源不可改；只能改 `hidden`；不可删除 |
| `salary_calculation_groups` | `id` | 可改名、可停用（`archived`）；不可删除 |
| `institution_rule_revisions` | `id` | 不可变：`package_id`、`version`、`package_source`、`content_hash`、`params_snapshot` |
| `institution_rule_effective_events` | `id` | 追加式；按 `stage`（session/obligation/period）；`kind` 为 `apply`（必须带 `revision_id`）或 `stop`（回退时停止新计算）；`supersedes_event_id` 每个事件最多被取代一次 |
| `salary_group_rule_revisions`、`salary_group_rule_effective_events` | `id` | 计薪组级的修订与生效事件，结构同上，外键指向计薪组 |
| `salary_group_membership_events` | `id` | 机构加入/移出计薪组的追加式历史（`join`/`leave` + 生效日 + `supersedes_event_id`） |
| `salary_obligations` | `id`（引擎 `obligation_id`） | `pricing_context` 保存创建时冻结的学生、年级、机构计价资料（D42）；`(template_id, source_event_id)` 唯一；来源、修订、计价快照不可改，`remaining`/`status`/`snapshot` 可推进；不可删除 |
| `salary_obligation_events` | `id` | 兑现/取消/到期/冲销等状态事件，追加式；兑现事件可带当次 `pricing_revision_id` 与 `pricing_context` |
| `salary_ledger_entries` | `id` | 不可变账本，金额 `amount_fen` 整数分；`entry_kind` 为 normal/deduction/reversal/adjustment，只有非 normal 可为负且必须写原因；冲销必须引用原记录，每条记录最多被冲销一次；只允许 `confirmed → settled` |
| `salary_period_records` | `id` | 以 `line_id` 关联（显示名只作 `line_label`）；`calculation_scope`（institution/group）+ `scope_id`；`status` 为 preview/void/locked/settled；每个作用域 + 期间 + `line_id` 只能有一条已锁定或已结算记录；锁定后只允许 `locked → settled` |
| `custom_field_definitions` | `id` | CHECK 强制 `id = 包ID:字段key:schemaVersion`（D34）；身份与类型不可改；只能停用，不可删除 |
| `custom_field_values` | `(definition_id, owner_type, owner_id)` | 归属 student/lesson/institution/period；触发器拒绝与字段定义归属不一致的值 |
| `rule_migration_state` | `id` | `scope_type` 为 account/institution/group；状态 not_migrated/in_progress/legacy_retained/active/rolled_back/partial_rollback；`effective_path`（initial/deferred_binding/forced，对应 D26 三条路径）与 `effective_from`；`migration_operation_id`、`operation_kind`、`server_revision` |
| `rule_migration_backup` | `id` | 切换前的金额、快照与机构配置；不可修改、不可删除 |
| `salary_write_guard` | `id=1` | **仅本机**，不同步、不进数据包；见 1.3 |

### 1.3 不可变约束的实现

- 每张需保护的表用 `BEFORE UPDATE` / `BEFORE DELETE` 触发器拒绝改写；`UPDATE` 只有在受保护列真的变化时才拒绝，同步写回相同内容不会被误拦。
- `salary_write_guard.maintenance=1` 时放行。只有三处会在**同一事务的保存点内**临时放行，出错或崩溃时随事务回滚，不会遗留放行状态：
  1. 数据包导入（整体恢复，导入前已有整库备份）；
  2. 资料关联清理（删除孤立记录属于修复）；
  3. 逐条同步应用服务器记录（服务器为权威，D33）。
- 服务端 `validatePack` 的内存校验库同样打开放行，保证孤立的账本记录能被清理而不是整包报错。
- 迁移运行器原来按分号切分语句，无法执行触发器；已改为识别 `CREATE TRIGGER … ; END`。

### 1.4 外键策略

- 只在框架表之间声明外键（修订 ← 生效事件、计薪组 ← 组级修订/事件/成员事件、权益 ← 权益事件、账本 ← 冲销、字段定义 ← 字段值、事件 ← 取代事件）。被引用的一方都不可删除。
- **历史表不对旧业务表（机构、学生、课次）声明外键**。否则旧版或其他设备删除学生、机构时，同步写入会在提交时触发外键失败而卡住，资料清理也会把审计历史当孤儿删掉。这些关联由后续任务在业务代码中校验。

### 1.5 D25 种子机构隐藏

- 迁移时：`inst-default`、`inst-ruixue` 若没有任何学生、课次、评价引用（薪资经课次、学生间接引用）即标为隐藏。种子行本身保留，旧外键与旧数据包不受影响。
- 新库：两个种子行迁移后都是隐藏。
- 实库（副本验证）：文小星 33 名学生、睿学 2 名学生，**都保持显示**。
- 为保证“有引用就显示”在同步、导入、记课时始终成立，加了触发器：学生、课次、评价写入机构引用时自动取消隐藏；被引用的机构即使收到 `user_visible=0` 也会恢复为 1。

---

## 二、同步登记（`server/src/sync-schema.json`）

```json
"apps": { "0.2.34": 49, "0.2.35": 50 },
"additions": { "50": { "tables": [15 张框架表], "columns": {
  "salary_institutions": ["official_institution_id","calculation_group_id","calc_mode","user_visible"],
  "tutoring_sessions": ["institution_id","pricing_order_key","occurrence_timezone","occurrence_local_date"] } } }
```

- 桌面端版本改为 **0.2.35+36**（`pubspec.yaml`、`update_version.dart`）。服务端已有测试要求“当前桌面版本能协商到服务端当前结构”，不改版本号就无法登记结构 50。这只是版本号，**没有打包或发布**。
- 新增服务端测试：按 manifest 逐版本构建结构，比较 49→50 的新增表和列必须与 `additions` 完全一致，且新列可空或带默认值、不删列不改名。以后漏登记会直接失败。
- 发布顺序不变：先部署服务器，再发布客户端。

## 三、捕获安全设计（防止新客户端或旧客户端向旧服务器推送新列）

### 3.1 风险

桌面端会按列集合重建同步触发器。若新版连接仍是旧代码的正式服务器（只认结构 49，遇到未知列返回 400），把新列写进触发器就会永远推送失败；而且触发器存在库里，之后重新打开 0.2.34 也会带着新列推送。

### 3.2 做法

1. **服务器声明可接收的列**：新服务器的 `/v2/sync/bootstrap` 除 `keys` 外，增加 `schema`（协商后的结构版本）和 `columns`（每张表可接收的列，已按客户端视图裁剪，并去掉 `user_preferences` 的本机设置列）。旧客户端会忽略这两个字段。
2. **按交集建触发器**：`RecordSyncStore.install(keys, serverColumns:)` 只为“本机列 ∩ 服务器声明列”建触发器；服务器没有声明的表不建触发器，并删除这类表上已有的同步触发器。
3. **服务器未声明时按最老结构**：旧服务器不返回 `columns`，客户端按 `server/src/sync-schema.json` 中 `oldestSchema` 之后的全部 `additions` 隐藏表和列，即只捕获结构 49 的内容。**框架表只在服务器声明支持时才同步。**
4. **唯一来源**：客户端副本 `app_flutter/lib/domain/services/sync_schema_contract.dart` 由 `tools/generate_cloud_pack_schema.py` 从服务器 JSON 生成；Flutter 测试逐字段比较两份内容。
5. **其余出口一并收口**：
   - `localRow` 只返回捕获列，启动对账、三方合并、冲突向导都不会因为服务器看不到的列而把整表记成“本机修改”；
   - `prepare()` 推送前再按捕获列裁剪；已排队但含有不被接收的表或列的待提交组会拆开重组（它从未被该服务器接受过）；
   - 整包上传（旧单机迁移 `/v1/legacy-migration` 的 `pack` 与 `originalJson`、未启用逐条同步账号的 `PUT /v1/snapshot`）按服务器结构裁剪，并把 `schemaVersion` 压到服务器结构（旧服务器会拒绝高于 49 的数据包）。
6. 服务器声明的列与结构保存在账号目录 `record-sync-columns.json`；**`record-sync-keys.json` 格式不变**，因为已安装的 0.2.34 也读它。

### 3.4 服务器对旧视图静默丢弃（用户决定，2026-11-04）

客户端收口只能约束新版。已安装的 0.2.34 在库迁移到 050 后，启动对账会用 `SELECT *` 把整行（含新列）重新排队；新版连过新服务器后留下的宽触发器，也会被 0.2.34 原样保留（它只“不存在才创建”）。为了不让旧版卡在 400，服务器改为：

- `POST /v2/sync/push`：
  - 表不在该客户端视图内但服务器认识：整条记录静默忽略，不存储，也不出现在回执里；
  - 列不在该客户端视图内但服务器认识：静默去掉，服务器原值按已有的字段级保留规则不变；
  - 服务器当前结构里根本没有的表或列：仍按原校验拒绝（400）。
- 整包写入（`PUT /v1/snapshot`、`/v1/legacy-migration`）：按视图去掉隐藏的表和列后，再用旧快照补回服务器原值；完全未知的表或列仍拒绝。
- 回执只含该客户端可见的列。只去掉了隐藏列的行，内容与服务器相同，版本号不增加。旧客户端 `accept()` 删除整批日志、用裁剪后的行更新 `sync_base`，本机新列保持原值，不会再次排队，**不会形成重发循环**（Flutter 测试按 0.2.34 行为模拟：本机捕获新列 → 推送 → 收到裁剪回执 → 日志与待提交清空 → `prepare()` 为空 → 同一变更经拉取再次到达也不排队）。同一操作重发得到相同回执。
- 最低可同步版本开关（D37/D40）仍优先：开启时旧版推送在裁剪之前就返回 426。
- 附带修正：逐条推送写入快照时，快照的 `schemaVersion` 标记提升到写入方的结构版本（只升不降），恢复时不会把已有框架数据的快照误判为旧数据包。

因此第九节原问题 2 中的降级风险已经消除：新版连过新服务器后再打开 0.2.34，它推送的新列和框架表记录会被丢弃而不是被拒绝。

### 3.3 验证覆盖

- 新客户端 + 旧服务器：新列、新表不进触发器；只改新列不产生同步记录；推送行不含新列；整包裁剪与版本下调。
- 新客户端 + 新服务器：新列、新表被捕获并推送；声明的列持久化。
- 同一个库从新服务器换到旧服务器：触发器收缩、框架表触发器被删除、已排队的宽结构待提交组被重组；再换回新服务器后重新扩展。
- 旧服务器重连对账：本机新列与云端不同，也不会被重新排队或记冲突。
- 工作台级：带声明的启动写出列文件并推送 `calc_mode`；同一账号随后遇到不声明的服务器，列文件删除、触发器收缩，推送行不含 `calc_mode`。

## 四、数据包

| 位置 | 改动 |
|---|---|
| `DataPackService.importTableOrder` | 加入 15 张框架表（父表在前）；`salaryFrameworkTables` 列表 |
| 导出选项 | 框架表随“辅导”资料整体导出，即使不含已完成课次的历史 |
| 导入 | 导入在放行保存点内执行，覆盖导入可以整体替换已确认账本；没有 `calc_mode` 的机构行按 `legacy` 导入；旧数据包见 4.1 |
| `data-pack-tables.json` / `data-pack-schema.sql` | 由生成器重新生成；生成器改为从 manifest 取最高版本，不再写死 49；同时生成客户端同步合约 |
| `data-pack-relations.json` 与 `DataIntegrityCleaner` | 新增可选关联 `salary_institutions.calculation_group_id → salary_calculation_groups`（失效时置空）；框架表之间的关联用 SQL 外键，由现有外键检查清理 |

### 4.1 旧数据包（框架之前）的识别与转换钩子（用户决定，2026-11-04）

用户决定：旧数据包必须识别出来，并用迁移助手（任务 11）的同一套转换变成新框架数据。转换器属于任务 11；本任务只负责识别、标记和清理。

- **识别**：同时满足以下条件才算旧数据包：
  - `schemaVersion` 缺失或小于 50（`DataPackService.frameworkSchemaVersion`）；
  - 包内有辅导资料（机构、学生、课次或薪资记录）；
  - 包内没有任何框架表，机构行也没有 `calc_mode`。
  后两条用来防止标记偏旧的云端快照被误判（这类快照里已有逐条同步写入的框架数据）。
- **覆盖导入**：先在放行保存点内清空本机全部框架表（含迁移状态），再导入；导入后所有机构为 `legacy`。导入前的整库自动备份照旧。
- **合并导入**：不清空框架表，只把包内机构行置为 `legacy`，账号迁移状态保持不变。
- **钩子**：`rule_migration_state` 中 `scope_type='account'`、`scope_id=''`（id 为 `account`）的行，`details.legacyImport = {packSchemaVersion, mode, importedAt}`。
  - 覆盖导入：该行重建为 `not_migrated`；
  - 合并导入：只写入该键。
  - 该行随账号同步。任务 11 的迁移助手看到这个键，就对本账号运行与首次迁移相同的转换，完成后删除该键。
- 云端导入（逐条同步账号）在副本库上执行同一逻辑，再把结果暂存为本机修改，因此清空与钩子也会同步到其他设备。

## 五、实库状态：**待执行（由协调方执行）**

- 核对时正式版 `teacher_time_manager.exe`（0.2.34，PID 16036）正在运行，按指令**没有改动实库**。用户选定方案 A：关闭 0.2.34 后由协调方运行脚本，此后日常使用新版。
- 已在实库副本上完整演练（备份 → 逐句执行 → 写入版本 → 核对），结果见下。

**执行方法**（先从托盘彻底退出软件）：

```powershell
cd D:\teacher-time-manager
python tools\apply_050_live.py
```

脚本行为：软件在运行时拒绝执行；要求当前版本为 49；先用 SQLite 备份到同目录 `data.db.before050-<时间>.sqlite`；在一个事务里逐句执行 050 并写入 `schema_version` 50；随后打印各表 `PRAGMA table_info`、`schema_version`、机构可见状态、外键与完整性检查。重复运行只做核对。

**实库副本上的核对结果（摘录）**：

```
执行前 schema_version MAX = 49
PRAGMA table_info(salary_institutions):
  14 official_institution_id    TEXT     notnull=0 default=None
  15 calculation_group_id       TEXT     notnull=0 default=None
  16 calc_mode                  TEXT     notnull=1 default='legacy'
  17 user_visible               INTEGER  notnull=1 default=1
PRAGMA table_info(tutoring_sessions):
  15 institution_id             TEXT     notnull=0 default=None
  16 pricing_order_key          TEXT     notnull=0 default=None
  17 occurrence_timezone        TEXT     notnull=0 default=None
  18 occurrence_local_date      TEXT     notnull=0 default=None
（16 张新表的 PRAGMA 全部打印，略）
SELECT version FROM schema_version: [46, 47, 48, 49, 50] (共 51 行, MAX=50)
salary_write_guard: [(1, 0)]
机构可见状态: [('inst-1781430125464-0','私课','legacy',1), ('inst-default','文小星','legacy',1), ('inst-ruixue','睿学','legacy',1)]
PRAGMA foreign_key_check: OK
PRAGMA integrity_check: ok
核对通过：迁移 050 的表、列、触发器、索引与 schema_version 均已存在。
```

> **注意：在新服务器部署之前，执行实库迁移后不要再用 0.2.34 连正式服务器。** 0.2.34 启动时用整库导出的摘要判断“本机是否干净”。加列后摘要必然变化，它会进入启动对账，用 `SELECT *` 把机构和课次整行（含新列）重新排队推送，而**旧**服务器会拒绝未知列。新版没有这个问题。新服务器部署后，3.4 的静默丢弃也能兜住 0.2.34。

## 六、服务端

| 文件 | 改动 |
|---|---|
| `server/src/rule-catalog-store.mjs`（新） | `installRuleCatalog(db)`：`official_institutions`、`rule_packages`（摘要、签名、密钥 ID、状态、更新策略；发布后不可改、不可删，只能 `published → retired`）、`shared_rule_packages`、`rule_migration_reports`（删账号时 `user_id` 置空，保留匿名报告）、`account_rule_assignments`（外键到具体规则包版本；`effective_month` 定下后不可改）、`migration_backup_refs` 与访问审计 `migration_backup_access`；用户相关表随账号删除级联 |
| `server/src/server.mjs` | `createService` 调用 `installRuleCatalog` |
| `server/src/updates.mjs` | `app_releases` 按需加列 `force_install`、`minimum_sync_version`；`latest()` 在 `release` 之外附带 `forceInstall`、`minimumSyncVersion`（旧客户端只读 `release`）；`list()` 带出这两项；新增 `setPolicy(build, …)`（后台入口归任务 11）；草稿插入改为写明列名 |
| `server/src/record-sync.mjs` / `sync-schema.mjs` | bootstrap 返回 `schema` 与 `columns`；推送对旧视图静默丢弃隐藏表和列（视图的 `accepts`/`reject` 改为 `strip`）；推送写入快照时提升结构标记 |
| `server/src/data-transfers.mjs` | 校验库打开放行；整包写入先 `strip` 再 `restore` |

## 七、改动文件

- 迁移：`migrations/050_salary_rule_framework.sql`（新）、`migrations/manifest.json`，及 `app_flutter/assets/project_root/migrations/` 下同名两个文件。
- 桌面端：`lib/data/db/migration_runner.dart`、`lib/domain/services/record_sync_store.dart`、`data_pack_service.dart`、`data_integrity_cleaner.dart`、`cloud_data_pack_transfer.dart`、`lib/app/cloud_gate.dart`、`salary_write_guard.dart`（新）、`sync_schema_view.dart`（新）、`sync_schema_contract.dart`（新，生成）、`update_version.dart`、`pubspec.yaml`。
- 服务端：`src/rule-catalog-store.mjs`（新）、`server.mjs`、`record-sync.mjs`、`sync-schema.mjs`、`sync-schema.json`、`data-transfers.mjs`、`updates.mjs`、`data-pack-tables.json`、`data-pack-schema.sql`（生成）、`data-pack-relations.json`。
- 工具：`tools/generate_cloud_pack_schema.py`、`tools/apply_050_live.py`（新）。
- 测试：`app_flutter/test/salary_framework_schema_test.dart`（新）、`sync_capture_safety_test.dart`（新）、`cloud_workspace_test.dart`；`server/test/rule-framework-schema.test.mjs`（新）、`sync-schema.test.mjs`、`record-sync.test.mjs`。

## 八、验证结果

| 命令 | 结果 |
|---|---|
| `server`: `npm test` | **46 / 46 通过**（新增 5 个；2026-11-04 修订后复跑，原“旧版推送新列被拒”的断言改为静默丢弃断言） |
| `app_flutter`: `flutter analyze` | **0 error、0 warning、145 info**，与基线 145 相同（修订后复跑） |
| `app_flutter`: `flutter test` | **407 通过、3 跳过、0 失败**（基线 391 + 2；新增 16 个，其中实库副本升级测试默认跳过；修订后复跑） |
| 实库副本升级测试 | `TTM_TEST_UPGRADE_DB=<副本>` 运行：版本 50、薪资记录数不变、被引用机构全部显示、全部 `legacy`、外键与完整性检查通过 |
| `apply_050_live.py --db <实库副本>` | 通过，输出见第五节；重复运行只核对 |
| `flutter build windows --release --dart-define=TTM_CLOUD_URL=https://api.teacherdesk.top` | **成功**，产物已包含 050 迁移；**未启动**（修订后重新构建） |

修订后新增或调整的覆盖：
- 旧视图推送隐藏列和隐藏表被静默丢弃，服务器原值保留，回执不含隐藏内容，同一操作重发得到相同回执；服务器不认识的列仍返回 400；
- 旧视图整包写入同样丢弃并补回服务器原值；
- 按 0.2.34 行为模拟的客户端收到裁剪回执后不再重发；
- 旧数据包覆盖导入会清空框架表、写入钩子、机构置为 `legacy`；合并导入保留框架数据并写入钩子；带框架数据但标记偏旧的包不算旧包；
- 逐条推送提升快照结构标记。

新增测试覆盖：全新库到 50、从 49 升级、D25 隐藏与自动取消隐藏；账本只能 `confirmed → settled`、冲销追加且唯一、正常明细不得为负；修订、生效事件、成员历史、权益事件、迁移备份、规则包内容不可改不可删；权益计价快照不可改；已锁定期间金额只能结算；字段 ID 命名空间与归属校验；放行只在保存点内生效且出错回滚；数据包往返包含全部框架表、覆盖导入可替换已确认账本、旧数据包机构按 `legacy`；服务端登记完整性、旧客户端裁剪、旧推送保留新列、旧推送夹带新列或新表被静默丢弃、规则包发布后不可变、账号删除级联、发布记录策略字段；第三节的全部捕获安全场景。

## 九、偏离与待确认

### 偏离（均为在方案范围内的实现选择）

1. 版本号改为 0.2.35+36（见第二节）。
2. 计薪组级修订与生效事件使用独立表 `salary_group_rule_revisions`、`salary_group_rule_effective_events`，组成员历史为 `salary_group_membership_events`；方案只写了“组级规则修订和加入/移出历史”，没有给表名。
3. 自定义字段的课次归属写作 `lesson`，与规则引擎 `customFields.owner` 一致（任务说明写的是 session）。
4. 各表在方案列出的列之外增加了必要列（如生效事件的 `kind`、`effective_timezone`，账本的 `calculation_scope`、`entry_kind`、`settled_at`、哈希列，期间记录的期间边界与时区），没有删减方案列出的列；`user_rule_packages` 用 `(package_id, version)` 作主键。
5. 不可变保护增加了本机表 `salary_write_guard` 与三处受控放行（第 1.3 节）。
6. 历史表不对机构、学生、课次声明外键（第 1.4 节）。`tutoring_sessions.institution_id` 也没有加入“失效置空”关联，避免静默抹掉历史归属。
7. 实库脚本用 Python（`tools/apply_050_live.py`）；以前的同类脚本是 Node。
8. **偏离任务 02 的协议（用户 2026-11-04 决定）**：任务 02 规定旧视图推送夹带新表或新列时返回 400「资料超出当前软件支持的结构，请更新软件」。现改为静默丢弃（第 3.4 节），服务器完全不认识的表和列仍然拒绝。

### 已确认的决定（2026-11-04）

1. **实库执行时机：方案 A**。用户关闭 0.2.34 后，由协调方运行 `tools/apply_050_live.py`，此后日常使用新版。本任务没有执行该脚本。
2. **降级风险不接受，改为服务器静默丢弃**：已实施，见第 3.4 节与偏离 8。
3. **旧数据包需要识别并转换为新框架数据**：
   - 本任务已实现识别、覆盖导入时清空框架表、机构置为 `legacy`，以及迁移助手钩子（第 4.1 节）；
   - 转换器本身属于任务 11。任务 11 须读取 `rule_migration_state` 账号行的 `details.legacyImport`，转换完成后删除该键。

### 仍需后续任务处理

1. `effective_from` 目前存本地日期加 `effective_timezone`，`pricing_order_key` 约定为“UTC 时间|逻辑时钟|课次 ID”的文本，具体格式由任务 07 定稿；服务端迁移操作的比较并交换表（方案 15.3）留给任务 11。
2. 部署提醒：`rule-catalog-store.mjs` 是新文件，`server/deploy/` 中按文件名列清单的旧脚本不会带上它（`Dockerfile` 复制整个 `src/` 会带上）。
