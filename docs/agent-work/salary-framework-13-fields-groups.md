# 任务 13：自定义字段、计薪组与学生归类 · 工作记录

| 项 | 内容 |
|---|---|
| 日期 | 2026-11-05 |
| 依据 | 方案（第七版）第六节 6.4、6.5，第十二节，第十五节 15.7；决策 D17、D20、D29、D32、D34、D49、D55；任务 03、06、07、08、10 工作记录 |
| 范围 | 桌面端自定义字段（表单、迁移与映射、停用）、计薪组（界面、成员历史、组级规则、组级计算）、学生归类页面；两端共享计算核心的组级与字段计算；服务端组级账本与唯一约束 |
| 未改动 | `packages/salary_rules`（第一轮；第二轮按用户答复加了一项静态检查，见第十一节）、`server/src/server.mjs`、`record-sync.mjs`、`institution_salary_panel.dart`、`docs/agent-work/README.md`、方案文档；没有新增数据库迁移，没有改实库、版本号与同步登记；未打包、未发布、未部署、未改安卓 |
| 旧算法 | 旧算法机构的计算路径未改动；没有规则模式机构的账号，计算核心输出与改动前逐字相同（共享样例 1～4 的结果哈希不变） |

---

## 一、结果摘要

1. **自定义字段**：规则包声明的字段按归属（学生、课次、机构、期间）自动出现在对应表单里，只对绑定了该规则修订的机构或计薪组生效；身份是 `<包ID>:<key>:<schemaVersion>`；改名靠 `aliases`；改类型、换版本或换规则包时必须逐项映射（含“明确留空”），映射前旧值保留、受影响记录停止计算；不再被任何绑定声明的字段只停用，值保留。
2. **计薪组**：可新建、改名、停用（不可删除）；机构条目加入/移出按 D20 生效（默认本月 1 日，可选今天；对齐到组级规则的完整期间边界；不早于已锁定期间的结束日），追加式保存历史；组级规则（`scope: group`）只计算期间明细，读取 `period.groupLessons`。
3. **组级计算两端一致**：`salary-ledger-core.mjs` 与 `salary_ledger_core.dart` 同步扩展；共享样例从 4 个增至 6 个（新增字段场景、计薪组场景），Node 与 Dart 的结果哈希逐字相同。
4. **唯一归属（D32）**：组内机构不再输出与组级明细同一 lineId 的期间明细（由计算核心统一处理并记问题）；服务器写账前再核对「作用域 + 期间 + lineId」唯一，并在同步记录上建立已锁定/已结算期间记录的唯一索引，第二条直接被数据库拒绝。
5. **学生归类页面**：按机构列出学生、多选批量移动；目标机构缺少的年级必须逐个映射；默认从当月 1 日起（可选今天或指定更早日期）；移动前在资料副本上重算并展示逐课差异、机构期间差异和**计薪组级差异**；以前的课补记原机构、已结算和已锁定期间内的课保留原机构；可查看归属历史。提供可复用入口供任务 11 处理 `needsReclassification`。
6. **D55**：服务器没有声明规则框架时，计薪组、规则字段的写入一律置灰或拒绝并显示同一句原因；旧算法机构之间的学生归类保持现有行为（见第六节）。

---

## 二、自定义字段

### 2.1 模型

| 项 | 实现 |
|---|---|
| 声明来源 | 机构（或计薪组）**最近一条修订**所用规则包的 `customFields`（`CustomFieldService.declsFor` / `scopeDecls`）；学生、课次字段 = 所属机构规则 + 该机构当前计薪组的组级规则 |
| 字段 ID | `<包ID>:<key>:<schemaVersion>`（与引擎一致，D34）；界面标签可以相同，数据按 ID 存，不按名称复用 |
| 归属 ID | 学生 `tutoring_classes.id`、课次 `tutoring_sessions.id`、机构 `salary_institutions.id`、期间 **`<机构ID或计薪组ID>|<期间键>`**（与账本期间来源 ID 同形） |
| 值 | `custom_field_values.value` 存规范 JSON（数字为精确十进制，空值为 SQL NULL）；保存前按声明校验（数值精度、上下限、选项、日期格式） |
| 定义 | `custom_field_definitions`：绑定规则时登记（`syncDefinitions`，在机构规则保存、新建机构、组级规则保存后自动执行）；不再被任何机构或计薪组的当前规则声明的定义改为 `retired`，**不删定义、不删值** |
| 别名 | `aliases` 写本包的 key（同一 schemaVersion）或本包的完整字段 ID；指向其他规则包的别名忽略（D34） |

### 2.2 计算核心中的字段规则（两端相同）

- 只把修订所用规则包**声明的字段 ID** 传给引擎；字段 ID 没有值时按本包别名取值；空值不传。
- **停止计算的条件**：某归属对声明字段 d 既没有 d 的值行、也没有别名值行，却有**同名字段**（key 等于 d 的 key 或别名 key）的其他 ID 的值——即旧 schemaVersion、改了类型，或来自另一个规则包——此时：
  - 单节课：该课 `blocked`，代码 `E_FIELD_MIGRATION`（服务器不冲销其已确认记录，旧值与旧金额保留）；
  - 期间：窗口内有这类课，或期间字段本身待迁移时，该期间不计算，记 `problems`，服务器不作废原预览；
  - 转化权益：新建权益时目标学生字段待迁移则跳过并记问题（服务器本次不写权益类记录）。
- 写入 d 的值行（哪怕值为 NULL，即“明确留空”）后恢复计算。

### 2.3 迁移与逐项映射（界面）

- 规则包目前**无法声明迁移表达式**：引擎 `customFields` 只接受 `key/owner/type/label/schemaVersion/options/scale/min/max/aliases/description`，多写 `migrate` 会被拒绝（见第十节）。因此本次只实现方案中的另一条路径：**用户逐项映射**。
- 机构规则设置页：若有待迁移项，显示红色卡片「N 项自定义字段需要迁移」→「逐项映射」；保存参数、应用官方更新、复制为自制规则包后若产生待迁移项，自动弹出映射对话框。计薪组管理页同样提供。
- 映射对话框：每项列出「归属 · 字段名（字段 ID）」「旧值（旧字段 ID：值）」；旧值能按新类型直接使用时预填建议（数字文本→数字、是/否→开关），仍需用户勾选确认；不能使用时须填写或勾选后留空；「稍后处理（暂停计算）」不写任何东西。
- 旧值永远保留，供快照、回退和审计读取。

### 2.4 表单位置

| 归属 | 位置 |
|---|---|
| 学生 | 课外辅导页「学生档案」与「试听转化」对话框：按所选机构（机构年级档位计价时）显示「规则字段（由所选机构的规则包声明）」，换机构即按新机构重建；保存学生后写入 |
| 课次 | 「记课完成」/「鸽子课」对话框底部「规则字段（课次）」；已上课次的记录行多一个「字段」小按钮（只在当前学生所属机构的规则声明了课次字段时出现） |
| 机构 | 机构规则设置页「规则字段（由规则包声明）」→「机构字段」，「保存机构字段」 |
| 期间 | 机构规则设置页「期间字段：<本期> <上期>」按钮；计薪组管理页「组级期间字段」 |

首页快速添加（`home_quick_add_dialog.dart`）未加字段：它只建学生和排课，字段可在学生档案中补填。

---

## 三、计薪组

### 3.1 数据（使用迁移 050 的表，无新迁移）

- `salary_calculation_groups`：新建、改名、停用（`archived=1`，只有没有成员时允许）；不可删除。
- `salary_group_membership_events`：每次加入/移出追加一条（`join`/`leave`、`effective_from`、冻结时区、`supersedes_event_id`）；同一机构同一生效日已有有效事件时，新事件取代它。机构第一次写成员事件、而它之前已有 `calculation_group_id`（无历史的旧数据）时，先补一条从最早日期起的加入，保证生效日以前的归属不变。
- `salary_institutions.calculation_group_id`：只是“当前所属”的冗余列（加入即写，移出在生效后清空）；计算一律按成员历史。
- `salary_group_rule_revisions` / `salary_group_rule_effective_events`：组级规则修订与**期间阶段**生效事件，不可变（D27）。

### 3.2 生效日（D20）

`SalaryGroupService.membershipDate`：
1. 默认本月 1 日，可选今天；
2. 组已绑定规则时，按组级规则的期间定义对齐到其后第一个完整期间边界（期间必须整期使用唯一归属）；
3. 不早于该组与该机构任何已锁定、已结算期间记录的结束日——**已锁定期间不重新分组**，迟到的差额只经服务器调整建议处理。
界面在确认框中写明实际生效日与被推后的原因。

组级规则生效日：与机构规则的期间阶段相同（本月 1 日对齐完整期间，或下一期间），同样不早于已锁定的组级期间。

### 3.3 组级规则绑定

- 只接受 `scope: group`、有期间阶段、**没有单节课与延迟权益阶段**的规则包（单节课由各机构规则计价，组级再算会重复）；机构反过来不能绑定组级规则包（`RulesInstitutionService.requireInstitutionPackage`）。
- 来源：官方目录（下载后检查 scope）或粘贴规则包（用户模式四道把关）；参数表单按声明生成，年级表按组内成员机构的年级合并展开；保存前副本试算并展示差异。

### 3.4 组级计算（两端相同）

- 课次的 `groupId` 改为**课次发生日按成员历史解析**的计薪组（没有成员事件的机构沿用 `calculation_group_id`；同日冲突记 `E_MEMBERSHIP_CONFLICT`，不归组）。
- 组级期间：对每节已按规则计价的课，取其所属计薪组在该日的期间阶段修订与窗口（期初修订规则同机构级）；组级期间输入为 `{period, timezone, groupLessons（含单节明细）, students, grades（成员机构年级合并，按机构 ID 排序先到先得）, group:{id}, fields（期间字段）}`；输出 `scope: 'group'`、`scopeId: 计薪组ID` 的期间记录，可声明替代按课计薪。
- **唯一归属（D32）**：组级期间与某机构期间重叠，且该机构在其期初属于这个计薪组时，机构期间中与组级明细同一 lineId 的明细被移除（合计随之重算），记问题 `E_GROUP_LINE_DUPLICATE`（作用域为 group，不阻止机构其余明细；服务器据此作废该机构那条明细的旧预览）。
- 结果哈希中组级期间的作用域写作 `group:<计薪组ID>`，与机构 ID 不会混淆；没有组级期间时摘要与改动前完全相同。

### 3.5 服务器

| 位置 | 改动 |
|---|---|
| `loadSalaryAccount` | 读取三张组级表 |
| `planLedger` | 期间问题按 `scopeId ?? institutionId` 保护原预览；写账前 `assertSingleOwner`：任一「作用域 + 期间 + lineId」重复即抛 `E_DUPLICATE_LINE`，本次复算回滚到保存点 |
| `installSalaryLedger` | `sync_records` 上的部分唯一索引 `sync_salary_period_line_owner`：`(user_id, calculation_scope, scope_id, period_key, line_id)`，只覆盖 `status IN ('locked','settled')` 的 `salary_period_records` |
| 锁定与结算 | 组级锁定记录与账本记录写 `calculation_scope='group'`；`settleSalary({kind:'period', groupId, periodKey, lineId})` 结算组级 `lock_on_settle` 明细；确认期间调整时沿用锁定记录的作用域 |

`server.mjs` 的结算路由原样透传请求体，所以组级结算不需要改路由；也不需要改 `record-sync.mjs`（组级表在结构 50 已登记同步）。

---

## 四、学生归类

### 4.1 流程（`StudentReclassificationPage`、`StudentReclassificationService`）

1. 左侧按机构列出在读学生（不含试听池），另有「未归属机构（议价学生）」组；可多选；每人可看「归属历史」。
2. 右侧选目标机构；目标机构没有的原年级逐个出现下拉框，**不选不能移动**（预览后「确认移动」置灰）。
3. 生效日：本月 1 日（默认）/ 今天 / 指定日期（纠正以前月份的未结算课）。
4. 「已结算的规则课也改记到新机构」：默认不勾选；勾选时不改原账，由服务器为这些课生成冲销与重记的待确认调整（第十二节、D29）。旧算法已结算的课始终保留原机构。
5. 「预览差异」：在资料副本上按计划改写学生与课次后用同一计算核心重算，展示逐课金额与「原机构 → 新机构」、机构期间明细差异、**计薪组期间明细（组级金额）差异**，以及提示（保留在原机构的课数、需要字段映射、目标规则要求的学生字段）。
6. 「确认移动」：一个保存点内写入。

### 4.2 写入规则（涉及规则模式机构时）

| 课次 | 处理 |
|---|---|
| 生效日以前 | 归属不变；没有记录机构的已完成旧课补记原机构（固定历史，以前月份汇总不变） |
| 生效日及以后、未结算、所在期间未锁定 | `institution_id` 改为目标机构；目标是规则机构时重新冻结计价键与本地日期；年级被映射时把完成快照中的旧年级改为映射后的年级；目标是旧算法机构时按旧算法补算该课薪资记录 |
| 生效日及以后、已结算或所在期间（原机构、目标机构或它们在该日的计薪组）已锁定 | 保留原机构（补记），列入「保留」；勾选「也改记」时规则已结算课按上一行处理 |
| 未上的课 | 已记录机构的改为目标机构；没有记录的随学生走 |

学生本身：`institution_id` 改为目标机构，年级按映射更新。议价学生（有自定义时薪）只能移到规则机构（旧算法下议价学生不归属机构）。

服务器收到同步后：未结算的规则金额自动「冲销 + 重记」到新机构；已结算/已锁定的只形成待确认调整；以前月份与锁定账不变。

### 4.3 归属历史

迁移 050 没有「学生归属事件」表，按要求不新增迁移。历史按**课次记录的机构**（方案第九节第一部分的权威来源；没有记录的旧课取学生当前机构）连续分段显示，例如「2026-11-05：文小星 · 一对一（1 节）」「2026-11-12 起：文小星 · 班课」。没有上过课的移动不会出现在历史里（不影响计算）。

用户已批准新增显式的移动历史表，**由任务 11 在其结构迁移中一并加入**（本任务不加迁移），设计见 4.5。

### 4.5 学生归属事件表（交给任务 11 的迁移；2026-11-05 用户批准）

表名 `student_institution_events`，**追加式、不可变**，随账号同步。

| 列 | 类型 | 说明 |
|---|---|---|
| `id` | TEXT PRIMARY KEY | 随机 32 位十六进制 |
| `operation_id` | TEXT NOT NULL | 同一次「确认移动」的所有学生共用；回退按批处理 |
| `kind` | TEXT NOT NULL DEFAULT 'move' CHECK(kind IN ('move','reverse')) | `reverse` 为任务 12 回退追加的反向事件 |
| `reverses_event_id` | TEXT REFERENCES student_institution_events(id) | `kind='reverse'` 时必填，否则为空（CHECK `(kind = 'reverse') = (reverses_event_id IS NOT NULL)`） |
| `student_id` | TEXT NOT NULL | `tutoring_classes.id`；不声明外键（与迁移 050 历史表的策略相同，第 1.4 节） |
| `from_institution_id` | TEXT | 原机构；议价学生原来没有机构时为空 |
| `to_institution_id` | TEXT NOT NULL | 目标机构 |
| `from_grade_level`、`to_grade_level` | TEXT NOT NULL | 移动前后的学生年级（记录年级映射） |
| `effective_from` | TEXT NOT NULL | 本地日期 `YYYY-MM-DD` |
| `effective_timezone` | TEXT NOT NULL DEFAULT 'Asia/Shanghai' | 写入时的账号时区 |
| `mode` | TEXT NOT NULL CHECK(mode IN ('framework','legacy')) | `legacy` = 旧算法机构之间移动，只改了学生（`session_changes` 为空数组） |
| `session_changes` | TEXT NOT NULL DEFAULT '[]' | JSON 数组，逐课记录本次实际写入：`{sessionId, fromInstitutionId, toInstitutionId, fromGradeLevel?, toGradeLevel?}`；`from*` 是写入**前**的原值（`fromInstitutionId` 可为 null，表示原来没有记录机构），既包括改记到目标机构的课，也包括生效日以前补记原机构的课 |
| `kept_session_ids` | TEXT NOT NULL DEFAULT '[]' | 已结算或在已锁定期间内而保留在原机构的课次 ID |
| `include_settled` | INTEGER NOT NULL DEFAULT 0 CHECK(include_settled IN (0,1)) | 是否勾选了「已结算的规则课也改记」 |
| `reason` | TEXT NOT NULL DEFAULT '' | 例如「学生归类」「迁移助手：议价学生重新归类」「回退到旧算法」 |
| `created_at` | TEXT NOT NULL | UTC ISO 时间 |

索引与保护：
- `CREATE INDEX idx_student_institution_events_student ON student_institution_events(student_id, effective_from)`；
- `CREATE INDEX idx_student_institution_events_operation ON student_institution_events(operation_id)`；
- `CREATE UNIQUE INDEX idx_student_institution_events_reverses ON student_institution_events(reverses_event_id) WHERE reverses_event_id IS NOT NULL`（每条移动最多被反向一次）；
- `BEFORE UPDATE`、`BEFORE DELETE` 触发器拒绝改写与删除，`salary_write_guard.maintenance=1` 时放行（同迁移 050 的其他历史表：数据包导入、资料清理、逐条同步应用服务器记录）。

同步与数据包登记（与迁移 051 的做法相同）：
- `server/src/sync-schema.json` 的 `additions["<任务 11 的结构版本>"].tables` 加入该表；客户端 `sync_schema_contract.dart`、`data-pack-tables.json`、`data-pack-schema.sql` 用 `tools/generate_cloud_pack_schema.py` 重新生成；
- `DataPackService.importTableOrder` 与 `salaryFrameworkTables` 加入该表（放在 `rule_migration_state` 之前即可，它只自引用）；旧数据包覆盖导入时随框架表一起清空；
- 不是服务器专属表（客户端源数据），服务器计算核心不读它（计价只看课次记录的机构）；
- 任务 10 的 `_requiredFrameworkSync`（`rules_institutions.dart`）加入该表，保证只有服务器声明了它才写。

学生归类的写入方式（表就绪后由本模块改，约 20 行）：
- `StudentReclassificationService.apply` 在同一个保存点内，为计划中的每名学生追加一行 `kind='move'`：`session_changes` 取自计划的 `sessionInstitution` 与 `snapshots`，并在写入前读出每节课原来的 `institution_id` 与快照年级作为 `from*`；`kept_session_ids` 取计划的 `kept`；
- 旧算法机构之间的移动：服务器声明了该表时写 `mode='legacy'`、`session_changes='[]'`；未声明（旧服务器）时不写（D55），行为与现在相同；
- 归属历史界面改为先列事件、再用课次推导补充没有事件的早期数据。

任务 12 回退的用法：
1. 取回退范围内（切换生效日以后、`kind='move'`、没有被反向）的事件，按 `created_at` 倒序逐条处理，同一 `operation_id` 一起处理；
2. 学生恢复 `from_institution_id` 与 `from_grade_level`（若此后又被移动过，以最近一条未反向的事件为准，倒序处理保证次序正确）；
3. `session_changes` 中每节课恢复为 `fromInstitutionId` 与 `fromGradeLevel`；这节课**此后已结算或所在期间已锁定**的不改源数据，列入 D18 的「已结算/已锁定差额」清单，由用户选择追加冲销与旧算法调整或保持不变；
4. 追加一条 `kind='reverse'`、`reverses_event_id` 指向原事件、`reason='回退到旧算法'` 的事件（`from`/`to` 与原事件对调，`session_changes` 记本次实际恢复的课），原事件不改不删；
5. 服务器收到源数据变化后照常复算：未结算的规则金额自动冲销重记，已结算的只形成待确认调整（D29）。

### 4.4 供任务 11 使用的入口

```dart
import 'package:teacher_time_manager/modules/tutoring/ui/student_reclassification_page.dart';

// 迁移助手：转换器给出的 needsReclassification（议价学生所在机构的规则不支持自定义时薪，D49）
final results = await showStudentReclassification(context, db,
    sourceInstitutionId: institutionId,
    studentIds: {for (final r in needsReclassification) r.studentId},
    lockSelection: true,
    reason: '以下议价学生所在机构的规则不支持自定义时薪，请把他们归到支持自定义时薪的机构。');
// results：每次确认的 {targetInstitutionId, studentIds, effectiveFrom, frameworkMode}
```

不需要界面时可直接用 `StudentReclassificationService(db).plan(...)` / `.apply(plan)`；`plan` 返回差异（`diff`）、保留的课、提示与是否可以执行（`ready`）。

---

## 五、计算核心改动清单（两端逐项对应）

| 项 | `salary_ledger_core.dart` | `salary-ledger-core.mjs` |
|---|---|---|
| 修订索引按作用域列 | `SalaryRevisionIndex(..., scopeColumn:)` | `createRevisionIndex(..., scopeColumn)` |
| 成员历史 | `SalaryMembershipIndex` | `createMembershipIndex` |
| 字段声明与别名 | `salaryFieldDecls`、`salaryFieldKeyOf` | `fieldDecls`、`fieldKeyOf` |
| 字段取值 / 停止计算 | `fieldsFor(owner, id, revision)`、`fieldBlock`、`E_FIELD_MIGRATION` | 同名函数 |
| 组级期间、期间字段、唯一归属 | 期间阶段重写为机构级 + 组级两类 | 同 |
| 输入新增 | `groupRevisions`、`groupEvents`、`memberships`（客户端 `RulesFramework.loadState`，服务端 `loadSalaryAccount`） | 同 |

共享样例生成器 `server/tool/salary-ledger-fixtures.mjs` 新增场景 5、6 与三个测试规则包，摘要增加 `periods[].scope` 与 `problems`；重新生成后核对：场景 1～4 的期望（去掉新增的两个键后）与改动前**逐字相同**。

---

## 六、旧服务器（不声明规则框架）上的确切行为

判定沿用任务 10 的 `RulesInstitutionService.frameworkSupported`（服务器在 bootstrap 中声明的同步列；结构 50 一次性声明全部 15 张框架表，含计薪组与字段表）。

| 功能 | 行为 |
|---|---|
| 计薪组 | 对话框只显示「云端服务暂不支持规则机构，升级后可用」；服务层新建、改名、成员、组级规则全部拒绝并给出同一句原因；不写任何组级表 |
| 规则字段 | 表单不显示；`syncDefinitions` 不写；保存与映射拒绝并给出同一原因 |
| 学生归类：旧算法机构之间 | **沿用现有行为**：只更新学生的 `institution_id` 与（映射后的）`grade_level`、`updated_at`，与在学生档案里改机构等价；不写 `tutoring_sessions.institution_id` 等结构 50 的列，不写任何框架表，不生成差异预览；已记薪资记录不变，以后的课按新机构计算。页面提示：旧算法的月度超课时等按学生当前机构汇总，以前月份的这类显示可能随之变化（旧算法本来如此，未改） |
| 学生归类：涉及规则模式机构 | 拒绝并提示原因（这类机构在旧服务器上本应不存在） |

在新服务器上，旧算法机构之间的移动同样沿用上表的旧行为（不补记课次机构），以免抢先改变任务 11 迁移助手「历史课次按学生当前机构推断」（D39）的输入。

---

## 七、`institution_salary_panel.dart` 接线片段（由协调方添加）

```dart
// 文件头
import 'package:teacher_time_manager/domain/salary_framework/custom_fields.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/salary_groups_dialog.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/student_reclassification_page.dart';

// 标题行 Wrap 的 children 中，「新建规则机构」按钮之后：
Tooltip(
  message: rulesSupported ? '' : rulesUnsupportedReason,
  child: TextButton.icon(
    onPressed: rulesSupported
        ? () async {
            await showSalaryGroupsDialog(context, widget.service.repo.db);
            widget.onChanged();
          }
        : null,
    icon: const Icon(Icons.groups_outlined),
    label: const Text('计薪组'),
  ),
),
TextButton.icon(
  onPressed: () async {
    await showStudentReclassification(context, widget.service.repo.db);
    widget.onChanged();
  },
  icon: const Icon(Icons.swap_horiz),
  label: const Text('学生归类'),
),

// 不支持时的说明行改为：
'「加入官方机构」「新建规则机构」「计薪组」：$rulesUnsupportedReason'

// 可选：规则模式机构行的副标题追加待迁移提示
final fieldScope = CustomFieldService(widget.service.repo.db).institutionScope(institution.id);
final pendingFields = fieldScope == null
    ? 0
    : CustomFieldService(widget.service.repo.db).pendingMigrations(fieldScope).length;
if (pendingFields > 0) '$pendingFields 项自定义字段待迁移，相关课次暂停计算（在「规则设置」中逐项映射）'
```

「学生归类」不置灰：旧服务器上旧算法机构之间仍可移动。

---

## 八、改动文件

| 文件 | 改动 |
|---|---|
| `app_flutter/lib/domain/salary_framework/salary_ledger_core.dart` | 成员历史、作用域索引、字段声明/别名/停止计算、组级期间、期间字段、唯一归属、哈希作用域标记 |
| `server/src/salary-ledger-core.mjs` | 同上（JS） |
| `server/src/salary-ledger.mjs` | 读取组级表、唯一归属核对与唯一索引、组级锁定/结算/调整的作用域 |
| `app_flutter/lib/domain/salary_framework/rules_framework.dart` | `loadState` 带组级规则与成员历史 |
| `app_flutter/lib/domain/salary_framework/rules_institutions.dart` | 机构不能绑定组级规则包；保存规则后登记字段定义 |
| `app_flutter/lib/domain/salary_framework/custom_fields.dart`（新） | 字段声明、取值、校验、登记与停用、待迁移项与映射、期间键 |
| `app_flutter/lib/domain/salary_framework/salary_groups.dart`（新） | 计薪组、成员历史与生效日、组级规则、副本试算 |
| `app_flutter/lib/domain/salary_framework/student_reclassification.dart`（新） | 学生归类计划、写入、归属历史 |
| `app_flutter/lib/domain/salary_framework/salary_state_diff.dart`（新） | 两次计算结果的逐课、机构期间、组级期间差异 |
| `app_flutter/lib/modules/tutoring/ui/custom_field_form.dart`（新） | 字段表单、归属编辑器、字段对话框、迁移映射对话框 |
| `app_flutter/lib/modules/tutoring/ui/salary_groups_dialog.dart`（新） | 计薪组列表、管理、组级规则绑定 |
| `app_flutter/lib/modules/tutoring/ui/student_reclassification_page.dart`（新） | 学生归类页面与入口 API |
| `app_flutter/lib/modules/tutoring/ui/salary_diff_view.dart`（新） | 差异展示与确认框 |
| `app_flutter/lib/modules/tutoring/ui/rules_institution_dialogs.dart` | 规则设置页的规则字段、期间字段、迁移卡片；规则变更后提示映射 |
| `app_flutter/lib/modules/tutoring/ui/tutoring_page.dart` | 学生档案/试听转化的学生字段，记课对话框的课次字段，课次行「字段」按钮 |
| `server/test/fixtures/salary-ledger/fields.ttmrule`、`fields-b.ttmrule`、`group.ttmrule`（新），`scenarios.json`（重新生成） | 共享样例 |
| `server/tool/salary-ledger-fixtures.mjs` | 场景 5、6；摘要带作用域与问题 |
| `server/test/salary-ledger.test.mjs` | 6 个场景的断言；计薪组集成测试 |
| `app_flutter/test/salary_ledger_core_test.dart` | 6 个场景、组级修订摘要替换、摘要带作用域与问题（与服务端生成器同形） |
| `app_flutter/test/salary_fields_groups_reclass_test.dart`（新） | 6 项领域测试 |
| `app_flutter/test/salary_fields_groups_reclass_ui_test.dart`（新） | 4 项界面测试 |

没有改：`trial_conversion_prompt.dart`、`student_profile_fields.dart`、`rule_param_form.dart`、`home_quick_add_dialog.dart`、`tutoring_service.dart`、`agenda_repository.dart`、`rule_params.dart`（不需要）。

---

## 九、验证

```
app_flutter> flutter analyze      → 145 issues found（全部为原有 info，与基线相同；0 error、0 warning）
app_flutter> flutter test         → +473 ~6 -1
             唯一失败：test/ai_rule_authoring_test.dart「new server: a failing paste shows problems; …」第 182 行
             （点击复制文档后剪贴板未收到内容）。这是任务 14 正在编写的新文件：ai_rule_authoring_dialog.dart
             20:45、测试 20:44 刚被修改，失败与本任务无关（不涉及字段、计薪组、归类与计算核心）；单独运行两次结果相同。
             本任务新增 10 项全部通过；其余全部通过（基线 444 / 5 跳过，期间其他任务也新增了测试）。
server> npm test                  → tests 84, pass 84, fail 0（含本任务更新的共享样例与新增计薪组集成测试）
共享样例                          → Node 与 Dart 6 个场景的 resultHash、每节课与期间 outputHash 逐字相同；
                                    场景 1～4 期望与改动前逐字相同
app_flutter> flutter build windows --release --dart-define=TTM_CLOUD_URL=https://api.teacherdesk.top
                                  → √ Built build\windows\x64\runner\Release\teacher_time_manager.exe
```

覆盖要点：

| 验收要求 | 测试 |
|---|---|
| 两个规则包各定义同名字段时数据互不影响 | 场景 5：`s3` 同时有两个包的 `renewed`，只取本包的 false；领域测试同 |
| 字段改类型必须经过迁移 | 场景 5：只有 `allowance:1` 的学生 `E_FIELD_MIGRATION`；映射为空后恢复；领域测试：映射前停止计算、映射后 117.50 元、旧值保留；换规则包后同名旧值逐项映射，建议值需确认 |
| 别名 | 场景 5 与领域测试：旧 key `level` 的值读给 `studentLevel` |
| 停用不删 | 换规则包后旧包字段定义为 `retired`，5 条旧值仍在 |
| 组内多个机构条目不重复发组级奖励 | 场景 6：组内机构的 `overtime_bonus` 移除、组级 20 元 / 40 元；组外机构不受影响；服务器集成测试：组级预览、组级锁定账 `calculation_scope='group'`、迟到修改只形成组级建议、数据库唯一索引拒绝第二条锁定记录、`assertSingleOwner` 拒绝重复输出 |
| 成员历史与 D20 | 场景 6：取代事件把 11 月加入改为 12 月；领域测试：11 月组级期间已锁定时移出被推到 12-01，历史 3 条 |
| 学生归类后以前月份汇总不变、锁定账不变 | 领域测试：生效日前的课金额与归属不变，已结算课保留原机构且仍为「已结算」；锁定期间内的课保留；年级未映射不能移动；组级差异 0 → 20 元 |
| 旧服务器 | 领域与界面测试：计薪组、字段写入给出同一原因；旧算法机构之间移动只改学生、不写课次机构列；涉及规则机构时拒绝 |

**运行验证**：构建时用户的测试版（PID 29508，20:10 启动）正在运行，按要求没有结束进程，也没有另启新版；构建成功，`data\app.so` 已是新代码，正在运行的进程内仍是旧代码。实库账号连接旧正式服务器且三家机构都是旧算法，所以新版中：计薪组与规则字段不会出现（入口接线后显示置灰原因），学生归类可用于旧算法机构之间的移动。本环境未截图；三项功能的界面由界面测试覆盖，请用户退出后经 `启动桌面测试版.vbs` 打开新版确认（入口按钮需协调方按第七节接线后才出现在机构面板上；规则设置页里的字段区块、课外辅导页的字段已直接可见于规则模式机构）。

---

## 十、偏离、待确认问题与遗留风险

### 用户答复（2026-11-05）

| # | 问题 | 决定 | 落实 |
|---|---|---|---|
| 1 | 学生移动历史表 | 批准，但随任务 11 的结构迁移一起加，本任务不加迁移 | 表设计、同步登记、写入方式与任务 12 的用法见 4.5 |
| 2 | 字段迁移 | 只做逐项映射，不做迁移表达式 | 维持现状（2.3） |
| 3 | 组级明细按 lineId 唯一归属 | 确认 | 维持现状（3.4） |
| 4 | 引擎禁止同一规则包内一个 key 声明给多种归属 | 实施（本任务接手 `packages/salary_rules` 的这项改动） | 见第十一节 |

### 引擎能力说明

1. **迁移表达式**：`customFields` 不支持声明迁移表达式；用户已确认只做逐项映射（第 2 项）。
2. **`aliases` 未被引擎校验**：引擎只是允许这个键，不检查内容；客户端与两端核心按本记录 2.1 的规则解释（本包 key 或本包完整 ID，其他包忽略）。建议以后由引擎静态检查别名格式并写入官方文档。
3. ~~同一 key 用于不同归属~~：已由引擎静态检查禁止（第十一节）。

### 实现约定

4. **“语义相同的组级奖励”按 lineId 判断**：用户已确认。
5. **学生归属历史**：在 4.5 的表加入之前，历史由课次记录的机构推导（4.3）。
6. **成员变化对齐完整期间**：成员关系还会影响 `student.priorRegularHoursGroup`（单节课阶段），统一对齐到组级规则的期间边界，选「今天」时也可能推到下一期间。
7. **组级规则包不能含单节课与延迟权益阶段**，机构不能绑定组级规则包。
8. **组级规则包的机构字段**：组级期间输入不传 `institution`，组级规则包声明的机构字段不会生效（组没有单一机构）；组级字段请用期间、学生、课次归属。
9. **新服务器上旧算法机构之间的移动也沿用旧行为**（第六节末段），不补记课次机构。

### 遗留风险

- 服务端唯一索引在启动时创建；正式库若已存在同作用域、同期间、同 lineId 的两条已锁定记录（按记录 ID 的生成方式不应出现），建索引会失败并阻止服务启动，部署前请在正式数据副本上验证一次。
- 学生字段跟随「最近修订」的规则：已安排在未来生效、但尚未生效的新规则声明的字段会提前出现在表单里。
- 移动学生后，若目标机构规则与该生已有字段同名（不同规则包），在逐项映射前这些课暂停计算；预览中会提示。
- 旧算法的月度统计按学生当前机构汇总（未改），旧算法机构之间移动学生后，以前月份的超课时等显示可能变化。
- 未在 `docs/agent-work/README.md` 登记（按本次指令）。

---

## 十一、第二轮（2026-11-05，按用户答复）

### 11.1 引擎：同一 key 只能属于一种归属

- 规则：同一规则包的 `customFields` 中，同一个 `key` 不能同时声明给 `student`、`lesson`、`institution`、`period` 中的两种。原因：字段 ID 为「规则包ID:key:schemaVersion」，不含归属，两个归属会得到同一个 ID，`custom_field_definitions` 无法分别保存，第二个归属的值会被触发器拒绝。
- 实现：`packages/salary_rules/lib/src/package.dart` 解析字段声明时静态检查，新增错误码 **`E_FIELD_OWNER_CONFLICT`**（第一道把关），位置指向冲突的第二条声明的 `key`（例如 `/customFields/1/key`）。中文全文可直接复制给 AI，例如：「规则包错误（E_FIELD_OWNER_CONFLICT），位置 /customFields/1/key：自定义字段 key「level」同时声明给了 student 和 lesson：字段 ID 为「规则包ID:key:schemaVersion」，不含归属，同一规则包内一个 key 只能属于一种归属（student、lesson、institution、period 之一）。请给其中一个改用不同的 key，例如「lessonLevel」」。
- 同一归属内重复声明仍报原来的 `E_SCHEMA`。
- 官方文档：`tool/rule_docs.dart` 的错误码表加入该码；运行 `dart run tool/generate_rule_docs.dart` 重新生成，更新了 `docs/salary-rules/v1/guide.md` 与 `app_flutter/assets/salary_rules_docs/v1/guide.md` 的生成区（只有错误码表多一行）。
- 已有样例：扫描 `rule-packs/`、`packages/salary_rules`、`server/test`、`server/src`、`docs/salary-rules`、`app_flutter/test`、`app_flutter/assets` 中所有带 `customFields` 的规则包（4 个），以及文档示例与引擎测试中的内联声明，**没有违反新规则的**；黄金哈希没有变化（`golden-hashes` 测试照常通过）。
- 新增测试：`test/stages_test.dart`「one custom field key belongs to one owner type」（错误码、位置、中文全文中包含两种归属与 key）。
- 服务端引擎产物：`npm run build:salary-engine -- --dart D:\flutter\bin\dart.bat` 重新生成 `server/src/vendor/`：产物 363,956 字节，SHA-256 `0aa52090…c733bb`；引擎源码 SHA-256 `ced051c1…aed82`（36 个文件）；156 个共享请求 JS 与 Dart VM 响应逐字节一致。

### 11.2 改动文件（本轮）

| 文件 | 改动 |
|---|---|
| `packages/salary_rules/lib/src/package.dart` | 跨归属同名 key 的静态检查 |
| `packages/salary_rules/tool/rule_docs.dart` | 错误码表加入 `E_FIELD_OWNER_CONFLICT` |
| `packages/salary_rules/test/stages_test.dart` | 1 项测试 |
| `docs/salary-rules/v1/guide.md`、`app_flutter/assets/salary_rules_docs/v1/guide.md` | 生成区重新生成 |
| `server/src/vendor/`（生成） | 引擎产物重新构建 |
| 本工作记录 | 4.3、4.5（移动历史表设计）、第十节、第十一节 |

### 11.3 验证（本轮）

```
packages/salary_rules> dart analyze   → No issues found!
packages/salary_rules> dart test      → +436: All tests passed!（含黄金哈希、文档新鲜度、新测试）
server> npm test                      → tests 84, pass 84, fail 0（含引擎产物新鲜度、共享样例）
app_flutter> flutter test             → +441 ~6 -3，三项都来自并行任务正在修改的文件：
   - ai_rule_authoring_test.dart：编译失败「Undefined name 'schema'」（第 64 行），任务 14 的测试 21:11 刚改；
   - cloud_workspace_test.dart（加载失败）、rule_sharing_test.dart（1 项）：运行时任务 15 正在改
     rule_share_dialogs.dart（21:13）与 rule_sharing_test.dart（21:13）；随后单独重跑
     cloud_workspace_test、rule_sharing_test 与本任务的 3 个测试文件：+44 全部通过。
```

本轮没有改 `app_flutter/lib`（只更新了内置的官方文档副本），没有重新构建 Windows 版。
