# 任务 14：官方规则文档与 AI 制作流程 · 工作记录

| 项 | 内容 |
|---|---|
| 日期 | 2026-11-05 |
| 依据 | 方案（第七版）第五、六、七、十、十一节；决策 D5、D35、D41～D43、D47～D51、D55；任务 03、05、08、10 工作记录 |
| 范围 | `docs/salary-rules/`（新）；`packages/salary_rules/tool/`、`test/`（只增，`lib/` 未改）；`rule-packs/samples/ai-authored/`（新）；`app_flutter` 两个新文件、文档资源副本、`pubspec.yaml` 资源登记、一个新测试 |
| 未改动 | 引擎 `lib/`（黄金哈希与服务端产物不变，未重建产物）、`server/`、数据库与迁移、实库、方案文档、`docs/agent-work/README.md`（按指令不登记）、任务 13/15 的文件、`institution_salary_panel.dart`；未打包、未发布、未部署、未改安卓 |
| 与任务文件的差异 | 任务文件第 4 条要求「文小星（兼职、全职）」范例；按 D50 不提供文小星全职，文档改为一份明确标注「自制规则包示例」的「月底薪 + 超额课时（替代按课计薪）」 |

---

## 一、结果摘要

1. 官方规则文档按方案 11.1 的 11 项大纲写成，放在 `docs/salary-rules/v1/`（`v1` = 规则语言 1）：正文 `guide.md`、JSON Schema `schema.md`、提示词模板 `prompt-template.md`，另有目录说明 `docs/salary-rules/README.md`。
2. 数据清单、集合项字段、参数类型、各项枚举、积木列表、资源上限、错误码、三份官方范例全文和 JSON Schema 都由引擎**自动生成**（`dart run tool/generate_rule_docs.dart`），文档新鲜度测试在过期时失败。
3. 文档中的 **89 个 JSON 代码块全部是自动测试**：9 份完整规则包（4 份正确示例、5 份按标注的错误码失败）、3 份官方范例（官方模式把关）、61 个积木小例子（每个白名单积木至少一个）、14 个片段（按 JSON Schema 的 `$defs` 校验）、示例底座与 Schema 全文；没有测试标签的 `json` 代码块会让测试失败。用改坏的例子做过反向验证，测试确实会失败。
4. 软件内「用 AI 制作规则」对话框：一键复制「官方文档 + 本机可用数据 + 提示词」；粘贴或导入 `.ttmrule`；本机跑把关，未通过时显示中文问题并一键复制给 AI；通过后显示测试 / 覆盖统计和中文回译、单节课与按期间试算；保存为自制规则包并新建规则机构，或改用于已有规则机构（先在副本上预览金额变化）；导出规则文件；可选用已配置的 AI 模型直接生成与按错误修改。云端不支持规则框架时（D55）只能复制、检查、试算、导出，保存按钮置灰并说明原因。
5. 验收：仅凭官方文档制作的 3 份规则包（按月超课时、每月 21 日开账的周期奖励、转化后第 3 节正式课兑现的奖励）都以用户模式通过四道把关（含试算），粘贴时分配本账号 `user.<随机>` 编号。
6. 验证：引擎 `dart analyze` 无问题、`dart test` 435 项通过（原 323 + 新 112，黄金哈希不变）；`flutter analyze` 145 条（与基线相同，新文件 0 条）；`flutter test` 474 通过 / 6 跳过、0 失败；`flutter build windows --release`（正式云端地址）成功，文档资源已打包。

---

## 二、文档结构（`docs/salary-rules/v1/guide.md`）

| 章 | 内容 | 方案 11.1 对应项 |
|---|---|---|
| 一 | 规则包能做什么、不能做什么，四道把关，资源上限（生成） | 1 |
| 二 | 顶层字段、最小完整规则包、明细声明、`explain` 模板、JSON 写法；Schema 见 `schema.md`（生成） | 2 |
| 三 | 单节课四分支、鸽子课（D41：任何课型、`normalAmount` / `regularAmount`、不写分支即不计薪、按课型 `case`）、延迟权益（`unit`、`nth`、`installments`、五项生命周期、`pricingVersion` 按 D42 快照语义）、转化奖励简写及 D43 默认值、期间与 `monthly` 简写 | 3 |
| 四 | 全部数据及可用位置、集合项字段、参数类型与默认精度、自定义字段、各项取值（均为生成） | 4 |
| 五 | 积木列表（生成）、示例底座、积木小例子（与第六章的舍入例子共 61 个）；**5.4 叠加语义（`tiered`、`segmented`，不写 `to` 时到无穷大）与连续区间语义（`tier_pick`、`allocate`）的区别**，含 720 / 560 / 2400 / 1440 对照 | 5 |
| 六 | 金额精度与确定性语义：单位、远离零舍入、中间不舍入、空值、除零、档位边界、负数、D43 参数精度、排序、时区 | 6 |
| 七 | 期间定义（D43：`fixed_cycle` 开账日 1～31 小月取月末、周默认周一）、`settlement` 三种与 `closeDelayDays`、`mode` replace / add 与 `replaces`（D47）、计薪组；两份完整示例（26 日开账超课时、底薪 + 超额替代按课计薪） | 7 |
| 八 | 测试结构、各阶段输入、`expect` 写法、权益示例、`@fixture` 格式、覆盖要求、`semanticParams` | 8 |
| 九 | 文小星（兼职）、睿学、通用年级时薪三份官方包全文与中文描述（生成）；说明没有文小星全职（D50）与「复制为自制规则包」（D51） | 9 |
| 十 | 给 AI 的写作要求：先问后写（列出常见歧义）、只输出 JSON、固定写 `user.draft` / `user`、只用列出的数据与积木、参数化、必须写测试并满足覆盖、收到错误后输出完整 JSON | 10 |
| 十一 | 常见错误对照表、5 份错误示范、全部 73 个错误码（生成） | 11 |

代码块标签与测试方式写在 `docs/salary-rules/README.md`。

## 三、自动生成与新鲜度测试

- `packages/salary_rules/tool/rule_docs.dart`：生成区由 `<!-- generated:名称 -->` … `<!-- /generated:名称 -->` 圈出。数据、积木、类型、枚举、上限取自引擎常量（`allKnownVars`、`sessionVars`、`obligationCreateScope`、`RulePackage.periodScope`、`ruleOps`、`parameterTypes`、`periodTypes`、`obligationPolicies`、`EngineLimits` 等），中文名取自引擎回译用的 `dataLabels`；错误码扫描引擎源码中的全部 `'E_…'`。工具只补充给人看的说明，**引擎新增或删除任何数据、积木、类型、枚举、错误码而说明没有同步时，生成直接报错**。
- `tool/generate_rule_docs.dart`：重写文档生成区，并把 `docs/salary-rules/v1/` 同步到 `app_flutter/assets/salary_rules_docs/v1/`（单一来源）。
- `test/rule_docs_test.dart`：文档与软件内副本逐份比对、副本没有多余文件、每个错误码都出现在文档中、提示词模板的两个模板和占位符齐全。
- 没有改引擎 `lib/`，因此服务端产物、黄金哈希都不需要重建。

## 四、范例即测试（`test/doc_examples_test.dart`）

| 标签 | 测试 | 数量 |
|---|---|---|
| `json ttmrule` | 用户模式、文件渠道四道把关必须通过，`id` 必须是 `user.draft`（最小规则包、26 日开账超课时、底薪 + 超额替代、签约奖与分期奖励课时） | 4 |
| `json ttmrule expect-error=…` | 必须报出该错误码（冒充官方、白名单外运算、测试预期错误、覆盖不足、阶段数据不可用） | 5 |
| `json ttmrule-official` | 官方模式把关必须通过 | 3 |
| `json block` | 在示例底座上计算：单节课例子替换本课型分支（鸽子课放进 `noShow`），期间例子作为一条期间明细；与 `expect` 比较或报出 `expectError` | 61 |
| `json fragment=<定义>` | 按 Schema `$defs/<定义>` 校验 | 14 |
| `json harness`、`json schema` | 底座结构；Schema 全文与 `rule-packs/schema` 一致 | 2 |

另有三项总体检查：每个代码块都有已知标签；白名单的 31 个积木都有小例子；正确 / 错误 / 官方范例的数量下限。反向验证：把一个小例子的预期改成 1.6、一个包内测试改成 31、一个鸽子课例子改为预期报错，测试分别失败并给出「预期 1.6，实际 1.50」等原因；验证后已还原。

## 五、软件内流程

### 5.1 新文件

- `app_flutter/lib/domain/salary_framework/ai_rule_authoring.dart`：文档资源读取与提示词拼装（可去掉完整范例、可附 Schema）、本机可用数据（规则语言与引擎版本、各可见机构的名称、计薪方式和年级代号，**不含学生与课次资料**）、从 AI 回复中提取 JSON、用户模式把关结果、试算（单节课、批量、期间、按期间、权益）、导出文件名、可选的 AI 模型生成。
- `app_flutter/lib/modules/tutoring/ui/ai_rule_authoring_dialog.dart`：`showAiRuleAuthoringDialog(context, db, {llmClient})`，返回新建或绑定的机构 ID。

### 5.2 对话框

1. **复制给 AI**：默认复制精简版（不含三份官方规则包全文，约 8 万字）；可勾选「包含完整范例（+约 3.8 万字）」「附 JSON Schema（+约 1.8 万字）」，选项上和「本次复制约 N 万字」处都显示字数；复制后提示字数与下一步做法（第十一节修订）。
2. **可选：软件内生成**：已配置 AI 模型（设置里 AI 排课所用的接口）时显示描述框与「用 <模型名> 生成」；AI 只回问题时原样显示，请老师补充描述后重新生成；未配置时说明可以跳过。
3. **粘贴或导入**：可连同 AI 说明文字一起粘贴；「导入 .ttmrule 文件」按 `file` 渠道把关，粘贴或改过的文本按 `authored` 渠道。
4. **检查**：未通过时逐条显示中文问题（与引擎 `aiText` 相同），「复制错误给 AI」复制按检查错误修改的提示词；用过软件内生成时还可「让 AI 按错误修改」。通过时显示测试条数、覆盖项数和中文回译。
5. **试算**：课型、时长 / 奖励课时、年级代号、自定义时薪、之前累计课时、鸽子课 → 单节课明细；另可用 JSON 输入按期间、批量课次、期间或延迟权益试算。参数取下方表单。
6. **保存**：「新建一个规则机构」（机构名默认取规则包名称，年级列表与参数表单复用任务 10 的组件）或「改用于已有规则机构」（年级取该机构，从本月 1 日起生效，保存前在资料副本上列出金额变化）。保存时调用 `RulesInstitutionService.importUserPackage`（四道把关 + 分配 `user.<随机>` + 存入 `user_rule_packages`），再调用 `createInstitution` 或 `preview` / `apply`。同一份文本重试时复用已保存的规则包，不会重复入库。
7. **导出规则文件**：已保存时导出带本账号编号的规范化文本，否则导出检查过的文本。

没有新增或修改 `rules_institutions.dart` 等共享文件，全部调用其现有接口。

### 5.3 可选 AI 模型路径

读取 `UserSettingsRepository.getPreferences().llmSettingsJson`，用 `OpenAiCompatibleClient`（超时放宽到 5 分钟，`max_tokens` 8192，温度 0.2）发送与「复制给 AI」相同的提示词，`{{RULES}}` 换成老师的描述；按错误修改时追加上一轮回复和修改提示词。复制到外部 AI 的路径完全不依赖它。

### 5.4 D55

`RulesInstitutionService.frameworkSupported` 为否时：复制、检查、试算、导出照常可用（都在本机完成，不写资料）；保存区显示「云端服务暂不支持规则机构，升级后可用：……但暂时不能保存或绑定」，「保存并创建机构」置灰。会员到期（只读库）时同样置灰并说明。

### 5.5 入口接线（由协调方加到 `institution_salary_panel.dart`）

```dart
import 'package:teacher_time_manager/modules/tutoring/ui/ai_rule_authoring_dialog.dart';

// _InstitutionSalaryPanelState 中：
Future<void> _createWithAi() async {
  final id = await showAiRuleAuthoringDialog(context, widget.service.repo.db);
  if (id != null) widget.onChanged();
}

// 标题行「新建规则机构」按钮之后：
TextButton.icon(
  onPressed: _createWithAi,
  icon: const Icon(Icons.auto_awesome_outlined),
  label: const Text('用 AI 制作规则'),
),
```

建议入口始终可用：对话框内部已按 D55 禁用保存并说明原因，旧服务器上老师仍能先做好、检查并导出规则包。若希望与「新建规则机构」一致整体置灰，可套用同一个 `Tooltip` + `rulesSupported ? _createWithAi : null` 写法。

---

## 六、验收：仅凭文档制作的三份规则包

文件在 `rule-packs/samples/ai-authored/`。每份的 `description` 是老师的中文规则描述（含按第十章需要追问后确认的口径）；制作时只读 `docs/salary-rules/v1/`，没有参考引擎源码。

| 文件 | 规则 | 用到的写法 | 测试 | 结果 |
|---|---|---|---|---|
| `monthly-overtime.ttmrule` | 年级时薪；试听每节 40；正式课鸽子课 30%、其他不计；自然月正式课超过 40 小时每小时 +15、超过 80 小时再 +10（叠加），结算后锁定 | `tiered` + `excess_only`、`case` 鸽子课、`period` + `lock_on_settle`、`@fixture`、`explain` | 10 | 通过（39 → 0、40 → 0、60 → 300、80 → 600、81 → 625、月首月末计入月外排除） |
| `fixed-cycle-bonus.ttmrule` | 每月 21 日开账；周期内非鸽子正式课满 30 节奖 300、满 50 节奖 600（只取最高档）；周期结束 5 天后自动锁定 | `fixed_cycle` + `startDay`、`count`、`tier_pick`、`lock_on_period_end` + `closeDelayDays` | 10 | 通过（0、29、30、40、50、51 节与周期首尾日 / 期外） |
| `nth-lesson-reward.ttmrule` | 新签（含未标记）转化后第 3 节正式课（鸽子课不算）一次性发 100 元，扩科不发；按转化时计价；60 天作废；试听删除取消、换机构 / 升级 / 已结算保留 | `obligations`：`unit: money`、`trigger.nth: 3`、`expiry`、五项生命周期；`or` + `is_empty` 处理未标记试听 | 10 | 通过（2 节未兑现、第 3 节兑现且中间鸽子课与试听不算、未标记按新签、扩科不发、到期作废、删除来源取消） |

`test/ai_authored_samples_test.dart`：三份分别以 `authored`、`file` 渠道跑四道把关（含一次单节课试算），全部通过；粘贴时分配 `user.<随机>`。

制作过程中的两处自查修改（都在第一次跑把关之前发现，第一次跑把关即全部通过）：

1. 周期奖励包的一条边界测试把「29 节 + 首日 1 节 = 30 节」的预期写成了 0（应为 300）——属于 AI 常见的验算错误，若未发现会被第二道把关以 `E_TEST_FAILED` 拒绝。
2. 第 N 节兑现包起初声明了「第几节兑现」参数，但文档没有说明 `nth` 只能写整数字面量，参数实际不起作用——这是文档缺口，见第七节。

## 七、制作中发现并已补上的文档缺口

| 缺口 | 补在 |
|---|---|
| `nth`、`installments`、`maxPerEvent`、`expiry.afterDays` 只能写整数字面量，不能用参数或表达式 | 3.3 |
| 试听未标记新签 / 扩科时 `trial.kind` 为空，直接 `==` 会报 `E_NULL`；给出「未标记按新签」的写法，口径不明先问 | 3.3 |
| 权益测试事件中 `source_deleted`、`rule_upgrade` 可省略 `studentId`；`source_deleted` 的 `sourceEventId` 写被删除的来源事件；同批事件计价键不能相同；`asOf` 到期日当天起作废；`money` 权益不经过 `redeemAs` 计价 | 8.2 |

写文档本身时一并写清的、引擎行为但此前工作记录之外没有成文的点：`money` 单位兑现直接成为一条以模板 id 为 lineId 的明细（与客户端、服务端账本实现一致）；`settlement` 不能用参数选择；`when` 不成立时不输出明细（不是 0）；期间集合中鸽子课仍在、要自己排除。

---

## 八、改动文件

| 文件 | 改动 |
|---|---|
| `docs/salary-rules/README.md` | 新增：目录、版本对应、维护约定、代码块标签 |
| `docs/salary-rules/v1/guide.md`、`schema.md`、`prompt-template.md` | 新增：官方文档、JSON Schema、提示词模板 |
| `packages/salary_rules/tool/rule_docs.dart`、`generate_rule_docs.dart` | 新增：生成器 |
| `packages/salary_rules/test/rule_docs_test.dart`、`doc_examples_test.dart`、`ai_authored_samples_test.dart` | 新增：112 项测试 |
| `rule-packs/samples/ai-authored/*.ttmrule` | 新增：三份验收规则包（子目录，不影响 `samples/` 的共享样例与 Node 端请求清单） |
| `app_flutter/assets/salary_rules_docs/v1/*.md` | 新增：文档副本（生成） |
| `app_flutter/pubspec.yaml` | 资源登记 `assets/salary_rules_docs/v1/` |
| `app_flutter/lib/domain/salary_framework/ai_rule_authoring.dart` | 新增 |
| `app_flutter/lib/modules/tutoring/ui/ai_rule_authoring_dialog.dart` | 新增 |
| `app_flutter/test/ai_rule_authoring_test.dart` | 新增：8 项（副本逐字节一致、复制内容、提取 JSON、把关与试算、中文问题、保存并新建机构、旧服务器与新服务器两个界面测试） |

## 九、验证

```
packages/salary_rules> dart analyze   → No issues found!
packages/salary_rules> dart test      → 00:01 +435: All tests passed!（原 323 + 新 112；lib/ 未改，golden-hashes.json 未变）
packages/salary_rules> dart run tool/generate_rule_docs.dart → 生成区与软件内副本已是最新
app_flutter> flutter analyze          → 145 issues found（全部为原有 info，新文件 0 条）
app_flutter> flutter test             → 00:22 +474 ~6: All tests passed!
           （基线 444 / 5；本任务新增 8 项，其余新增来自同时进行的任务；没有失败项）
app_flutter> flutter build windows --release --dart-define=TTM_CLOUD_URL=https://api.teacherdesk.top
           → √ Built build\windows\x64\runner\Release\teacher_time_manager.exe
             data\app.so 20:54 更新；data\flutter_assets\assets\salary_rules_docs\v1\ 含 3 份文档
```

服务端：没有改引擎 `lib/`，不需要重建产物，未运行 `npm test`。

构建时用户的测试版（PID 29508，20:10 启动）正在运行，按要求没有结束进程、也没有启动新版本。对话框尚未接入任何入口（第五节第 5 部分），所以这次构建中它被裁剪，运行中的版本行为不变。

## 十、待确认问题与遗留风险

1. **实际运行版本中的一次完整流程（任务验收第 3 条）尚未完成**：需要 (a) 协调方接上入口；(b) 云端服务器声明规则框架（当前正式服务器不支持，按 D55 只能检查、试算、导出，不能保存绑定）；(c) 用户退出正在运行的测试版后经 `启动桌面测试版.vbs` 重新打开。具备条件后可按「复制 → 外部 AI → 粘贴 → 检查 → 试算 → 保存」走一遍。
2. **入口在旧服务器上是否整体置灰**：本记录建议入口常开、对话框内禁用保存（第五节第 5 部分），请协调方决定。
3. **Node 端没有跑文档范例与 `ai-authored` 样例**：Dart 端已覆盖；如要求两端跑同一批，需要在 `server/tool/salary-engine-shared.mjs` 加入这些请求并重建对照文件，超出本任务的文件范围。
4. **复制内容较长**：已按用户决定默认复制精简版（约 8 万字），需要时再加完整范例和 Schema（第十一节）。软件内 AI 生成同样受所配模型的上下文长度限制。
5. **参数表单组件复用**：对话框使用任务 10 的 `RuleParamForm`、`RuleGradeListEditor`（任务 13 可能同时修改该文件），若其构造参数变化需同步调整对话框。
6. 未在 `docs/agent-work/README.md` 登记（按本次指令）。

---

## 十一、修订记录（2026-11-05，按用户答复）

### 11.1 用户决定

| # | 问题 | 决定 | 落实 |
|---|---|---|---|
| 1 | 复制给 AI 的默认内容 | 默认不含完整范例（精简版，约 8 万字），需要时可加完整范例与 Schema；界面显示各选项的大致字数 | 见 11.2 |
| 2 | 入口接线 | 协调方已在 `institution_salary_panel.dart` 接入「用 AI 制作规则」，入口常开，保存按 D55 在对话框内禁用 | 本任务未改该文件 |
| 3 | Node 端跑文档范例 | 推迟到任务 17 | 本次不改 |

### 11.2 改动

| 文件 | 改动 |
|---|---|
| `app_flutter/lib/domain/salary_framework/ai_rule_authoring.dart` | `docs()`、`buildPrompt()` 默认 `includeExamples: false`；新增 `promptSizes(machine)`（精简版字数、加范例多出的字数、加 Schema 多出的字数）与 `approxChars()`（「约 8.0 万字」「约 900 字」） |
| `app_flutter/lib/modules/tutoring/ui/ai_rule_authoring_dialog.dart` | 默认不勾选「包含完整范例」；文档读取后计算一次本机数据与各选项字数；说明文字写明默认是精简版及何时加范例；两个选项显示「+约 N 万字」，旁边显示「本次复制约 N 万字」，随勾选变化；复制成功提示用同样的写法 |
| `app_flutter/test/ai_rule_authoring_test.dart` | 默认精简版不含官方包全文与 Schema、勾选后包含；字数与拼出的全文长度一致、精简版在 6～10 万字之间；界面显示字数、默认复制精简版、勾选「包含完整范例」后字数变大且复制内容含官方包全文 |

文档与引擎包（`docs/salary-rules/`、`packages/salary_rules/`）本次未改动（任务 13 正在修改）。

### 11.3 验证

```
app_flutter> flutter test test/ai_rule_authoring_test.dart → +8: All tests passed!
app_flutter> flutter analyze          → 145 issues found（与基线相同，新文件 0 条）
app_flutter> flutter test             → 00:21 +476 ~6: All tests passed!（没有失败项；比上次多出的 2 项来自同时进行的任务）
packages/salary_rules> dart test test/rule_docs_test.dart test/doc_examples_test.dart test/ai_authored_samples_test.dart
                                      → +112: All tests passed!（只读运行；当前时刻任务 13 的进行中改动没有让文档过期）
```

任务 13 修改引擎后需要重新运行 `dart run tool/generate_rule_docs.dart`，它会同时更新 `docs/salary-rules/v1/` 与 `app_flutter/assets/salary_rules_docs/v1/`；在两边都更新之前，`rule_docs_test.dart` 与 Flutter 端「软件内文档副本与仓库文档逐字节相同」测试会失败，属于预期的过期提醒。本次没有重新构建 Windows 版本。

---

## 十二、补充（2026-11-06，任务 12 期间）：兑现金额结算方式 `settlement`

规则语言新增延迟权益模板（含 `conversionReward` 简写）的可选字段 `settlement`（`per_lesson` / `with_period`，默认 `with_period`），官方规则包写 `per_lesson`。文档随之更新（设计说明见任务 12 工作记录第十八节）：

- `guide.md`：3.3 权益字段表加 `settlement` 行；3.4 简写字段表与默认值说明加 `settlement`，并新增一个带 `per_lesson` 的 `json fragment=conversionReward` 范例；第七章新增 **7.3「延迟权益兑现金额的结算方式」**（取值表、默认值与理由、与期间锁定和 `onSettled` 的关系、`json fragment=obligation` 范例），原 7.3～7.6 顺延为 7.4～7.7，文内交叉引用同步改；第十章「给 AI 的写作要求」第 1 条提问清单加「奖励课能否单独结算」，第 8 条加 `settlement` 写法。
- 生成区：4.5「各项取值」新增「兑现金额结算 `settlement`（可选）」一行（`tool/rule_docs.dart` 的标签表与引擎取值集合逐项核对）；九、完整范例（官方包全文）与 `schema.md`（JSON Schema 新增 `$defs/redemptionSettlement`）由 `dart run tool/generate_rule_docs.dart` 重新生成，软件内副本 `app_flutter/assets/salary_rules_docs/v1/` 同步更新。
- 验证：`packages/salary_rules` 下 `dart test` 439 项全部通过（含 `rule_docs_test.dart` 新鲜度、`doc_examples_test.dart` 新增的两个片段范例按 Schema 校验）；Flutter 全量测试通过（含软件内文档副本逐字节相同测试）。
