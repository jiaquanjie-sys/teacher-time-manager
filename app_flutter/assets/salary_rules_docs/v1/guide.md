# 时间工作台计薪规则包官方文档（规则语言 1）

本文档说明如何编写「时间工作台」的计薪规则包（`.ttmrule` 文件）。读者是老师和帮老师写规则包的 AI：老师把本文档和自己机构的计薪规则交给任意 AI，AI 按本文档输出规则包 JSON，老师粘贴回软件，软件检查通过后即可使用。

<!-- generated:engine-info -->
| 项目 | 值 |
|---|---|
| 规则语言版本（规则包 `language`） | 1 |
| 引擎 | salary_rules@1.0.0 |
| 规则包格式（`format`） | `ttm-salary-rule` |
| 文件扩展名 | `.ttmrule`（UTF-8 JSON） |
<!-- /generated:engine-info -->

阅读顺序：第一章至第三章讲概念与结构，第四章、第五章是全部数据和全部积木（查阅用），第六章、第七章讲确定性语义、期间与结算，第八章讲测试样例，第九章是完整范例，第十章是给 AI 的写作要求，第十一章是常见错误。文档中凡标有「自动生成」的表格都直接取自规则引擎，与软件实际行为一致。

---

## 一、规则包是什么，能做什么，不能做什么

规则包是一份**声明式 JSON**：它描述「每节课怎么算钱、每个期间额外发什么、哪些奖励延后兑现」。软件本身不内置任何机构的计薪算法，只负责记课、收集数据、按规则包计算、落账和结算；**所有金额都由规则包计算**。

### 1.1 能做什么

- 每节课的金额：正式课、试听课、转化奖励课、鸽子课各自怎么算；是否使用学生自定义时薪由规则包决定。
- 按年级查价格表（年级由老师在机构里增删，规则包只声明每个年级要填哪些价格列）。
- 按学生累计课时分段加价（一节课跨过门槛时在门槛处拆段）。
- 延迟兑现的权益：试听转化奖励、第 N 节课兑现的奖励、分期兑现、到期作废。
- 按期间汇总：自然周、自然月、自然季度、每月固定日开账、滚动天数；超课时奖励、满勤奖、季度奖、底薪加超额等；期间金额可以替代按课计薪。
- 期间金额的结算方式：实时计算、结算后锁定、期间结束后自动锁定。
- 声明参数（时薪、比例、门槛、档位、开关），软件自动生成表单让老师填写和修改。
- 声明自定义字段（学生、课次、机构、结算期间上额外记录的数据，例如「是否续费」「当月扣款」）。

### 1.2 不能做什么

- 不能执行代码、写循环、联网、读写文件，也不能读取当前时间（只能用课次日期）。
- 只能使用第四章数据清单中的数据和第五章积木表中的运算；出现其他运算名或数据名，整个规则包加载失败。机构要用软件没有记录的数据时，声明自定义字段，由老师录入。
- 不能修改已经结算、锁定的金额；纠错只能由软件追加冲销或调整记录。
- 不能自称官方：`id` 以 `official` 开头或 `source` 为 `official` 的规则包只能来自服务器官方目录，粘贴或导入时一律拒绝。
- 规则包之外的东西（记课、改课、删除、试听转化标记、鸽子课标记、结算动作）由软件负责，规则包不能控制。

### 1.3 加载前的四道把关

无论规则包来自哪里，软件都先检查再使用：

1. **格式与静态检查**：JSON 写法、规则语言版本、运算白名单、引用的数据和参数是否存在、是否冒充官方、循环引用、资源上限、是否有测试。
2. **测试样例与覆盖检查**：逐条运行规则包自带的 `tests`，任何一条与预期不符就拒绝（「预期 560，实际 720」）；测试必须覆盖每个分支、每个档位边界的低于 / 等于 / 高于等情况（第八章）。**覆盖不足同样拒绝加载。**
3. **中文回译**：把规则逐条翻译成中文给老师确认。
4. **试算**：老师输入任意数据或用自己某个月的真实课次试算，与机构实发工资对照。

每个问题都带错误码、出错位置（JSON Pointer，例如 `/session/regular/amount`）和一段可以直接复制给 AI 的中文。

### 1.4 资源上限（自动生成）

<!-- generated:limits -->
| 项目 | 上限 | 超出时 |
|---|---|---|
| 规则包大小 | 256 KB（UTF-8） | `E_LIMIT_SIZE` |
| 表达式节点 | 5000 个（定义只计一次） | `E_LIMIT_NODES` |
| 嵌套层数 | 32 层（含 ref 展开） | `E_LIMIT_DEPTH` |
| 档位 | 50 档 | `E_LIMIT_TIERS` |
| 年级表 | 100 行 | `E_LIMIT_GRADE_ROWS` |
| 自定义字段 | 30 个 | `E_LIMIT_FIELDS` |
| 测试样例 | 200 条 | `E_LIMIT_TESTS` |
| 单次计算步数 | 200000 步（每个节点 1 步，集合每项再加 1 步） | `E_STEP_BUDGET` |
| 测试夹具展开 | 10000 节课 | `E_LIMIT_FIXTURE` |
| 中间结果 | 绝对值小于 10^15 | `E_OVERFLOW` |
| 单条明细 | 绝对值小于 10^13 元 | `E_OVERFLOW` |
| JSON 数字 | 绝对值小于 10^15，最多 18 位小数，不能用指数写法 | `E_NUMBER_RANGE` / `E_NUMBER_FORMAT` |
<!-- /generated:limits -->

---

## 二、文件格式与字段说明

规则包是 UTF-8 编码的 JSON 对象，文件扩展名 `.ttmrule`。完整的 JSON Schema 见同目录 `schema.md`。

### 2.1 顶层字段

| 字段 | 必填 | 说明 |
|---|---|---|
| `format` | 是 | 固定为 `"ttm-salary-rule"` |
| `language` | 是 | 规则语言版本，本文档对应 `1` |
| `id` | 是 | 规则包 ID。点分隔的若干段，每段以字母或数字开头，只含字母、数字、下划线、连字符，不含冒号，总长 ≤ 128。**AI 写的规则包一律写 `"user.draft"`**，软件保存时会分配 `user.<32 位随机十六进制>` |
| `name` | 是 | 规则包名称，例如「某某机构（兼职）」 |
| `version` | 是 | 「主.次.修」三段式，例如 `"1.0.0"`；改金额算法升主版本或次版本，只改文字升修订号 |
| `source` | 否 | 只能写 `"user"`（官方包才是 `"official"`） |
| `description` | 否 | 中文规则全文。只用于展示，不参与计算，但请完整写出机构规则，方便老师核对 |
| `scope` | 否 | `institution`（默认，机构级）或 `group`（计薪组级，见 7.7） |
| `parameters` | 否 | 参数声明列表（4.3） |
| `customFields` | 否 | 自定义字段声明列表（4.4） |
| `definitions` | 否 | 公共表达式：`{"定义名": 表达式}`，用 `{"ref": "定义名"}` 引用；定义名以字母开头，只含字母、数字、下划线 |
| `periodDefinition` | 有期间阶段时必填 | 期间定义（第七章） |
| `session` | 否 | 单节课阶段的四个分支（3.1） |
| `obligations` | 否 | 延迟权益模板列表（3.3） |
| `conversionReward` | 否 | 转化奖励的兼容简写（3.4），会被编译成一项延迟权益 |
| `period` | 否 | 期间阶段（3.5、第七章） |
| `monthly` | 否 | 自然月期间阶段的兼容简写；与 `period` 二选一 |
| `fixtures` | 否 | 测试夹具：批量构造课次（8.4） |
| `tests` | 是 | 测试样例列表，至少 1 条，最多 200 条（第八章） |
| `semanticParams` | 否 | 平台语义测试使用的代表性参数；自制规则包可以不写（8.6） |
| `explain` | 否 | 规则说明模板：按老师当前参数生成中文说明（2.4） |

不允许出现表中以外的顶层字段。

### 2.2 一个最小的完整规则包

下面是一个能直接通过四道把关的规则包：正式课按年级时薪乘以课时，试听课按年级试听价，没有写鸽子课分支（鸽子课不计薪）。

```json ttmrule
{
  "format": "ttm-salary-rule",
  "language": 1,
  "id": "user.draft",
  "name": "示例：年级时薪（最小）",
  "version": "1.0.0",
  "source": "user",
  "description": "正式课按年级时薪乘以课时；试听课每节按年级试听价，与时长无关；没有写鸽子课处理，鸽子课不计薪。",
  "parameters": [
    { "key": "grades", "label": "年级价格表", "type": "grade_columns",
      "columns": [
        { "key": "hourly", "label": "正式课时薪", "type": "money", "min": 0 },
        { "key": "trial", "label": "试听课单价", "type": "money", "min": 0 }
      ],
      "default": { "junior_high": { "hourly": 80, "trial": 30 }, "senior_1": { "hourly": 90, "trial": 30 } } }
  ],
  "session": {
    "regular": { "lineId": "regular", "line": "正式课",
      "amount": { "*": [ { "lookup": [ "grades", { "var": "grade.key" }, "hourly" ] }, { "var": "lesson.hours" } ] } },
    "trial": { "lineId": "trial", "line": "试听课",
      "amount": { "lookup": [ "grades", { "var": "grade.key" }, "trial" ] } }
  },
  "explain": [
    { "forEach": "grades", "text": "{label}：正式课 {hourly} 元/小时，试听课 {trial} 元/节。", "empty": "还没有填写任何年级。" },
    { "text": "鸽子课不计薪。每条明细四舍五入到分。" }
  ],
  "tests": [
    { "name": "高一 90 分钟：90 × 1.5 = 135",
      "session": { "lesson": { "type": "regular", "minutes": 90 }, "grade": { "key": "senior_1" } },
      "expect": { "正式课": 135 } },
    { "name": "初中 50 分钟：80 × 50/60 = 66.666… 取整 66.67",
      "session": { "lesson": { "type": "regular", "minutes": 50 }, "grade": { "key": "junior_high" } },
      "expect": { "regular": 66.67 } },
    { "name": "试听课按试听价 30，与时长无关",
      "session": { "lesson": { "type": "trial", "minutes": 40 }, "grade": { "key": "senior_1" } },
      "expect": { "trial": 30 } },
    { "name": "鸽子课没有写处理：不产生薪资",
      "session": { "lesson": { "type": "regular", "minutes": 90, "noShow": true }, "grade": { "key": "senior_1" } },
      "expect": { "正式课": null, "$total": 0 } }
  ]
}
```

### 2.3 明细声明

每个单节课分支、每条期间明细都是一条「明细声明」，计算结果是一条带名称的薪资明细：

| 字段 | 必填 | 说明 |
|---|---|---|
| `lineId` | 是 | 稳定 ID：字母开头，含字母、数字、`_`、`.`、`-`，≤ 64 字符；在规则包内唯一。数据库关联、冲销、去重都用它 |
| `line` | 是 | 显示名称，例如「正式课」；可以改名，不影响身份 |
| `amount` | 是 | 金额表达式（元）。结果最终四舍五入到分 |
| `kind` | 否 | `base`（默认，不得为负）、`adjustment`、`deduction`、`reversal`（允许为负，必须写 `reason`） |
| `when` | 否 | 输出条件；为 false 时**不输出这条明细**（不是输出 0） |
| `reason` | 非 base 时必填 | 原因：文本，或得到文本的表达式 |
| `detail` | 否 | 附带数据（例如参与计算的课时），随明细一起显示 |
| `settlement` | 期间明细必填 | 结算方式（第七章） |
| `mode` | 期间明细可选 | `add` / `replace`（第七章） |

一个分支需要输出多条明细时写 `{"lines": [明细, 明细, ...]}`：

```json fragment=sessionBranch
{ "lines": [
  { "lineId": "regular", "line": "正式课", "amount": { "*": [ 100, { "var": "lesson.hours" } ] } },
  { "lineId": "weekend_bonus", "line": "周末加价", "amount": 10,
    "when": { ">=": [ { "var": "lesson.weekday" }, 6 ] } }
] }
```

### 2.4 规则说明模板 `explain`

`explain` 只用于在机构设置页和薪资明细页按老师**当前参数**生成中文说明，不参与计算。每项：

| 字段 | 说明 |
|---|---|
| `text` | 文字，可写 `{参数key}` 占位符，替换为参数当前值（布尔写「是 / 否」） |
| `when` | 可选条件，**只能读参数**（`param`），不能读任何数据 |
| `forEach` | 可选，档位或年级表参数的 key：对每一行重复 `text`；年级表行可用 `{key}`、`{label}` 与各列，档位行可用 `{from}`、`{to}`（未写为「不封顶」）与各字段 |
| `empty` | 可选，与 `forEach` 一起用：没有任何行时的文字 |

档位、年级表参数不能直接写进 `text`，要用 `forEach`。花括号只能用来写占位符。最多 100 条，每条最多 500 字。

```json fragment=explainItem
{ "when": { "param": "overtimeEnabled" },
  "text": "当月正式课超过 {monthlyQuota} 小时的部分每小时加 {overtimePerHour} 元。" }
```

### 2.5 JSON 写法要求

- 数字写普通十进制：`100`、`0.5`、`26.67`。**不能**用指数（`1e5`）、正号（`+5`）、前导零（`05`）、`1.` 或 `.5`，也不能写 `NaN`、`Infinity`。
- 数字绝对值小于 10^15，小数最多 18 位；参数值还受声明精度限制（4.3）。
- 同一个对象里不能有重复的键；不能用 `__proto__`、`constructor`、`prototype` 作键名。
- 表达式中不能写 `null`；空值只能来自框架数据，用 `is_empty` 判断。

---

## 三、计算阶段

规则包按阶段组织，每个阶段输出若干条带名称的明细。

| 阶段 | 何时计算 | 能读的数据 | 输出 |
|---|---|---|---|
| `session` 单节课 | 每节完成的课（正式课、试听课、转化奖励课、鸽子课） | 这节课、这个学生、年级、试听信息、累计课时、参数 | 这节课的明细，服务器确认后写入薪资账本 |
| `obligations` 延迟权益 | 试听转化、完成课次等事件发生时 | 事件、学生、已有权益状态、参数 | 创建权益、触发兑现、到期、取消 |
| `period` 期间汇总 | 查看或结算一个期间时 | 期间内的课次集合（含每节课已确认的单节明细）、业务事件、期间字段、参数 | 期间明细，声明结算方式，可以替代按课计薪 |

### 3.1 单节课 `session`

四个分支：

| 分支 | 适用于 |
|---|---|
| `regular` | 未标记鸽子课的正式课 |
| `trial` | 未标记鸽子课的试听课 |
| `conversionReward` | 未标记鸽子课的转化奖励课（延迟权益兑现时产生，`lesson.rewardHours` 为奖励课时） |
| `noShow` | 标记为鸽子课的**任何**课型（3.2） |

分支选择：课次不是鸽子课时按 `lesson.type` 选 `regular` / `trial` / `conversionReward`；该分支没有声明时报 `E_NO_BRANCH`，**不会按 0 计**。所以机构有试听课就必须写 `trial` 分支（试听不给钱也要写 `"amount": 0`）。

### 3.2 鸽子课 `noShow`

- **任何课型都可以标记为鸽子课**（正式课、试听课、转化奖励课）。标记为鸽子课的课一律走 `noShow` 分支，怎么计薪完全由规则包决定。
- **规则包没有声明 `noShow` 分支时，鸽子课没有薪资**：不报错，合计 0 元。
- `noShow` 分支可以读两个参考金额：
  - `normalAmount`：以「没有鸽子」运行**这节课本课型自己的分支**得到的金额（各明细先取整到分再相加）。正式课的 `normalAmount` 就是正式课金额，试听课的就是试听金额。
  - `regularAmount`：以「没有鸽子」运行**正式课分支**得到的金额（兼容写法）。
- 这两个参考金额**只能**在 `noShow` 分支中读取，在其他分支（或被它们引用的定义）中读取会报 `E_RECURSION`。
- 读 `normalAmount` 而这节课的课型没有自己的分支时，值为空值，参与运算报 `E_NULL`。
- 按课型区分鸽子课用普通的 `case`：

```json fragment=sessionLine
{ "lineId": "no_show", "line": "鸽子课",
  "amount": { "case": [ { "var": "lesson.type" },
    "regular", { "*": [ { "var": "normalAmount" }, { "/": [ { "param": "noShowRate" }, 100 ] } ] },
    "trial", 0,
    0 ] } }
```

- 鸽子课**不计入**学生累计正式课时（`student.priorRegularHours*`）。在期间阶段，鸽子课仍在 `period.lessons` 集合里（`item.lesson.noShow` 为 true），统计课时时要自己排除。
- 老师描述规则时没有说鸽子课怎么算，AI 必须先问（见第十章），不要自行决定。

### 3.3 延迟权益 `obligations`

延迟权益是「现在产生、以后兑现」的钱或课时，例如试听转化奖励、第 3 节课兑现的奖励。每项模板：

| 字段 | 必填 | 说明 |
|---|---|---|
| `id` | 是 | 模板 ID（标识符）。每项权益的 ID 为 `<模板id>:<来源事件id>` |
| `on` | 是 | 创建事件：`trial_converted`（试听转化）或 `lesson_completed`（完成一节课） |
| `when` | 否 | 创建条件，可读事件中的课次、学生、年级、试听数据 |
| `value` | 是 | 权益总量表达式；为 0 时不创建，为负报错 |
| `unit` | 是 | `hours`：兑现时按 `redeemAs` 分支计价，`lesson.rewardHours` 为本次兑现的课时；`money`：兑现数量就是金额（元），直接成为一条明细，`lineId` 为模板 id |
| `trigger` | 是 | `"immediate"`（创建时立即兑现），或 `{"event": "lesson_completed", "when": 条件, "nth": N}` |
| `installments` | 否 | 分几期兑现，默认 1；立即兑现只能 1 期。每期 = 总量 ÷ 期数，最后一期取剩余，精确无误差 |
| `maxPerEvent` | 非立即兑现时必填 | 一次事件最多兑现本模板的几项权益（同一学生同时有多项时） |
| `redeemAs` | 是 | 兑现时使用的单节课分支名（必须已声明）。`unit` 为 `money` 时不参与计价，但仍须写一个已声明的分支 |
| `pricingVersion` | 是 | `origin` 或 `current`，见下 |
| `expiry` | 是 | `"never"` 或 `{"afterDays": N}`：自创建日起第 N 天（含）起作废剩余部分 |
| `cancelWhen` | 否 | 触发事件时的取消条件 |
| `onSourceDeleted`、`onStudentMoved`、`onRuleUpgrade`、`onExpired`、`onSettled` | 是 | 五项生命周期处理，**必须全部显式写出**（取值见 4.5） |
| `settlement` | 否 | 兑现金额怎样结算：`per_lesson` 像单节课一样由老师单独结算；`with_period` 不单独结算，随兑现课所在期间锁定或结算。**不写时为 `with_period`**，详见 7.3 |

触发：`nth` 为 N 时，权益创建后**第 N 次**符合条件的事件开始兑现，之后每次符合条件的事件兑现一期；创建权益的事件本身不算一次。`trigger.when` 与 `cancelWhen` 可以读 `obligation.*`（剩余量、已触发次数等）。

`nth`（1～1000）、`installments`（1～1000）、`maxPerEvent`（1～1000）、`expiry.afterDays`（1～3660）**只能写整数字面量**，不能用参数或表达式；只有 `when`、`value`、`trigger.when`、`cancelWhen` 是表达式。想让老师调整「第几节兑现」，只能改规则包。

试听没有标记新签 / 扩科时 `trial.kind` 是空值，直接写 `{"==": [{"var": "trial.kind"}, "new_sign"]}` 会报 `E_NULL`。机构把未标记的试听当新签时写 `{"or": [{"is_empty": {"var": "trial.kind"}}, {"==": [{"var": "trial.kind"}, "new_sign"]}]}`；口径不明时先问老师。

计价依据（`pricingVersion`）：

- `origin`：兑现时**规则修订和学生资料（年级、自定义时薪、学生自定义字段、机构字段）全部使用权益创建时的快照**。转化后学生升年级、改时薪，都不影响这笔奖励。
- `current`：兑现时规则修订和学生资料全部使用兑现事件发生时的资料。

处理顺序（确定、可复现）：事件按计价键排序；每个事件先处理到期，再处理删除来源 / 换机构 / 规则升级，再对已有权益做触发，最后创建新权益。同一学生同时满足的多项权益按「创建计价键、obligation_id」依次处理，每个事件最多兑现 `maxPerEvent` 项。

### 3.4 转化奖励简写 `conversionReward`

常见的「试听转化后发奖励课时」可以用简写，加载时编译成 `id` 为 `conversion_reward` 的延迟权益：

| 字段 | 说明 |
|---|---|
| `timing` | `next_regular`：下一节正式课（非鸽子课）兑现一笔；`immediate`：转化时立即兑现 |
| `pricingVersion` | `origin` 或 `current`（必填） |
| `hours` | 奖励课时表达式，可读试听类型、年级等；为 0 时不创建 |
| `when`、`expiry`、`maxPerEvent`、五项生命周期 | 可选，覆盖默认值 |
| `settlement` | 可选：`per_lesson` 或 `with_period`（默认），含义同 3.3，详见 7.3 |

简写的默认值：**来源试听删除则取消（`onSourceDeleted: cancel`），学生换机构、规则升级、已结算后保留（`keep`），到期作废，永不过期（`expiry: never`）**，`maxPerEvent` 为 1，兑现金额随期间结算（`settlement: with_period`）；兑现时按 `conversionReward` 分支计价（必须声明该分支）。官方规则包都写了 `"settlement": "per_lesson"`：奖励课和普通课一样可以单独标记结算。

```json fragment=conversionReward
{ "timing": "next_regular", "pricingVersion": "origin",
  "hours": { "if": [ { "==": [ { "var": "trial.kind" }, "expand" ] }, 0,
                     { "lookup": [ "grades", { "var": "grade.key" }, "rewardHours" ] } ] } }
```

```json fragment=conversionReward
{ "timing": "next_regular", "pricingVersion": "origin", "settlement": "per_lesson",
  "hours": { "lookup": [ "grades", { "var": "grade.key" }, "rewardHours" ] } }
```

### 3.5 期间 `period` 与月度简写 `monthly`

```json fragment=periodLine
{ "lineId": "overtime_bonus", "line": "超课时奖励", "mode": "add", "settlement": "realtime",
  "amount": { "tiered": [
    { "sum": [ { "var": "period.lessons" },
               { "and": [ { "==": [ { "var": "item.lesson.type" }, "regular" ] }, { "not": { "var": "item.lesson.noShow" } } ] },
               { "var": "item.lesson.hours" } ] },
    { "param": "overtime" }, "excess_only" ] } }
```

- `period`：`{"lines": [期间明细...], "replaces"?: [替代声明...]}`，必须同时写 `periodDefinition`。
- `monthly`：期间明细列表，是 `calendar_month` 的兼容简写；没写 `periodDefinition` 时按「自然月、账号冻结时区」处理。`monthly` 中每条明细自己写 `mode` 和 `replaces`。可以在 `monthly` 中读 `month.key`、`month.lessons`（等同 `period.key`、`period.lessons`）。
- 期间阶段**只读集合**：每节课的字段用 `item.lesson.*` 在集合汇总里读取；期间阶段不能直接读 `lesson.hours` 这类单节课数据。
- 期间、结算、替代按课计薪的写法见第七章。

---

## 四、全部数据、参数类型、自定义字段

框架只提供原始数据，不替规则做任何价格判断。例如「哪些课计入超课时」「是否排除有自定义时薪的学生」都由规则包自己用集合汇总筛选。

### 4.1 全部数据（自动生成）

<!-- generated:data-list -->
用 `{"var": "<数据名>"}` 读取。表中「✓」表示该位置可以读取；在不可用的位置读取，加载时报 `E_VAR_NOT_AVAILABLE`，写了表中没有的名字报 `E_UNKNOWN_VAR`。

| 数据 | 含义 | 单位 / 取值 | 单节课分支 | 权益创建（when、value） | 权益触发（trigger.when、cancelWhen） | 期间（机构级） | 期间（计薪组级） |
|---|---|---|---|---|---|---|---|
| `lesson.id` | 课次 ID | 文本 | ✓ | ✓ | ✓ |  |  |
| `lesson.type` | 课型 | `regular` 正式课、`trial` 试听课、`conversion_reward` 转化奖励课 | ✓ | ✓ | ✓ |  |  |
| `lesson.noShow` | 是否鸽子课 | 布尔（true 表示鸽子课） | ✓ | ✓ | ✓ |  |  |
| `lesson.minutes` | 时长（分钟） | 整数分钟 | ✓ | ✓ | ✓ |  |  |
| `lesson.hours` | 课时（小时） | 小时，等于 minutes ÷ 60 的精确值（90 分钟 = 1.5） | ✓ | ✓ | ✓ |  |  |
| `lesson.date` | 上课日期 | 本地日期 `YYYY-MM-DD`，记课时冻结 | ✓ | ✓ | ✓ |  |  |
| `lesson.weekday` | 星期几（1 为星期一） | 1～7，1 为星期一，由本地日期推算 | ✓ | ✓ | ✓ |  |  |
| `lesson.startTime` | 开始时间 | 本地时间 `HH:mm` | ✓ | ✓ | ✓ |  |  |
| `lesson.timezone` | 课次时区 | IANA 时区名，例如 `Asia/Shanghai` | ✓ | ✓ | ✓ |  |  |
| `lesson.utc` | 上课时刻（UTC） | UTC 时刻文本，例如 `2026-11-02T02:00:00Z` | ✓ | ✓ | ✓ |  |  |
| `lesson.rewardHours` | 奖励课时 | 小时；只有转化奖励课有值 | ✓ | ✓ | ✓ |  |  |
| `lesson.institutionId` | 课次所属机构 ID | 文本 | ✓ | ✓ | ✓ |  |  |
| `grade.key` | 年级代号 | 机构年级代号（文本），例如 `senior_1` | ✓ | ✓ | ✓ |  |  |
| `grade.label` | 年级名称 | 年级名称（文本） | ✓ | ✓ | ✓ |  |  |
| `student.id` | 学生 ID | 文本 | ✓ | ✓ | ✓ |  |  |
| `student.customHourlyRate` | 学生自定义时薪 | 元/小时；没有设置时为空（空不等于 0） | ✓ | ✓ | ✓ |  |  |
| `trial.kind` | 试听类型 | `new_sign` 新签、`expand` 扩科；未标记时为空 | ✓ | ✓ | ✓ |  |  |
| `trial.converted` | 试听是否已转化 | 布尔；未标记时为空 | ✓ | ✓ | ✓ |  |  |
| `student.priorRegularHours` | 本节课之前该生的累计正式课时（不分机构） | 小时 | ✓ |  |  |  |  |
| `student.priorRegularHoursHere` | 本节课之前该生在本机构的累计正式课时 | 小时 | ✓ |  |  |  |  |
| `student.priorRegularHoursGroup` | 本节课之前该生在本计薪组的累计正式课时 | 小时（没有计薪组时等于在本机构的累计） | ✓ |  |  |  |  |
| `institution.id` | 机构 ID | 文本 | ✓ | ✓ | ✓ | ✓ | ✓ |
| `event.id` | 事件 ID | 文本 |  | ✓ | ✓ |  |  |
| `event.type` | 事件类型 | 见下方「延迟权益事件」 |  | ✓ | ✓ |  |  |
| `event.date` | 事件日期 | 本地日期 |  | ✓ | ✓ |  |  |
| `obligation.id` | 权益 ID | 文本，`<权益模板 id>:<来源事件 id>` |  |  | ✓ |  |  |
| `obligation.unit` | 权益单位 | `hours` 或 `money` |  |  | ✓ |  |  |
| `obligation.total` | 权益总量 | 权益总量（小时或元） |  |  | ✓ |  |  |
| `obligation.remaining` | 权益剩余量 | 尚未兑现的数量 |  |  | ✓ |  |  |
| `obligation.createdDate` | 权益创建日期 | 本地日期 |  |  | ✓ |  |  |
| `obligation.triggerCount` | 权益已触发次数 | 创建后已经出现过几次符合触发条件的事件 |  |  | ✓ |  |  |
| `obligation.redeemedCount` | 权益已兑现期数 | 已经兑现的期数 |  |  | ✓ |  |  |
| `period.key` | 期间标识 | 期间标识，例如 `2026-11`、`2026-Q4`、`W2026-11-02`、`C2026-10-26`、`R7:2026-11-15` |  |  |  | ✓ | ✓ |
| `period.start` | 期间开始日 | 本地日期（含） |  |  |  | ✓ | ✓ |
| `period.end` | 期间结束日（不含） | 本地日期（不含） |  |  |  | ✓ | ✓ |
| `period.type` | 期间类型 | 期间类型，见下方「期间类型」 |  |  |  | ✓ | ✓ |
| `period.timezone` | 期间时区 | IANA 时区名（创建期间时冻结） |  |  |  | ✓ | ✓ |
| `period.lessons` | 本期间本机构的课次 | 集合：本期间、本机构的已完成课次（按课次 ID 排序） |  |  |  | ✓ |  |
| `period.groupLessons` | 本期间本计薪组的课次 | 集合：本期间、本计薪组的课次 |  |  |  |  | ✓ |
| `period.events` | 本期间的业务事件 | 集合：本期间的业务事件 |  |  |  | ✓ | ✓ |
| `month.key` | 月份 | 月份 `YYYY-MM`；只在 `calendar_month` 时可用 |  |  |  | ✓ | ✓ |
| `month.lessons` | 当月课次 | 集合，同 `period.lessons`；只在 `calendar_month` 的机构级规则中可用 |  |  |  | ✓ |  |
| `group.id` | 计薪组 ID | 文本 |  |  |  |  | ✓ |
| `normalAmount` | 这节课按本课型正常上课的金额 | 元；以「没有鸽子」运行该课型自己分支的金额（各明细先取整到分再相加） | 仅鸽子课分支 |  |  |  |  |
| `regularAmount` | 这节课按正式课分支计算的金额 | 元；以「没有鸽子」运行正式课分支的金额（兼容写法） | 仅鸽子课分支 |  |  |  |  |

自定义字段用 `{"field": "<归属>.<字段key>"}` 读取，不用 `var`。各位置能读取的字段归属：

| 位置 | 可读取的字段归属 |
|---|---|
| 单节课分支、延迟权益 | student、lesson、institution |
| 期间阶段（集合外） | institution、period |
| 期间集合项（`item.`） | student、lesson（写成 `{"field": "item.student.<key>"}`） |
| 规则说明 `explain` 的 `when` | 不能读取任何数据，只能读参数 |
<!-- /generated:data-list -->

数据口径补充：

- `student.priorRegularHours`：按全序计价键排在本节课**之前**的该生正式课累计课时，不分机构；不含试听课、转化奖励课和鸽子课；同一时刻的两节课也按稳定顺序依次计入（不会互相排除）。`…Here` 只统计本机构的课，`…Group` 按计薪组统计。
- `lesson.date`、`lesson.startTime` 是记课时按课次时区冻结的本地值；以后改账号时区不影响历史课次。
- 年级 `grade.key` 是这节课**发生时**的年级（课次快照），不是学生现在的年级。

### 4.2 集合项的字段（自动生成）

<!-- generated:item-fields -->
集合汇总（`sum`、`count`、`group_sum`）的条件和取值里，用 `item.` 引用当前这一项。不同集合的项有不同字段：

**课次集合**（`period.lessons`、`month.lessons`、`period.groupLessons`）的每一项：

| 写法 | 含义 | 单位 / 取值 |
|---|---|---|
| `item.lesson.id` | 课次 ID | 文本 |
| `item.lesson.type` | 课型 | `regular` 正式课、`trial` 试听课、`conversion_reward` 转化奖励课 |
| `item.lesson.noShow` | 是否鸽子课 | 布尔（true 表示鸽子课） |
| `item.lesson.minutes` | 时长（分钟） | 整数分钟 |
| `item.lesson.hours` | 课时（小时） | 小时，等于 minutes ÷ 60 的精确值（90 分钟 = 1.5） |
| `item.lesson.date` | 上课日期 | 本地日期 `YYYY-MM-DD`，记课时冻结 |
| `item.lesson.weekday` | 星期几（1 为星期一） | 1～7，1 为星期一，由本地日期推算 |
| `item.lesson.startTime` | 开始时间 | 本地时间 `HH:mm` |
| `item.lesson.timezone` | 课次时区 | IANA 时区名，例如 `Asia/Shanghai` |
| `item.lesson.utc` | 上课时刻（UTC） | UTC 时刻文本，例如 `2026-11-02T02:00:00Z` |
| `item.lesson.rewardHours` | 奖励课时 | 小时；只有转化奖励课有值 |
| `item.lesson.institutionId` | 课次所属机构 ID | 文本 |
| `item.grade.key` | 年级代号 | 机构年级代号（文本），例如 `senior_1` |
| `item.grade.label` | 年级名称 | 年级名称（文本） |
| `item.student.id` | 学生 ID | 文本 |
| `item.student.customHourlyRate` | 学生自定义时薪 | 元/小时；没有设置时为空（空不等于 0） |
| `item.trial.kind` | 试听类型 | `new_sign` 新签、`expand` 扩科；未标记时为空 |
| `item.trial.converted` | 试听是否已转化 | 布尔；未标记时为空 |
| `item.lines.<lineId>` | 服务器已确认的该课单节明细金额 | 元；lineId 必须是本规则包单节课明细的 lineId |
| `{"field": "item.student.<key>"}`、`{"field": "item.lesson.<key>"}` | 该课的学生 / 课次自定义字段 | 按字段声明 |

**事件集合**（`period.events`）的每一项：

| 写法 | 含义 |
|---|---|
| `item.id` | 事件 ID |
| `item.type` | 事件类型 |
| `item.date` | 事件本地日期 |
| `item.studentId` | 学生 ID |
| `item.obligationId` | 相关权益 ID |
| `item.units` | 数量 |

**`group_sum` 的结果**（可以再交给 `sum`、`count` 或 `allocate`）：`item.key`（分组键）、`item.value`（该组合计）。

**`allocate` 的结果**（分段集合）：`item.key`、`item.quantity`（该段数量）、`item.from`、`item.to`、`item.rate`（该段单价）、`item.amount`（该段金额）、`item.band.index`（所在区间序号，从 0 起）、`item.band.from`、`item.band.to`、`item.band.<区间字段>`。
`allocate` 第 2 个参数（排序单价）里可读 `item.key`、`item.value`；第 4 个参数（区间单价）里可读 `item.key`、`item.quantity`、`item.from`、`item.to`、`item.band.*`。
<!-- /generated:item-fields -->

### 4.3 参数

规则包在 `parameters` 中声明需要老师填写的参数，软件按声明自动生成设置表单，老师可以随时修改（修改会生成新的规则修订，不覆盖历史）。**机构规则里出现的单价、比例、门槛、档位、开关都应该写成参数**并给出 `default`，方便老师调整。

参数声明字段：`key`（标识符，必填）、`label`（表单显示名）、`type`（必填）、`default`、`description`，数值类型可写 `min`、`max`、`scale`，`enum` 必须写 `options`，`grade_columns` 必须写 `columns`，`tiers` 可写 `fields`。

<!-- generated:param-types -->
**参数 `parameters[*].type`**（老师在机构设置里填写，软件按声明生成表单）：

| 类型 | 含义与表单 | 默认最多小数位 |
|---|---|---|
| `money` | 金额（元）。数字输入框，可设 `min`、`max`、`scale` | 2 位 |
| `hours` | 课时（小时）。数字输入框 | 4 位 |
| `number` | 普通数值（次数、系数等）。数字输入框 | 6 位 |
| `percent` | 百分比，写 0～100（50 表示 50%）。未写 `min`/`max` 时范围就是 0～100 | 4 位 |
| `bool` | 开关，取值 `true` / `false` | — |
| `enum` | 下拉选项，必须写 `options`（互不相同的文本），取值是其中之一 | — |
| `grade_columns` | 年级表：每个机构年级一行，列由 `columns` 声明；年级本身由老师在机构里增删 | — |
| `tiers` | 档位表：`[{"from": 数, "to"?: 数, 字段...}]`，可增删档；用 `fields` 声明每档的字段 | — |

**年级表的列 `columns[*].type`、档位字段 `fields[*].type`**：`money`、`hours`、`number`、`percent`、`bool`、`enum`、`text`。

**自定义字段 `customFields[*].type`**：`money`、`hours`、`number`、`percent`、`bool`、`enum`、`text`、`date`；归属 `owner`：`student`、`lesson`、`institution`、`period`。

数值类型可以用 `scale` 改写小数位上限（0～10）。参数值、默认值、测试里的参数值超过小数位时报 `E_PARAM_PRECISION`，超出 `min`/`max` 报 `E_PARAM_RANGE`。
<!-- /generated:param-types -->

年级表参数的值是 `{"年级代号": {"列key": 值}}`。年级代号由机构决定（常用：`primary` 小学、`junior_high` 初中、`senior_1` 高一、`senior_2` 高二、`senior_3` 高三，机构也可以有 `custom_1` 这类自定义代号）；软件「本机可用数据」会列出本机机构的年级代号。

```json fragment=parameter
{ "key": "grades", "label": "年级价格表", "type": "grade_columns",
  "columns": [
    { "key": "hourly", "label": "正式课时薪", "type": "money", "min": 0 },
    { "key": "isSenior", "label": "是否算高中", "type": "bool" }
  ],
  "default": { "junior_high": { "hourly": 80, "isSenior": false }, "senior_1": { "hourly": 90, "isSenior": true } } }
```

档位参数的值是 `[{"from": 数, "to"?: 数, 字段...}]`：`from` 含本值、`to` 不含本值；`from` 必须严格递增；写了 `to` 必须大于本档 `from`、且不超过下一档 `from`。档位的含义随积木不同（5.4），务必读懂。

```json fragment=parameter
{ "key": "overtime", "label": "超课时奖励档位", "type": "tiers",
  "fields": [ { "key": "add", "label": "每小时加价", "type": "money", "min": 0 } ],
  "default": [ { "from": 60, "add": 8 }, { "from": 100, "add": 12 } ] }
```

```json fragment=parameter
{ "key": "overtimeScope", "label": "超课时计算方式", "type": "enum",
  "options": [ "excess_only", "all_hours" ], "default": "excess_only" }
```

参数未填写又没有默认值时，读取它报 `E_PARAM_MISSING`。

### 4.4 自定义字段

机构要用软件没有记录的数据（例如学生「是否续费」、课次「课程类型」、机构「教师职级」、期间「当月扣款」）时，在 `customFields` 中声明，软件在对应表单中显示字段让老师录入。

| 字段 | 说明 |
|---|---|
| `key` | 标识符 |
| `owner` | `student`、`lesson`、`institution`、`period` |
| `type` | 见 4.3 末尾的自定义字段类型 |
| `label` | 表单显示名 |
| `schemaVersion` | 可选，默认 1；字段改类型、改含义时升版本 |
| `options`、`min`、`max`、`scale` | 同参数 |
| `aliases`、`description` | 可选 |

- 每个字段的真实 ID 是 `<规则包ID>:<key>:<schemaVersion>`，不同规则包的同名字段绝不混用。
- 读取：`{"field": "student.renewed"}`；期间集合项内：`{"field": "item.student.renewed"}`。老师没有填写时为空值，要先用 `is_empty` 判断。
- 测试样例中给字段值：学生 `"student": {"fields": {"renewed": true}}`，课次 `"fields": {...}`，期间 `"fields": {"penalty": 50.5}`。

```json fragment=customField
{ "key": "penalty", "owner": "period", "type": "money", "label": "当月扣款", "min": 0 }
```

### 4.5 各项取值（自动生成）

<!-- generated:enums -->
| 项目 | 可选值 |
|---|---|
| 单节课分支 `session.*` | `regular` 正式课分支；`trial` 试听课分支；`conversionReward` 转化奖励课分支；`noShow` 鸽子课分支 |
| 课型 `lesson.type` | `regular`、`trial`、`conversion_reward` |
| 试听类型 `trial.kind` | `new_sign`、`expand` |
| 期间类型 `periodDefinition.type` | `calendar_week` 自然周；`weekStart` 可选，默认 `monday`；`calendar_month` 自然月（别名 `monthly`）；`calendar_quarter` 自然季度（1–3、4–6、7–9、10–12 月）；`fixed_cycle` 每月固定日开账；必须写 `startDay`（1～31），当月没有这一天时取该月最后一天；`rolling_days` 滚动天数；必须写 `days`（1～366），给定日期是窗口最后一天 |
| 周起始 `weekStart` | `monday`、`tuesday`、`wednesday`、`thursday`、`friday`、`saturday`、`sunday` |
| 期间时区 `periodDefinition.timezone` | `account_frozen`（使用期间创建时冻结的账号时区，推荐）或具体 IANA 时区名 |
| 宽限天数 `closeDelayDays` | 0～31 的整数 |
| 期间明细结算 `settlement` | `realtime` 实时计算，随期间内课次变化，不能结算锁定；`lock_on_settle` 老师发起结算时由服务器复算后锁定，之后不可变；`lock_on_period_end` 期间结束、过了 `closeDelayDays` 宽限天数后由服务器锁定（别名 `lock_on_month_end`，只能用在 `monthly` 简写） |
| 明细类型 `kind` | `base` 普通明细（默认），金额不得为负；`adjustment` 调整，允许为负，必须写 `reason`；`deduction` 扣款，允许为负，必须写 `reason`；`reversal` 冲销，允许为负，必须写 `reason` |
| 期间明细 `mode` | `add` 在按课计薪之外另加（默认）；`replace` 替代被替代的单节明细（必须配合 `replaces`） |
| 规则作用域 `scope` | `institution` 机构级（默认，读 `period.lessons`）；`group` 计薪组级（读 `period.groupLessons`） |
| 权益创建事件 `on` | `trial_converted`、`lesson_completed` |
| 权益触发事件 `trigger.event` | `lesson_completed` |
| 权益单位 `unit` | `hours`（按 `redeemAs` 分支计价）、`money`（兑现数量就是金额，元） |
| 权益计价 `pricingVersion` | `origin` 按创建时的规则和学生资料；`current` 按兑现时的规则和学生资料 |
| 权益期限 `expiry` | `"never"` 或 `{"afterDays": 1～3660}` |
| 权益 `onSourceDeleted`（来源事件（例如试听）被删除时） | `cancel`、`keep` |
| 权益 `onStudentMoved`（学生换到其他机构时） | `cancel`、`keep` |
| 权益 `onRuleUpgrade`（机构规则升级时） | `keep`、`cancel` |
| 权益 `onExpired`（过了期限时） | `forfeit` |
| 权益 `onSettled`（已兑现的部分已经结算、来源又被删除时） | `keep`、`reverse` |
| 兑现金额结算 `settlement`（可选） | `per_lesson` 兑现金额像单节课一样由老师单独结算，结算后不可变；`with_period` 不单独结算，随兑现课所在期间锁定或结算（默认，不写即为此值） |
| 权益事件 `events[*].type` | `trial_converted` 试听转化（可创建权益）；`lesson_completed` 完成一节课（可创建权益，也是唯一的触发事件）；`source_deleted` 来源事件被删除（按 `onSourceDeleted` 处理）；`student_moved` 学生换机构（按 `onStudentMoved` 处理）；`rule_upgrade` 规则升级（按 `onRuleUpgrade` 处理） |
| 权益状态 `status` | `active`、`fulfilled`、`expired`、`cancelled` |
| 导入渠道（软件记录，不写进规则包） | `official_catalog` 服务器官方目录；`admin` 后台上传（管理员）；`authored` 软件内制作或粘贴（含 AI 生成）；`file` 导入 .ttmrule 文件；`share` 分享码导入 |
| 把关模式 | `user` 用户规则包（自制、文件、分享码）；`submission` 投稿审核（申请转为官方）；`official` 官方规则包（后台发布、官方目录） |
<!-- /generated:enums -->

---

## 五、全部积木

### 5.1 积木列表（自动生成）

<!-- generated:block-list -->
规则语言 1 只有下面 31 种积木（白名单）。每个运算写成只有一个键的对象 `{"运算名": [参数...]}`，只有一个参数时可以省略数组。出现其他运算名，整个规则包加载失败（`E_UNKNOWN_OP`）。

| 积木 | 写法 | 含义 |
|---|---|---|
| `var` | `{"var": "数据名"}` | 读取框架数据（见「全部数据」）；可能为空值 |
| `param` | `{"param": "参数key"}` | 读取老师填写的参数；未填写且没有默认值时报 E_PARAM_MISSING |
| `field` | `{"field": "归属.字段key"}` | 读取规则包声明的自定义字段；集合项内写 item.student.key |
| `ref` | `{"ref": "定义名"}` | 引用 definitions 中的公共表达式；不能循环引用 |
| `+` | `{"+": [a, b, ...]}` | 相加，至少 2 个参数 |
| `-` | `{"-": [a, b]} 或 {"-": [a]}` | 相减；只有 1 个参数时取负 |
| `*` | `{"*": [a, b, ...]}` | 相乘，至少 2 个参数 |
| `/` | `{"/": [a, b]}` | 相除；除数为 0 报 E_DIV_ZERO |
| `min` | `{"min": [a, ...]}` | 取最小值 |
| `max` | `{"max": [a, ...]}` | 取最大值 |
| `round_money` | `{"round_money": a}` | 在中间步骤显式四舍五入（远离零）到分 |
| `==` | `{"==": [a, b]}` | 相等；两边类型必须相同，任一边为空值即报错 |
| `!=` | `{"!=": [a, b]}` | 不相等；规则同 == |
| `>` | `{">": [a, b]}` | 大于；只比较两个数值、两个日期或两个时间 |
| `>=` | `{">=": [a, b]}` | 大于等于 |
| `<` | `{"<": [a, b]}` | 小于 |
| `<=` | `{"<=": [a, b]}` | 小于等于 |
| `and` | `{"and": [c1, c2, ...]}` | 并且；按顺序短路，条件必须是布尔值 |
| `or` | `{"or": [c1, c2, ...]}` | 或者；按顺序短路 |
| `not` | `{"not": c}` | 取反 |
| `is_empty` | `{"is_empty": x}` | 空值、空文本、空集合为 true；0 和 false 不是空 |
| `if` | `{"if": [条件1, 结果1, 条件2, 结果2, ..., 否则]}` | 多分支条件；必须有「否则」，只计算选中的分支 |
| `case` | `{"case": [对象, 值1, 结果1, ..., 默认?]}` | 按值匹配；匹配值必须是字面量且不重复；没有匹配又没有默认时报 E_NO_BRANCH |
| `lookup` | `{"lookup": ["年级表参数key", 年级代号, "列key"]}` | 查年级表；没有该年级或单元格没填报 E_LOOKUP_MISSING |
| `tier_pick` | `{"tier_pick": [数值, 档位, "字段"?]}` | 落在哪一档取哪一档的字段（默认 value）；区间连续：第 i 档到下一档 from 为止 |
| `tiered` | `{"tiered": [数值, 档位, "excess_only" 或 "all"]}` | 累进，各档叠加，读每档 add：excess_only 只计该档区间内的数量，all 落入该档时按全部数量计 |
| `segmented` | `{"segmented": [起点, 长度, 基础单价, 档位]}` | 区间 [起点, 起点+长度) 跨过门槛时拆段，每段单价 = 基础单价 + 段起点已生效各档 add 之和 |
| `sum` | `{"sum": [集合, 条件, 取值]}` | 对集合中满足条件的项求和；条件、取值里用 item. |
| `count` | `{"count": [集合, 条件]}` | 数满足条件的项 |
| `group_sum` | `{"group_sum": [集合, 分组键, 条件, 取值]}` | 按键分组求和，结果是集合（item.key、item.value），按键排序 |
| `allocate` | `{"allocate": [group_sum结果, 排序单价, 区间表, 区间单价]}` | 把各组数量按单价从低到高依次填进区间表（从 0 起连续覆盖），返回分段集合，再用 sum 求和 |
<!-- /generated:block-list -->

### 5.2 积木小例子的读法

下面每个小例子写成一个 JSON 对象：`expr` 是表达式，`session` 或 `period` 是计算输入（写法与测试样例相同，见第八章），`expect` 是结果（金额已按明细规则取整到分；布尔、文本结果直接写 true / false / 文本），`expectError` 表示这个写法会报的错误码。小例子都在下面这份「示例底座」上计算：它声明了参数、自定义字段和正式课 / 试听课 / 转化奖励课三个基础分支；单节课例子的 `expr` 替换这节课课型的分支（鸽子课例子放进 `noShow` 分支），期间例子的 `expr` 作为一条期间明细。

```json harness
{
  "parameters": [
    { "key": "grades", "label": "年级价格表", "type": "grade_columns",
      "columns": [
        { "key": "hourly", "label": "正式课时薪", "type": "money" },
        { "key": "trial", "label": "试听课单价", "type": "money" },
        { "key": "isSenior", "label": "是否算高中", "type": "bool" }
      ],
      "default": { "junior_high": { "hourly": 80, "trial": 30, "isSenior": false },
                   "senior_1": { "hourly": 90, "trial": 30, "isSenior": true } } },
    { "key": "noShowRate", "label": "鸽子课计薪比例", "type": "percent", "default": 50 },
    { "key": "overtime", "label": "超课时档位", "type": "tiers",
      "fields": [ { "key": "add", "label": "每小时加价", "type": "money" } ],
      "default": [ { "from": 60, "add": 8 }, { "from": 100, "add": 12 } ] },
    { "key": "baseTiers", "label": "底薪档（按高中课时占比）", "type": "tiers",
      "fields": [ { "key": "value", "label": "底薪", "type": "money" } ],
      "default": [ { "from": 0, "value": 3000 }, { "from": 0.3, "value": 3500 } ] },
    { "key": "bonusTiers", "label": "累计课时加价", "type": "tiers",
      "fields": [ { "key": "add", "label": "每小时加价", "type": "money" } ],
      "default": [ { "from": 20, "add": 15 }, { "from": 40, "add": 5 } ] },
    { "key": "bands", "label": "课时分配区间", "type": "tiers",
      "fields": [ { "key": "rate", "label": "单价系数", "type": "number" } ],
      "default": [ { "from": 0, "rate": 0 }, { "from": 50, "rate": 1 } ] }
  ],
  "customFields": [
    { "key": "renewed", "owner": "student", "type": "bool", "label": "是否续费" },
    { "key": "penalty", "owner": "period", "type": "money", "label": "当月扣款", "min": 0 }
  ],
  "definitions": { "hourly": { "lookup": [ "grades", { "var": "grade.key" }, "hourly" ] } },
  "periodDefinition": { "type": "calendar_month", "timezone": "account_frozen" },
  "session": {
    "regular": { "lineId": "regular", "line": "正式课", "amount": { "*": [ { "ref": "hourly" }, { "var": "lesson.hours" } ] } },
    "trial": { "lineId": "trial", "line": "试听课", "amount": { "lookup": [ "grades", { "var": "grade.key" }, "trial" ] } },
    "conversionReward": { "lineId": "conversion_reward", "line": "转化奖励课", "amount": { "*": [ { "ref": "hourly" }, { "var": "lesson.rewardHours" } ] } }
  }
}
```

### 5.3 取值、算术、比较与条件

读取框架数据：90 分钟的课，`lesson.hours` 是 1.5。

```json block
{ "expr": { "var": "lesson.hours" },
  "session": { "lesson": { "type": "regular", "minutes": 90 }, "grade": { "key": "senior_1" } },
  "expect": 1.5 }
```

`lesson.weekday`：2026-11-02 是星期一。

```json block
{ "expr": { "var": "lesson.weekday" },
  "session": { "lesson": { "type": "regular", "minutes": 60, "date": "2026-11-02" }, "grade": { "key": "senior_1" } },
  "expect": 1 }
```

文本数据：

```json block
{ "expr": { "var": "grade.key" },
  "session": { "lesson": { "type": "regular", "minutes": 60 }, "grade": { "key": "senior_1" } },
  "expect": "senior_1" }
```

写了数据清单中没有的名字：

```json block
{ "expr": { "var": "lesson.price" },
  "session": { "lesson": { "type": "regular", "minutes": 60 }, "grade": { "key": "senior_1" } },
  "expectError": "E_UNKNOWN_VAR" }
```

在单节课中读期间数据：

```json block
{ "expr": { "count": [ { "var": "period.lessons" }, true ] },
  "session": { "lesson": { "type": "regular", "minutes": 60 }, "grade": { "key": "senior_1" } },
  "expectError": "E_VAR_NOT_AVAILABLE" }
```

读参数（百分比参数写 0～100）：

```json block
{ "expr": { "param": "noShowRate" },
  "session": { "lesson": { "type": "regular", "minutes": 60 }, "grade": { "key": "senior_1" } },
  "expect": 50 }
```

测试中改参数值：

```json block
{ "expr": { "param": "noShowRate" }, "params": { "noShowRate": 30 },
  "session": { "lesson": { "type": "regular", "minutes": 60 }, "grade": { "key": "senior_1" } },
  "expect": 30 }
```

读自定义字段：续费学生每节加 2 元，没填写按未续费。

```json block
{ "expr": { "if": [ { "is_empty": { "field": "student.renewed" } }, 0, { "field": "student.renewed" }, 2, 0 ] },
  "session": { "lesson": { "type": "regular", "minutes": 60 }, "grade": { "key": "senior_1" },
               "student": { "fields": { "renewed": true } } },
  "expect": 2 }
```

引用公共定义（底座里 `hourly` = 年级时薪）：

```json block
{ "expr": { "*": [ { "ref": "hourly" }, 2 ] },
  "session": { "lesson": { "type": "regular", "minutes": 60 }, "grade": { "key": "senior_1" } },
  "expect": 180 }
```

加、减、乘、除：

```json block
{ "expr": { "+": [ { "var": "lesson.hours" }, 0.5 ] },
  "session": { "lesson": { "type": "regular", "minutes": 90 }, "grade": { "key": "senior_1" } },
  "expect": 2 }
```

```json block
{ "expr": { "-": [ { "*": [ 90, { "var": "lesson.hours" } ] }, 20 ] },
  "session": { "lesson": { "type": "regular", "minutes": 90 }, "grade": { "key": "senior_1" } },
  "expect": 115 }
```

`-` 只有一个参数时取负（只有 `adjustment`、`deduction`、`reversal` 明细允许负数）：

```json block
{ "expr": { "-": [ 30 ] },
  "session": { "lesson": { "type": "regular", "minutes": 60 }, "grade": { "key": "senior_1" } },
  "expect": -30 }
```

```json block
{ "expr": { "/": [ 100, 3 ] },
  "session": { "lesson": { "type": "regular", "minutes": 60 }, "grade": { "key": "senior_1" } },
  "expect": 33.33 }
```

除数为 0 不会得到 0，而是报错：

```json block
{ "expr": { "/": [ 100, { "-": [ { "var": "lesson.hours" }, 1 ] } ] },
  "session": { "lesson": { "type": "regular", "minutes": 60 }, "grade": { "key": "senior_1" } },
  "expectError": "E_DIV_ZERO" }
```

`min`、`max`：

```json block
{ "expr": { "*": [ 100, { "min": [ { "var": "lesson.hours" }, 2 ] } ] },
  "session": { "lesson": { "type": "regular", "minutes": 150 }, "grade": { "key": "senior_1" } },
  "expect": 200 }
```

```json block
{ "expr": { "max": [ 0, { "-": [ { "var": "lesson.hours" }, 2 ] } ] },
  "session": { "lesson": { "type": "regular", "minutes": 90 }, "grade": { "key": "senior_1" } },
  "expect": 0 }
```

`round_money` 在中间步骤显式取整（不写时中间不取整，见第六章）：

```json block
{ "expr": { "*": [ { "round_money": 33.335 }, 2 ] },
  "session": { "lesson": { "type": "regular", "minutes": 60 }, "grade": { "key": "senior_1" } },
  "expect": 66.68 }
```

```json block
{ "expr": { "*": [ 33.335, 2 ] },
  "session": { "lesson": { "type": "regular", "minutes": 60 }, "grade": { "key": "senior_1" } },
  "expect": 66.67 }
```

比较（`==`、`!=` 两边类型必须相同；`>`、`>=`、`<`、`<=` 只比较两个数值、两个日期 `YYYY-MM-DD` 或两个时间 `HH:mm`）与逻辑运算：

```json block
{ "expr": { "and": [ { "!=": [ { "var": "lesson.type" }, "trial" ] },
                     { ">": [ { "var": "lesson.minutes" }, 30 ] },
                     { "<=": [ { "var": "lesson.minutes" }, 120 ] } ] },
  "session": { "lesson": { "type": "regular", "minutes": 90 }, "grade": { "key": "senior_1" } },
  "expect": true }
```

```json block
{ "expr": { "and": [ { "==": [ { "var": "lesson.type" }, "regular" ] },
                     { ">=": [ { "var": "lesson.startTime" }, "18:00" ] },
                     { "<": [ { "var": "lesson.date" }, "2026-12-01" ] } ] },
  "session": { "lesson": { "type": "regular", "minutes": 90, "date": "2026-11-20", "startTime": "19:00" },
               "grade": { "key": "senior_1" } },
  "expect": true }
```

```json block
{ "expr": { "or": [ { "is_empty": { "var": "trial.kind" } }, { "==": [ { "var": "trial.kind" }, "new_sign" ] } ] },
  "session": { "lesson": { "type": "trial", "minutes": 40 }, "grade": { "key": "senior_1" },
               "trial": { "kind": "expand", "converted": true } },
  "expect": false }
```

```json block
{ "expr": { "not": { "is_empty": { "var": "student.customHourlyRate" } } },
  "session": { "lesson": { "type": "regular", "minutes": 60 }, "grade": { "key": "senior_1" },
               "student": { "customHourlyRate": 150 } },
  "expect": true }
```

数字和文本比较报类型错误；空值不能比较（空值不等于 0）：

```json block
{ "expr": { "==": [ { "var": "lesson.hours" }, "1.5" ] },
  "session": { "lesson": { "type": "regular", "minutes": 90 }, "grade": { "key": "senior_1" } },
  "expectError": "E_TYPE" }
```

```json block
{ "expr": { ">": [ { "var": "student.customHourlyRate" }, 100 ] },
  "session": { "lesson": { "type": "regular", "minutes": 60 }, "grade": { "key": "senior_1" } },
  "expectError": "E_NULL" }
```

`is_empty`：没有自定义时薪为空；自定义时薪为 0 **不是**空。

```json block
{ "expr": { "is_empty": { "var": "student.customHourlyRate" } },
  "session": { "lesson": { "type": "regular", "minutes": 60 }, "grade": { "key": "senior_1" } },
  "expect": true }
```

```json block
{ "expr": { "is_empty": { "var": "student.customHourlyRate" } },
  "session": { "lesson": { "type": "regular", "minutes": 60 }, "grade": { "key": "senior_1" },
               "student": { "customHourlyRate": 0 } },
  "expect": false }
```

`if`：有自定义时薪用自定义时薪，否则用年级时薪（自定义时薪为 0 时就是 0 元）：

```json block
{ "expr": { "*": [ { "if": [ { "is_empty": { "var": "student.customHourlyRate" } }, { "ref": "hourly" },
                             { "var": "student.customHourlyRate" } ] },
                   { "var": "lesson.hours" } ] },
  "session": { "lesson": { "type": "regular", "minutes": 120 }, "grade": { "key": "senior_1" },
               "student": { "customHourlyRate": 150 } },
  "expect": 300 }
```

多分支 `if`（条件、结果、条件、结果……、否则），从前往后取第一个成立的：

```json block
{ "expr": { "if": [ { ">=": [ { "var": "lesson.hours" }, 2 ] }, 100,
                    { ">=": [ { "var": "lesson.hours" }, 1 ] }, 60,
                    30 ] },
  "session": { "lesson": { "type": "regular", "minutes": 90 }, "grade": { "key": "senior_1" } },
  "expect": 60 }
```

`case`：按值匹配，最后一个落单的参数是默认值：

```json block
{ "expr": { "case": [ { "var": "trial.kind" }, "new_sign", 80, "expand", 50, 30 ] },
  "session": { "lesson": { "type": "trial", "minutes": 40 }, "grade": { "key": "senior_1" },
               "trial": { "kind": "expand", "converted": true } },
  "expect": 50 }
```

没有匹配又没有默认值时报错：

```json block
{ "expr": { "case": [ { "var": "lesson.type" }, "trial", 1 ] },
  "session": { "lesson": { "type": "regular", "minutes": 60 }, "grade": { "key": "senior_1" } },
  "expectError": "E_NO_BRANCH" }
```

`lookup`：查年级表。没有该年级（或该格没填）时报错，不会按 0 计：

```json block
{ "expr": { "lookup": [ "grades", { "var": "grade.key" }, "trial" ] },
  "session": { "lesson": { "type": "trial", "minutes": 40 }, "grade": { "key": "junior_high" } },
  "expect": 30 }
```

```json block
{ "expr": { "lookup": [ "grades", { "var": "grade.key" }, "isSenior" ] },
  "session": { "lesson": { "type": "regular", "minutes": 60 }, "grade": { "key": "senior_1" } },
  "expect": true }
```

```json block
{ "expr": { "lookup": [ "grades", { "var": "grade.key" }, "hourly" ] },
  "session": { "lesson": { "type": "regular", "minutes": 60 }, "grade": { "key": "senior_3" } },
  "expectError": "E_LOOKUP_MISSING" }
```

### 5.4 档位积木：叠加语义与连续区间语义（务必区分）

四个读档位的积木对「档位」的理解不同：

| 积木 | 语义 | 第 i 档的范围 | 同一个数值会命中 |
|---|---|---|---|
| `tiered`、`segmented` | **叠加**：每档独立计算再相加，读每档的 `add` | `[from_i, to_i)`；**没写 `to` 时到无穷大**（不在下一档门槛处停止） | 所有覆盖它的档（可以多档） |
| `tier_pick`、`allocate` | **连续区间**：恰好落在一档 | `[from_i, to_i)`；没写 `to` 时到下一档的 `from` 为止，最后一档无上界 | 恰好一档 |

两者都是 `from` 含本值、`to` 不含本值。所以：

- 「超过 60 小时的部分每小时加 8 元，超过 100 小时的部分每小时**再加** 12 元」→ `tiered` + `excess_only`，档位 `[{"from":60,"add":8},{"from":100,"add":12}]`：120 小时 = (120−60)×8 + (120−100)×12 = 720。
- 「60～100 小时的部分每小时加 8 元，100 小时以上的部分每小时加 12 元（**不叠加**）」→ 第一档写 `to`：`[{"from":60,"to":100,"add":8},{"from":100,"add":12}]`：120 小时 = 40×8 + 20×12 = 560。
- `tiered` + `all`（全部数量都按档计）同样叠加：档位不写 `to` 时 120 小时 = 120×8 + 120×12；要「达到 100 小时后全部按 12 元，不再加 8 元」，第一档必须写 `"to": 100`。
- 「按高中占比选底薪：不到 30% 底薪 3000，达到 30% 底薪 3500」→ `tier_pick`，档位 `[{"from":0,"value":3000},{"from":0.3,"value":3500}]`，0.3 恰好落在第二档。

`tiered`（叠加，仅超出部分）：

```json block
{ "expr": { "tiered": [ 120, { "param": "overtime" }, "excess_only" ] },
  "period": { "period": { "key": "2026-11" }, "lessons": [] },
  "expect": 720 }
```

恰好等于门槛时，超出部分为 0：

```json block
{ "expr": { "tiered": [ 60, { "param": "overtime" }, "excess_only" ] },
  "period": { "period": { "key": "2026-11" }, "lessons": [] },
  "expect": 0 }
```

第一档写 `to`，两档不叠加：

```json block
{ "expr": { "tiered": [ 120, [ { "from": 60, "to": 100, "add": 8 }, { "from": 100, "add": 12 } ], "excess_only" ] },
  "period": { "period": { "key": "2026-11" }, "lessons": [] },
  "expect": 560 }
```

`all`：数值落入的每一档都按全部数量计，档位不写 `to` 时会叠加：

```json block
{ "expr": { "tiered": [ 120, { "param": "overtime" }, "all" ] },
  "period": { "period": { "key": "2026-11" }, "lessons": [] },
  "expect": 2400 }
```

```json block
{ "expr": { "tiered": [ 120, [ { "from": 60, "to": 100, "add": 8 }, { "from": 100, "add": 12 } ], "all" ] },
  "period": { "period": { "key": "2026-11" }, "lessons": [] },
  "expect": 1440 }
```

```json block
{ "expr": { "tiered": [ 80, { "param": "overtime" }, "all" ] },
  "period": { "period": { "key": "2026-11" }, "lessons": [] },
  "expect": 640 }
```

`tier_pick`（连续区间，取档内字段，默认字段名 `value`）：

```json block
{ "expr": { "tier_pick": [ 0.3, { "param": "baseTiers" } ] },
  "period": { "period": { "key": "2026-11" }, "lessons": [] },
  "expect": 3500 }
```

```json block
{ "expr": { "tier_pick": [ 0.29, { "param": "baseTiers" } ] },
  "period": { "period": { "key": "2026-11" }, "lessons": [] },
  "expect": 3000 }
```

第 3 个参数指定字段名；档位也可以直接写在表达式里：

```json block
{ "expr": { "*": [ { "var": "lesson.hours" },
                   { "tier_pick": [ { "var": "lesson.hours" }, [ { "from": 0, "rate": 50 }, { "from": 2, "rate": 60 } ], "rate" ] } ] },
  "session": { "lesson": { "type": "regular", "minutes": 120 }, "grade": { "key": "senior_1" } },
  "expect": 120 }
```

数值低于第一档 `from` 时不在任何档内：

```json block
{ "expr": { "tier_pick": [ -1, { "param": "baseTiers" } ] },
  "period": { "period": { "key": "2026-11" }, "lessons": [] },
  "expectError": "E_TIER_NO_MATCH" }
```

`segmented`（叠加，按起点拆段）：学生之前已上 19 小时，本节 2 小时，满 20 小时起每小时加 15 元 → 1 小时 × 90 + 1 小时 × 105 = 195：

```json block
{ "expr": { "segmented": [ { "var": "student.priorRegularHours" }, { "var": "lesson.hours" },
                           { "ref": "hourly" }, { "param": "bonusTiers" } ] },
  "session": { "lesson": { "type": "regular", "minutes": 120 }, "grade": { "key": "senior_1" },
               "student": { "priorRegularHours": 19 } },
  "expect": 195 }
```

起点恰好等于门槛时整节按加价后单价；跨过第二档时两档的 `add` 叠加（39.5 → 40.5：0.5 × 105 + 0.5 × 110）：

```json block
{ "expr": { "segmented": [ { "var": "student.priorRegularHours" }, { "var": "lesson.hours" },
                           { "ref": "hourly" }, { "param": "bonusTiers" } ] },
  "session": { "lesson": { "type": "regular", "minutes": 60 }, "grade": { "key": "senior_1" },
               "student": { "priorRegularHours": 39.5 } },
  "expect": 107.5 }
```

### 5.5 集合汇总与课时分配

集合汇总只能遍历框架提供的集合（`period.lessons`、`month.lessons`、`period.groupLessons`、`period.events`）或 `group_sum`、`allocate` 的结果，条件和取值里用 `item.` 引用当前一项（4.2）。它不是通用循环，步数受上限约束。

`sum`：当月非鸽子正式课课时（试听课、鸽子课不计）：

```json block
{ "expr": { "sum": [ { "var": "period.lessons" },
                     { "and": [ { "==": [ { "var": "item.lesson.type" }, "regular" ] }, { "not": { "var": "item.lesson.noShow" } } ] },
                     { "var": "item.lesson.hours" } ] },
  "period": { "period": { "key": "2026-11" }, "lessons": [
    { "id": "a", "type": "regular", "minutes": 120, "date": "2026-11-03" },
    { "id": "b", "type": "regular", "minutes": 90, "date": "2026-11-30" },
    { "id": "c", "type": "regular", "minutes": 120, "date": "2026-11-05", "noShow": true },
    { "id": "d", "type": "trial", "minutes": 60, "date": "2026-11-06" },
    { "id": "e", "type": "regular", "minutes": 120, "date": "2026-12-01" } ] },
  "expect": 3.5 }
```

`count`：当月试听课节数：

```json block
{ "expr": { "count": [ { "var": "period.lessons" }, { "==": [ { "var": "item.lesson.type" }, "trial" ] } ] },
  "period": { "period": { "key": "2026-11" }, "lessons": [
    { "id": "a", "type": "regular", "minutes": 120, "date": "2026-11-03" },
    { "id": "d", "type": "trial", "minutes": 60, "date": "2026-11-06" } ] },
  "expect": 1 }
```

读服务器已确认的单节明细金额（`item.lines.<lineId>`，lineId 必须是本规则包的单节课明细；测试中在课次上写 `"lines"`）：

```json block
{ "expr": { "sum": [ { "var": "period.lessons" }, { "not": { "is_empty": { "var": "item.lines.regular" } } },
                     { "var": "item.lines.regular" } ] },
  "period": { "period": { "key": "2026-11" }, "lessons": [
    { "id": "a", "type": "regular", "minutes": 120, "date": "2026-11-03", "lines": { "regular": 180 } },
    { "id": "b", "type": "trial", "minutes": 40, "date": "2026-11-04", "lines": { "trial": 30 } } ] },
  "expect": 180 }
```

`group_sum`：按年级分组求和（结果是集合，`item.key` 为分组键、`item.value` 为合计），再取高一的课时：

```json block
{ "expr": { "sum": [ { "group_sum": [ { "var": "period.lessons" }, { "var": "item.grade.key" },
                                      { "==": [ { "var": "item.lesson.type" }, "regular" ] }, { "var": "item.lesson.hours" } ] },
                     { "==": [ { "var": "item.key" }, "senior_1" ] }, { "var": "item.value" } ] },
  "period": { "period": { "key": "2026-11" }, "lessons": [
    { "id": "a", "type": "regular", "minutes": 120, "date": "2026-11-03", "gradeKey": "senior_1" },
    { "id": "b", "type": "regular", "minutes": 60, "date": "2026-11-04", "gradeKey": "junior_high" },
    { "id": "c", "type": "regular", "minutes": 90, "date": "2026-11-05", "gradeKey": "senior_1" } ] },
  "expect": 3.5 }
```

集合项读自定义字段：当月续费学生的正式课节数 × 2 元：

```json block
{ "expr": { "*": [ 2, { "count": [ { "var": "period.lessons" },
    { "and": [ { "==": [ { "var": "item.lesson.type" }, "regular" ] },
               { "not": { "is_empty": { "field": "item.student.renewed" } } },
               { "field": "item.student.renewed" } ] } ] } ] },
  "period": { "period": { "key": "2026-11" }, "lessons": [
    { "id": "a", "type": "regular", "minutes": 60, "date": "2026-11-03", "student": { "fields": { "renewed": true } } },
    { "id": "b", "type": "regular", "minutes": 60, "date": "2026-11-04", "student": { "fields": { "renewed": false } } },
    { "id": "c", "type": "regular", "minutes": 60, "date": "2026-11-05" } ] },
  "expect": 2 }
```

`allocate`：把各年级课时按单价从低到高依次填进区间表（区间表必须从 0 起连续覆盖），返回分段集合。下例「前 50 小时是任务课时（系数 0），超过 50 小时的部分按年级时薪计」：初中 30 小时（80 元）先填 0～30，高一 40 小时（90 元）填 30～70，其中 50～70 的 20 小时 × 90 = 1800：

```json block
{ "expr": { "sum": [ { "allocate": [
      { "group_sum": [ { "var": "period.lessons" }, { "var": "item.grade.key" },
                       { "==": [ { "var": "item.lesson.type" }, "regular" ] }, { "var": "item.lesson.hours" } ] },
      { "lookup": [ "grades", { "var": "item.key" }, "hourly" ] },
      { "param": "bands" },
      { "*": [ { "var": "item.band.rate" }, { "lookup": [ "grades", { "var": "item.key" }, "hourly" ] } ] } ] },
    true, { "var": "item.amount" } ] },
  "period": { "period": { "key": "2026-11" }, "lessons": [
    { "id": "a", "type": "regular", "minutes": 1800, "date": "2026-11-03", "gradeKey": "junior_high" },
    { "id": "b", "type": "regular", "minutes": 2400, "date": "2026-11-04", "gradeKey": "senior_1" } ] },
  "expect": 1800 }
```

区间表没有从 0 起覆盖时报错（不会把空隙里的课时当 0 元）：

```json block
{ "expr": { "sum": [ { "allocate": [
      { "group_sum": [ { "var": "period.lessons" }, { "var": "item.grade.key" }, true, { "var": "item.lesson.hours" } ] },
      0, [ { "from": 10, "rate": 1 } ], { "var": "item.band.rate" } ] },
    true, { "var": "item.amount" } ] },
  "period": { "period": { "key": "2026-11" }, "lessons": [
    { "id": "a", "type": "regular", "minutes": 1800, "date": "2026-11-03", "gradeKey": "junior_high" } ] },
  "expectError": "E_ALLOCATE_UNCOVERED" }
```

期间数据与期间自定义字段（扣款明细要用 `deduction` 类型并写原因）：

```json block
{ "expr": { "if": [ { "is_empty": { "field": "period.penalty" } }, 0, { "-": [ { "field": "period.penalty" } ] } ] },
  "period": { "period": { "key": "2026-11" }, "lessons": [], "fields": { "penalty": 50.5 } },
  "expect": -50.5 }
```

```json block
{ "expr": { "and": [ { "==": [ { "var": "period.key" }, "2026-11" ] }, { "==": [ { "var": "period.start" }, "2026-11-01" ] },
                     { "==": [ { "var": "period.end" }, "2026-12-01" ] } ] },
  "period": { "period": { "date": "2026-11-15" }, "lessons": [] },
  "expect": true }
```

### 5.6 鸽子课的参考金额

正式课鸽子课按正常金额的 50%：高一 50 分钟正常 75 元 → 37.5：

```json block
{ "expr": { "*": [ { "var": "normalAmount" }, { "/": [ { "param": "noShowRate" }, 100 ] } ] },
  "session": { "lesson": { "type": "regular", "minutes": 50, "noShow": true }, "grade": { "key": "senior_1" } },
  "expect": 37.5 }
```

试听课鸽子课：`normalAmount` 是试听金额 30，`regularAmount` 是按正式课算的 40 分钟 60 元：

```json block
{ "expr": { "*": [ { "var": "normalAmount" }, { "/": [ { "param": "noShowRate" }, 100 ] } ] },
  "session": { "lesson": { "type": "trial", "minutes": 40, "noShow": true }, "grade": { "key": "senior_1" } },
  "expect": 15 }
```

```json block
{ "expr": { "var": "regularAmount" },
  "session": { "lesson": { "type": "trial", "minutes": 40, "noShow": true }, "grade": { "key": "senior_1" } },
  "expect": 60 }
```

在鸽子课以外的分支读参考金额：

```json block
{ "expr": { "var": "normalAmount" },
  "session": { "lesson": { "type": "regular", "minutes": 60 }, "grade": { "key": "senior_1" } },
  "expectError": "E_RECURSION" }
```

---

## 六、金额精度与舍入（确定性语义）

同一份规则、同样的数据，在任何设备上算出的金额完全相同。规则：

1. **单位**：规则中金额以「元」为单位，用精确十进制计算（引擎内部是精确有理数，不用二进制浮点）；账本统一存整数「分」。时长原始值是整数分钟，`lesson.hours` = 分钟 ÷ 60 的精确值；百分比参数写 0～100。
2. **舍入**：中间运算**不舍入**；每条最终明细按「四舍五入、远离零」舍入到分（1.005 → 1.01，−1.005 → −1.01）；合计是已舍入明细之和。需要中间舍入时显式写 `round_money`。鸽子课的 `normalAmount` 是「各明细先取整到分再相加」的金额，乘比例后再按明细规则取整。
3. **空值**：缺失值和空值不等于 0。空值参与算术、比较、条件都报 `E_NULL`；先用 `is_empty` 判断。`is_empty` 对空值、空文本、空集合为真，对 0、false 为假。
4. **除零、查表缺项、类型不匹配、溢出、无效日期**：本次计算失败并报错（可定位到表达式），**不会生成 0 元记录**。
5. **档位边界**：`from` 含本值、`to` 不含本值；`from` 严格递增、不重叠。叠加与连续区间两种语义见 5.4。
6. **负数**：普通明细（`base`）不得为负，算出负数报 `E_NEGATIVE`；只有 `adjustment`、`deduction`、`reversal` 允许负数，且必须写 `reason`。权益值不得为负。
7. **参数精度默认值**：金额 2 位、课时 4 位、百分比 4 位、普通数值 6 位小数，可以用 `scale` 改写；`26.670` 视同 `26.67`。
8. **排序**：集合进入规则前按稳定键排序（期间课次按课次 ID），聚合结果与输入顺序无关；累计课时、权益处理按全序计价键（UTC 时间 → 逻辑时钟 → 课次 ID）依次处理，同一时刻也有确定顺序。
9. **时区**：课次保存冻结的本地日期和时区，期间按本地日期归属。`periodDefinition.timezone` 推荐写 `account_frozen`；写死具体时区（如 `Asia/Shanghai`）时，课次或期间时区与之不一致直接报 `E_TIMEZONE`，引擎不做时区换算。
10. **条件分支**：`if` 必须有否则分支，只计算选中的分支；`and`、`or` 按顺序短路。

```json block
{ "expr": { "*": [ 10.005, 1 ] },
  "session": { "lesson": { "type": "regular", "minutes": 60 }, "grade": { "key": "senior_1" } },
  "expect": 10.01 }
```

```json block
{ "expr": { "-": [ 0, 1.005 ] },
  "session": { "lesson": { "type": "regular", "minutes": 60 }, "grade": { "key": "senior_1" } },
  "expect": -1.01 }
```

中间不舍入：95 元/小时上 50 分钟是 79.1666…，明细取整为 79.17：

```json block
{ "expr": { "*": [ 95, { "var": "lesson.hours" } ] },
  "session": { "lesson": { "type": "regular", "minutes": 50 }, "grade": { "key": "senior_1" } },
  "expect": 79.17 }
```

---

## 七、计薪期间、结算与锁定

### 7.1 期间定义 `periodDefinition`

| 字段 | 说明 |
|---|---|
| `type` | 期间类型（见下表） |
| `timezone` | `account_frozen`（推荐）或 IANA 时区名 |
| `closeDelayDays` | 宽限天数 0～31；有 `lock_on_period_end` 明细时必填 |
| `weekStart` | 仅 `calendar_week`：`monday`～`sunday`，**默认 `monday`（周一为一周起点）** |
| `startDay` | 仅 `fixed_cycle`：每月开账日 **1～31**；当月没有这一天时取该月最后一天 |
| `days` | 仅 `rolling_days`：1～366 |

| 类型 | 期间（本地日期，半开区间 `[start, end)`） | 期间键 |
|---|---|---|
| `calendar_week` | 从 `weekStart` 起 7 天 | `W2026-11-02`（起始日） |
| `calendar_month` | 自然月 | `2026-11` |
| `calendar_quarter` | 1–3、4–6、7–9、10–12 月 | `2026-Q4` |
| `fixed_cycle` | 本月开账日到下月开账日（不含）；例如开账日 26：10-26 至 11-25 | `C2026-10-26`（开账日） |
| `rolling_days` | 以给定日期为最后一天的 N 天 | `R7:2026-11-15` |

固定日开账的月末处理：开账日 31 时，2027 年 2 月从 02-28 开账，2028 年 2 月从 02-29 开账，4 月从 04-30 开账；每个周期的结束日就是下一个月的开账日，周期首尾相接、不重叠也没有空隙。滚动期间只适合实时展示，不能和同一规则的固定期间重复结算。

```json fragment=periodDefinition
{ "type": "calendar_week", "weekStart": "monday", "timezone": "account_frozen" }
```

```json fragment=periodDefinition
{ "type": "fixed_cycle", "startDay": 31, "timezone": "account_frozen", "closeDelayDays": 3 }
```

### 7.2 结算方式 `settlement`

每条期间明细必须声明结算方式：

| 取值 | 含义 |
|---|---|
| `realtime` | 实时计算，随期间内课次变化，**不能结算** |
| `lock_on_settle` | 老师发起结算时，服务器用权威资料和同一规则版本复算，校验后锁定；之后不可变 |
| `lock_on_period_end` | 期间结束、再过 `closeDelayDays` 天后由服务器锁定（锁定日 = 期间结束日 + 宽限天数）；**必须**在 `periodDefinition` 写 `closeDelayDays` |

锁定后仍可以改正课次等源数据，但不改原账：服务器计算差额，生成冲销 / 调整建议，老师确认后追加。`settlement` 是规则里的固定写法，**不能用参数选择**；想让老师切换结算方式，只能分别写两份规则包。

单节课明细不需要声明结算方式：老师可以逐节标记结算，结算时服务器复算校验，之后不可变。

### 7.3 延迟权益兑现金额的结算方式

延迟权益（含 `conversionReward` 简写）每兑现一次，账本里就多一笔「兑现明细」（例如一节转化奖励课的金额）。它怎样结算由权益模板的 `settlement` 决定：

| 取值 | 含义 |
|---|---|
| `per_lesson` | 像单节课一样，老师可以单独标记结算这笔兑现；服务器复算校验后标为已结算，之后不可变 |
| `with_period`（默认） | 不能单独结算；兑现课所在期间被锁定或结算后，这笔兑现随之不可变。规则包没有可锁定的期间明细时，兑现金额一直随资料变化 |

- **不写 `settlement` 时按 `with_period`**：这是加入本字段之前所有规则包的行为，已有规则包的结果和哈希不变。
- 官方规则包写 `per_lesson`，与软件旧版本「奖励课单独记一条薪资、可以单独标记结算」的习惯一致。
- 两种方式都遵守 7.2 的锁定规则：兑现所在期间被锁定后，即使是 `per_lesson` 也不能再改原账；已结算或已锁定的兑现若因资料变化需要改金额，只生成冲销 / 调整建议，老师确认后追加。
- `settlement` 只决定「能不能单独结算」，不改变兑现金额，也不影响 `onSettled`（已结算的兑现在来源删除时保留还是冲销）。

```json fragment=obligation
{ "id": "signup_bonus", "on": "trial_converted", "value": 50, "unit": "money", "trigger": "immediate",
  "redeemAs": "regular", "pricingVersion": "origin", "expiry": "never", "settlement": "per_lesson",
  "onSourceDeleted": "cancel", "onStudentMoved": "keep", "onRuleUpgrade": "keep", "onExpired": "forfeit", "onSettled": "keep" }
```

### 7.4 替代按课计薪：`mode` 与 `replaces`

期间明细的 `mode`：

- `add`（默认）：在按课计薪之外**另加**的钱（超课时奖励、满勤奖），可以统计已经按课计薪的课。
- `replace`：这条金额用来**替代**被替代的单节明细（例如底薪 + 超额）。

替代声明写在 `period.replaces`（`monthly` 简写中写在每条 `mode: replace` 的明细上）：

```json fragment=replaceRule
{ "when": { "==": [ { "var": "item.lesson.type" }, "regular" ] }, "sessionLineIds": [ "regular" ] }
```

- `when` 对期间内**每节课**判断是否被替代，`sessionLineIds` 列出被替代的单节明细 lineId。被替代的课，单节金额只作参考，标记为「已由期间计算替代」，不能单独结算、不会重复发放。
- 声明了 `period.replaces` 时，**每条**期间明细都必须写 `mode`，并且至少一条为 `replace`；没有替代声明时不能写 `replace`。
- `when` 要覆盖替代用明细统计的全部课次，否则同一笔钱可能既按课又按期间发放。

### 7.5 示例：每月 26 日开账的超课时奖励（期间结束 3 天后锁定）

```json ttmrule
{
  "format": "ttm-salary-rule",
  "language": 1,
  "id": "user.draft",
  "name": "示例：每月 26 日开账的超课时奖励",
  "version": "1.0.0",
  "source": "user",
  "description": "正式课每小时 100 元。每月 26 日开账（26 日至下月 25 日为一个周期），周期内非鸽子正式课超过 30 小时的部分每小时加 10 元；恰好 30 小时不加。周期结束 3 天后由服务器锁定。",
  "parameters": [
    { "key": "hourly", "label": "正式课时薪", "type": "money", "min": 0, "default": 100 },
    { "key": "overtime", "label": "超课时档位", "type": "tiers",
      "fields": [ { "key": "add", "label": "每小时加价", "type": "money", "min": 0 } ],
      "default": [ { "from": 30, "add": 10 } ] }
  ],
  "definitions": {
    "cycleHours": { "sum": [ { "var": "period.lessons" },
      { "and": [ { "==": [ { "var": "item.lesson.type" }, "regular" ] }, { "not": { "var": "item.lesson.noShow" } } ] },
      { "var": "item.lesson.hours" } ] }
  },
  "periodDefinition": { "type": "fixed_cycle", "startDay": 26, "timezone": "account_frozen", "closeDelayDays": 3 },
  "session": {
    "regular": { "lineId": "regular", "line": "正式课", "amount": { "*": [ { "param": "hourly" }, { "var": "lesson.hours" } ] } }
  },
  "period": {
    "lines": [
      { "lineId": "overtime_bonus", "line": "超课时奖励", "mode": "add", "settlement": "lock_on_period_end",
        "amount": { "tiered": [ { "ref": "cycleHours" }, { "param": "overtime" }, "excess_only" ] },
        "detail": { "ref": "cycleHours" } }
    ]
  },
  "fixtures": {
    "h30": { "repeat": 15, "lesson": { "type": "regular", "minutes": 120, "date": "2026-11-10" } }
  },
  "tests": [
    { "name": "正式课 2 小时：100 × 2 = 200",
      "session": { "lesson": { "type": "regular", "minutes": 120 } }, "expect": { "regular": 200 } },
    { "name": "周期内 29 小时：低于门槛，奖励 0",
      "period": { "period": { "key": "C2026-10-26" },
                  "lessons": [ { "id": "a", "type": "regular", "minutes": 1740, "date": "2026-11-02" } ] },
      "expect": { "overtime_bonus": 0 } },
    { "name": "周期内恰好 30 小时：奖励 0",
      "period": { "period": { "key": "C2026-10-26" }, "lessons": "@fixture:h30" },
      "expect": { "overtime_bonus": 0 } },
    { "name": "31 小时：(31 − 30) × 10 = 10；周期首日 10-26 与末日 11-25 计入，10-25 与 11-26 不计入，鸽子课不计入",
      "period": { "period": { "date": "2026-11-01" }, "lessons": [
        { "id": "first", "type": "regular", "minutes": 1200, "date": "2026-10-26" },
        { "id": "last", "type": "regular", "minutes": 660, "date": "2026-11-25" },
        { "id": "noshow", "type": "regular", "minutes": 600, "date": "2026-11-03", "noShow": true },
        { "id": "before", "type": "regular", "minutes": 600, "date": "2026-10-25" },
        { "id": "after", "type": "regular", "minutes": 600, "date": "2026-11-26" } ] },
      "expect": { "overtime_bonus": 10 } }
  ]
}
```

期间 `C2026-10-26` 是 `[2026-10-26, 2026-11-26)`，锁定日（`lockOnOrAfter`）为 2026-11-29。

### 7.6 示例：底薪 + 超额课时（替代按课计薪，自制规则包示例）

> 这是一份**示例**自制规则包，用来说明替代按课计薪的写法，不对应任何真实机构，也不是官方规则包。官方不提供文小星全职规则包；需要全职类算法的老师可以参照本例让 AI 编写自己的规则包。

```json ttmrule
{
  "format": "ttm-salary-rule",
  "language": 1,
  "id": "user.draft",
  "name": "示例：月底薪 + 超额课时",
  "version": "1.0.0",
  "source": "user",
  "description": "每月底薪 3000 元，包含 40 小时正式课；当月正式课不再按课计薪，由底薪和超额课时替代：非鸽子正式课超过 40 小时的部分每小时 80 元。当月非鸽子正式课达到 20 节另加满勤奖 200 元。试听课照常每节 50 元，不被替代。鸽子课不计薪。期间金额结算后锁定。",
  "parameters": [
    { "key": "hourly", "label": "正式课参考时薪", "type": "money", "min": 0, "default": 100 },
    { "key": "trialFee", "label": "试听课单价", "type": "money", "min": 0, "default": 50 },
    { "key": "baseSalary", "label": "月底薪", "type": "money", "min": 0, "default": 3000 },
    { "key": "includedHours", "label": "底薪包含课时", "type": "hours", "min": 0, "default": 40 },
    { "key": "extraRate", "label": "超额每小时", "type": "money", "min": 0, "default": 80 },
    { "key": "attendanceBonus", "label": "满勤奖", "type": "money", "min": 0, "default": 200 },
    { "key": "attendanceLessons", "label": "满勤节数", "type": "number", "min": 0, "default": 20 }
  ],
  "definitions": {
    "itemRegular": { "and": [ { "==": [ { "var": "item.lesson.type" }, "regular" ] }, { "not": { "var": "item.lesson.noShow" } } ] },
    "monthHours": { "sum": [ { "var": "period.lessons" }, { "ref": "itemRegular" }, { "var": "item.lesson.hours" } ] }
  },
  "periodDefinition": { "type": "calendar_month", "timezone": "account_frozen" },
  "session": {
    "regular": { "lineId": "regular", "line": "正式课（参考）", "amount": { "*": [ { "param": "hourly" }, { "var": "lesson.hours" } ] } },
    "trial": { "lineId": "trial", "line": "试听课", "amount": { "param": "trialFee" } }
  },
  "period": {
    "replaces": [ { "when": { "==": [ { "var": "item.lesson.type" }, "regular" ] }, "sessionLineIds": [ "regular" ] } ],
    "lines": [
      { "lineId": "base_salary", "line": "底薪", "mode": "replace", "settlement": "lock_on_settle",
        "amount": { "param": "baseSalary" } },
      { "lineId": "extra_hours", "line": "超额课时", "mode": "replace", "settlement": "lock_on_settle",
        "amount": { "*": [ { "max": [ 0, { "-": [ { "ref": "monthHours" }, { "param": "includedHours" } ] } ] }, { "param": "extraRate" } ] },
        "detail": { "ref": "monthHours" } },
      { "lineId": "attendance_bonus", "line": "满勤奖", "mode": "add", "settlement": "lock_on_settle",
        "when": { ">=": [ { "count": [ { "var": "period.lessons" }, { "ref": "itemRegular" } ] }, { "param": "attendanceLessons" } ] },
        "amount": { "param": "attendanceBonus" } }
    ]
  },
  "fixtures": {
    "n20": { "repeat": 20, "lesson": { "type": "regular", "minutes": 120, "date": "2026-11-10" } },
    "n19": { "repeat": 19, "lesson": { "type": "regular", "minutes": 120, "date": "2026-11-10" } }
  },
  "tests": [
    { "name": "正式课参考金额：2 小时 × 100 = 200",
      "session": { "lesson": { "type": "regular", "minutes": 120 } }, "expect": { "regular": 200 } },
    { "name": "试听课每节 50",
      "session": { "lesson": { "type": "trial", "minutes": 40 } }, "expect": { "trial": 50 } },
    { "name": "20 节共 40 小时：底薪 3000、超额 0、满勤奖 200；20 节正式课被替代，试听课不被替代",
      "month": { "key": "2026-11", "lessons": [ "@fixture:n20", { "id": "t", "type": "trial", "minutes": 40, "date": "2026-11-11" } ] },
      "expect": { "base_salary": 3000, "extra_hours": 0, "attendance_bonus": 200, "$replacedCount": 20, "$total": 3200 } },
    { "name": "只有 5 节 10 小时：底薪照发 3000，没有满勤奖",
      "month": { "key": "2026-11", "lessons": [
        { "id": "a", "type": "regular", "minutes": 120, "date": "2026-11-02" },
        { "id": "b", "type": "regular", "minutes": 120, "date": "2026-11-03" },
        { "id": "c", "type": "regular", "minutes": 120, "date": "2026-11-04" },
        { "id": "d", "type": "regular", "minutes": 120, "date": "2026-11-05" },
        { "id": "e", "type": "regular", "minutes": 120, "date": "2026-11-06" } ] },
      "expect": { "base_salary": 3000, "extra_hours": 0, "attendance_bonus": null } },
    { "name": "21 节 42 小时：超额 2 × 80 = 160；月首月末计入，月外与鸽子课不计入",
      "month": { "key": "2026-11", "lessons": [ "@fixture:n19",
        { "id": "first", "type": "regular", "minutes": 120, "date": "2026-11-01" },
        { "id": "last", "type": "regular", "minutes": 120, "date": "2026-11-30" },
        { "id": "noshow", "type": "regular", "minutes": 120, "date": "2026-11-12", "noShow": true },
        { "id": "before", "type": "regular", "minutes": 120, "date": "2026-10-31" },
        { "id": "after", "type": "regular", "minutes": 120, "date": "2026-12-01" } ] },
      "expect": { "base_salary": 3000, "extra_hours": 160, "attendance_bonus": 200 } }
  ]
}
```

期间试算（软件「试算」中的「按月试算」）的合计 = 期间内各节课的单节金额 − 被替代的单节明细 + 期间明细。

### 7.7 计薪组（跨机构合计）

需要把多个机构条目合在一起计算（例如同一家机构的两个合同）时，老师在软件里建立计薪组。组级规则写 `"scope": "group"`，期间阶段读 `period.groupLessons` 和 `group.id`，不能读 `period.lessons`。每个「计薪组 + 期间 + lineId」只有一个归属，组内机构不能再输出语义相同的组级奖励。

---

## 八、测试样例

每个规则包都**必须**写测试样例，软件加载前逐条运行，任何一条不符、或覆盖不足，都拒绝加载。

### 8.1 测试样例的结构

| 字段 | 说明 |
|---|---|
| `name` | 测试名称。建议写清计算过程，例如「高一 90 分钟：90 × 1.5 = 135」 |
| `description` | 可选 |
| `params` | 可选：本条测试使用的参数（没写的参数取 `default`） |
| `session` / `sessions` / `period` / `month` / `obligations` | **恰好一个**：计算阶段与输入 |
| `expect` | 预期结果（与 `expectError` 二选一） |
| `expectError` | 预期报出的错误码 |

`expect` 的写法：

- 单节课、期间：键是明细的 `lineId` 或显示名 `line`，值是金额（数字，按取整到分后的金额比较）；值为 `null` 表示**这条明细不应出现**（例如 `when` 不成立）；`$total` 是合计；`$replacedCount`（期间）是被替代的课次数。
- `sessions`：`{"<课次 id>": {lineId 或 line: 金额}}`。
- `obligations`：`{"<模板id>:<来源事件id>": {"status": ..., "remaining": ..., "redeemedCount": ..., "triggerCount": ...}}`，只比较写出的字段；`$redemptions` 是本次兑现次数。

### 8.2 各阶段的输入

**`session`（单节课）**：

| 键 | 内容 |
|---|---|
| `lesson` | `type`（必填）、`minutes`（或可整除成分钟的 `hours`）、`noShow`、`date`、`startTime`、`timezone`、`utc`、`rewardHours`、`id`、`institutionId`、`gradeKey`、`fields` |
| `student` | `id`、`customHourlyRate`、`priorRegularHours`、`priorRegularHoursHere`、`priorRegularHoursGroup`、`fields` |
| `grade` | `{"key", "label"}`（也可以在 `lesson.gradeKey` 写年级代号） |
| `trial` | `{"kind": "new_sign" 或 "expand", "converted": 布尔}` |
| `institution` | `{"id", "fields"}` |

**`sessions`（一批课次，按全序计价键累计学生课时）**：`{"lessons": [...], "students": {"<学生 id>": {"customHourlyRate", "gradeKey", "fields", "base": {"all", "institutions", "groups"}}}, "grades": {"代号": "名称"}, "institution": {...}}`。每节课必须有 `id`、`studentId`，以及 `utc`（或 `pricingKey: {"utc", "clock", "id"}`）；`base` 是这批课之前的起始累计课时；`"price": false` 的课只参与累计、不计价。

**`period`（期间）**：`{"period": {"key": "期间键"} 或 {"date": "期间内任一日"}, "lessons": [...], "events": [...], "students": {...}, "grades": {...}, "institution": {...}, "fields": {期间字段}, "timezone"?: ...}`。课次必须有 `id`、`type`、`date`，可以有 `minutes`、`noShow`、`gradeKey`、`student`（内嵌学生资料）或 `studentId`（配合 `students`）、`trial`、`fields`、`lines`（服务器已确认的单节明细 `{"lineId": 金额}`）。测试中不写 `timezone` 时按 `Asia/Shanghai`。

**`month`**：`period` 的月度写法：`{"key": "2026-11" 或 "date": ..., "lessons": [...], ...}`，其余键同 `period`。

**`obligations`（延迟权益）**：`{"events": [事件...], "obligations": [已有权益快照...], "asOf": "日期"?}`。事件：`id`、`type`（4.5）、`utc`（或 `pricingKey`）、`date`、`studentId`（`source_deleted`、`rule_upgrade` 可省略，其余必填），以及按需的 `lesson`（完成的课）、`grade`、`trial`、`student`、`institutionId`、`revisionId`、`sourceEventId`（`source_deleted` 必填，写被删除的来源事件 id）。同一批事件的计价键不能完全相同。`asOf` 用来在没有事件时推进到期（到期日当天起作废）。`unit` 为 `money` 的权益兑现时直接得到一条金额明细，不经过 `redeemAs` 分支计价，测试里用 `$redemptions` 和权益状态检查（每个已声明的单节课分支仍然各要一条测试）。

```json fragment=test
{ "name": "新签转化后下一节正式课兑现",
  "obligations": { "events": [
    { "id": "conv", "type": "trial_converted", "utc": "2026-11-01T02:00:00Z", "date": "2026-11-01", "studentId": "s1",
      "grade": { "key": "senior_1" }, "trial": { "kind": "new_sign", "converted": true } },
    { "id": "l1", "type": "lesson_completed", "utc": "2026-11-02T02:00:00Z", "date": "2026-11-02", "studentId": "s1",
      "lesson": { "id": "l1", "type": "regular", "minutes": 120 } } ] },
  "expect": { "conversion_reward:conv": { "status": "fulfilled", "remaining": 0 }, "$redemptions": 1 } }
```

### 8.3 示例：延迟权益（立即发放的签约奖 + 分期兑现的奖励课时）

```json ttmrule
{
  "format": "ttm-salary-rule",
  "language": 1,
  "id": "user.draft",
  "name": "示例：签约奖与分期奖励课时",
  "version": "1.0.0",
  "source": "user",
  "description": "正式课每小时 100 元，奖励课按同样时薪计。新签试听转化时立即发 50 元签约奖；另奖励 2 小时课时，从转化后的第 1 节正式课（非鸽子课）开始分 2 次兑现，每次 1 小时，每节课最多兑现一笔，按转化时的规则与学生资料计价；转化 30 天后未兑现的部分作废。扩科转化不发。试听被删除时两项都取消；学生换机构、规则升级时保留；已结算的兑现保留。",
  "parameters": [
    { "key": "hourly", "label": "时薪", "type": "money", "min": 0, "default": 100 },
    { "key": "signBonus", "label": "签约奖", "type": "money", "min": 0, "default": 50 },
    { "key": "rewardHours", "label": "奖励课时", "type": "hours", "min": 0, "default": 2 }
  ],
  "definitions": {
    "isNewSign": { "==": [ { "var": "trial.kind" }, "new_sign" ] }
  },
  "session": {
    "regular": { "lineId": "regular", "line": "正式课", "amount": { "*": [ { "param": "hourly" }, { "var": "lesson.hours" } ] } },
    "conversionReward": { "lineId": "reward_lesson", "line": "奖励课", "amount": { "*": [ { "param": "hourly" }, { "var": "lesson.rewardHours" } ] } }
  },
  "obligations": [
    { "id": "sign_bonus", "on": "trial_converted", "when": { "ref": "isNewSign" },
      "value": { "param": "signBonus" }, "unit": "money", "trigger": "immediate",
      "redeemAs": "regular", "pricingVersion": "origin", "expiry": "never",
      "onSourceDeleted": "cancel", "onStudentMoved": "keep", "onRuleUpgrade": "keep", "onExpired": "forfeit", "onSettled": "keep" },
    { "id": "reward_hours", "on": "trial_converted", "when": { "ref": "isNewSign" },
      "value": { "param": "rewardHours" }, "unit": "hours",
      "trigger": { "event": "lesson_completed", "nth": 1,
                   "when": { "and": [ { "==": [ { "var": "lesson.type" }, "regular" ] }, { "not": { "var": "lesson.noShow" } } ] } },
      "installments": 2, "maxPerEvent": 1, "redeemAs": "conversionReward", "pricingVersion": "origin",
      "expiry": { "afterDays": 30 },
      "onSourceDeleted": "cancel", "onStudentMoved": "keep", "onRuleUpgrade": "keep", "onExpired": "forfeit", "onSettled": "keep" }
  ],
  "tests": [
    { "name": "正式课 1.5 小时 = 150",
      "session": { "lesson": { "type": "regular", "minutes": 90 } }, "expect": { "regular": 150 } },
    { "name": "奖励课 1 小时 = 100",
      "session": { "lesson": { "type": "conversion_reward", "rewardHours": 1 } }, "expect": { "reward_lesson": 100 } },
    { "name": "新签转化：签约奖立即兑现；第 1 节正式课兑现奖励课时 1 小时，剩余 1 小时",
      "obligations": { "events": [
        { "id": "conv", "type": "trial_converted", "utc": "2026-11-01T02:00:00Z", "date": "2026-11-01", "studentId": "s1",
          "trial": { "kind": "new_sign", "converted": true } },
        { "id": "l1", "type": "lesson_completed", "utc": "2026-11-02T02:00:00Z", "date": "2026-11-02", "studentId": "s1",
          "lesson": { "id": "l1", "type": "regular", "minutes": 60 } } ] },
      "expect": { "sign_bonus:conv": { "status": "fulfilled", "remaining": 0 },
                  "reward_hours:conv": { "status": "active", "remaining": 1, "redeemedCount": 1 }, "$redemptions": 2 } },
    { "name": "第 2 节正式课兑现最后 1 小时；鸽子课不触发",
      "obligations": { "events": [
        { "id": "conv", "type": "trial_converted", "utc": "2026-11-01T02:00:00Z", "date": "2026-11-01", "studentId": "s1",
          "trial": { "kind": "new_sign", "converted": true } },
        { "id": "l1", "type": "lesson_completed", "utc": "2026-11-02T02:00:00Z", "date": "2026-11-02", "studentId": "s1",
          "lesson": { "id": "l1", "type": "regular", "minutes": 60 } },
        { "id": "l2", "type": "lesson_completed", "utc": "2026-11-03T02:00:00Z", "date": "2026-11-03", "studentId": "s1",
          "lesson": { "id": "l2", "type": "regular", "minutes": 60, "noShow": true } },
        { "id": "l3", "type": "lesson_completed", "utc": "2026-11-04T02:00:00Z", "date": "2026-11-04", "studentId": "s1",
          "lesson": { "id": "l3", "type": "regular", "minutes": 60 } } ] },
      "expect": { "reward_hours:conv": { "status": "fulfilled", "remaining": 0, "redeemedCount": 2 }, "$redemptions": 3 } },
    { "name": "30 天后仍有剩余：作废",
      "obligations": { "events": [
        { "id": "conv", "type": "trial_converted", "utc": "2026-11-01T02:00:00Z", "date": "2026-11-01", "studentId": "s1",
          "trial": { "kind": "new_sign", "converted": true } },
        { "id": "l1", "type": "lesson_completed", "utc": "2026-11-02T02:00:00Z", "date": "2026-11-02", "studentId": "s1",
          "lesson": { "id": "l1", "type": "regular", "minutes": 60 } } ], "asOf": "2026-12-01" },
      "expect": { "reward_hours:conv": { "status": "expired", "remaining": 1 } } },
    { "name": "扩科转化：两项都不创建",
      "obligations": { "events": [
        { "id": "conv", "type": "trial_converted", "utc": "2026-11-01T02:00:00Z", "date": "2026-11-01", "studentId": "s1",
          "trial": { "kind": "expand", "converted": true } } ] },
      "expect": { "$redemptions": 0 } }
  ]
}
```

### 8.4 测试夹具 `@fixture`

需要大量课次（例如「当月 60 小时」）时，不必逐节写，在顶层 `fixtures` 中定义夹具，在课次列表中引用：

- 定义：`"fixtures": {"<名称>": {"repeat": N, "lesson": {课次字段}}}`，也可以是多个模板组成的数组（依次展开）。
- 引用：`"lessons": "@fixture:<名称>"`，或在课次数组中写一项 `"@fixture:<名称>"`，与普通课次混写。
- 展开后的课次 `id` 为 `<名称>#0001`、`<名称>#0002`……；没写 `studentId` 时为 `<名称>-student`；没写 `pricingKey` 时按本地日期零点 UTC 和递增的逻辑时钟生成，保证先后顺序确定。
- 单次展开最多 10000 节课。

```json fragment=fixtureTemplate
{ "repeat": 30, "lesson": { "type": "regular", "minutes": 120, "date": "2026-11-02", "gradeKey": "junior_high" } }
```

### 8.5 覆盖要求（不满足即拒绝加载，错误码 `E_COVERAGE`）

测试必须覆盖：

1. 每个声明的单节课分支至少一条测试。
2. 每个 `if` 的每个分支（含「否则」）；每个 `case` 的每个匹配值和默认分支。
3. 每个 `is_empty` 的「为空」与「不为空」。
4. 明细 `when`、替代声明 `when`、权益创建 `when` 的「成立」与「不成立」。
5. 每个档位边界的**低于、恰好等于、高于**（`tiered`、`tier_pick`、`segmented` 按区间起点、`allocate` 按各组总数量）。边界取规则包自己的档位（字面量或参数默认值的每个 `from` 和 `to`）；边界不大于 0、或连续区间语义的第一档下界不要求「低于」。
6. 有期间阶段时：至少一条期间测试；有课次恰好落在期间第一天或最后一天（应计入）；有课次落在期间之外（应排除）。
7. 每个延迟权益模板：创建、兑现；分多期时有部分兑现；声明了期限时有到期作废。
8. 单节课读取 `student.priorRegularHours*` 时：一条 `sessions` 测试，其中同一学生有两节课的 UTC 开始时间完全相同。
9. 没有被引用的 `definitions` 也要求覆盖；用不上的定义请删除。

覆盖不足时，错误信息会列出缺少的情况，例如「测试覆盖不足：累进档位（tiered），缺少以下情况的测试样例：数值恰好等于边界 60」。

### 8.6 平台语义测试参数 `semanticParams`

官方规则包和投稿（申请转为官方）规则包还要通过平台独立维护的语义测试集（检查鸽子课不比正常上课多、课时越长钱不越少、同一时刻的课结果一致、期间首尾相接、替代后不重复发放等），所以必须在顶层写 `semanticParams`：一套有代表性的参数（写法与测试的 `params` 相同，年级表至少一个年级并填满每一列）。它不参与计薪。**老师自制的规则包可以不写**；写了也会按参数声明校验。

---

## 九、完整范例

下面三份是服务器官方目录中的官方规则包全文（自动生成，与官方目录一致），每份都附中文规则描述。它们以官方身份发布，**不能原样粘贴导入**；参考它们编写自制规则包时，必须把 `id` 改为 `user.draft`、`source` 改为 `user`。官方规则包的数字、开关、档位都是参数，老师可以直接在机构设置里修改；需要改计算逻辑时，在机构规则设置中「复制为自制规则包」。

官方不提供文小星（全职）规则包；全职类「底薪 + 超额 + 替代按课计薪」的写法见 7.6 的自制规则包示例。

### 9.1 文小星（兼职）

<!-- generated:example-wenxiaoxing-parttime -->
- 规则包：`official.wenxiaoxing-parttime`，版本 1.0.0，测试样例 21 条。
- 中文规则描述（规则包 `description` 原文）：文小星兼职计薪。文小星没有议价（自定义时薪）学生，本包不使用学生自定义时薪：有议价学生时请把他们归到支持自定义时薪的机构规则（例如「年级时薪」）。正式课按年级时薪乘以课时；试听课按年级试听价（填 0 即 0 元），与时长无关；新签（含未标记类型）转化后按年级奖励课时在下一节正式课兑现，按转化时的规则与学生资料计价，奖励课时先取整到整分钟；扩科不发奖励。鸽子课按课型分别设比例（正式课默认 50%，试听课、转化奖励课默认 0% 不计薪），比例乘该课正常上课的金额（先取整到分）。超课时奖励（默认开启）：每个自然月统计本机构非鸽子正式课课时（不含试听和转化奖励课），月配额大于 0 且课时严格超过月配额时，按「仅超出部分」（默认）或「全部课时」乘以每小时加价（默认 50 小时、每小时 +10 元）；实时计算，不能结算（如需结算后锁定，请复制为自制规则包后修改）。所有数值和开关都可以由老师在参数中修改。

```json ttmrule-official
{
  "format": "ttm-salary-rule",
  "language": 1,
  "id": "official.wenxiaoxing-parttime",
  "name": "文小星（兼职）",
  "version": "1.0.0",
  "source": "official",
  "description": "文小星兼职计薪。文小星没有议价（自定义时薪）学生，本包不使用学生自定义时薪：有议价学生时请把他们归到支持自定义时薪的机构规则（例如「年级时薪」）。正式课按年级时薪乘以课时；试听课按年级试听价（填 0 即 0 元），与时长无关；新签（含未标记类型）转化后按年级奖励课时在下一节正式课兑现，按转化时的规则与学生资料计价，奖励课时先取整到整分钟；扩科不发奖励。鸽子课按课型分别设比例（正式课默认 50%，试听课、转化奖励课默认 0% 不计薪），比例乘该课正常上课的金额（先取整到分）。超课时奖励（默认开启）：每个自然月统计本机构非鸽子正式课课时（不含试听和转化奖励课），月配额大于 0 且课时严格超过月配额时，按「仅超出部分」（默认）或「全部课时」乘以每小时加价（默认 50 小时、每小时 +10 元）；实时计算，不能结算（如需结算后锁定，请复制为自制规则包后修改）。所有数值和开关都可以由老师在参数中修改。",
  "parameters": [
    { "key": "grades", "label": "年级价格表", "type": "grade_columns",
      "columns": [
        { "key": "hourly", "label": "正式课时薪", "type": "money", "min": 0 },
        { "key": "trial", "label": "试听课单价", "type": "money", "min": 0 },
        { "key": "rewardHours", "label": "新签转化奖励课时", "type": "hours", "min": 0 }
      ],
      "default": {
        "junior_high": { "hourly": 80, "trial": 26.67, "rewardHours": 0 },
        "senior_1": { "hourly": 90, "trial": 30, "rewardHours": 0 },
        "senior_2": { "hourly": 95, "trial": 31.67, "rewardHours": 0 },
        "senior_3": { "hourly": 100, "trial": 33.33, "rewardHours": 0 }
      } },
    { "key": "noShowRate", "label": "正式课鸽子课计薪比例", "type": "percent", "default": 50 },
    { "key": "trialNoShowRate", "label": "试听课鸽子课计薪比例", "type": "percent", "default": 0 },
    { "key": "rewardNoShowRate", "label": "转化奖励课鸽子课计薪比例", "type": "percent", "default": 0 },
    { "key": "overtimeEnabled", "label": "启用超课时奖励", "type": "bool", "default": true },
    { "key": "monthlyQuota", "label": "超课时月配额（小时）", "type": "hours", "min": 0, "default": 50 },
    { "key": "overtimePerHour", "label": "超课时每小时加价", "type": "money", "min": 0, "default": 10 },
    { "key": "overtimeScope", "label": "超课时计算方式", "type": "enum", "options": [ "excess_only", "all_hours" ], "default": "excess_only" }
  ],
  "definitions": {
    "hourly": { "lookup": [ "grades", { "var": "grade.key" }, "hourly" ] },
    "rewardMinutes": { "*": [ { "round_money": { "/": [ { "*": [ { "var": "lesson.rewardHours" }, 60 ] }, 100 ] } }, 100 ] },
    "overtimeHours": { "sum": [ { "var": "period.lessons" },
      { "and": [ { "==": [ { "var": "item.lesson.type" }, "regular" ] },
                 { "not": { "var": "item.lesson.noShow" } } ] },
      { "var": "item.lesson.hours" } ] }
  },
  "periodDefinition": { "type": "calendar_month", "timezone": "account_frozen" },
  "session": {
    "regular": { "lineId": "regular", "line": "正式课", "amount": { "*": [ { "ref": "hourly" }, { "var": "lesson.hours" } ] } },
    "trial": { "lineId": "trial", "line": "试听课", "amount": { "lookup": [ "grades", { "var": "grade.key" }, "trial" ] } },
    "conversionReward": { "lineId": "conversion_reward", "line": "转化奖励课",
      "amount": { "/": [ { "*": [ { "ref": "hourly" }, { "ref": "rewardMinutes" } ] }, 60 ] } },
    "noShow": { "lineId": "no_show", "line": "鸽子课",
      "amount": { "case": [ { "var": "lesson.type" },
                            "regular", { "*": [ { "var": "normalAmount" }, { "/": [ { "param": "noShowRate" }, 100 ] } ] },
                            "trial", { "*": [ { "var": "normalAmount" }, { "/": [ { "param": "trialNoShowRate" }, 100 ] } ] },
                            { "*": [ { "var": "normalAmount" }, { "/": [ { "param": "rewardNoShowRate" }, 100 ] } ] } ] } }
  },
  "conversionReward": {
    "timing": "next_regular",
    "pricingVersion": "origin",
    "settlement": "per_lesson",
    "hours": { "if": [ { "or": [ { "is_empty": { "var": "trial.kind" } }, { "==": [ { "var": "trial.kind" }, "new_sign" ] } ] },
                       { "lookup": [ "grades", { "var": "grade.key" }, "rewardHours" ] }, 0 ] }
  },
  "monthly": [
    { "lineId": "overtime_bonus", "line": "超课时奖励", "mode": "add", "settlement": "realtime",
      "when": { "and": [ { "param": "overtimeEnabled" },
                         { ">": [ { "param": "monthlyQuota" }, 0 ] },
                         { ">": [ { "ref": "overtimeHours" }, { "param": "monthlyQuota" } ] } ] },
      "amount": { "*": [ { "case": [ { "param": "overtimeScope" },
                                     "all_hours", { "ref": "overtimeHours" },
                                     "excess_only", { "-": [ { "ref": "overtimeHours" }, { "param": "monthlyQuota" } ] } ] },
                         { "param": "overtimePerHour" } ] },
      "detail": { "ref": "overtimeHours" } }
  ],
  "explain": [
    { "text": "正式课按年级时薪乘以课时（本规则不使用学生自定义时薪）。" },
    { "forEach": "grades", "text": "{label}：正式课 {hourly} 元/小时，试听课 {trial} 元/节，新签转化奖励 {rewardHours} 小时。", "empty": "年级价格表还没有填写任何年级。" },
    { "text": "试听课按年级试听价，与时长无关；试听价为 0 时不计薪。" },
    { "text": "新签（含未标记类型）试听转化后，在该生下一节正式课时兑现一节转化奖励课：奖励课时按年级表，先四舍五入到整分钟再乘以年级时薪，按转化时的价格与学生资料计算；扩科转化不发奖励。" },
    { "when": { "and": [ { "param": "overtimeEnabled" }, { ">": [ { "param": "monthlyQuota" }, 0 ] }, { "==": [ { "param": "overtimeScope" }, "excess_only" ] } ] },
      "text": "超课时奖励：当月正式课（不含鸽子课、试听课和转化奖励课）超过 {monthlyQuota} 小时的部分每小时加 {overtimePerHour} 元；恰好 {monthlyQuota} 小时不发。实时计算，不能结算。" },
    { "when": { "and": [ { "param": "overtimeEnabled" }, { ">": [ { "param": "monthlyQuota" }, 0 ] }, { "==": [ { "param": "overtimeScope" }, "all_hours" ] } ] },
      "text": "超课时奖励：当月正式课（不含鸽子课、试听课和转化奖励课）超过 {monthlyQuota} 小时时，全部这些课时每小时加 {overtimePerHour} 元；恰好 {monthlyQuota} 小时不发。实时计算，不能结算。" },
    { "when": { "or": [ { "not": { "param": "overtimeEnabled" } }, { "==": [ { "param": "monthlyQuota" }, 0 ] } ] }, "text": "不计超课时奖励。" },
    { "when": { "==": [ { "param": "noShowRate" }, 0 ] }, "text": "正式课鸽子课不计薪。" },
    { "when": { "!=": [ { "param": "noShowRate" }, 0 ] }, "text": "正式课鸽子课按正常上课金额（先取整到分）的 {noShowRate}% 计薪。" },
    { "when": { "==": [ { "param": "trialNoShowRate" }, 0 ] }, "text": "试听课鸽子课不计薪。" },
    { "when": { "!=": [ { "param": "trialNoShowRate" }, 0 ] }, "text": "试听课鸽子课按试听金额的 {trialNoShowRate}% 计薪。" },
    { "when": { "==": [ { "param": "rewardNoShowRate" }, 0 ] }, "text": "转化奖励课的鸽子课不计薪。" },
    { "when": { "!=": [ { "param": "rewardNoShowRate" }, 0 ] }, "text": "转化奖励课的鸽子课按奖励课金额的 {rewardNoShowRate}% 计薪。" },
    { "text": "每条明细四舍五入到分。" }
  ],
  "fixtures": {
    "h50": { "repeat": 25, "lesson": { "type": "regular", "minutes": 120, "date": "2026-10-15", "gradeKey": "junior_high" } },
    "h60": { "repeat": 30, "lesson": { "type": "regular", "minutes": 120, "date": "2026-10-15", "gradeKey": "junior_high" } }
  },
  "semanticParams": {
    "grades": {
      "junior_high": { "hourly": 75, "trial": 26.67, "rewardHours": 1.67 },
      "senior_1": { "hourly": 90, "trial": 30, "rewardHours": 1.67 },
      "senior_2": { "hourly": 95, "trial": 0, "rewardHours": 0 },
      "senior_3": { "hourly": 100, "trial": 33.33, "rewardHours": 1.5 }
    },
    "noShowRate": 50, "trialNoShowRate": 50, "rewardNoShowRate": 50,
    "overtimeEnabled": true, "monthlyQuota": 50, "overtimePerHour": 10, "overtimeScope": "excess_only"
  },
  "tests": [
    { "name": "正式课按年级时薪：高一 90 × 1.5 小时 = 135",
      "session": { "lesson": { "type": "regular", "minutes": 90 }, "grade": { "key": "senior_1" } }, "expect": { "正式课": 135 } },
    { "name": "正式课 50 分钟：95 × 50/60 = 79.17",
      "session": { "lesson": { "type": "regular", "minutes": 50 }, "grade": { "key": "senior_2" } }, "expect": { "regular": 79.17 } },
    { "name": "试听课按年级试听价：初中 26.67",
      "session": { "lesson": { "type": "trial", "minutes": 40 }, "grade": { "key": "junior_high" } }, "expect": { "试听课": 26.67 } },
    { "name": "年级试听价为 0 也有效：0 元",
      "params": { "grades": { "senior_1": { "hourly": 90, "trial": 0, "rewardHours": 0 } } },
      "session": { "lesson": { "type": "trial", "minutes": 40 }, "grade": { "key": "senior_1" } }, "expect": { "trial": 0 } },
    { "name": "转化奖励课：1.67 小时先取整为 100 分钟，75 × 100/60 = 125",
      "params": { "grades": { "junior_high": { "hourly": 75, "trial": 26.67, "rewardHours": 1.67 } } },
      "session": { "lesson": { "type": "conversion_reward", "rewardHours": 1.67 }, "grade": { "key": "junior_high" } }, "expect": { "转化奖励课": 125 } },
    { "name": "正式课鸽子课：先全价取整 79.17，再按 50% 取整 39.59",
      "session": { "lesson": { "type": "regular", "minutes": 50, "noShow": true }, "grade": { "key": "senior_2" } }, "expect": { "鸽子课": 39.59, "正式课": null } },
    { "name": "正式课鸽子课比例可调：改为 100% 时按全价 79.17",
      "params": { "noShowRate": 100 },
      "session": { "lesson": { "type": "regular", "minutes": 50, "noShow": true }, "grade": { "key": "senior_2" } }, "expect": { "鸽子课": 79.17 } },
    { "name": "试听课鸽子课默认不计薪",
      "session": { "lesson": { "type": "trial", "minutes": 40, "noShow": true }, "grade": { "key": "junior_high" } }, "expect": { "no_show": 0 } },
    { "name": "试听课鸽子课比例改为 50%：26.67 × 50% = 13.335 取整 13.34",
      "params": { "trialNoShowRate": 50 },
      "session": { "lesson": { "type": "trial", "minutes": 40, "noShow": true }, "grade": { "key": "junior_high" } }, "expect": { "no_show": 13.34 } },
    { "name": "转化奖励课鸽子课默认不计薪",
      "session": { "lesson": { "type": "conversion_reward", "rewardHours": 1, "noShow": true }, "grade": { "key": "junior_high" } }, "expect": { "no_show": 0 } },
    { "name": "当月 4210 分钟（70.17 小时）：(4210/60 − 50) × 10 = 201.67",
      "month": { "key": "2026-10", "lessons": [ { "id": "a", "type": "regular", "minutes": 4210, "date": "2026-10-15" } ] },
      "expect": { "超课时奖励": 201.67 } },
    { "name": "恰好 50 小时：不严格超过配额，不出现明细",
      "month": { "key": "2026-10", "lessons": "@fixture:h50" }, "expect": { "overtime_bonus": null, "$total": 0 } },
    { "name": "50 小时零 1 分钟：1/60 × 10 = 0.17",
      "month": { "key": "2026-10", "lessons": [ { "id": "a", "type": "regular", "minutes": 3001, "date": "2026-10-15" } ] },
      "expect": { "overtime_bonus": 0.17 } },
    { "name": "按全部课时计：60 小时 × 10 = 600",
      "params": { "overtimeScope": "all_hours" },
      "month": { "key": "2026-10", "lessons": "@fixture:h60" }, "expect": { "overtime_bonus": 600 } },
    { "name": "按全部课时计但恰好等于配额：不出现明细",
      "params": { "overtimeScope": "all_hours" },
      "month": { "key": "2026-10", "lessons": "@fixture:h50" }, "expect": { "overtime_bonus": null } },
    { "name": "关闭超课时奖励：超过配额也不出现明细",
      "params": { "overtimeEnabled": false },
      "month": { "key": "2026-10", "lessons": "@fixture:h60" }, "expect": { "overtime_bonus": null, "$total": 0 } },
    { "name": "月配额为 0：不计超课时奖励",
      "params": { "monthlyQuota": 0 },
      "month": { "key": "2026-10", "lessons": "@fixture:h60" }, "expect": { "overtime_bonus": null } },
    { "name": "口径与边界：月首月末计入；月外、试听、转化奖励课、鸽子课不计入",
      "month": { "key": "2026-10", "lessons": [
        { "id": "first", "type": "regular", "minutes": 1800, "date": "2026-10-01" },
        { "id": "last", "type": "regular", "minutes": 1800, "date": "2026-10-31" },
        { "id": "before", "type": "regular", "minutes": 600, "date": "2026-09-30" },
        { "id": "after", "type": "regular", "minutes": 600, "date": "2026-11-01" },
        { "id": "trial", "type": "trial", "minutes": 600, "date": "2026-10-04" },
        { "id": "reward", "type": "conversion_reward", "minutes": 100, "rewardHours": 1.67, "date": "2026-10-05" },
        { "id": "noshow", "type": "regular", "minutes": 600, "date": "2026-10-06", "noShow": true } ] },
      "expect": { "overtime_bonus": 100 } },
    { "name": "新签转化：创建权益并在下一节正式课兑现",
      "params": { "grades": { "senior_1": { "hourly": 90, "trial": 30, "rewardHours": 1.67 } } },
      "obligations": { "events": [
        { "id": "conv", "type": "trial_converted", "utc": "2026-11-01T02:00:00Z", "date": "2026-11-01", "studentId": "s1",
          "grade": { "key": "senior_1" }, "trial": { "converted": true } },
        { "id": "l1", "type": "lesson_completed", "utc": "2026-11-02T02:00:00Z", "date": "2026-11-02", "studentId": "s1",
          "lesson": { "id": "l1", "type": "regular", "minutes": 120 } } ] },
      "expect": { "conversion_reward:conv": { "status": "fulfilled", "remaining": 0 }, "$redemptions": 1 } },
    { "name": "新签转化：类型为 new_sign 时同样创建权益",
      "params": { "grades": { "senior_1": { "hourly": 90, "trial": 30, "rewardHours": 1.67 } } },
      "obligations": { "events": [
        { "id": "conv", "type": "trial_converted", "utc": "2026-11-01T02:00:00Z", "date": "2026-11-01", "studentId": "s1",
          "grade": { "key": "senior_1" }, "trial": { "kind": "new_sign", "converted": true } } ] },
      "expect": { "conversion_reward:conv": { "status": "active", "remaining": 1.67 } } },
    { "name": "扩科转化不发奖励",
      "params": { "grades": { "senior_1": { "hourly": 90, "trial": 30, "rewardHours": 1.67 } } },
      "obligations": { "events": [
        { "id": "conv", "type": "trial_converted", "utc": "2026-11-01T02:00:00Z", "date": "2026-11-01", "studentId": "s1",
          "grade": { "key": "senior_1" }, "trial": { "kind": "expand", "converted": true } } ] },
      "expect": { "$redemptions": 0 } }
  ]
}
```
<!-- /generated:example-wenxiaoxing-parttime -->

### 9.2 睿学

<!-- generated:example-ruixue -->
- 规则包：`official.ruixue`，版本 1.0.0，测试样例 25 条。
- 中文规则描述（规则包 `description` 原文）：睿学：学生累计课时加价。睿学没有议价（自定义时薪）学生，本包不使用学生自定义时薪：有议价学生时请把他们归到支持自定义时薪的机构规则。正式课的基础时薪为年级时薪；按该生此前累计的正式课课时（不分机构，不含试听、转化奖励课和鸽子课；同一时刻的课按稳定顺序依次计入）分段加价：累计满某个门槛（含门槛本身）后的课时每小时加上该档加价，多档叠加（默认满 20 小时 +15、满 40 小时再 +5）；一节课跨过门槛时在门槛处拆段，各段按段起点的单价计。试听课：启用一口价时（默认启用）按新签/扩科 × 是否转化取一口价（默认 80/30/50/30 元，未标记类型按新签），与时长无关；未启用时按年级试听价。新签（含未标记类型）转化后按年级奖励课时在下一节正式课兑现，按转化时的规则与学生资料计价，奖励课时先取整到整分钟，不加累计加价；扩科不发奖励。鸽子课按课型分别设比例（正式课默认 50%，按含累计加价的正常金额先取整再按比例取整；试听课、转化奖励课默认 0% 不计薪）。所有数值、档位和开关都可以由老师在参数中修改。

```json ttmrule-official
{
  "format": "ttm-salary-rule",
  "language": 1,
  "id": "official.ruixue",
  "name": "睿学",
  "version": "1.0.0",
  "source": "official",
  "description": "睿学：学生累计课时加价。睿学没有议价（自定义时薪）学生，本包不使用学生自定义时薪：有议价学生时请把他们归到支持自定义时薪的机构规则。正式课的基础时薪为年级时薪；按该生此前累计的正式课课时（不分机构，不含试听、转化奖励课和鸽子课；同一时刻的课按稳定顺序依次计入）分段加价：累计满某个门槛（含门槛本身）后的课时每小时加上该档加价，多档叠加（默认满 20 小时 +15、满 40 小时再 +5）；一节课跨过门槛时在门槛处拆段，各段按段起点的单价计。试听课：启用一口价时（默认启用）按新签/扩科 × 是否转化取一口价（默认 80/30/50/30 元，未标记类型按新签），与时长无关；未启用时按年级试听价。新签（含未标记类型）转化后按年级奖励课时在下一节正式课兑现，按转化时的规则与学生资料计价，奖励课时先取整到整分钟，不加累计加价；扩科不发奖励。鸽子课按课型分别设比例（正式课默认 50%，按含累计加价的正常金额先取整再按比例取整；试听课、转化奖励课默认 0% 不计薪）。所有数值、档位和开关都可以由老师在参数中修改。",
  "parameters": [
    { "key": "grades", "label": "年级价格表", "type": "grade_columns",
      "columns": [
        { "key": "hourly", "label": "正式课时薪", "type": "money", "min": 0 },
        { "key": "trial", "label": "试听课单价（未启用一口价时）", "type": "money", "min": 0 },
        { "key": "rewardHours", "label": "新签转化奖励课时", "type": "hours", "min": 0 }
      ],
      "default": {
        "custom_1": { "hourly": 80, "trial": 0, "rewardHours": 0 },
        "custom_2": { "hourly": 85, "trial": 0, "rewardHours": 0 },
        "custom_3": { "hourly": 90, "trial": 0, "rewardHours": 0 },
        "custom_4": { "hourly": 95, "trial": 0, "rewardHours": 0 },
        "custom_5": { "hourly": 100, "trial": 0, "rewardHours": 0 }
      } },
    { "key": "bonusTiers", "label": "累计课时加价档位", "type": "tiers",
      "fields": [ { "key": "add", "label": "每小时加价", "type": "money", "min": 0 } ],
      "default": [ { "from": 20, "add": 15 }, { "from": 40, "add": 5 } ] },
    { "key": "trialFlatEnabled", "label": "试听课按一口价", "type": "bool", "default": true },
    { "key": "flatNewSignConverted", "label": "新签已转化试听价", "type": "money", "min": 0, "default": 80 },
    { "key": "flatNewSignUnconverted", "label": "新签未转化试听价", "type": "money", "min": 0, "default": 30 },
    { "key": "flatExpandConverted", "label": "扩科已转化试听价", "type": "money", "min": 0, "default": 50 },
    { "key": "flatExpandUnconverted", "label": "扩科未转化试听价", "type": "money", "min": 0, "default": 30 },
    { "key": "noShowRate", "label": "正式课鸽子课计薪比例", "type": "percent", "default": 50 },
    { "key": "trialNoShowRate", "label": "试听课鸽子课计薪比例", "type": "percent", "default": 0 },
    { "key": "rewardNoShowRate", "label": "转化奖励课鸽子课计薪比例", "type": "percent", "default": 0 }
  ],
  "definitions": {
    "hourly": { "lookup": [ "grades", { "var": "grade.key" }, "hourly" ] },
    "rewardMinutes": { "*": [ { "round_money": { "/": [ { "*": [ { "var": "lesson.rewardHours" }, 60 ] }, 100 ] } }, 100 ] },
    "isExpand": { "and": [ { "not": { "is_empty": { "var": "trial.kind" } } },
                           { "==": [ { "var": "trial.kind" }, "expand" ] } ] },
    "converted": { "if": [ { "is_empty": { "var": "trial.converted" } }, false, { "var": "trial.converted" } ] },
    "flatPrice": { "if": [ { "ref": "isExpand" },
                           { "if": [ { "ref": "converted" }, { "param": "flatExpandConverted" }, { "param": "flatExpandUnconverted" } ] },
                           { "if": [ { "ref": "converted" }, { "param": "flatNewSignConverted" }, { "param": "flatNewSignUnconverted" } ] } ] }
  },
  "session": {
    "regular": { "lineId": "regular", "line": "正式课",
      "amount": { "segmented": [ { "var": "student.priorRegularHours" }, { "var": "lesson.hours" },
                                 { "ref": "hourly" }, { "param": "bonusTiers" } ] } },
    "trial": { "lineId": "trial", "line": "试听课",
      "amount": { "if": [ { "param": "trialFlatEnabled" }, { "ref": "flatPrice" },
                          { "lookup": [ "grades", { "var": "grade.key" }, "trial" ] } ] } },
    "conversionReward": { "lineId": "conversion_reward", "line": "转化奖励课",
      "amount": { "/": [ { "*": [ { "ref": "hourly" }, { "ref": "rewardMinutes" } ] }, 60 ] } },
    "noShow": { "lineId": "no_show", "line": "鸽子课",
      "amount": { "case": [ { "var": "lesson.type" },
                            "regular", { "*": [ { "var": "normalAmount" }, { "/": [ { "param": "noShowRate" }, 100 ] } ] },
                            "trial", { "*": [ { "var": "normalAmount" }, { "/": [ { "param": "trialNoShowRate" }, 100 ] } ] },
                            { "*": [ { "var": "normalAmount" }, { "/": [ { "param": "rewardNoShowRate" }, 100 ] } ] } ] } }
  },
  "conversionReward": {
    "timing": "next_regular",
    "pricingVersion": "origin",
    "settlement": "per_lesson",
    "hours": { "if": [ { "or": [ { "is_empty": { "var": "trial.kind" } }, { "==": [ { "var": "trial.kind" }, "new_sign" ] } ] },
                       { "lookup": [ "grades", { "var": "grade.key" }, "rewardHours" ] }, 0 ] }
  },
  "explain": [
    { "text": "正式课：按年级时薪，再按该生此前累计的正式课课时（不分机构，不含试听、转化奖励课和鸽子课）分段加价（本规则不使用学生自定义时薪）。" },
    { "forEach": "bonusTiers", "text": "累计满 {from} 小时（含）后，每小时加 {add} 元（多档叠加）。", "empty": "没有累计加价档：正式课按年级时薪乘以课时。" },
    { "text": "一节课跨过门槛时在门槛处拆段，各段按段起点的单价计；同一时刻的多节课按稳定顺序依次计入累计。" },
    { "forEach": "grades", "text": "{label}：正式课 {hourly} 元/小时，试听课（未启用一口价时）{trial} 元/节，新签转化奖励 {rewardHours} 小时。", "empty": "年级价格表还没有填写任何年级。" },
    { "when": { "param": "trialFlatEnabled" },
      "text": "试听课按一口价，与时长无关：新签已转化 {flatNewSignConverted} 元，新签未转化 {flatNewSignUnconverted} 元，扩科已转化 {flatExpandConverted} 元，扩科未转化 {flatExpandUnconverted} 元；未标记类型按新签。" },
    { "when": { "not": { "param": "trialFlatEnabled" } }, "text": "试听课按年级试听价，与时长无关；试听价为 0 时不计薪。" },
    { "text": "新签（含未标记类型）试听转化后，在该生下一节正式课时兑现一节转化奖励课：奖励课时按年级表，先四舍五入到整分钟再乘以年级时薪（不加累计加价），按转化时的价格与学生资料计算；扩科转化不发奖励。" },
    { "when": { "==": [ { "param": "noShowRate" }, 0 ] }, "text": "正式课鸽子课不计薪。" },
    { "when": { "!=": [ { "param": "noShowRate" }, 0 ] }, "text": "正式课鸽子课按正常上课金额（含累计加价，先取整到分）的 {noShowRate}% 计薪。" },
    { "when": { "==": [ { "param": "trialNoShowRate" }, 0 ] }, "text": "试听课鸽子课不计薪。" },
    { "when": { "!=": [ { "param": "trialNoShowRate" }, 0 ] }, "text": "试听课鸽子课按试听金额的 {trialNoShowRate}% 计薪。" },
    { "when": { "==": [ { "param": "rewardNoShowRate" }, 0 ] }, "text": "转化奖励课的鸽子课不计薪。" },
    { "when": { "!=": [ { "param": "rewardNoShowRate" }, 0 ] }, "text": "转化奖励课的鸽子课按奖励课金额的 {rewardNoShowRate}% 计薪。" },
    { "text": "每条明细四舍五入到分。" }
  ],
  "semanticParams": {
    "grades": {
      "custom_1": { "hourly": 80, "trial": 26.67, "rewardHours": 1 },
      "custom_3": { "hourly": 90, "trial": 30, "rewardHours": 1.5 },
      "custom_5": { "hourly": 100, "trial": 0, "rewardHours": 0 }
    },
    "bonusTiers": [ { "from": 20, "add": 15 }, { "from": 40, "add": 5 } ],
    "trialFlatEnabled": true,
    "flatNewSignConverted": 80,
    "flatNewSignUnconverted": 30,
    "flatExpandConverted": 50,
    "flatExpandUnconverted": 30,
    "noShowRate": 50, "trialNoShowRate": 50, "rewardNoShowRate": 50
  },
  "tests": [
    { "name": "高一 90：累计 0 起上 50 小时 = 20×90 + 20×105 + 10×110 = 5000",
      "session": { "lesson": { "type": "regular", "hours": 50 }, "grade": { "key": "custom_3" }, "student": { "priorRegularHours": 0 } },
      "expect": { "正式课": 5000 } },
    { "name": "累计已 50 小时，再上 10 小时全段 110 = 1100",
      "session": { "lesson": { "type": "regular", "hours": 10 }, "grade": { "key": "custom_3" }, "student": { "priorRegularHours": 50 } },
      "expect": { "正式课": 1100 } },
    { "name": "低于门槛：累计 19 小时上 1 小时，门槛 20 在课末不拆段 = 90",
      "session": { "lesson": { "type": "regular", "minutes": 60 }, "grade": { "key": "custom_3" }, "student": { "priorRegularHours": 19 } },
      "expect": { "regular": 90 } },
    { "name": "等于门槛：累计恰好 20 小时，整节按 105（含门槛本身）",
      "session": { "lesson": { "type": "regular", "minutes": 60 }, "grade": { "key": "custom_3" }, "student": { "priorRegularHours": 20 } },
      "expect": { "regular": 105 } },
    { "name": "跨过门槛：累计 19.5 小时上 1 小时 = 0.5×90 + 0.5×105 = 97.5",
      "session": { "lesson": { "type": "regular", "minutes": 60 }, "grade": { "key": "custom_3" }, "student": { "priorRegularHours": 19.5 } },
      "expect": { "regular": 97.5 } },
    { "name": "两档之间：累计 30 小时上 1 小时 = 105",
      "session": { "lesson": { "type": "regular", "minutes": 60 }, "grade": { "key": "custom_3" }, "student": { "priorRegularHours": 30 } },
      "expect": { "regular": 105 } },
    { "name": "等于第二档：累计恰好 40 小时上 1 小时 = 110",
      "session": { "lesson": { "type": "regular", "minutes": 60 }, "grade": { "key": "custom_3" }, "student": { "priorRegularHours": 40 } },
      "expect": { "regular": 110 } },
    { "name": "加价档位可调：满 10 小时 +20 时，累计 12 小时上 1 小时 = 110",
      "params": { "bonusTiers": [ { "from": 10, "add": 20 } ] },
      "session": { "lesson": { "type": "regular", "minutes": 60 }, "grade": { "key": "custom_3" }, "student": { "priorRegularHours": 12 } },
      "expect": { "regular": 110 } },
    { "name": "没有加价档位时按基础时薪：80 × 1.5 = 120",
      "params": { "bonusTiers": [] },
      "session": { "lesson": { "type": "regular", "minutes": 90 }, "grade": { "key": "custom_1" }, "student": { "priorRegularHours": 30 } },
      "expect": { "regular": 120 } },
    { "name": "同一时刻两节课按稳定顺序依次累计：累计 19 小时，各 2 小时 = 195 与 210",
      "sessions": {
        "lessons": [
          { "id": "a", "studentId": "s1", "type": "regular", "minutes": 120, "utc": "2026-11-03T02:00:00Z", "date": "2026-11-03" },
          { "id": "b", "studentId": "s1", "type": "regular", "minutes": 120, "utc": "2026-11-03T02:00:00Z", "date": "2026-11-03" } ],
        "students": { "s1": { "gradeKey": "custom_3", "base": { "all": 19 } } } },
      "expect": { "a": { "regular": 195 }, "b": { "regular": 210 } } },
    { "name": "试听一口价：新签已转化 80",
      "session": { "lesson": { "type": "trial", "minutes": 50 }, "trial": { "kind": "new_sign", "converted": true } }, "expect": { "试听课": 80 } },
    { "name": "试听一口价：新签未转化 30",
      "session": { "lesson": { "type": "trial", "minutes": 50 }, "trial": { "kind": "new_sign", "converted": false } }, "expect": { "试听课": 30 } },
    { "name": "试听一口价：扩科已转化 50",
      "session": { "lesson": { "type": "trial", "minutes": 40 }, "trial": { "kind": "expand", "converted": true } }, "expect": { "试听课": 50 } },
    { "name": "试听一口价：扩科未转化 30",
      "session": { "lesson": { "type": "trial", "minutes": 40 }, "trial": { "kind": "expand", "converted": false } }, "expect": { "试听课": 30 } },
    { "name": "试听一口价：未标记类型按新签、未给出转化状态按未转化",
      "session": { "lesson": { "type": "trial", "minutes": 40 } }, "expect": { "试听课": 30 } },
    { "name": "一口价可调：新签已转化改为 100",
      "params": { "flatNewSignConverted": 100 },
      "session": { "lesson": { "type": "trial", "minutes": 40 }, "trial": { "kind": "new_sign", "converted": true } }, "expect": { "试听课": 100 } },
    { "name": "未启用一口价：按年级试听价",
      "params": { "trialFlatEnabled": false, "grades": { "custom_3": { "hourly": 90, "trial": 30, "rewardHours": 0 } } },
      "session": { "lesson": { "type": "trial", "minutes": 40 }, "grade": { "key": "custom_3" } }, "expect": { "trial": 30 } },
    { "name": "转化奖励课不加累计加价：1.67 小时取整为 100 分钟，90 × 100/60 = 150",
      "session": { "lesson": { "type": "conversion_reward", "rewardHours": 1.67 }, "grade": { "key": "custom_3" }, "student": { "priorRegularHours": 50 } },
      "expect": { "转化奖励课": 150 } },
    { "name": "正式课鸽子课：含累计加价的全价 97.5 取整后按 50% = 48.75",
      "session": { "lesson": { "type": "regular", "minutes": 60, "noShow": true }, "grade": { "key": "custom_3" }, "student": { "priorRegularHours": 19.5 } },
      "expect": { "鸽子课": 48.75, "正式课": null } },
    { "name": "试听课鸽子课默认不计薪",
      "session": { "lesson": { "type": "trial", "minutes": 40, "noShow": true }, "trial": { "kind": "new_sign", "converted": true } },
      "expect": { "no_show": 0 } },
    { "name": "转化奖励课鸽子课比例改为 50%：90 × 50% = 45",
      "params": { "rewardNoShowRate": 50 },
      "session": { "lesson": { "type": "conversion_reward", "rewardHours": 1, "noShow": true }, "grade": { "key": "custom_3" } },
      "expect": { "no_show": 45 } },
    { "name": "缺少累计课时数据时报错而不是按 0 计",
      "session": { "lesson": { "type": "regular", "minutes": 60 }, "grade": { "key": "custom_3" } },
      "expectError": "E_NULL" },
    { "name": "新签转化：按年级奖励课时创建权益，下一节正式课兑现",
      "params": { "grades": { "custom_3": { "hourly": 90, "trial": 0, "rewardHours": 1.67 } } },
      "obligations": { "events": [
        { "id": "conv", "type": "trial_converted", "utc": "2026-11-01T02:00:00Z", "date": "2026-11-01", "studentId": "s1",
          "grade": { "key": "custom_3" }, "trial": { "kind": "new_sign", "converted": true } },
        { "id": "l1", "type": "lesson_completed", "utc": "2026-11-02T02:00:00Z", "date": "2026-11-02", "studentId": "s1",
          "lesson": { "id": "l1", "type": "regular", "minutes": 120 } } ] },
      "expect": { "conversion_reward:conv": { "status": "fulfilled", "remaining": 0 }, "$redemptions": 1 } },
    { "name": "未标记类型按新签：创建权益",
      "params": { "grades": { "custom_3": { "hourly": 90, "trial": 0, "rewardHours": 1.67 } } },
      "obligations": { "events": [
        { "id": "conv", "type": "trial_converted", "utc": "2026-11-01T02:00:00Z", "date": "2026-11-01", "studentId": "s1",
          "grade": { "key": "custom_3" }, "trial": { "converted": true } } ] },
      "expect": { "conversion_reward:conv": { "status": "active", "remaining": 1.67 } } },
    { "name": "扩科转化不发奖励",
      "params": { "grades": { "custom_3": { "hourly": 90, "trial": 0, "rewardHours": 1.67 } } },
      "obligations": { "events": [
        { "id": "conv", "type": "trial_converted", "utc": "2026-11-01T02:00:00Z", "date": "2026-11-01", "studentId": "s1",
          "grade": { "key": "custom_3" }, "trial": { "kind": "expand", "converted": true } } ] },
      "expect": { "$redemptions": 0 } }
  ]
}
```
<!-- /generated:example-ruixue -->

### 9.3 通用「年级时薪」

<!-- generated:example-grade-hourly -->
- 规则包：`official.grade-hourly`，版本 1.0.0，测试样例 18 条。
- 中文规则描述（规则包 `description` 原文）：通用官方规则包，供用户自建机构使用（例如「私课」）。本包支持学生自定义时薪（议价学生）：正式课有自定义时薪（含 0）时按自定义时薪，否则按年级时薪，乘以课时；试听课有自定义时薪时按自定义时薪的几分之一（参数，默认三分之一），否则按年级试听价（填 0 即 0 元），与时长无关。新签（含未标记类型）试听转化后按学生年级的奖励课时在下一节正式课兑现一节转化奖励课，奖励课时先四舍五入到整分钟再乘以时薪，按转化时的规则与学生资料计价；扩科转化不发奖励。鸽子课按课型分别设比例（都是参数）：正式课默认 50%，试听课默认 0%（不计薪），转化奖励课默认 0%（不计薪）；比例乘的是该课正常上课的金额（先取整到分），结果再取整到分。所有价格、比例都可以由老师在参数中修改。

```json ttmrule-official
{
  "format": "ttm-salary-rule",
  "language": 1,
  "id": "official.grade-hourly",
  "name": "年级时薪",
  "version": "1.0.0",
  "source": "official",
  "description": "通用官方规则包，供用户自建机构使用（例如「私课」）。本包支持学生自定义时薪（议价学生）：正式课有自定义时薪（含 0）时按自定义时薪，否则按年级时薪，乘以课时；试听课有自定义时薪时按自定义时薪的几分之一（参数，默认三分之一），否则按年级试听价（填 0 即 0 元），与时长无关。新签（含未标记类型）试听转化后按学生年级的奖励课时在下一节正式课兑现一节转化奖励课，奖励课时先四舍五入到整分钟再乘以时薪，按转化时的规则与学生资料计价；扩科转化不发奖励。鸽子课按课型分别设比例（都是参数）：正式课默认 50%，试听课默认 0%（不计薪），转化奖励课默认 0%（不计薪）；比例乘的是该课正常上课的金额（先取整到分），结果再取整到分。所有价格、比例都可以由老师在参数中修改。",
  "parameters": [
    { "key": "grades", "label": "年级价格表", "type": "grade_columns",
      "columns": [
        { "key": "hourly", "label": "正式课时薪", "type": "money", "min": 0 },
        { "key": "trial", "label": "试听课单价", "type": "money", "min": 0 },
        { "key": "rewardHours", "label": "新签转化奖励课时", "type": "hours", "min": 0 }
      ],
      "default": {
        "junior_high": { "hourly": 80, "trial": 26.67, "rewardHours": 0 },
        "senior_1": { "hourly": 90, "trial": 30, "rewardHours": 0 },
        "senior_2": { "hourly": 95, "trial": 31.67, "rewardHours": 0 },
        "senior_3": { "hourly": 100, "trial": 33.33, "rewardHours": 0 }
      } },
    { "key": "customTrialDivisor", "label": "自定义时薪学生的试听课按时薪的几分之一", "type": "number", "scale": 0, "min": 1, "default": 3 },
    { "key": "noShowRate", "label": "正式课鸽子课计薪比例", "type": "percent", "default": 50 },
    { "key": "trialNoShowRate", "label": "试听课鸽子课计薪比例", "type": "percent", "default": 0 },
    { "key": "rewardNoShowRate", "label": "转化奖励课鸽子课计薪比例", "type": "percent", "default": 0 }
  ],
  "definitions": {
    "hourly": { "if": [ { "is_empty": { "var": "student.customHourlyRate" } },
                        { "lookup": [ "grades", { "var": "grade.key" }, "hourly" ] },
                        { "var": "student.customHourlyRate" } ] },
    "rewardMinutes": { "*": [ { "round_money": { "/": [ { "*": [ { "var": "lesson.rewardHours" }, 60 ] }, 100 ] } }, 100 ] }
  },
  "session": {
    "regular": { "lineId": "regular", "line": "正式课", "amount": { "*": [ { "ref": "hourly" }, { "var": "lesson.hours" } ] } },
    "trial": { "lineId": "trial", "line": "试听课",
      "amount": { "if": [ { "is_empty": { "var": "student.customHourlyRate" } },
                          { "lookup": [ "grades", { "var": "grade.key" }, "trial" ] },
                          { "/": [ { "var": "student.customHourlyRate" }, { "param": "customTrialDivisor" } ] } ] } },
    "conversionReward": { "lineId": "conversion_reward", "line": "转化奖励课",
      "amount": { "/": [ { "*": [ { "ref": "hourly" }, { "ref": "rewardMinutes" } ] }, 60 ] } },
    "noShow": { "lineId": "no_show", "line": "鸽子课",
      "amount": { "case": [ { "var": "lesson.type" },
                            "regular", { "*": [ { "var": "normalAmount" }, { "/": [ { "param": "noShowRate" }, 100 ] } ] },
                            "trial", { "*": [ { "var": "normalAmount" }, { "/": [ { "param": "trialNoShowRate" }, 100 ] } ] },
                            { "*": [ { "var": "normalAmount" }, { "/": [ { "param": "rewardNoShowRate" }, 100 ] } ] } ] } }
  },
  "conversionReward": {
    "timing": "next_regular",
    "pricingVersion": "origin",
    "settlement": "per_lesson",
    "hours": { "if": [ { "or": [ { "is_empty": { "var": "trial.kind" } }, { "==": [ { "var": "trial.kind" }, "new_sign" ] } ] },
                       { "lookup": [ "grades", { "var": "grade.key" }, "rewardHours" ] }, 0 ] }
  },
  "explain": [
    { "text": "正式课：学生有自定义时薪（含 0 元）时按自定义时薪，否则按年级时薪，乘以课时。" },
    { "forEach": "grades", "text": "{label}：正式课 {hourly} 元/小时，试听课 {trial} 元/节，新签转化奖励 {rewardHours} 小时。", "empty": "年级价格表还没有填写任何年级。" },
    { "text": "试听课：有自定义时薪的学生按自定义时薪的 1/{customTrialDivisor}，其他学生按年级试听价，与时长无关；试听价为 0 时不计薪。" },
    { "text": "新签（含未标记类型）试听转化后，在该生下一节正式课时兑现一节转化奖励课：奖励课时按年级表，先四舍五入到整分钟再乘以时薪，按转化时的价格与学生资料计算；扩科转化不发奖励。" },
    { "when": { "==": [ { "param": "noShowRate" }, 0 ] }, "text": "正式课鸽子课不计薪。" },
    { "when": { "!=": [ { "param": "noShowRate" }, 0 ] }, "text": "正式课鸽子课按正常上课金额（先取整到分）的 {noShowRate}% 计薪。" },
    { "when": { "==": [ { "param": "trialNoShowRate" }, 0 ] }, "text": "试听课鸽子课不计薪。" },
    { "when": { "!=": [ { "param": "trialNoShowRate" }, 0 ] }, "text": "试听课鸽子课按试听金额的 {trialNoShowRate}% 计薪。" },
    { "when": { "==": [ { "param": "rewardNoShowRate" }, 0 ] }, "text": "转化奖励课的鸽子课不计薪。" },
    { "when": { "!=": [ { "param": "rewardNoShowRate" }, 0 ] }, "text": "转化奖励课的鸽子课按奖励课金额的 {rewardNoShowRate}% 计薪。" },
    { "text": "每条明细四舍五入到分。" }
  ],
  "semanticParams": {
    "grades": {
      "junior_high": { "hourly": 75, "trial": 26.67, "rewardHours": 1.67 },
      "senior_1": { "hourly": 90, "trial": 30, "rewardHours": 1.67 },
      "senior_2": { "hourly": 95, "trial": 0, "rewardHours": 0 },
      "senior_3": { "hourly": 100, "trial": 33.33, "rewardHours": 1.5 }
    },
    "customTrialDivisor": 3,
    "noShowRate": 50,
    "trialNoShowRate": 50,
    "rewardNoShowRate": 50
  },
  "tests": [
    { "name": "正式课按年级时薪：高一 90 × 1.5 小时 = 135",
      "session": { "lesson": { "type": "regular", "minutes": 90 }, "grade": { "key": "senior_1" } }, "expect": { "正式课": 135 } },
    { "name": "正式课自定义时薪优先：150 × 2 小时 = 300",
      "session": { "lesson": { "type": "regular", "minutes": 120 }, "grade": { "key": "senior_1" }, "student": { "customHourlyRate": 150 } }, "expect": { "regular": 300 } },
    { "name": "自定义时薪为 0 也优先于年级价：0 元",
      "session": { "lesson": { "type": "regular", "minutes": 60 }, "grade": { "key": "senior_3" }, "student": { "customHourlyRate": 0 } }, "expect": { "regular": 0 } },
    { "name": "正式课 50 分钟：95 × 50/60 = 79.1666… 取整 79.17",
      "session": { "lesson": { "type": "regular", "minutes": 50 }, "grade": { "key": "senior_2" } }, "expect": { "regular": 79.17 } },
    { "name": "试听课按年级试听价：初中 26.67（与时长无关）",
      "session": { "lesson": { "type": "trial", "minutes": 40 }, "grade": { "key": "junior_high" } }, "expect": { "试听课": 26.67 } },
    { "name": "年级试听价为 0 也有效：0 元",
      "params": { "grades": { "senior_1": { "hourly": 90, "trial": 0, "rewardHours": 0 } } },
      "session": { "lesson": { "type": "trial", "minutes": 40 }, "grade": { "key": "senior_1" } }, "expect": { "trial": 0 } },
    { "name": "试听课有自定义时薪：100 ÷ 3 = 33.33",
      "session": { "lesson": { "type": "trial", "minutes": 60 }, "grade": { "key": "senior_1" }, "student": { "customHourlyRate": 100 } }, "expect": { "trial": 33.33 } },
    { "name": "自定义时薪试听改为二分之一：100 ÷ 2 = 50",
      "params": { "customTrialDivisor": 2 },
      "session": { "lesson": { "type": "trial", "minutes": 60 }, "grade": { "key": "senior_1" }, "student": { "customHourlyRate": 100 } }, "expect": { "trial": 50 } },
    { "name": "转化奖励课：1.67 小时先取整为 100 分钟，75 × 100/60 = 125",
      "params": { "grades": { "junior_high": { "hourly": 75, "trial": 26.67, "rewardHours": 1.67 } } },
      "session": { "lesson": { "type": "conversion_reward", "rewardHours": 1.67 }, "grade": { "key": "junior_high" } }, "expect": { "转化奖励课": 125 } },
    { "name": "转化奖励课按自定义时薪：120 × 1.5 小时 = 180",
      "session": { "lesson": { "type": "conversion_reward", "rewardHours": 1.5 }, "grade": { "key": "senior_1" }, "student": { "customHourlyRate": 120 } }, "expect": { "conversion_reward": 180 } },
    { "name": "正式课鸽子课：先全价取整 79.17，再按 50% 取整 39.59",
      "session": { "lesson": { "type": "regular", "minutes": 50, "noShow": true }, "grade": { "key": "senior_2" } }, "expect": { "鸽子课": 39.59, "正式课": null } },
    { "name": "试听课鸽子课默认不计薪",
      "session": { "lesson": { "type": "trial", "minutes": 40, "noShow": true }, "grade": { "key": "junior_high" } }, "expect": { "no_show": 0 } },
    { "name": "试听课鸽子课比例改为 50%：26.67 × 50% = 13.335 取整 13.34",
      "params": { "trialNoShowRate": 50 },
      "session": { "lesson": { "type": "trial", "minutes": 40, "noShow": true }, "grade": { "key": "junior_high" } }, "expect": { "no_show": 13.34 } },
    { "name": "转化奖励课鸽子课默认不计薪；比例改为 100% 时按奖励课金额",
      "params": { "rewardNoShowRate": 100 },
      "session": { "lesson": { "type": "conversion_reward", "rewardHours": 1, "noShow": true }, "grade": { "key": "junior_high" } }, "expect": { "no_show": 80 } },
    { "name": "年级表没有该年级时报错，不按 0 计",
      "session": { "lesson": { "type": "regular", "minutes": 60 }, "grade": { "key": "elementary" } }, "expectError": "E_LOOKUP_MISSING" },
    { "name": "新签转化：按年级奖励课时创建权益，下一节正式课兑现",
      "params": { "grades": { "senior_1": { "hourly": 90, "trial": 30, "rewardHours": 1.67 } } },
      "obligations": { "events": [
        { "id": "conv", "type": "trial_converted", "utc": "2026-11-01T02:00:00Z", "date": "2026-11-01", "studentId": "s1",
          "grade": { "key": "senior_1" }, "trial": { "kind": "new_sign", "converted": true } },
        { "id": "l1", "type": "lesson_completed", "utc": "2026-11-02T02:00:00Z", "date": "2026-11-02", "studentId": "s1",
          "lesson": { "id": "l1", "type": "regular", "minutes": 120 } } ] },
      "expect": { "conversion_reward:conv": { "status": "fulfilled", "remaining": 0, "redeemedCount": 1 }, "$redemptions": 1 } },
    { "name": "未标记类型的试听按新签处理：创建权益",
      "params": { "grades": { "senior_1": { "hourly": 90, "trial": 30, "rewardHours": 1.67 } } },
      "obligations": { "events": [
        { "id": "conv", "type": "trial_converted", "utc": "2026-11-01T02:00:00Z", "date": "2026-11-01", "studentId": "s1",
          "grade": { "key": "senior_1" }, "trial": { "converted": true } } ] },
      "expect": { "conversion_reward:conv": { "status": "active", "remaining": 1.67 }, "$redemptions": 0 } },
    { "name": "扩科转化不发奖励",
      "params": { "grades": { "senior_1": { "hourly": 90, "trial": 30, "rewardHours": 1.67 } } },
      "obligations": { "events": [
        { "id": "conv", "type": "trial_converted", "utc": "2026-11-01T02:00:00Z", "date": "2026-11-01", "studentId": "s1",
          "grade": { "key": "senior_1" }, "trial": { "kind": "expand", "converted": true } } ] },
      "expect": { "$redemptions": 0 } }
  ]
}
```
<!-- /generated:example-grade-hourly -->

---

## 十、给 AI 的写作要求

你（AI）的任务是把老师用中文描述的机构计薪规则，写成一份能通过上述四道把关的规则包。请严格遵守：

1. **规则有歧义或缺信息时，先向老师提问，不要猜**。这时只输出问题清单，不输出 JSON。常见需要确认的点：
   - 试听课、转化奖励课、鸽子课怎么计薪（没说鸽子课时必须问；不写鸽子课分支 = 鸽子课不计薪）；
   - 「超过 X 小时」是否包含恰好等于 X；档位是叠加还是分段不叠加（5.4）；按超出部分还是全部课时计；
   - 统计口径：是否包含试听课、转化奖励课、鸽子课、自定义时薪学生的课；
   - 期间：自然月、自然周（周几开始）、季度还是每月几号开账；期间金额是实时显示、结算后锁定，还是期末自动锁定（宽限几天）；期间金额是另加还是替代按课计薪；
   - 延迟奖励：什么时候产生、第几节课兑现、分几次、多久作废、按产生时还是兑现时的价格、试听被删除或学生换机构时怎么办；奖励课能不能像普通课一样单独结算（`settlement`）；
   - 有没有议价（自定义时薪）学生，他们按什么算。
2. **只输出一份规则包 JSON**，不要输出解释文字；不要省略任何部分，不要写注释（JSON 不支持注释）。
3. 固定写法：`"format": "ttm-salary-rule"`、`"language": 1`、`"id": "user.draft"`、`"source": "user"`、`"version": "1.0.0"`；`name` 写机构名称；`description` 用中文完整写出规则。**不要**把 `official` 写进 `id` 或 `source`。
4. **只使用第四章数据清单中的数据和第五章积木表中的运算**，不要编造运算名、数据名或字段。软件没有记录的数据用 `customFields` 声明，并在 `description` 中告诉老师需要录入什么。规则语言确实表达不了的算法，直接告诉老师，不要硬凑。
5. 机构规则中的单价、比例、门槛、档位、开关都写成 `parameters` 并给出 `default`，金额最多 2 位小数；推荐写 `explain` 模板让老师看懂。
6. **必须写测试样例**，并满足第八章的覆盖要求：每个分支、每个档位边界的低于 / 等于 / 高于、空值、`when` 的成立与不成立、期间首尾日与期外、延迟权益的创建 / 兑现 / 部分兑现 / 到期都要有；测试名写清计算过程，预期金额自己验算，按明细取整到分。
7. 期间明细必须写 `settlement`；有替代按课计薪时每条期间明细都写 `mode`；`lock_on_period_end` 必须配 `closeDelayDays`。
8. 延迟权益必须写全 `unit`、`trigger`、`redeemAs`、`pricingVersion`、`expiry`、`maxPerEvent`（非立即兑现）和五项生命周期处理；老师要求奖励课单独结算时写 `"settlement": "per_lesson"`，不写则随期间结算（7.3）。
9. 数字写普通十进制，不用指数；百分比参数写 0～100。
10. 收到软件返回的检查错误时，逐条按错误码和位置修改，**输出修改后的完整 JSON**（不是只输出改动部分）。不要为了让测试通过而改预期金额，除非老师确认原来的预期算错了。

---

## 十一、常见错误与校验报错对照表

### 11.1 最常见的问题

| 现象 | 错误码 | 改法 |
|---|---|---|
| 自称官方（`source: "official"` 或 id 以 `official.` 开头） | `E_IMPERSONATION` | `source` 写 `user`，`id` 写 `user.draft` |
| 用了不存在的运算，例如 `round`、`sumif`、`floor` | `E_UNKNOWN_OP` | 只用积木表中的运算；取整到分用 `round_money` |
| 数据名写错，例如 `lesson.price`、`student.grade` | `E_UNKNOWN_VAR` | 对照数据清单；年级是 `grade.key` |
| 在单节课中读期间数据、在期间阶段直接读 `lesson.hours` | `E_VAR_NOT_AVAILABLE` | 期间阶段用 `sum` 遍历 `period.lessons`，在里面读 `item.lesson.hours` |
| 学生没有自定义时薪时比较或乘法报错 | `E_NULL` | 先 `is_empty` 判断，再决定用哪个价格 |
| 没写试听课分支，试听课计价报错 | `E_NO_BRANCH` | 补 `session.trial`；不给钱也写 `"amount": 0` |
| 期间明细没写结算方式 | `E_SCHEMA` | 补 `settlement` |
| 普通明细算出负数 | `E_NEGATIVE` | 检查公式；确实要扣钱时用 `"kind": "deduction"` 并写 `reason` |
| 测试预期与实际不符 | `E_TEST_FAILED` | 先核对规则描述，再改规则或改预期 |
| 只测了一部分情况 | `E_COVERAGE` | 按提示补测试：档位边界的低于、等于、高于，`if` 每个分支，期间首尾日与期外 |
| 某个阶段没有测试 | `E_TESTS_STAGE` | 每个阶段至少一条对应的测试 |
| 测试中的年级在年级表里没有 | `E_LOOKUP_MISSING` | 测试 `params` 或参数默认值中填全该年级的每一列 |
| 叠加 / 不叠加理解反了，金额偏大 | `E_TEST_FAILED` | 读 5.4：`tiered` 不写 `to` 时会叠加 |
| 延迟权益缺生命周期处理 | `E_OBLIGATION_POLICY` | 写全五项处理和 `expiry`、`maxPerEvent` |
| 数字写成 `1e3`、`05` | `E_NUMBER_FORMAT` | 写成 `1000`、`5` |

### 11.2 故意写错的规则包

下面几份规则包是**错误示范**，软件会拒绝它们。

冒充官方：

```json ttmrule expect-error=E_IMPERSONATION
{
  "format": "ttm-salary-rule", "language": 1, "id": "official.my-school", "name": "我的机构", "version": "1.0.0", "source": "official",
  "session": { "regular": { "lineId": "regular", "line": "正式课", "amount": { "*": [ 100, { "var": "lesson.hours" } ] } } },
  "tests": [ { "name": "1 小时 100", "session": { "lesson": { "type": "regular", "minutes": 60 } }, "expect": { "regular": 100 } } ]
}
```

使用白名单以外的运算：

```json ttmrule expect-error=E_UNKNOWN_OP
{
  "format": "ttm-salary-rule", "language": 1, "id": "user.draft", "name": "我的机构", "version": "1.0.0", "source": "user",
  "session": { "regular": { "lineId": "regular", "line": "正式课", "amount": { "round": [ { "*": [ 95, { "var": "lesson.hours" } ] } ] } } },
  "tests": [ { "name": "1 小时 95", "session": { "lesson": { "type": "regular", "minutes": 60 } }, "expect": { "regular": 95 } } ]
}
```

测试预期算错（实际是 (120 − 60) × 8 + (120 − 100) × 12 = 720，不是 560）：

```json ttmrule expect-error=E_TEST_FAILED
{
  "format": "ttm-salary-rule", "language": 1, "id": "user.draft", "name": "我的机构", "version": "1.0.0", "source": "user",
  "parameters": [ { "key": "overtime", "label": "超课时档位", "type": "tiers",
    "fields": [ { "key": "add", "label": "每小时加价", "type": "money" } ],
    "default": [ { "from": 60, "add": 8 }, { "from": 100, "add": 12 } ] } ],
  "periodDefinition": { "type": "calendar_month", "timezone": "account_frozen" },
  "period": { "lines": [ { "lineId": "overtime_bonus", "line": "超课时奖励", "settlement": "realtime",
    "amount": { "tiered": [ { "sum": [ { "var": "period.lessons" }, { "==": [ { "var": "item.lesson.type" }, "regular" ] }, { "var": "item.lesson.hours" } ] },
                            { "param": "overtime" }, "excess_only" ] } } ] },
  "tests": [ { "name": "120 小时", "month": { "key": "2026-11", "lessons": [ { "id": "a", "type": "regular", "minutes": 7200, "date": "2026-11-02" } ] },
               "expect": { "overtime_bonus": 560 } } ]
}
```

测试覆盖不足（只测了一种情况，缺档位边界与期间边界）：

```json ttmrule expect-error=E_COVERAGE
{
  "format": "ttm-salary-rule", "language": 1, "id": "user.draft", "name": "我的机构", "version": "1.0.0", "source": "user",
  "parameters": [ { "key": "overtime", "label": "超课时档位", "type": "tiers",
    "fields": [ { "key": "add", "label": "每小时加价", "type": "money" } ],
    "default": [ { "from": 60, "add": 8 } ] } ],
  "periodDefinition": { "type": "calendar_month", "timezone": "account_frozen" },
  "period": { "lines": [ { "lineId": "overtime_bonus", "line": "超课时奖励", "settlement": "realtime",
    "amount": { "tiered": [ { "sum": [ { "var": "period.lessons" }, { "==": [ { "var": "item.lesson.type" }, "regular" ] }, { "var": "item.lesson.hours" } ] },
                            { "param": "overtime" }, "excess_only" ] } } ] },
  "tests": [ { "name": "120 小时：60 × 8 = 480", "month": { "key": "2026-11", "lessons": [ { "id": "a", "type": "regular", "minutes": 7200, "date": "2026-11-02" } ] },
               "expect": { "overtime_bonus": 480 } } ]
}
```

在单节课中读期间数据：

```json ttmrule expect-error=E_VAR_NOT_AVAILABLE
{
  "format": "ttm-salary-rule", "language": 1, "id": "user.draft", "name": "我的机构", "version": "1.0.0", "source": "user",
  "session": { "regular": { "lineId": "regular", "line": "正式课",
    "amount": { "*": [ 100, { "count": [ { "var": "period.lessons" }, true ] } ] } } },
  "tests": [ { "name": "1 节", "session": { "lesson": { "type": "regular", "minutes": 60 } }, "expect": { "regular": 100 } } ]
}
```

### 11.3 全部错误码（自动生成）

<!-- generated:error-codes -->
| 错误码 | 出现在 | 含义与改法 |
|---|---|---|
| `E_ALLOCATE_UNCOVERED` | 计算 | allocate 的区间表没有从 0 起连续覆盖全部数量。最后一档不要写 to |
| `E_ARITY` | 第一道 | 积木的参数个数不对。对照积木表的写法 |
| `E_COVERAGE` | 第二道 | 测试覆盖不足：缺少某个分支、档位边界（低于 / 等于 / 高于）、空值、期间边界、权益创建 / 兑现 / 部分兑现 / 到期或同一时刻课次的测试。按提示补测试 |
| `E_CYCLE` | 第一道 | definitions 之间循环引用。改成单向引用 |
| `E_DATE` | 计算 | 日期、时间或时区写法错误，或期间计算的课次缺少 date |
| `E_DIV_ZERO` | 计算 | 除数为 0。先判断除数是否为 0，例如总课时为 0 时比例按 0 处理 |
| `E_DUPLICATE_LINE` | 第一道 | 两条明细用了同一个 lineId。每条明细的 lineId 在规则包内必须唯一 |
| `E_FIELD_OWNER_CONFLICT` | 第一道 | 同一个自定义字段 key 声明给了两种归属。字段 ID 不含归属，一个 key 只能属于 student、lesson、institution、period 中的一种 |
| `E_FIXTURE` | 测试 | `@fixture:<名称>` 引用的夹具不存在或写法错误 |
| `E_IDENTITY` | 第一道（后台） | 官方规则包的 id 必须以 `official.` 开头且 `source` 为 `official`。老师自制的规则包不会遇到 |
| `E_IMPERSONATION` | 第一道 | 非官方渠道的规则包自称官方（id 以 `official` 开头或 `source` 为 `official`）。把 `source` 改为 `user`，id 写成 `user.draft` 之类 |
| `E_INPUT` | 计算 | 计算输入（测试样例里的课次、事件等）写法错误：课型不支持、缺 id、minutes 与 hours 不一致、计价键重复等 |
| `E_INTERNAL` | 软件 | 引擎内部错误。请把规则包和报错反馈给软件作者 |
| `E_JSON` | 第一道 | JSON 写法错误（缺逗号、引号、括号等）。按报错的行列号修正，只输出纯 JSON |
| `E_JSON_DANGEROUS_KEY` | 第一道 | 使用了 `__proto__`、`constructor`、`prototype` 作为键名。改用其他名字 |
| `E_JSON_DUPLICATE_KEY` | 第一道 | 同一个对象里出现了重复的键。删除或合并重复的键 |
| `E_JSON_UNICODE` | 第一道 | 文本里有非法的 Unicode（不成对的代理项）。删除该字符 |
| `E_LANGUAGE` | 第一道 | `language` 高于本软件支持的规则语言版本。写 `"language": 1`；如果确实需要新版本语言，请更新软件 |
| `E_LIMIT_DEPTH` | 第一道 | 表达式嵌套太深。拆成几个 definitions |
| `E_LIMIT_FIELDS` | 第一道 | 自定义字段超过上限 |
| `E_LIMIT_FIXTURE` | 测试 | 夹具展开的课次超过上限 |
| `E_LIMIT_GRADE_ROWS` | 第一道 / 计算 | 年级表行数超过上限 |
| `E_LIMIT_NODES` | 第一道 | 表达式节点太多。用 definitions + ref 复用公共部分 |
| `E_LIMIT_SIZE` | 第一道 | 规则包超过大小上限。删除重复内容，把重复的表达式放进 definitions |
| `E_LIMIT_TESTS` | 第一道 | 测试样例超过上限 |
| `E_LIMIT_TIERS` | 第一道 / 计算 | 档位超过上限 |
| `E_LOOKUP_MISSING` | 计算 | 年级表中没有该年级，或该年级这一列没有填写。测试里的年级必须在参数（默认值或测试 params）中填全 |
| `E_NEGATIVE` | 计算 | 普通明细（kind 为 base）算出负数，或权益值为负。检查公式；确实要扣钱时用 `kind: "deduction"` 并写 `reason` |
| `E_NO_BRANCH` | 计算 | 这节课的课型没有对应的单节课分支，或 case 没有匹配又没有默认值。声明该分支（例如 trial），或给 case 加默认值 |
| `E_NO_STAGE` | 计算 | 对没有期间阶段的规则包做期间计算 |
| `E_NULL` | 计算 | 空值参与了运算或比较（空值不等于 0）。先用 `is_empty` 判断，例如学生没有自定义时薪时改用年级时薪 |
| `E_NUMBER_FORMAT` | 第一道 | 数字写法不允许：指数（1e5）、NaN、Infinity、正号、前导零、`1.` 这类写法。写成普通十进制，例如 100000、0.5 |
| `E_NUMBER_RANGE` | 第一道 | 数字太大（绝对值 ≥ 10^15）或小数超过 18 位 |
| `E_OBLIGATION_POLICY` | 第一道 | 延迟权益缺少必须声明的项：`maxPerEvent`、`expiry`，或五项生命周期处理之一 |
| `E_OBLIGATION_SNAPSHOT` | 计算 | 按创建时计价（origin）的权益缺少创建时的学生资料快照。由软件处理，规则包不会遇到 |
| `E_OBLIGATION_TEMPLATE` | 计算 | 已有权益的模板不在本规则修订中。由软件处理 |
| `E_OVERFLOW` | 计算 | 金额或中间结果超出允许范围 |
| `E_PARAM_MISSING` | 计算 | 参数没有填写，也没有默认值。给参数写 `default`，或在测试 `params` 中给出 |
| `E_PARAM_PRECISION` | 第一道 / 计算 | 参数值小数位超过声明精度（金额 2 位、课时 4 位、百分比 4 位、数值 6 位，可用 scale 改） |
| `E_PARAM_RANGE` | 第一道 / 计算 | 参数值超出 `min` / `max` |
| `E_PARAM_TYPE` | 第一道 / 计算 | 参数值类型不对（例如百分比写成文本、选项不在 options 中、年级表多了未声明的列） |
| `E_PARAM_UNKNOWN` | 计算 | 给出了规则包没有声明的参数 |
| `E_PERIOD` | 计算 | 期间键格式不对、与期间边界不对齐，或 key 与 date 同时给出 / 都没给 |
| `E_RANGE` | 计算 | segmented 长度为负，或 allocate 分组数量为负 |
| `E_RECURSION` | 第一道 | 在鸽子课分支以外读取了 `normalAmount` / `regularAmount`。这两个只能在 `session.noShow` 中使用 |
| `E_REQUEST` | 软件调用 | 调用引擎的请求写法错误。规则包作者不会遇到 |
| `E_SCHEMA` | 第一道 | 规则包结构不符合格式：缺少必填字段、多了不认识的字段、取值不在可选范围、id/版本号格式不对、`mode`/`settlement`/`reason` 等写法问题。按报错位置对照第二章和 JSON Schema 修改 |
| `E_SCOPE` | 第一道 / 计算 | `item.` 只能在集合汇总的条件或取值里使用 |
| `E_SEMANTIC` | 平台语义测试（投稿 / 官方） | 平台语义测试集发现规则缺陷，例如鸽子课比正常上课还多、课时越长钱越少、替代按课计薪后重复发放 |
| `E_SEMANTIC_COVERAGE` | 平台语义测试（投稿 / 官方） | `semanticParams` 不完整，超过 20% 的场景被跳过。补全年级表的每一列、档位和比例 |
| `E_SEMANTIC_PARAMS` | 平台语义测试（投稿 / 官方） | 投稿或官方规则包缺少顶层 `semanticParams` |
| `E_SIGNATURE` | 第一道（官方目录） | 官方规则包签名未通过。老师自制的规则包不会遇到 |
| `E_STEP_BUDGET` | 计算 | 计算步数超过上限。减少嵌套的集合汇总 |
| `E_SYNTAX` | 第一道 | 表达式写法错误：一个运算对象有多个键、直接写了 null、数组单独作为表达式、case 匹配值不是字面量或重复、tiered 方式写错等 |
| `E_TEST` | 第二道 | 测试样例本身写法错误：必须恰好包含一个阶段键，并二选一写 `expect` 或 `expectError` |
| `E_TESTS_MISSING` | 第一道 | 没有 `tests`。每个规则包都必须写测试样例 |
| `E_TESTS_STAGE` | 第一道 | 某个计算阶段没有对应的测试（单节课要有 session/sessions 测试，期间要有 period/month 测试，权益要有 obligations 测试） |
| `E_TEST_FAILED` | 第二道 | 测试样例算出的金额与预期不符（「预期 X，实际 Y」）。先确认规则描述，再改规则或改预期；不要为了通过而改预期 |
| `E_TIER` | 第一道 / 计算 | 档位写错：缺少 from、from 没有严格递增、to 不大于 from 或与下一档重叠、缺少该积木要读的字段（tiered/segmented 读 add，tier_pick 读 value 或指定字段） |
| `E_TIER_NO_MATCH` | 计算 | tier_pick 的数值不在任何档位内。第一档 from 写到最小可能值（通常是 0） |
| `E_TIMEZONE` | 计算 | 规则写死的时区与课次 / 期间时区不一致。一般写 `account_frozen` |
| `E_TYPE` | 第一道 / 计算 | 类型不匹配：数字与文本比较、条件不是布尔值、在需要集合的地方给了数值等 |
| `E_UNKNOWN_COLUMN` | 第一道 | lookup 的列名不在该年级表的 `columns` 中 |
| `E_UNKNOWN_FIELD` | 第一道 / 计算 | 用了没有在 `customFields` 中声明的自定义字段，或字段路径写错 |
| `E_UNKNOWN_LINE` | 第一道 | `item.lines.<lineId>` 或替代声明引用了不存在的单节课 lineId |
| `E_UNKNOWN_OP` | 第一道 | 使用了白名单以外的运算。只能用积木表中的运算，不要自创 |
| `E_UNKNOWN_PARAM` | 第一道 | 用了没有在 `parameters` 中声明的参数，或 explain 占位符不是参数键 |
| `E_UNKNOWN_REF` | 第一道 | `ref` 引用的定义不存在 |
| `E_UNKNOWN_VAR` | 第一道 | 读取了数据清单中没有的数据，或集合项没有该字段。只能用数据清单中的名字 |
| `E_VAR_NOT_AVAILABLE` | 第一道 | 数据存在，但不能在这个位置读取（例如在单节课里读 `period.lessons`，在期间阶段读 `lesson.hours`）。对照数据清单的「可用位置」 |
| `E_VERSION_BUMP` | 版本规则 | 改了金额算法却只升了修订号。改金额算法要升主版本或次版本 |
| `E_VERSION_ID` | 版本规则 | 新版本与上一版本的 id 不同 |
| `E_VERSION_NOT_NEWER` | 版本规则 | 内容变了但版本号没有升高 |
| `E_VERSION_PREVIOUS` | 版本规则 | 提供的上一版本无法加载 |
<!-- /generated:error-codes -->
