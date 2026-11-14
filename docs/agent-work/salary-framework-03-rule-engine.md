# 任务 03：规则引擎核心（纯 Dart 包）· 工作记录

| 项 | 内容 |
|---|---|
| 日期 | 2026-11-03（2026-11-04 按待确认问题的答复修订，见第十六节） |
| 依据 | `docs/salary-rule-framework-design-2026-11-02.md`（第七版）第四节 4.1/4.2、第五节、第六节、第七节、第十二节第 1/4 条、第十三节；决策 D2、D30、D31、D35、D36；`salary-framework-01-inventory.md` 第三节 |
| 范围 | 新建 `packages/salary_rules/`（引擎）与 `rule-packs/samples/`（共享样例）；未接入软件 |
| 未改动 | `app_flutter/`、`server/`、数据库、`src/`、`docs/agent-work/README.md`（按本次指令不登记）；未打包、未部署 |
| 引擎版本 | `salary_rules@1.0.0`，规则语言 `language: 1` |

---

## 一、结果摘要

1. 引擎是纯 Dart 包，**零运行时依赖**（只有 dev 依赖 `test`，离线 `dart pub get --offline` 即可解析）；核心不使用 `dart:io`、isolate 或二进制浮点。
2. 第五节第二部分的全部积木、第五节第四部分的确定性语义、三个计算阶段（含 `conversionReward`、`monthly` 两个兼容简写）、稳定 `lineId`、资源上限和计算哈希均已实现。
3. 方案第七节示例规则包原样放入 `rule-packs/samples/`，**120 课时 → 超课时奖励 720 元**、**自定义时薪 2 小时 → 正式课 300 元**均通过。
4. 现盘点第三节的四类旧算法各写了一份能力样例，复现了盘点和旧测试中的数字（睿学 50h×90 = 5000、鸽子课半价 67.5、全职 8050 / 9350 等）。
5. `dart analyze`：无问题；`dart test`：**175 项全部通过**。
6. 额外做了任务 04 的前置可行性验证：用 `dart compile js` 编译后在 Node v24.16.0 中跑全部 40 个共享请求，**响应（金额与哈希）与 Dart VM 逐字节一致**。验证用的临时文件已删除，正式的 Node 封装和测试仍属任务 04。
7. 第十四节的 10 个待确认问题已全部按用户答复（2026-11-03）定稿，其中鸽子课、固定周期开账日、周起始日、兑现课计价资料 4 项改了实现。

---

## 二、架构

```
packages/salary_rules/
  lib/salary_rules.dart          对外导出
  lib/src/
    rational.dart                BigInt 精确有理数、远离零舍入
    json.dart                    精确数字 JSON 解析器、规范化 JSON
    sha256.dart                  纯 Dart SHA-256
    dates.dart                   本地日期、UTC 时刻、全序计价键
    errors.dart                  RuleError（错误码 + JSON Pointer + 中文原因）
    limits.dart                  资源上限、引擎版本
    values.dart                  档位表、年级表、集合等运行时值
    json_access.dart             读取 JSON 结构的校验工具
    params.dart                  参数/列/自定义字段声明与取值校验、档位解析
    expr.dart                    表达式 AST 与求值（步数预算、引用链）
    compiler.dart                JSON → AST：白名单、引用、循环、作用域、节点数与嵌套检查
    lines.dart                   明细声明与计算（负数限制、舍入）
    period_definition.dart       期间定义与期间窗口推算
    obligation_template.dart     延迟权益模板（含 conversionReward 编译）
    package.dart                 规则包加载与全部静态检查（含 monthly 编译）
    facts.dart                   框架输入 → 规则可读数据
    fixtures.dart                测试夹具 @fixture 展开
    calculator.dart              SalaryRuleEngine：session / sessions / period / periodFor
    obligations.dart             延迟权益状态推进
    hashing.dart                 计算哈希与结果哈希
    test_runner.dart             运行规则包自带 tests
    api.dart                     JSON 进、JSON 出入口
  test/                          单元测试与共享样例测试
  tool/update_golden_hashes.dart 重新生成黄金哈希
rule-packs/samples/              共享样例（*.ttmrule、*.cases.json、golden-hashes.json）
```

处理流程：规则包文本 → 大小检查 → 精确 JSON 解析 → 结构与静态检查、编译为 AST（`RulePackage`）→ 参数快照校验（`ResolvedParams`）→ 按阶段计算 → 明细舍入 → 附加哈希。

---

## 三、数值模型

- `Rational`：分子、分母均为 `BigInt`，每次运算后约分，分母恒为正。金额、课时、比例、百分比都用它；任何位置都不出现 `double`。
- `lesson.hours = minutes / 60`，为精确有理数（例如 4210 分钟 = 421/6 小时）。
- 中间运算不舍入；只有 `round_money` 和**每条最终明细**按「四舍五入、远离零」舍入到分（1.005 → 1.01，−1.005 → −1.01）。合计是已舍入明细之和。
- 溢出：任一中间结果绝对值 ≥ 10^15，或分母超过 256 位，即报 `E_OVERFLOW`；最终明细绝对值须 < 10^13 元，保证「分」落在 JS 安全整数范围内。
- 输出金额同时给出 `"amount": "720.00"`（字符串）与 `"amountFen": 72000`（整数分）。

## 四、JSON 数字解析

`dart:convert` 会把数字变成 `double`，因此引擎自带解析器（`json.dart`），按原始十进制文本构造 `Rational`：

- 只接受 `-?(0|[1-9]\d*)(\.\d+)?`；**拒绝**指数形式（`1e5`）、`NaN`、`Infinity`、正号、前导零、`1.` 这类不完整小数。
- 绝对值须 < 10^15，小数位不超过 18 位（超出报 `E_NUMBER_RANGE`）。
- 同时拒绝重复键、`__proto__`/`constructor`/`prototype` 键名、不成对代理项（非法 Unicode）和未转义控制字符；错误给出行列号。
- 「超过声明精度」在参数与字段层检查：数值类型按 `scale` 限制小数位，未声明时 money 2 位、hours 4 位、percent 4 位、number 6 位（见待确认问题 1）；`26.670` 视同 `26.67`。
- 规范化 JSON（`canonicalJson`）：对象键按 UTF-16 码元排序，无空白，数字写成最短十进制（`1.50` → `1.5`）；Dart 与 JS 下逐字节相同。

---

## 五、积木（规则语言 1）

所有积木写成 `{"运算名": [参数…]}`；只有一个参数时可省略数组。不在白名单的运算一律 `E_UNKNOWN_OP`。

| 类别 | 积木 | 语义要点 |
|---|---|---|
| 取值 | `var`、`param`、`field` | `var` 路径必须在数据清单中且在当前阶段可用；缺失值为空值。`param` 未填写且无默认值时报错。`field` 写 `<owner>.<key>`，必须在 `customFields` 声明 |
| 算术 | `+ - * /`、`min`、`max`、`round_money` | `-` 单参数取负；除数为 0 报 `E_DIV_ZERO` 并定位到除数节点 |
| 比较逻辑 | `== != > >= < <=`、`and`、`or`、`not`、`is_empty` | `==` 两边必须同类型；大小比较只用于数值、两个日期或两个时间；任何一边为空值即报错（空值请先 `is_empty`）。`and`/`or` 短路，条件必须是布尔值。`is_empty` 对空值、空文本、空集合为真，对 0 为假 |
| 条件 | `if`、`case` | `if` 为「条件, 结果, …, 否则」，必须有否则分支，只计算选中分支。`case` 为「对象, 匹配值, 结果, …[, 默认]」，匹配值必须是字面量且不重复，没有匹配且无默认时报错 |
| 查表 | `lookup(年级表参数名, 年级代号, 列名)` | 第一个参数必须是 `grade_columns` 参数名字面量；列名为字面量时静态检查列存在。没有该年级或单元格未填写都报 `E_LOOKUP_MISSING` |
| 分档 | `tier_pick(数值, 档位[, 字段])` | 连续区间语义：第 i 档为 `[from_i, to_i 或 from_{i+1})`，最后一档未写 `to` 时无上界；取档内字段（默认 `value`），落空报错 |
| 累进 | `tiered(数值, 档位, excess_only|all)` | 叠加语义：每档 `[from, to 或 ∞)` 独立计算后相加，读取每档 `add`。`excess_only` 计入该档区间内的数量；`all` 在数值落在该档时按全部数量计 |
| 分段计价 | `segmented(起点, 长度, 基础单价, 档位)` | 区间 `[起点, 起点+长度)` 只在**严格落在区间内**的档位端点处拆段；每段单价 = 基础单价 + 段起点处生效的各档 `add`（`>=` from 生效） |
| 集合汇总 | `sum(集合, 条件, 取值)`、`count(集合, 条件)`、`group_sum(集合, 分组键, 条件, 取值)` | 只能遍历框架集合或积木产生的集合；条件与取值中用 `item.*`；每遍历一项额外计 1 步；`group_sum` 结果按键排序 |
| 课时分配 | `allocate(各组数量, 排序单价, 区间表, 区间单价)` | 各组按单价从低到高、同价按键排序后依次排在数量轴上（从 0 开始），与区间表（连续区间语义）求交；每段按「区间单价」表达式计价（可读 `item.key`、`item.band.index`、`item.band.*`、`item.quantity`）；返回分段集合，可再用 `sum` 求和。数量没有被区间表完整覆盖时报错 |
| 复用 | `definitions` + `ref` | 定义只编译一次；静态检查拒绝循环引用；定义里用到的数据会在每个引用处按所在阶段重新核对 |

档位校验：`from` 严格递增；写了 `to` 必须大于本档 `from` 且不超过下一档 `from`；最多 50 档。错误示例：「档位第 2 档门槛 80 必须大于第 1 档门槛 100（档位按 from 严格递增）」。

---

## 六、计算阶段

### 6.1 单节课 `session`

- 分支：`regular`、`trial`、`conversionReward`、`noShow`；每个分支是一条明细声明，或 `{"lines": [多条明细]}`。
- 分支选择：`lesson.noShow=false` 时按 `lesson.type`（`regular` / `trial` / `conversion_reward`）选分支，分支未声明报 `E_NO_BRANCH`，不会按 0 计。
- 鸽子课（决定 3）：**任何课型**都可以标记为鸽子课，`lesson.noShow=true` 时一律走 `noShow` 分支，怎么计薪完全由规则包决定。
  - 规则包**没有声明 `noShow` 分支**时，鸽子课不产生薪资：`lines` 为空、合计 0.00，不报错。
  - `noShow` 分支可读两个参考金额。它们都在同一规则修订下以 `lesson.noShow=false` 计算，各明细先舍入到分再相加（与旧代码「先取整再折半」一致）：
    - `normalAmount`：这节课**本课型自己的分支**的金额。正式课的 `normalAmount` 与旧的 `regularAmount` 相同。
    - `regularAmount`：`regular` 分支的金额，保留作兼容写法。
  - 两个参考金额只在被读取时才计算。对应分支未声明时值为空值，按空值语义处理：参与运算即报 `E_NULL`，也可以先用 `is_empty` 判断。
  - 按课型区分鸽子课计薪用普通表达式即可（例如 `case` 对 `lesson.type` 分别给出 0 或 `normalAmount × 比例`），不需要新语法。
  - 递归：只有 `noShow` 分支能读这两个金额；`regular`、`trial`、`conversionReward` 分支（含它们引用的定义）读取时加载即报 `E_RECURSION`，因此计算参考金额时不会再读到参考金额。
  - 鸽子课一律不计入学生累计正式课时（与课型无关）。
- 可用数据：方案 6.1 全部字段，外加 `lesson.id`、`lesson.timezone`、`lesson.utc`、`lesson.institutionId`、`student.id`、`institution.id`。

### 6.2 批量单节课与累计课时（D30）

`sessions` 输入一批课次：先按**全序计价键**（UTC 时间 → 逻辑时钟 → UUID）排序，再逐条计价并累计：

- `student.priorRegularHours`：该生排在本节之前的正式、非鸽子课累计（不分机构）；`…Here` 按课次所属机构；`…Group` 按计薪组，无计薪组时等于 `…Here`。
- 同一时刻的课也逐条计入（测试：累计 19 小时、同一时刻两节各 2 小时 → 195 元与 210 元）。计价键完全相同直接报错。
- `price:false` 的课只参与累计不计价（例如其他机构的历史课）。输入视为从头开始的完整历史；只传部分窗口时，用 `students.<id>.base` 给出起始累计。

### 6.3 延迟权益 `obligation`

模板字段：`id`、`on`（`trial_converted` / `lesson_completed`）、`when`、`value`、`unit`（hours / money）、`trigger`（`immediate`，或 `{"event":"lesson_completed","when":…,"nth":N}`）、`installments`、`maxPerEvent`、`redeemAs`（用于计价的 session 分支）、`pricingVersion`（origin / current）、`expiry`（never / `{"afterDays":N}`）、`cancelWhen`，以及五项**必须显式声明**的生命周期处理：`onSourceDeleted`、`onStudentMoved`、`onRuleUpgrade`、`onExpired`、`onSettled`。缺任何一项静态检查报 `E_OBLIGATION_POLICY`。

处理规则：

- 事件按计价键排序；每个事件先处理到期，再处理删除来源 / 换机构 / 规则升级，再对已有权益做触发，最后创建新权益（创建事件本身不算触发）。
- 同时满足的多项权益按「创建计价键、obligation_id」依次处理，每个事件最多兑现 `maxPerEvent` 项。
- `nth`：创建后第 N 次符合条件的事件开始兑现，之后每次符合条件的事件兑现一期；分期金额为总值 / 期数，最后一期取剩余，精确无误差。
- `obligation_id = <模板id>:<来源事件id>`，可跨设备复现；重复回放同一事件不会重复创建。
- 到期：`createdDate + afterDays` 当天起视为过期，剩余作废；也可用 `asOf` 在没有事件时推进到期。
- 删除来源且声明 `cancel`：剩余取消，已兑现未结算的发出撤销指令，已结算的按 `onSettled` 发出冲销指令或保留。
- 计价资料（决定 6）：权益创建时把学生计价资料冻结进快照 `pricingContext`，包括学生 ID、自定义时薪、学生自定义字段、年级代号与名称、机构 ID 与机构字段。它的形状与单节课输入的 `student` / `grade` / `institution` 相同。
  - `origin`：兑现时**规则修订和学生资料都取自创建时快照**，之后学生升年级、改自定义时薪都不影响。
  - `current`：兑现时修订和学生资料都取自兑现事件。
  - `origin` 权益的快照里缺少 `pricingContext` 时，兑现即报 `E_OBLIGATION_SNAPSHOT`，不会拿兑现时的资料代替。
- 输出：
  - 权益快照（含 `pricingContext`，可原样作为下次调用的输入）。
  - 兑现指令：单位、期数、`pricingVersion`、`pricingRevisionId`、`pricingContext`。
  - 动作日志。
  - 兑现课的金额由调用方（任务 07）用 `pricingRevisionId` 对应修订的 session 阶段计算，输入为 `{"lesson": {"type": "conversion_reward", "rewardHours": 兑现数量}, ...pricingContext}`。测试已演示：转化时高一、兑现时升到高二或改了自定义时薪，`origin` 仍是 180 元，`current` 分别是 200 元、240 元。
- 事件里的年级可以写在 `grade`，也可以写在 `student.gradeKey`。

`conversionReward` 简写编译为 `id = conversion_reward` 的通用模板：`next_regular` → 触发事件为正式、非鸽子课，`nth=1`、`maxPerEvent=1`；`immediate` → 立即兑现；`value` 为 0 时不创建。未写的生命周期处理取默认值：删除来源取消，学生换机构、规则升级、已结算保留，到期作废，默认永不过期（决定 2）。

### 6.4 期间 `period`

- `periodDefinition.type`：
  - `calendar_week`：`weekStart` 可选，未声明时为星期一（决定 5）。
  - `calendar_month`：别名 `monthly`。
  - `calendar_quarter`。
  - `fixed_cycle`：必须声明 `startDay` 1～31；当月天数不足时取该月最后一天（决定 4）。例如开账日 31：2027 年 2 月从 02-28 开账，2028 年 2 月从 02-29 开账，4 月从 04-30 开账。每个周期的结束日就是下一个月的开账日，因此周期首尾相接、不重叠也没有空隙；测试对 1～31 每个开账日在 2026-12～2028-12 逐日验证了这一点。
  - `rolling_days`：必须声明 `days`，给定日期为窗口最后一天。
  - 全部为本地日期半开区间 `[start, end)`。
- 期间键：`2026-11`、`2026-Q4`、`W2026-11-02`、`C2026-10-26`、`R7:2026-11-15`；可以给键或期间内任一日期，键与边界不对齐即报错。
- 时区冻结：课次按框架冻结的本地日期 `date` 归期；`timezone: account_frozen` 时，账号以后改时区不影响历史课次所属期间；规则写明具体 IANA 时区时，期间和课次的冻结时区必须与之相同，否则报 `E_TIMEZONE`（引擎不做时区换算）。
- 明细必须声明 `settlement`：`realtime`、`lock_on_settle`、`lock_on_period_end`（别名 `lock_on_month_end`，必须在定义里给 `closeDelayDays` 0～31，输出 `lockOnOrAfter = 期末 + 宽限天数`）。
- 「替代按课计薪」：`replaces: [{"when": <对每节课 item 的条件>, "sessionLineIds": [...]}]`；输出被替代的课及其明细 ID，供框架标记「已由期间计算替代」。`monthly` 简写中写 `mode: "replace"` 加 `replaces`。
- 作用域：机构级（默认）只读 `period.lessons`；`scope: "group"` 的计薪组级规则只读 `period.groupLessons` 与 `group.id`。`month.key`、`month.lessons` 仅在 `calendar_month` 时可用。
- 集合项可读 `item.lesson.*`、`item.student.id/customHourlyRate`、`item.grade.*`、`item.trial.*`、学生/课次自定义字段，以及服务器确认的单节明细 `item.lines.<lineId>`。
- `period.lessons` 进入规则前按课次 ID 排序（期间阶段没有依赖顺序的积木，聚合结果与输入顺序无关）。

### 6.5 自定义字段

`customFields` 声明 `key`、`owner`（student / lesson / institution / period）、`type`、`schemaVersion`（默认 1）；稳定 ID 为 `<规则包ID>:<key>:<schemaVersion>`。输入可以用稳定 ID 或本包 key；其他命名空间的 ID 一律忽略，不会按同名混用（D34）。最多 30 个。

---

## 七、错误模型

所有错误都是 `RuleError`：

| 字段 | 含义 |
|---|---|
| `code` | 稳定错误码，例如 `E_NULL`、`E_DIV_ZERO`、`E_TYPE`、`E_LOOKUP_MISSING`、`E_OVERFLOW`、`E_DATE`、`E_TIER`、`E_TIER_NO_MATCH`、`E_NEGATIVE`、`E_RECURSION`、`E_CYCLE`、`E_UNKNOWN_OP`、`E_UNKNOWN_VAR`、`E_VAR_NOT_AVAILABLE`、`E_SCOPE`、`E_PARAM_PRECISION`、`E_LIMIT_*`、`E_STEP_BUDGET`、`E_OBLIGATION_POLICY`、`E_OBLIGATION_SNAPSHOT`、`E_TIMEZONE`、`E_PERIOD` 等 |
| `path` | 出错节点在规则包中的 JSON Pointer，例如 `/definitions/price/~1/1`（`/` 运算的第 2 个参数） |
| `via` | 经由哪些 `ref` 引用到达出错位置 |
| `aiText` | 可直接复制给 AI 的中文全文，例如「规则包错误（E_DIV_ZERO），位置 /definitions/price/~1/1（经由 /expr → /definitions/rate/*/1 引用）：除数为 0（在「/」运算中），请先判断除数是否为 0」 |

空值、除零、类型不匹配、查表缺项、溢出、无效日期都会让本次计算失败，不生成 0 元记录。

## 八、资源上限

| 项目 | 上限 | 错误码 |
|---|---|---|
| 规则包大小 | 256 KB（UTF-8 字节，解析前检查） | `E_LIMIT_SIZE` |
| 表达式节点 | 5,000 个（定义只计一次） | `E_LIMIT_NODES` |
| 嵌套层数 | 32 层（含 `ref` 展开后的实际层数） | `E_LIMIT_DEPTH` |
| 档位 | 50 档（字面量与参数值） | `E_LIMIT_TIERS` |
| 年级表 | 100 行 | `E_LIMIT_GRADE_ROWS` |
| 自定义字段 | 30 个 | `E_LIMIT_FIELDS` |
| 测试样例 | 200 条 | `E_LIMIT_TESTS` |
| 步数预算 | 每个计算单元（一节课、一个期间、一个权益事件）200,000 步；每个节点 1 步，集合每项另加 1 步；请求可用 `options.stepBudget` 调低 | `E_STEP_BUDGET` |
| 测试夹具 | 单次展开最多 10,000 节课 | `E_LIMIT_FIXTURE` |

## 九、哈希定义

- `packageDigest = SHA-256(规范化 JSON(规则包))`：与缩进、换行、键顺序无关。
- `paramsDigest = SHA-256(规范化 JSON(参数快照))`：快照为套用默认值并校验后的参数。
- `calculationHash = SHA-256(规范化 JSON({engine: "salary_rules@1.0.0", language: 1, stage, package: packageDigest, params: paramsDigest, input: SHA-256(规范化 JSON(输入))}))`。
  - 单节课的「输入」是**实际读取的最小输入**（`usedInputs`：读到的数据、读到的参数，以及决定分支的 `lesson.type`、`lesson.noShow`），可直接写入课次快照。
  - 期间与权益阶段的「输入」是整个输入对象。
- `outputHash = SHA-256(规范化 JSON({calculation: calculationHash, output: 不含哈希的结果}))`，用于跨设备逐笔复核。
- SHA-256 为纯 Dart 实现，只用 32 位以内的位运算，已用 FIPS 测试向量和 .NET 计算结果核对，并在 Node 中验证一致。

---

## 十、引擎入口（供任务 04）

### 10.1 Dart API

```dart
final package = RulePackage.load(text);                 // 加载 + 全部静态检查
final engine = SalaryRuleEngine(package, params: json); // 参数快照校验
engine.session(input);      // 单节课（直接给出 priorRegularHours）
engine.sessions(input);     // 一批课次，按计价键累计
engine.period(input);       // 期间汇总
engine.periodFor(input);    // 只确定期间与锁定日
engine.obligations(input);  // 延迟权益
runPackageTests(package);   // 规则包自带 tests
```

### 10.2 JSON 进、JSON 出

```dart
String handleJsonRequest(String requestText);
```

- 请求：`{"op": "...", "package": "<规则包 JSON 文本>"（或对象）, "params": {...}, "input": {...}, "options": {"stepBudget": N}}`。
- `op`：`engineInfo`、`check`、`session`、`sessions`、`period`、`periodFor`、`obligations`、`runTests`。
- 响应：`{"ok": true, "result": {...}}` 或 `{"ok": false, "error": {"code", "message", "path", "via", "aiText"}}`，以规范化 JSON 输出。
- 包内只用 `dart:convert`（UTF-8）与 `BigInt`，没有 `dart:io`、isolate、`DateTime.now()`；已实测可以被 `dart compile js` 编译并在 Node 中运行。

### 10.3 主要输入格式

- 课次：`id`、`type`、`noShow`、`minutes`（或可整除成分钟的 `hours`）、`date`（冻结的本地日期）、`startTime`、`timezone`、`utc`、`rewardHours`、`institutionId`、`groupId`、`studentId`、`gradeKey`、`pricingKey {utc, clock, id}`、`price`、`trial {kind, converted}`、`lines {lineId: 金额}`、`fields`、`student`。
- 单节课：`{"lesson", "student" (含 customHourlyRate、priorRegularHours*、fields), "grade" {key,label}, "trial", "institution"}`。
- 批量：`{"lessons", "students" {id: {customHourlyRate, gradeKey, fields, base {all, institutions, groups}}}, "grades" {key: label}, "institution"}`。
- 期间：`{"period" {key|date}, "timezone", "lessons" | "groupLessons", "events", "students", "grades", "institution", "group", "fields"}`。
- 权益：`{"events": [{id, type, utc|pricingKey, date, revisionId, studentId, institutionId, lesson, student, grade, trial, sourceEventId, toInstitutionId}], "obligations": [上次输出的快照，含 pricingContext], "asOf"}`。
- 兑现指令：`{obligationId, eventId, installment, of, units, unit, redeemAs, pricingVersion, pricingRevisionId, pricingContext {student {id, customHourlyRate, fields}, grade {key, label}, institution {id, fields}}}`。
- 引擎输出的快照可以不经 JSON 直接传回 Dart API（整数字段接受 Dart `int`）。

---

## 十一、共享样例（`rule-packs/samples/`）

| 文件 | 内容 | 复现的数字 |
|---|---|---|
| `example-grade-hourly.ttmrule` + `.cases.json` | 方案第七节示例原文（补了夹具定义，见偏离 1；鸽子课仍用兼容写法 `regularAmount`） | 120 课时 → 720；自定义时薪 2h → 300；60 → 0、61 → 8、101 → 340；排除自定义时薪/试听/鸽子课；期间边界与跨 UTC 月界的冻结日期；新签转化权益创建与兑现（兑现指令带创建时的年级快照）；扩科不创建；试听课鸽子课按 `regularAmount` 53.33 折半 → 26.67 |
| `capability-grade-hourly.ttmrule` | 年级时薪 + 自定义时薪优先（含 0）+ 试听（自定义时薪 ÷3，否则试听价）+ 鸽子课按 `normalAmount` × 比例 | 正式课鸽子课 67.5、40、100.67 → 50.34、全价 10.005 → 10.01 → 半价 5.01（与旧代码一致）；试听课鸽子课 26.67 → 13.34、自定义时薪试听 33.33 → 16.67；没有本课型分支的转化奖励课鸽子课读 `normalAmount` → 报 `E_NULL` |
| `capability-ruixue.ttmrule` + `.cases.json` | 学生累计课时分段加价 + 试听一口价 | 50h×90 = 5000、累计 50 再 10h = 1100、19→20 不拆段 90、恰好 20 → 105、19.5 → 97.5；一口价 80/30/50/30、未标记按新签；同一时刻两节课 195 + 210 |
| `capability-wenxiaoxing-parttime.ttmrule` | 年级时薪 + 月度超课时（仅超出部分、严格超过配额才出现明细）+ 转化奖励 + 按课型区分的鸽子课（`case`：试听 0，其他按 `normalAmount` × 比例） | 4210 分钟 → 201.67；恰好 50h 无明细；50h 零 1 分钟 → 0.17；排除自定义时薪、试听、奖励课、鸽子课；正式课鸽子课 180 → 90；试听课鸽子课 0 |
| `capability-wenxiaoxing-fulltime.ttmrule` + `.cases.json` | 全职底薪（按高中占比 `[min,max)`，最后一档无上界）+ 任务课时按客单价从低到高抵扣 + 阶梯 + 替代按课计薪；没有声明鸽子课处理 | 40h → 3500；占比 0.5 / 恰好 0.3 → 4000；90h 高一 → 8050；小学 30 + 初中 20 + 高一 40 → 8050；小学 60 + 高三 40 → 9350；无课 → 0；正式课、试听课鸽子课 → 无明细、合计 0 |
| `capability-generic-stages.ttmrule` + `.cases.json` | 通用权益（第 2 节起分 3 次兑现、30 天到期、按兑现时修订计价）+ 季度期间 + `lock_on_period_end` + 自定义字段 + 扣款明细 | 季度边界与锁定日、100h 全部课时 ×5 = 500、扣款 −50.50、部分兑现后到期剩余 2、两项权益按创建顺序兑现、删除来源时冲销/撤销 |
| `golden-hashes.json` | 26 个成功用例的 `calculationHash` / `outputHash` | Node 端以此为一致性目标 |

这些是**引擎能力样例**，不是正式规则包（正式包由任务 08 负责）。

用例文件格式（Dart 与 Node 共用）：`{"package": "<文件名>", "params": {...}, "cases": [{"name", "op", "params"?, "input", "options"?, "expect" | "expectError", "expectErrorPath"?}]}`；`expect` 是结果 JSON 的子集，金额写成 `"720.00"` 字符串。修改引擎版本、哈希定义或样例后，在 `packages/salary_rules` 下运行 `dart run tool/update_golden_hashes.dart` 重新生成黄金哈希。

---

## 十二、验证结果

在 `packages/salary_rules/` 下（Dart SDK 3.13.0，`D:\flutter\bin\cache\dart-sdk\bin\dart.exe`）：

```
dart pub get --offline   → 依赖已从本机缓存解析（test 1.31.1）
dart analyze             → No issues found!
dart test                → 00:00 +175: All tests passed!
```

| 测试文件 | 数量 | 覆盖 |
|---|---|---|
| `blocks_test.dart` | 32 | 每种积木；档位低于/等于/高于门槛；分段计价门槛在课首、课中、课末；分配同价按键；引用链与循环 |
| `stages_test.dart` | 34 | 分支、负数限制、`when`、鸽子课（任何课型、未声明时为 0、`normalAmount` 与 `regularAmount`、按课型 `case`、缺本课型分支时的空值、递归拒绝、不计入累计）、阶段数据可用性、自定义字段命名空间、参数精度与范围、lineId 唯一、权益策略声明、立即兑现、规则升级、到期、兑现课计价资料（origin 与 current 的对比、快照随状态传递、缺快照报错）、五种期间类型（含周默认星期一、固定周期 29～31 日取月末与逐日连续性）与日期运算 |
| `numeric_json_test.dart` | 11 | 有理数与 1.005 类舍入；指数、NaN、重复键、危险键、非法 Unicode；规范化 JSON；SHA-256 向量 |
| `limits_hash_api_test.dart` | 13 | 大小、节点、嵌套（含 ref）、档位、年级表、字段、测试数量、步数预算中止；哈希确定性与敏感性；JSON 入口错误信封 |
| `samples_test.dart` | 85 | 6 份样例的全部内置 tests、5 个用例文件、黄金哈希 |

JS 可行性预检（临时文件已删除）：`dart compile js -O2` 编译成功；Node v24.16.0 运行全部 40 个共享请求（6 个 runTests + 34 个用例，其中 6 个为预期报错），与 Dart VM 输出逐字节一致，`differences=0`。

---

## 十三、偏离与实现约定

1. **方案第七节示例的测试写法**：示例中的 `"month": {"lessons": "@fixture:regular-120h"}` 无法单独运行，因为 `@fixture` 格式尚未定义、也没有指明期间。样例中补了一个 `fixtures` 段（`{"repeat": 60, "lesson": {...}}`），并在该测试里补了 `"key": "2026-11"`；其余内容与方案原文一致。
2. **档位未写 `to` 的含义随积木不同**：`tiered` / `segmented` 采用叠加语义（每档到无穷大，示例 720 依赖此语义；若按连续区间算会得到 560）；`tier_pick` / `allocate` 采用连续区间语义（截止到下一档 `from`），用来表达「最后一档上界闭合」的底薪档。两者都满足「from 含、to 不含、from 严格递增」。官方文档（任务 14）需要写明。
3. `allocate` 的区间表必须从 0 起连续覆盖全部数量，否则报错，而不是像旧代码那样空隙课时不计费（L5）；全职样例把 0–50 写成单价为 0 的任务课时段。
4. `if` 必须带否则分支；表达式中不允许 `null` 字面量；`==` 遇到空值报错，需先 `is_empty`。这是为了落实「空值不等于 0、不得静默」。
5. 期间集合按课次 ID 排序；批量单节课按全序计价键排序。
6. 测试样例（仅 `tests`）未写期间时区时默认 `Asia/Shanghai`。
7. 任务 00 第六部分要求在 `docs/agent-work/README.md` 登记，本次按指令**未登记**。
8. 方案 4.2 写「以分为单位的整数或定点十进制计算」，5.4 写「中间算术不舍入」；实现采用精确有理数，只在最终明细取整到分，两条同时满足。

---

## 十四、待确认问题（已全部确认）

10 个问题均已由用户于 2026-11-03 答复，下表为最终决定和落实情况：

| # | 问题 | 用户决定（2026-11-03） | 落实 |
|---|---|---|---|
| 1 | 参数精度默认值 | 保持现状：money 2 位、hours 4 位、percent 4 位、number 6 位，`scale` 可覆盖 | 无改动 |
| 2 | 权益生命周期可选值与 `conversionReward` 简写默认值 | 保持现状：删除来源取消；学生换机构、规则升级、已结算保留；到期作废；默认永不过期 | 无改动 |
| 3 | 非正式课的鸽子课 | **任何课型都可以标记为鸽子课**，怎么计薪完全由规则包决定。框架提供 `lesson.noShow`、`lesson.type` 和参考金额：`normalAmount`（本课型分支、`noShow=false`）与兼容的 `regularAmount`（正式课分支、`noShow=false`）；禁止递归；规则包未声明鸽子课处理时不产生薪资（0，不报错）；读 `normalAmount` 但本课型没有分支属于缺少数据，按空值语义报错；按课型区分用普通 `case` | **已改**，见 6.1 节；没有新增语法 |
| 4 | `fixed_cycle` 开账日 29～31 | 允许 1～31，小月取该月最后一天 | **已改**，见 6.4 节；含 2027-02 → 28 日、2028-02 → 29 日、4 月 → 30 日的边界测试和逐日连续性测试 |
| 5 | `calendar_week` 周起始日 | 未声明时默认星期一 | **已改** |
| 6 | 兑现课的计价上下文 | `origin` 时**全部**输入（规则修订和学生年级、自定义时薪等资料）都取自创建时快照；`current` 全部取兑现时 | **已改**，见 6.3 节；权益快照和兑现指令都带 `pricingContext` |
| 7 | `@fixture` 格式 | 保持现状，由任务 14 写进官方文档 | 无改动 |
| 8 | 跨时区课次 | 保持现状：由框架保证同一时区，不一致即报错 | 无改动 |
| 9 | 金额上限 | 保持现有技术上限 | 无改动 |
| 10 | 期间阶段读取单节金额 | 保持现状：由输入提供服务器确认的 `lines`，引擎不补算 | 无改动 |

## 十五、遗留风险

- 正式的 Node 封装、服务端一致性测试和构建流程仍属任务 04；本次只做了可行性预检。
- 规则包签名、JSON Schema、覆盖率检查（每个分支、每个档位边界都要有样例）和中文回译属于任务 05；本次的 `tests` 只做执行与比对，不检查覆盖率。
- 能力样例与正式官方包不是一回事；正式包的参数转换、预检报告和 D36 分类由任务 08 负责。
- 迁移时转换的待发转化奖励（D38）按 `origin` 计价，任务 11 生成权益快照时必须同时写入 `pricingContext`（2026-11-01 时的学生资料），否则兑现会报 `E_OBLIGATION_SNAPSHOT`。

---

## 十六、修订记录（2026-11-04，按第十四节答复）

### 代码改动

| 文件 | 改动 |
|---|---|
| `lib/src/compiler.dart` | 新增数据 `normalAmount`；`normalAmount` 与 `regularAmount` 统一为只能在鸽子课分支读取的参考金额，其他分支读取报 `E_RECURSION` |
| `lib/src/expr.dart` | 求值上下文支持首次读取时才计算的数据，用于两个参考金额 |
| `lib/src/calculator.dart` | 鸽子课适用于任何课型；未声明鸽子课分支时输出空明细（0）；参考金额按需计算，对应分支未声明时为空值 |
| `lib/src/package.dart` | 取消「声明鸽子课分支必须同时声明正式课分支」的检查 |
| `lib/src/period_definition.dart` | `fixed_cycle` 开账日 1～31，小月取月末；`calendar_week` 默认星期一 |
| `lib/src/obligations.dart` | 权益快照新增 `pricingContext`；兑现指令输出 `pricingContext`（origin 取快照，current 取兑现事件）；origin 缺快照报 `E_OBLIGATION_SNAPSHOT`；事件年级可写在 `student.gradeKey` |
| `lib/src/json_access.dart` | 整数和数字字段也接受 Dart `int`，修复引擎输出的快照不经 JSON 直接传回时被拒绝的问题 |
| `test/stages_test.dart` | 新增鸽子课 5 项、兑现课计价资料 3 项、固定周期 2 项；按新决定更新原有的周起始日、固定周期、鸽子课递归 3 项断言 |

### 样例改动

| 文件 | 改动 |
|---|---|
| `capability-grade-hourly.ttmrule` | 鸽子课改用 `normalAmount`；正式课鸽子课结果不变（67.5 等）；新增试听课鸽子课 13.34 / 16.67、转化奖励课鸽子课缺本课型分支报错 |
| `capability-wenxiaoxing-parttime.ttmrule` | 鸽子课用 `case`：试听 0、其他按 `normalAmount` × 比例；新增 2 条测试 |
| `capability-wenxiaoxing-fulltime.cases.json` | 新增「未声明鸽子课处理 → 0」的正式课、试听课 2 个用例 |
| `example-grade-hourly.cases.json` | 新增试听课鸽子课按兼容写法 `regularAmount` 计的用例；兑现用例断言 `pricingContext` |
| `golden-hashes.json` | 重新生成，见下 |

### 黄金哈希变化（23 → 26 条）

- **新增 3 条**：上面新增的 3 个用例。
- **5 条只改了 `outputHash`**：兑现指令和权益快照新增了 `pricingContext` 字段，属于正当的语义变化。这 5 条的输入和 `calculationHash` 不变：
  - `example-grade-hourly` 的新签转化兑现；
  - `capability-generic-stages` 的 4 个权益用例（分期兑现与到期、两项权益依次兑现、删除来源、学生换机构）。
- **其余 18 条完全不变**，其中包括正式课鸽子课和全部期间用例，说明改动没有影响原有金额。
- 引擎版本仍为 `1.0.0`。尚未发布，如果升级版本号，全部哈希都会变化。
