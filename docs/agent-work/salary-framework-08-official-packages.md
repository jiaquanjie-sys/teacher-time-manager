# 任务 08：官方规则包改写与服务器全量预检 · 工作记录

| 项 | 内容 |
|---|---|
| 日期 | 2026-11-05（同日按用户对 7 个问题的答复修订，见第一节） |
| 依据 | 方案（第七版）第三、七、十节，第十五节第一部分；决策 D9、D17、D21、D36、D41～D43、D47、D48；任务 01、03、04、05 工作记录 |
| 范围 | `rule-packs/official/`；`packages/salary_rules/`（只增：转换器库、规则说明 `explain`、测试、开发工具）；`rule-packs/schema/ttmrule.schema.json`（只增 `explain`）；`server/tool/` 预检工具；`server/test/` 新测试；服务端引擎产物重建 |
| 未改动 | `app_flutter/`（只运行了已有的旧算法回归测试来导出对照值）、`server/src/server.mjs`、`record-sync.mjs`、`salary-ledger*`、`sync-schema.json`、`admin*`、`reviews*`、`rule-catalog*`、`rule-signing.mjs`、数据库与迁移、实库、方案文档、`docs/agent-work/README.md`（按指令不登记）、`rule-packs/samples/`（含全职能力样例，原样保留）；未打包、未发布、未部署；未生成任何签名密钥 |
| 引擎版本 | 仍为 `salary_rules@1.0.0`、规则语言 1；计算语义不变，`rule-packs/samples/golden-hashes.json` 未变 |

---

## 一、用户决定（2026-11-05）与落实

原则：鸽子课、议价学生等怎么计薪由**各机构的规则包**决定，不由软件限制；官方规则的细节也都要能由老师调整。

| # | 决定 | 落实 |
|---|---|---|
| 1 | 鸽子课：正式课 50%（可调参数，保留「全价先取整再按比例取整」）；试听课 0%（参数）；转化奖励课同样做成参数、默认 0%，并写进说明 | 四份官方包都有 `noShowRate`（默认 50）、`trialNoShowRate`（默认 0）、`rewardNoShowRate`（默认 0）；鸽子课分支按课型 `case` 选比例，乘 `normalAmount`（正常金额，各明细先取整到分），最终明细再取整 |
| 2 | 文小星没有议价学生：文小星官方包去掉自定义时薪逻辑；自定义时薪只放在有这类学生的机构所用的包里（通用年级时薪包明确支持）；转换器把文小星（以及其他不支持自定义时薪的包）中的议价学生标为「需要重新归类」，不静默丢弃 | 文小星（兼职）、睿学两份包都不读自定义时薪（睿学同样没有议价学生）；两份通用包保留并在说明中写明；转换器输出 `needsReclassification`（学生 ID、自定义时薪、说明）和提示 `W_NEEDS_RECLASSIFICATION`；预检把这些学生的课按归到通用「年级时薪」预演 |
| 3 | 不提供文小星全职官方包；开启全职的机构转换为「没有官方规则包；可暂时保留旧算法或制作自制规则包」（D17）；保留引擎能力样例 | 删除 `official.wenxiaoxing-fulltime`；转换结果 `status: no_official_package`、`reasons: [N_FULLTIME]`、`options: [keep_legacy, user_package]`；`rule-packs/samples/capability-wenxiaoxing-fulltime.*` 未动 |
| 4 | 官方包的数字、开关、档位都是参数并带目录默认值；期间结算默认 realtime，引擎能安全地用参数选结算方式就开放，否则写明「需复制为自制规则包」；6 月 4 条历史差异冻结、不调整；文小星兼职目录默认：超课时开启、50 小时、+10 元/小时 | 第三节参数表；**规则语言中 `settlement` 是明细声明的字面量，不能由参数选择**，包说明与规则说明写明「如需结算后锁定，请复制为自制规则包后修改」；历史差异见第九节；文小星默认值已按要求设置 |
| 5 | 新增引擎 API（Dart + JSON 操作，例如 `explain`），按老师当前参数生成确定的中文说明，供设置页和薪资明细页（界面属任务 10）；不得改变现有黄金哈希 | 新增规则包可选字段 `explain`（说明模板）与操作 `{"op":"explain"}`，见第六节；黄金哈希未变 |
| 6 | 另一账号里用户自建的「文小星」：迁移助手会询问是否关联官方机构，转换器给出「可能是官方机构」提示 | 转换结果 `possibleOfficialMatch {name, institutionId, message}`；按名称「文小星」「睿学」「睿学教育」匹配，内置机构本身不提示 |

---

## 二、结果摘要

1. 官方规则包现为 **4 份**：文小星（兼职）、睿学、年级时薪、年级时薪 + 超课时。4 份都以官方模式通过四道把关（格式、测试与覆盖、中文回译、平台语义测试集），符合 JSON Schema，Dart 与 Node 结论相同。
2. 转换器结果分两种：`converted`（可附带「需要重新归类」学生和「可能是官方机构」提示）与 `no_official_package`（开启全职、同时启用多种机制）。
3. 新增 `explain`：例如文小星默认参数输出「当月正式课（不含鸽子课、试听课和转化奖励课）超过 50 小时的部分每小时加 10 元……正式课鸽子课按正常上课金额（先取整到分）的 50% 计薪。试听课鸽子课不计薪。转化奖励课的鸽子课不计薪。」
4. **在新的账号库副本上重跑预检：4 个账号「应一致」0 条，「方案有意改变」0 条，「旧代码缺陷」5 条**（与修订前相同：6 月 4 条历史记录 + 年视图 L1），旧算法移植与真实旧代码再次逐项一致。
5. 验证：引擎 `dart analyze` 无问题，`dart test` 323 项通过；服务端 `npm test` 78 项通过；重建产物后共享请求 156 个，JS 与 Dart VM 逐字节一致。

---

## 三、官方规则包与参数

文件在 `rule-packs/official/`，文件名即 `<id>.ttmrule`；版本均为 1.0.0（尚未发布过，修订不升版本）。

| 规则包 | 名称 | 自定义时薪 | 期间阶段 | 测试 | 内容摘要 SHA-256 |
|---|---|---|---|---|---|
| `official.wenxiaoxing-parttime` | 文小星（兼职） | 不使用 | 月度超课时 | 21 | `0f2abb90…330c8c88` |
| `official.ruixue` | 睿学 | 不使用 | 无 | 25 | `c32be684…3768764` |
| `official.grade-hourly` | 年级时薪 | 支持 | 无 | 18 | `3c986f77…f1392c` |
| `official.grade-hourly-overtime` | 年级时薪 + 超课时 | 支持 | 月度超课时 | 19 | `6e1e0b99…0c8fbce` |

### 3.1 参数表（括号内为目录默认值）

**共同参数（4 份都有）**

| 参数 | 类型 | 含义 |
|---|---|---|
| `grades` | 年级表 | 每个年级：正式课时薪 `hourly`、试听课单价 `trial`、新签转化奖励课时 `rewardHours`（默认初中 80/26.67/0、高一 90/30/0、高二 95/31.67/0、高三 100/33.33/0；睿学为 `custom_1～5` 80～100、试听 0、奖励 0） |
| `noShowRate` | 百分比 | 正式课鸽子课计薪比例（50） |
| `trialNoShowRate` | 百分比 | 试听课鸽子课计薪比例（0） |
| `rewardNoShowRate` | 百分比 | 转化奖励课鸽子课计薪比例（0） |

**通用两份包另有**

| 参数 | 类型 | 含义 |
|---|---|---|
| `customTrialDivisor` | 整数 ≥ 1 | 自定义时薪学生的试听课按时薪的几分之一（3，即旧代码的三分之一） |

**两份超课时包另有**

| 参数 | 类型 | 含义 |
|---|---|---|
| `overtimeEnabled` | 开关 | 启用超课时奖励（开） |
| `monthlyQuota` | 小时 | 月配额（50）；为 0 时不计 |
| `overtimePerHour` | 元 | 每小时加价（10） |
| `overtimeScope` | 选项 | `excess_only` 仅超出部分（默认）/ `all_hours` 全部课时 |

**睿学另有**

| 参数 | 类型 | 含义 |
|---|---|---|
| `bonusTiers` | 档位 | 累计课时加价：满 `from` 小时（含）后每小时加 `add` 元，多档叠加（满 20 +15、满 40 再 +5）；可为空 |
| `trialFlatEnabled` | 开关 | 试听课按一口价（开）；关时按年级试听价 |
| `flatNewSignConverted` / `flatNewSignUnconverted` / `flatExpandConverted` / `flatExpandUnconverted` | 元 | 一口价（80 / 30 / 50 / 30） |

### 3.2 不是参数、写在规则里的内容

| 内容 | 原因与修改方法 |
|---|---|
| 期间明细结算方式 `realtime` | 规则语言中 `settlement` 是明细声明的字面量，不能由参数选择；需要结算后锁定时复制为自制规则包，把 `settlement` 改为 `lock_on_settle` |
| 转化奖励兑现时机 `next_regular`、计价 `origin` | D21、D42 已确定；同样是声明字面量 |
| 奖励课时先四舍五入到整分钟 | 旧行为（D36）；属于算法，不是数值设置 |
| 超课时只统计正式、非鸽子课 | 口径；通用包另外排除自定义时薪学生（与旧代码相同） |

### 3.3 单节课规则

| 分支 | 文小星（兼职）、睿学 | 两份通用包 |
|---|---|---|
| 正式课 | 年级时薪 × 课时；睿学再按累计课时 `segmented` 分段加价 | 自定义时薪（含 0）优先，否则年级时薪，× 课时 |
| 试听课 | 年级试听价；睿学开启一口价时按新签/扩科 × 是否转化取一口价（未标记按新签） | 自定义时薪 ÷ `customTrialDivisor`，否则年级试听价 |
| 转化奖励课 | 奖励课时取整到分钟 × 年级时薪 ÷ 60（不加累计加价） | 同左，时薪按自定义时薪优先 |
| 鸽子课 | 按课型：正式课 `normalAmount × noShowRate%`，试听课 `× trialNoShowRate%`，转化奖励课 `× rewardNoShowRate%` | 同左 |
| 转化奖励权益 | 新签或未标记类型按年级奖励课时创建，扩科为 0；`next_regular`、`origin` | 同左 |

每份包的测试覆盖全部分支、空值两面、`case` 每个值、`when` 成立与不成立、档位边界的低于/等于/高于、期间首尾与期外、权益创建与兑现、同一时刻两节课（睿学），并为每个可调参数加了改值后的测试（例如试听鸽子课改为 50%：26.67 → 13.34；正式课鸽子课改为 100%；一口价、加价档位、自定义时薪试听比例改值）。`semanticParams` 中三种鸽子课比例都取 50%，使语义测试集覆盖非 0 比例。

---

## 四、旧行为对照（D36）

与修订前相同，只有两处变化：

- 文小星、睿学不再读取自定义时薪。旧代码中这两家没有议价学生，已入账金额不受影响；当前账号唯一的议价学生没有所属机构（旧代码归入文小星），转换器把他列为需要重新归类。
- 不再改写全职算法，原第五节 L3（全职并入议价学生）、L5（区间空隙）、L6（单节结算）不再涉及官方包；开启全职的机构暂留旧算法或改用自制规则包。

其余对照（时薪优先级、试听价为 0 有效、试听兜底、一口价、鸽子课取整、奖励课取整到分钟、睿学跨门槛拆段、超课时严格超过配额、按课次快照年级计价等）见预检报告和测试，结论不变。

---

## 五、转换器（`package:salary_rules/legacy_convert.dart`，操作 `legacyConvert`）

### 5.1 输入

```json
{
  "institution": {salary_institutions 行，列名原样},
  "gradeRates": [salary_institution_grade_rates 行],
  "students": [{"id", "gradeKey", "customHourlyRate"}],
  "studentGradeKeys": ["课次快照中出现的其他年级代号"]
}
```

`students` 为归属本机构的学生（没有机构的学生按旧代码归文小星时也要传入）；数字可为数字或数字文本；规则 JSON 为空串、空值或非法时按未配置。

### 5.2 结果种类

| `status` | 含义 | 附带内容 |
|---|---|---|
| `converted` | 有对应的官方规则包 | `package {id, version, name}`、`params`；可能附带 `needsReclassification`（议价学生需要归到支持自定义时薪的机构）、`possibleOfficialMatch`（与官方机构同名） |
| `no_official_package` | 没有对应的官方规则包 | `reasons`：`N_FULLTIME`（开启全职）、`N_COMBINATION`（同时启用累计加价与超课时或全职）；`options: ["keep_legacy", "user_package"]` |

选包顺序：开启全职 → 没有官方包；启用累计加价或一口价 → 睿学；内置文小星 → 文小星（兼职）；开启超课时且月配额大于 0 → 年级时薪 + 超课时；其他 → 年级时薪。所有结果都带 `features`、`grades`（框架年级列表，含补入年级）、`warnings`。

### 5.3 提示码

| 码 | 含义 |
|---|---|
| `W_NEEDS_RECLASSIFICATION` | 规则包不使用自定义时薪，而机构有议价学生（含自定义时薪为 0 的学生） |
| `W_SYNTHESIZED_GRADE` | 学生年级不在机构年级表，已按旧兜底价补入 |
| `W_LEGACY_JSON_INVALID` | 旧规则 JSON 非空但无法解析，按未配置 |
| `W_KIND_MISMATCH`、`W_NOT_BUILTIN`、`W_PARTTIME_AS_GENERIC` | 规则类型、机构身份与所选规则包的说明（自建兼职/全职型机构以后开启全职时没有官方包） |
| `W_NEGATIVE`、`W_PRECISION`、`W_TIER_MERGED`、`W_DUPLICATE_GRADE` | 旧数据中的负数、超精度、重复档位与年级 |

转换参数：三种鸽子课比例取 50 / 0 / 0（旧代码只有正式课鸽子课）；通用包 `customTrialDivisor` 取 3；超课时开关、配额、加价、方式照搬旧配置。

共享用例 `rule-packs/official/legacy-convert.cases.json`（19 条），Dart 与 Node 读取同一文件。

---

## 六、规则说明 API（`explain`）

### 6.1 规则包字段

规则包顶层新增可选字段 `explain`（JSON Schema 已同步），只用于展示，不参与计薪，不计入金额算法摘要（`computationDigest` 不变），计入内容摘要与签名：

```json
"explain": [
  { "text": "正式课按年级时薪乘以课时。" },
  { "forEach": "grades", "text": "{label}：正式课 {hourly} 元/小时……", "empty": "年级价格表还没有填写任何年级。" },
  { "when": { "and": [ { "param": "overtimeEnabled" }, { ">": [ { "param": "monthlyQuota" }, 0 ] } ] },
    "text": "当月正式课超过 {monthlyQuota} 小时的部分每小时加 {overtimePerHour} 元。" }
]
```

- `{参数键}` 替换为参数值（数字写最短十进制，布尔为「是 / 否」，选项写原值）；
- `when` 用规则语言表达式，**只能读参数**（读框架数据在加载时报 `E_VAR_NOT_AVAILABLE`）；
- `forEach` 对档位或年级表逐行重复：年级表行可用 `{key}`、`{label}`、各列，档位行可用 `{from}`、`{to}`（未写为「不封顶」）、各字段；`empty` 为没有行时的文字；
- 静态检查：未知占位符、档位或年级表直接写进文字、多余花括号、`forEach` 不是档位或年级表、超过 100 条或单条超过 500 字，都在第一道把关报错。

### 6.2 操作

- JSON：`{"op": "explain", "package": ..., "params": {...}, "input": {"grades": [{"key", "label"}]}}`；Dart：`explainPackage(package, params:, input:)`。
- `input.grades` 可选，给出机构的年级顺序与名称；没列出的年级按代号排序排在后面，名称为代号。
- 输出 `{package {id, version, name}, source: "package" | "generated", lines, text, parameters: [{key, label, type, value}]}`。参数按规则包声明校验（不合法即报错，例如比例 120%）、套用默认值；结果只由规则包、参数和年级列表决定。
- 规则包没有 `explain` 时（例如用户自制包），`source: "generated"`，逐项列出参数取值。

### 6.3 示例（实库文小星的转换参数）

```
正式课按年级时薪乘以课时（本规则不使用学生自定义时薪）。
初二：正式课 75 元/小时，试听课 26.67 元/节，新签转化奖励 1.67 小时。
……
超课时奖励：当月正式课（不含鸽子课、试听课和转化奖励课）超过 50 小时的部分每小时加 10 元；恰好 50 小时不发。实时计算，不能结算。
正式课鸽子课按正常上课金额（先取整到分）的 50% 计薪。
试听课鸽子课不计薪。
转化奖励课的鸽子课不计薪。
每条明细四舍五入到分。
```

---

## 七、预检工具

用法与比对方法同修订前（`server/tool/salary-precheck.mjs`，账号库与 `cloud.sqlite` 先复制再只读打开）。修订后的变化：

- 向转换器传入机构的学生（含自定义时薪），对 `needsReclassification` 的学生按归到通用「年级时薪」（同一年级价格表）预演单节金额，并把他们从本机构的期间汇总中排除（与旧代码超课时不计议价学生一致）；报告提示 `N_RECLASSIFY`。
- `no_official_package` 的机构不参与比对，报告提示 `N_NO_PACKAGE`（列出课次数；切换前仍按旧算法）。
- `possibleOfficialMatch` 报告提示 `N_OFFICIAL_MATCH`。
- 报告末尾的「待用户确认」改为「已确认的口径（2026-11-05）」。

月度旧金额仍采用「把旧公式移植进工具」，并用旧算法回归测试在副本上导出的真实旧代码结果核对（理由见修订前记录：服务器上只有云端快照；移植后能逐笔区分规则包错误、浮点取整和旧价格写入的记录）。

---

## 八、预检结果（2026-11-05 17:19 复制的账号库副本）

报告：`docs/agent-work/salary-framework-08-precheck/precheck-report.md`、`precheck-report.json`（已用实库全部学生名与备注片段检索，0 命中）。

| 账号 | 机构 | 转换结果 | 已完成课次 | 单节一致 | 应一致 | 方案有意改变 | 旧代码缺陷 |
|---|---|---|---|---|---|---|---|
| 当前登录账号（实库副本） | 文小星 | 文小星（兼职）；1 名议价学生需重新归类（暂无已完成课次） | 387 | 383 | 0 | 0 | 5 |
| | 睿学 | 睿学（补入年级 `senior_1`） | 1 | 1 | 0 | 0 | 0 |
| | 私课 | 年级时薪 | 5 | 5 | 0 | 0 | 0 |
| 本机账号 fc729d66 | 文小星（内置） | 文小星（兼职） | 3 | 3 | 0 | 0 | 0 |
| | 文小星（用户自建） | 年级时薪；**提示可能是官方机构文小星** | 113 | 113 | 0 | 0 | 0 |
| | 学盟、掌门 | 年级时薪 | 47 / 13 | 全部 | 0 | 0 | 0 |
| | 睿学、来米 | 睿学、年级时薪 | 0 | — | 0 | 0 | 0 |
| 本机账号 ca133a3b、a006fcd5 | 文小星、睿学 | 文小星（兼职）、睿学 | 0 | — | 0 | 0 | 0 |

- 旧算法移植核对：薪资记录 569 条、首页超课时 26 项、首页月度已赚 14 项，全部与真实旧代码一致。
- 当前账号文小星逐月超课时：7 月 405、8 月 990、10 月 201.67，新旧一致。
- 「旧代码缺陷」5 条与修订前相同，按用户决定**冻结、不调整**：
  - 课次 `0000019f-2441…`、`0000019f-7744…`（6 月，高三 1 小时）：旧 95.00，新 100.00（之后改价）；
  - 课次 `0000019f-b088…`、`0000019f-8ab3…`（6 月，奖励课 1.67 小时）：旧 125.25，新 125.00（早期版本公式）；
  - 2026 年视图超课时（L1）：旧 3441.67，逐月之和 1596.67（只影响显示）。

---

## 九、改动文件

| 文件 | 改动 |
|---|---|
| `rule-packs/official/official.wenxiaoxing-parttime.ttmrule`、`official.ruixue.ttmrule`、`official.grade-hourly.ttmrule`、`official.grade-hourly-overtime.ttmrule` | 4 份官方规则包（修订：鸽子课三种比例参数、文小星与睿学去掉自定义时薪、通用包 `customTrialDivisor`、超课时开关、`explain`、补充改参数的测试） |
| `rule-packs/official/official.wenxiaoxing-fulltime.ttmrule` | **删除** |
| `rule-packs/official/legacy-convert.cases.json` | 转换器共享用例 19 条（修订：新结果种类、重新归类、同名提示、全职无官方包） |
| `rule-packs/official/official.wenxiaoxing-parttime.legacy.cases.json` | 以真实旧代码结果为期望值的对照用例 4 条（去掉议价学生课次） |
| `rule-packs/schema/ttmrule.schema.json` | 新增顶层 `explain` 与 `$defs/explainItem` |
| `packages/salary_rules/lib/src/explain.dart` | 新增：规则说明模板的解析、静态检查与生成 |
| `packages/salary_rules/lib/src/package.dart` | 顶层字段加入 `explain`，加载时解析并保存（其他字段与检查不变） |
| `packages/salary_rules/lib/src/versioning.dart` | 金额算法摘要排除 `explain` |
| `packages/salary_rules/lib/src/api.dart`、`lib/salary_rules.dart` | 新增 `explain`、`legacyConvert` 操作与导出 |
| `packages/salary_rules/lib/legacy_convert.dart`、`lib/src/legacy_convert.dart` | 转换器（修订：结果种类、重新归类、同名提示、去掉全职参数生成） |
| `packages/salary_rules/test/official_packages_test.dart` | 官方包把关、Schema、参数默认值、用例、转换器、`explain` 测试（46 项） |
| `packages/salary_rules/tool/gate_file.dart` | 按官方模式对规则包文件跑四道把关的开发工具 |
| `server/tool/salary-precheck.mjs`、`salary-precheck-lib.mjs`、`salary-precheck-legacy.mjs`、`salary-precheck-reference.mjs` | 预检工具（修订：重新归类预演、无官方包机构、同名提示、确认口径） |
| `server/tool/salary-engine-shared.mjs` | 共享请求加入官方包的官方模式把关、规范化、默认参数规则说明、官方用例、转换器用例（`official/` 前缀，35 个） |
| `server/test/salary-official.test.mjs` | 6 项：官方包把关、官方用例、转换器、`explain`、旧算法移植、模拟账号端到端（含重新归类、无官方包、同名提示与只读检查） |
| `server/test/salary-engine.test.mjs` | 「非把关请求仍为 48 个」的统计排除 `official/` 前缀（一行） |
| `server/src/vendor/salary-rules.js`、`salary-rules.manifest.json`、`server/test/fixtures/salary-engine-dart-responses.json` | 重新构建：产物 363,015 字节，SHA-256 `30e355ac…4df1df67`；源码 SHA-256 `54090afd…b847994`（36 个文件） |
| `docs/agent-work/salary-framework-08-precheck/precheck-report.md`、`precheck-report.json` | 预检报告（重新生成） |

---

## 十、验证

```
packages/salary_rules> dart analyze   → No issues found!
packages/salary_rules> dart test      → 00:01 +323: All tests passed!（golden-hashes.json 未改动，样例黄金哈希测试通过）
server> npm run build:salary-engine -- --dart D:\flutter\bin\dart.bat
        → 已生成 salary_rules@1.0.0（Dart 3.13.0），产物 363015 字节
        → 共享请求 156 个，JS 与 Dart VM 响应逐字节一致
server> npm test                      → tests 78, pass 78, fail 0, skipped 0
app_flutter> flutter test test/legacy_salary_regression_test.dart（两个账号副本，导出旧代码结果）→ All tests passed
server> node tool/salary-precheck.mjs …（4 个账号副本 + 2 份旧代码导出）
        → 应一致 0 条、方案有意改变 0 条、旧代码缺陷 5 条
        → 旧算法移植核对：记录 569 / 超课时 26 / 月度已赚 14 项，全部一致
```

服务端 78 项中本任务的是 `salary-official.test.mjs` 6 项和 `salary-engine.test.mjs` 的计数调整；其余为任务 07、09 同时新增，运行时没有失败项。账号库副本和旧代码导出文件（含学生姓名）已从临时目录删除。

---

## 十一、偏离、遗留风险与待办

1. **`docs/agent-work/README.md` 未登记**：按指令不改该文件。
2. **结算方式不能参数化**：规则语言把 `settlement` 作为明细声明的字面量；要让老师在官方包里切换结算方式，需要规则语言支持「按参数选择结算方式」，这属于引擎语义变更，本次没有做，已在包说明中写明替代办法。
3. **`explain` 是规则包格式的新增字段**：只增不改，旧规则包和样例不受影响；官方文档（任务 14）需要补充写法，界面（任务 10）调用 `explain` 操作展示。
4. **课次计价要用课次冻结的年级**（L12）：任务 07、11 生成单节课输入时取课次快照年级（旧数据为 `completion_snapshot.gradeLevel`）。
5. **迁移助手（任务 11）**：调用转换器时传入 `students`（含没有机构、按旧代码归文小星的学生）和课次快照年级；处理 `needsReclassification`（请用户把议价学生归到支持的机构）、`possibleOfficialMatch`（询问是否关联官方机构）、`no_official_package`（暂留旧算法或制作自制规则包）。
6. **「奖励禁用」标记**：规则包看不到，需要框架在这类转化上不发出转化事件或带出标记（任务 07/11）。
7. 预检工具依赖仓库里的 `rule-packs/official/`，只在仓库内运行；本任务没有签名任何规则包，也没有生成任何密钥。

---

## 十二、补充（2026-11-06，任务 12 期间）：转化奖励兑现的结算方式

用户决定：延迟权益兑现（例如转化奖励课）怎样结算**由规则包决定**；官方规则包默认「像普通课一样单独结算」，保持旧版「奖励课单独一条薪资、可单独标记结算」的习惯。

- 规则语言新增权益模板（含 `conversionReward` 简写）可选字段 `settlement`：`per_lesson`（单独结算）或 `with_period`（随期间锁定或结算）；**不写为 `with_period`**，即加入该字段前的行为。详见任务 12 工作记录第十八节、官方文档 3.3、3.4、7.3。
- 4 份官方规则包的 `conversionReward` 都加了 `"settlement": "per_lesson"`，其余不变；版本号仍为 `1.0.0`（尚未发布，内容摘要变化）。官方模式四道把关全部通过（`official_packages_test.dart`）。
- 新内容摘要：`official.wenxiaoxing-parttime` `9f9e214c6671…`、`official.ruixue` `7b6dc8c20bee…`、`official.grade-hourly` `a1c42722f93b…`（`official.grade-hourly-overtime` 同样更新，预检不使用）。
- **在新的账号库副本上重跑预检（2026-11-06，4 个账号，只读备份副本，用后删除）**：应一致 0 条、方案有意改变 0 条、旧代码缺陷 5 条（与之前相同）；旧算法移植与真实旧代码核对：当前账号薪资记录 396 条 / 超课时 13 项 / 月度已赚 7 项、本机账号 fc729d66 记录 176 条 / 13 项 / 7 项，全部一致。结算方式不改金额，所以对比结果不变。报告已重新生成（`salary-framework-08-precheck/`），已用两个账号的全部学生名检索，0 命中。
