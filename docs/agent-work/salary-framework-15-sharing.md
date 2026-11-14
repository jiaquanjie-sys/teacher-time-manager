# 任务 15：规则包在线分享 · 工作记录

| 项 | 内容 |
|---|---|
| 日期 | 2026-11-05 |
| 依据 | 方案（第七版）第八节第一部分、第九节第二部分、第十节、第十三节、第十四节；决策 D4、D10、D12、D34、D48、D53、D55；任务 05、06、09、10 工作记录 |
| 范围 | `server/`：分享模块、客户端接口、后台「分享管理」、测试与说明；`app_flutter/`：新增分享领域服务、分享界面与测试（只新增文件） |
| 未改动 | `record-sync.mjs`、`rule-catalog-store.mjs`（扩展放在新模块的安装步骤中）、`salary-ledger*.mjs`、`packages/salary_rules`、`server/src/vendor/`、任务 13/14 负责的客户端文件、`institution_salary_panel.dart`、客户端迁移与实库、方案文档、`docs/agent-work/README.md`（按指令不登记）；未打包、未发布、未部署、未改安卓 |
| 入口 | 界面入口由协调方接入机构面板（接线代码见第九节，协调方已接入） |
| 修订 | 2026-11-05 按用户对第十二节四个问题的答复修订：未开通会员可保存到「我的规则包」但不能记课，其余三项保持现状，见第十三节 |

---

## 一、结果摘要

1. 服务端新模块 `rule-sharing.mjs`：发布分享、我的分享、修改有效期、撤销、新版本、按码读取、导入确认、批量状态查询八个接口，全部需要登录；读取不返回分享者身份。
2. 服务器只保存规则包本身：请求只接受 `content` 和 `expiry`，带 `params`、`lessons` 等任何多余字段直接 400；内容经服务端引擎**用户模式四道把关**（渠道 `share`）通过后，存引擎规范化文本与摘要。冒充官方（`official.` 前缀或 `source: official`）返回 422 `E_IMPERSONATION`。
3. 有效期 7 / 30 / 90 天、指定日期（北京时间当天结束）、长期有效（`expires_at` 为空）；可修改、撤销；过期、撤销、下架分别返回 410 和明确提示；已导入的用户不受影响。
4. 新版本：同一分享码指向新版本，服务端按版本规则检查（同一 ID、版本更高、改金额算法必须升主 / 次版本）；版本历史只追加；已导入的用户通过状态接口拿到新版本号，客户端提示「有新版本」，由用户自行选择更新，并可把仍用旧版本的机构切换过去（沿用参数，从本月 1 日起）。
5. 分享码 20 位 Crockford Base32（100 比特随机数），显示为 `XXXXX-XXXXX-XXXXX-XXXXX`；不提供任何公开列表；按账号限制分享数量、频率和读取次数，输错的分享码另行限流防枚举。
6. 后台「分享管理」：查询、筛选、详情（版本历史、操作记录、当前内容）、下架（必填原因，与操作日志同一事务，日志失败整体回滚）；符合 CSP（独立脚本，无内联脚本、`on*=`、`style=`）。
7. 客户端：分享中心（我的规则包 → 分享；我的分享 → 复制、有效期、新版本、撤销；输入分享码导入；新版本提示）、导入对话框（预览名称 / 说明 / 版本 / 有效期 → 四道把关结果与中文回译 → 按参数表单试算一节课 → 加入我的规则包 → 用它新建机构或把旧版本机构切换到新版本）、新版本提示条。D55：服务器不支持规则框架时入口置灰，原因与规则机构入口相同。
8. 跨设备：对真实本机服务器实测，导入者设备 1 推送后，设备 2 从 bootstrap 拿到 `user_rule_packages`（含 `share_code`）和机构修订，规则可用；新版本导入并切换后，设备 2 通过 pull 拿到新版本和新修订。
9. 验证：`npm test` 84 / 84；`flutter analyze` 146 条（新文件 0 条，见第十一节）；`flutter test` 456 通过 / 6 跳过；端到端测试对真实本机服务器通过；`flutter build windows --release` 成功。

---

## 二、接口（全部需要 `Authorization: Bearer`，未登录 401）

| 方法与路径 | 请求 | 说明 |
|---|---|---|
| `POST /v1/rule-shares` | `{content, expiry}` | 发布分享，返回 201 与分享摘要。`content` 为规则包 JSON 文本（≤ 256 KB，请求体上限 1 MB） |
| `GET /v1/rule-shares` | — | 我的分享：`{rows:[{code, packageId, version, name, status, expiresAt, importCount, created, updated, versions, takedownReason?}]}` |
| `POST /v1/rule-shares/<code>/expiry` | `{expiry}` | 修改有效期（从现在起重新计算；已撤销 / 已下架 409） |
| `POST /v1/rule-shares/<code>/revoke` | `{}` | 撤销，不能恢复 |
| `POST /v1/rule-shares/<code>/versions` | `{content}` | 发布新版本，同一分享码 |
| `GET /v1/rule-shares/<code>` | — | 读取：`{format:"ttm-rule-share-v1", code, packageId, version, name, description, expiresAt, contentHash, updated, content, own, canRecord}` |
| `POST /v1/rule-shares/<code>/import` | `{version}` | 客户端加入后确认，用于导入次数；版本已变返回 409 `E_SHARE_CHANGED` |
| `POST /v1/rule-shares/status` | `{codes:[…≤100]}` | 每个码：`{code, status}`，有效时另给 `packageId, version, expiresAt`；不返回内容与身份 |

`expiry`：`{kind:"days", days:7|30|90}`、`{kind:"date", date:"YYYY-MM-DD"}`（必须晚于今天、不超过 10 年）、`{kind:"never"}`。

错误：服务器原来只返回 `{message}`；本任务让带 `E_` 错误码的失败额外返回 `code`（旧客户端忽略该字段）。分享相关错误码：`E_SHARE_FIELDS`（多余字段）、`E_IMPERSONATION`、`E_GATE`（附可复制给 AI 的中文）、`E_SIZE`、`E_SHARE_LIMIT`、`E_SHARE_RATE`、`E_SHARE_NOT_FOUND`、`E_SHARE_EXPIRED`（「该分享码已于 2026-11-22 到期，不能导入；请联系分享者延长有效期或重新分享」）、`E_SHARE_REVOKED`、`E_SHARE_TAKEN_DOWN`、`E_SHARE_CLOSED`、`E_SHARE_CHANGED`。

后台（`/admin/api/rules/*`，复用后台登录、CSRF、`Sec-Fetch-Site` 与 `Origin` 检查）：`GET shares?q=&status=&page=`、`GET shares/detail?code=`、`POST shares/take-down {code, reason}`（操作日志 `take-down-rule-share`）。

---

## 三、数据模型（服务端，均为新增或加列，`installRuleSharing` 在 `installRuleCatalog` 之后运行）

| 表 / 列 | 用途与约束 |
|---|---|
| `shared_rule_packages`（任务 06 已建）新增 `revoked_at`、`taken_down_at`、`takedown_reason`、`taken_down_by` | 当前版本、状态、有效期、导入次数。状态取值不变（`active` / `revoked`），下架记为 `revoked` + `taken_down_at`；触发器禁止修改已下架的行。按需 `ALTER TABLE ADD COLUMN`，重复安装不变 |
| `shared_rule_package_versions(code, version, package_id, content, content_hash, created)` | 每次发布的版本内容，只追加（触发器禁止修改） |
| `shared_rule_imports(code, user_id, version, imported_at)` | 导入确认；`import_count` 按账号去重累加，分享者自己不计 |
| `shared_rule_package_events(id, code, action, actor, reason, version, expires_at, created)` | `create` / `new_version` / `expiry` / `revoke` / `take_down`，只追加；24 小时新版本次数据此统计 |

账号删除时，分享、版本、导入、事件随 `users` 外键级联删除。

客户端没有新表：导入结果写入任务 06 的 `user_rule_packages`（`source='share'`、`share_code` 为分享码，内容与摘要不可改）。

---

## 四、分享码与限制

- 生成：`crypto.randomBytes(20)` 每字节取低 5 位映射到 Crockford Base32 字母表（`0-9A-Z` 去掉 I、L、O、U），20 位共 100 比特；冲突时重新生成。
- 输入：忽略大小写、空白和连字符，O 视为 0，I / L 视为 1；客户端 `normalizeRuleShareCode` 与服务端 `normalizeShareCode` 规则相同（双端测试）。
- 限制（`defaultShareLimits`，`createService({ruleShareLimits})` 可调）：

| 项 | 初值 | 超限 |
|---|---|---|
| 同时有效的分享码 | 20 | 429 `E_SHARE_LIMIT` |
| 累计分享码（含已撤销） | 200 | 429 `E_SHARE_LIMIT` |
| 24 小时内新建 | 10 | 429 `E_SHARE_RATE` |
| 24 小时内发布新版本 | 30 | 429 `E_SHARE_RATE` |
| 每 15 分钟提交发布 / 新版本（含未通过检查的提交，限制引擎负载） | 30 | 429 |
| 每 15 分钟按分享码读取 | 60 | 429 |
| 每 15 分钟输入不存在的分享码 | 20 | 429 |
| 每 15 分钟批量查询状态 / 单次分享码数 | 60 / 100 | 429 / 400 |

数量与 24 小时频率在事务内按数据库统计（重启不丢失）；15 分钟窗口沿用 `server.mjs` 的按账号内存限流。按 100 比特、每账号每 15 分钟 20 次猜测，猜中任一有效码的概率可以忽略。

---

## 五、隐私保证

1. 请求白名单：发布只接受 `content` 与 `expiry`，新版本只接受 `content`；带参数、课时、学生资料等任何其他字段一律拒绝，不写库（测试断言请求带 `params` 时库中无行）。
2. 客户端只上传 `user_rule_packages.content`（规则包本身）；机构参数在 `institution_rule_revisions.params_snapshot`，分享流程从不读取。端到端测试中分享者机构参数含 321.5 元，导入者读到的内容不含该值，且与分享者本机规则包文本逐字相同。
3. 服务器存的是引擎规范化文本，测试断言其顶层字段都是规则包字段。
4. 读取与状态接口不返回分享者的账号 ID、手机号、姓名（测试在响应全文中搜索三者均不存在）；`own` 只告诉读者「这是不是你自己的分享」。后台可以看到分享者，用于处理违规。
5. 规则包作者自己写进规则包的内容（参数默认值、测试样例）属于规则包本身，会随分享发出；客户端分享对话框提示「只分享规则包本身，不包含你填写的参数（单价等）、课时和学生资料」。

---

## 六、后台「分享管理」

- 左侧导航「分享管理」（`admin.html`），脚本 `admin-rule-shares.js`（由 `/admin/rule-shares.js` 提供），复用 `admin-app.js` 与 `admin-rules.js` 的工具函数；事件处理全部在脚本中赋值。
- 列表：分享码、规则包名称与 ID、版本、状态（有效 / 已过期 / 已撤销 / 已下架，下架显示原因）、有效期、导入次数、版本数、分享者（姓名、手机号）、创建与更新时间；按分享码、规则包 ID、手机号、姓名、账号 ID 查询，按状态筛选，50 条分页。
- 详情：版本历史（版本、摘要、时间）、操作记录（创建、新版本、修改有效期、分享者撤销、管理员下架，含操作人和原因）、当前内容。
- 下架：弹窗填写原因（必填）后提交；成功后写操作日志，列表与详情刷新。操作日志页显示为「下架规则包分享」。

---

## 七、客户端流程

文件：`lib/domain/salary_framework/rule_sharing.dart`（接口、模型、本机服务）、`lib/modules/tutoring/ui/rule_share_dialogs.dart`（界面）。接口用现有 `CloudClient`（`CloudAccountScope.clientOf(context)`，带登录令牌）。

### 7.1 分享中心 `showRuleShareCenter(context, db)`

- 顶部：不可用原因（D55 或未登录）、隐私说明、「输入分享码导入」「刷新」。
- 「分享的规则包有新版本」：每项「名称：1.0.0 → 1.0.1」与「查看并更新」。
- 「我的规则包」：`user_rule_packages`（未隐藏）逐版本列出名称、版本、来源（自制 / 导入 · 非官方 / 分享 · 非官方）、ID、来自哪个分享码；每项「分享」。
- 「我的分享」：分享码、状态、有效期、导入次数、版本数、下架原因；未关闭的分享有「复制分享码」「有效期」「新版本」「撤销」。

### 7.2 分享 `showRuleShareCreateDialog`

选择有效期（7 天 / 30 天 / 90 天 / 指定日期 / 长期有效）→「生成分享码」→ 显示可选中的分享码、复制按钮、到期日。

### 7.3 新版本

列出本机同一规则包 ID、版本更高的版本供选择；也可以粘贴修改后的 JSON，先按自制规则包检查并存入本机（调用任务 10 的 `importUserPackage`；ID 不同则提示必须沿用同一 ID），再发布。

### 7.4 导入 `showRuleShareImportDialog(context, db, {code})`

1. 输入分享码 →「读取」：名称、版本、「来源：分享 · 非官方 · 规则包 ID · 到期日」、作者说明（注明不参与计算）。
2. 本机用户模式四道把关（渠道 `share`，冒充官方在第一道被拒绝）：通过时说明三道检查已通过；未通过时显示可复制给 AI 的中文原因，不能加入。
3. 「中文回译（请核对）」展开为引擎回译全文。
4. 试算：参数表单（规则包声明生成、默认值预填）+ 课型、分钟、年级 →「试算」显示每条明细与合计；不写库。
5. 「加入我的规则包」：保存到 `user_rule_packages`（保留原 ID；与本账号已有规则包冲突时改用新 ID 并提示），然后调用导入确认。
6. 加入后：若有机构仍用该规则包的旧版本，逐个「切换到 1.0.1」（副本预览变化后确认，沿用参数、从本月 1 日起）；「用这份规则包新建机构」（名称、年级、上面填写的参数，从本月 1 日起计薪）。

### 7.5 新版本提示 `RuleShareUpdateNotice(db: db)`

账号有通过分享码导入的规则包时，查询一次状态；有新版本时显示一行「分享的规则包「…」有新版本 1.0.1（本机 1.0.0）」和「查看」。不支持、未登录或请求失败时不显示。

### 7.6 D12（未开通会员，2026-11-05 按用户决定修订，见第十三节）

- 服务器读取响应带 `canRecord`（会员状态）；导入确认不要求会员。
- 未开通会员可以读取、查看把关结果与回译、试算，并**可以「加入我的规则包」**；「新建机构」「切换到新版本」不可用，按钮与提示为「开通会员后可用于记课」。

---

## 八、D55 与跨设备同步

- **D55**：`RuleSharingService.supported` 与规则机构入口使用同一判定（`RulesInstitutionService.frameworkSupported`，即服务器在 bootstrap 中声明了框架表与列）；不支持时分享中心、导入、分享按钮置灰，显示 `rulesUnsupportedReason`（「云端服务暂不支持规则机构，升级后可用」），`importShared` 也拒绝。服务器支持框架但没有分享接口（404「接口不存在」）时，显示「云端服务暂不支持规则包分享，升级后可用」。
- **跨设备**：`user_rule_packages` 已在 `sync-schema.json` 结构 50 登记，服务器 bootstrap 声明其全部列（`package_id, version, content_hash, source, share_code, content, hidden, created_at, updated_at`），客户端据此建捕获触发器。端到端测试用两台空设备（同一导入者账号）验证：
  1. 设备 1 bootstrap → 导入分享 → 建机构 → 推送；
  2. 设备 2 bootstrap 后拿到该行（`source='share'`、`share_code`、内容逐字相同）和机构修订，`binding.available` 为真、`packageText` 通过摘要校验；
  3. 设备 1 导入新版本并切换机构后推送，设备 2 pull 后有 1.0.0、1.0.1 两行，机构绑定变为 1.0.1。
  自制规则包（`source='authored'`）走同一张表和同一机制。

---

## 九、入口接线（由协调方加入 `institution_salary_panel.dart`）

在「加入官方机构」「新建规则机构」两个按钮之后加入：

```dart
import 'package:teacher_time_manager/modules/tutoring/ui/rule_share_dialogs.dart';

// …标题行 Wrap 的 children 中：
Tooltip(
  message: rulesSupported ? '' : rulesUnsupportedReason,
  child: TextButton.icon(
    onPressed: rulesSupported
        ? () async {
            await showRuleShareCenter(context, widget.service.repo.db);
            widget.onChanged();
          }
        : null,
    icon: const Icon(Icons.share_outlined),
    label: const Text('规则包分享'),
  ),
),

// …不支持时的说明文字改为：
'「加入官方机构」「新建规则机构」「规则包分享」：$rulesUnsupportedReason'

// …标题行下方（机构列表之前）：
if (rulesSupported) RuleShareUpdateNotice(db: widget.service.repo.db),
```

如需从机构规则设置页直接分享某个自制包：`showRuleShareCreateDialog(context, db, RuleSharingService(db).userPackage(packageId, version)!)`。

---

## 十、改动文件

| 文件 | 改动 |
|---|---|
| `server/src/rule-sharing.mjs`（新） | 分享码、有效期、安装步骤（加列与三张新表）、八个客户端操作、后台列表 / 详情 / 下架 |
| `server/src/server.mjs` | 安装与创建分享模块（`ruleShareLimits` 选项）；`/v1/rule-shares*` 路由（在通用限流之后）；错误响应附带 `E_` 错误码。原有三个 `/v2/salary/*` 路由与 10 分钟薪资巡检未改 |
| `server/src/admin-rules.mjs` | `createRuleAdminRoutes(catalog, sharing)`；`shares`、`shares/detail`、`shares/take-down` |
| `server/src/admin-web.mjs` | 传入 `ruleSharing`；静态资源 `/admin/rule-shares.js` |
| `server/src/admin-rule-shares.js`（新） | 后台「分享管理」页面脚本 |
| `server/src/admin-rules.js` | `rule-shares` 视图交给新脚本 |
| `server/src/admin.html`、`admin-app.js` | 导航与脚本引用；操作日志中文名 |
| `server/README-admin.md` | 「规则包分享」一节 |
| `server/test/rule-sharing.test.mjs`（新） | 5 项测试（第十一节） |
| `server/tool/rule-share-e2e-server.mjs`（新） | 端到端测试用本机服务（临时目录，结束即删） |
| `app_flutter/lib/domain/salary_framework/rule_sharing.dart`（新） | 分享接口、模型、本机检查 / 试算 / 导入 / 新版本 / 切换 |
| `app_flutter/lib/modules/tutoring/ui/rule_share_dialogs.dart`（新） | 分享中心、分享、有效期、新版本、导入、新版本提示 |
| `app_flutter/test/rule_sharing_test.dart`、`rule_share_ui_test.dart`、`rule_share_e2e_test.dart`（新） | 7 + 5 + 1 项 |

---

## 十一、测试与结果

```
server> node --test test/rule-sharing.test.mjs   → tests 5, pass 5
server> npm test                                  → tests 84, pass 84, fail 0（基线 78；本任务新增 5，另 1 项为并发任务新增）
app_flutter> flutter analyze（只分析本任务 5 个新文件） → No issues found!
app_flutter> flutter analyze                      → 146 issues（全部为 info；本任务文件 0 条，见下）
app_flutter> flutter test                         → +456 ~6: All tests passed!（基线 444 / 5；本任务新增 12 项通过、端到端 1 项默认跳过）
端到端：server> node tool/rule-share-e2e-server.mjs → <临时目录>\e2e.json
       app_flutter> $env:TTM_RULE_SHARE_E2E_CONFIG=…; flutter test test/rule_share_e2e_test.dart → +1: All tests passed!
       结束后在临时目录创建 stop 文件，服务停止并删除临时目录（核对 Test-Path 为 False）
app_flutter> flutter build windows --release "--dart-define=TTM_CLOUD_URL=https://api.teacherdesk.top"
       → √ Built build\windows\x64\runner\Release\teacher_time_manager.exe
```

服务端测试覆盖：

| 测试 | 覆盖 |
|---|---|
| 分享码与有效期 | 2000 个码不重复且符合字母表；格式化、容错输入、非法输入；7 天、长期、指定日期（北京时间当天结束），非法天数、过去日期、不存在的日期、超过 10 年、空值 |
| 发布与读取 | 未登录 / 无效令牌 401；带 `params`、`lessons` 400 且不写库；存规范化文本、摘要与引擎一致、只含规则包字段；读取字段集合固定、不含分享者账号 ID / 手机号 / 姓名；容错输入读取；会员到期 `canRecord` 为假但仍可读取；导入次数同一账号一次、分享者不计；官方包、`source: official`、`official.` 前缀都是 `E_IMPERSONATION`；缺测试 `E_GATE`、无法解析 422、超 256 KB 413、非法有效期 400 |
| 有效期、新版本、撤销 | 过期 410 与到期日文字、过期不能确认导入；他人不能改（404）；指定日期延长、改长期；状态接口；他人不能发新版本；同版本、换 ID 的新版本 422；新版本后读取与状态为 1.0.1、旧版本确认 409、同一账号不重复计数；版本历史只追加；撤销后 410、状态不给版本、不能延期 / 新版本 / 再撤销；不存在与格式错误的提示；事件序列 |
| 限制 | 同时有效数量、24 小时新建、24 小时新版本；不存在的码单独限流；读取限流按账号、另一账号不受影响、窗口过后恢复；状态查询超过 100 个码 400 |
| 后台 | 未登录 401；列表含分享者与导入次数；按分享码、手机号查询；详情内容与读取一致；错误 CSRF / 跨站 / 外部 Origin 403、无会话 401、缺原因 400；操作日志失败回滚且分享仍可读；成功下架写日志（操作人、目标、原因）；重复下架 409；下架后读取 410、分享者看到原因、不能延期 / 新版本；触发器禁止恢复；按状态筛选；事件记录；页面引用独立脚本，脚本无 `on*=`、`style=`、`eval`、`new Function` |

客户端测试覆盖：分享码规范化与服务端一致、有效期 JSON 与显示；四道把关与回译、单节课试算 150.00、加入后 `source='share'` 与分享码、重复加入不新增；官方包被拒且不写库；ID 冲突改用新 ID；只读时可检查、可试算、不能加入；D55 不支持时原因相同；新版本提示（过期、撤销不提示）、升级导入、机构切换沿用参数且金额不变。界面：D55 下入口置灰与原因、未登录提示、导入对话框全流程（预览、把关、试算 80.00、加入、导入确认、新建机构为规则模式且来源为非官方）、只读时加入按钮禁用但能试算、分享只上传规则包内容并显示分享码与到期日。

关于 `flutter analyze` 的 146 条：比基线多 1 条，按文件分组后本任务 5 个文件都是 0 条，增加的一条在并发任务改动的文件中（`tutoring_page.dart` 等，不属于本任务）。全量 `flutter test` 第一次运行时 `cloud_workspace_test.dart` 加载失败，单独运行与再次全量运行均通过，属于并发代理同时改文件造成的编译时机问题。服务端本次未见引擎产物新鲜度失败（任务 14 重建期间可能出现，属于并发原因）。

**实际运行版本**：构建时用户的测试版（PID 29508，20:10 启动）正在运行，按要求没有结束、也没有启动新版本。构建成功，`data\app.so` 更新为 20:42；本任务的界面尚未接入任何页面（等待协调方按第九节接线），所以当前运行版本里看不到分享入口。接线后再构建，退出旧进程并用 `启动桌面测试版.vbs` 打开即可验证；实库账号连接的正式服务器尚未声明框架结构，入口会按 D55 置灰并显示原因。

---

## 十二、待确认问题与遗留风险

### 待确认问题（第一轮提出；用户已于 2026-11-05 全部答复，落实见第十三节）

1. 未开通会员时能否保存到「我的规则包」→ **允许保存和试算，不能绑定机构、不能记课**。
2. 发布分享是否要求会员 → **保持不要求**。
3. 修改有效期能否缩短 → **保持允许**（任意未来时间或长期有效）。
4. 转分享 → **保持允许**。

修订后待确认问题：无。

### 遗留风险

- 导入时如果本账号已有同 ID 的另一份规则包，按身份规则改用新 ID 保存；之后该分享的新版本仍会按原 ID 比较，可能再次以新 ID 保存，机构切换提示只针对本机同 ID 的旧版本。属于少见情况。
- 导入次数统计依赖客户端调用导入确认；统计失败不影响本机保存。
- 后台列表在内存中按状态筛选，分享记录达到数万条后需要改为 SQL 分页。
- `server/deploy/` 中按文件名列清单的旧脚本不会带上新文件 `rule-sharing.mjs`、`admin-rule-shares.js`（`Dockerfile` 复制整个 `src/` 会带上）。
- 投稿（分享者申请转为官方规则包）不在本任务范围。
- 本任务未在 `docs/agent-work/README.md` 登记（按指令不改该文件）。

---

## 十三、修订记录（2026-11-05，按第十二节答复）

### 13.1 用户决定

| # | 问题 | 决定 | 落实 |
|---|---|---|---|
| 1 | 未开通会员 | 允许把分享的规则包存入「我的规则包」并试算；不能绑定机构、不能记课（D12） | 见 13.2～13.4 |
| 2 | 发布分享是否要求会员 | 保持不要求 | 无改动 |
| 3 | 有效期能否缩短 | 保持允许 | 无改动 |
| 4 | 转分享 | 保持允许 | 无改动 |
| — | 入口接线 | 协调方已在机构面板接入「规则包分享」（受 D55 控制）与 `RuleShareUpdateNotice` | 本任务未改该文件 |

### 13.2 只读期间的单表写入例外（`RuleSharingService._insertSharedPackage`）

会员到期时资料库为只读（`cloud_gate.dart` 按 `membership.canWrite` 设置 `PRAGMA query_only`，写入口统一由 `write_access.dart` 的 `assertDatabaseWritable` 拒绝）。分享导入是唯一例外，范围限定如下：

1. **只在只读原因是会员时放行**：以服务器读取分享时返回的 `canRecord` 为准（`canSaveShare = !readOnly || !share.canRecord`）。服务器说是会员、本机却只读，说明只读来自同步状态（缓存查看、冲突、恢复中等），一律拒绝，提示 `readOnlyDataMessage`（错误码 `READ_ONLY`）。
2. **有未处理的同步冲突时拒绝**。
3. **只执行一条固定的 INSERT**：方法不接受任意 SQL 或回调，只插入这一行 `user_rule_packages`（来源 `share`）。
4. **核对触发器**：`user_rule_packages` 上只允许迁移 050 的两个不可变保护触发器（只拦 UPDATE / DELETE）和 `RecordSyncStore` 的三个同步捕获触发器；出现其他触发器拒绝写入。
5. **核对行数**：在保存点内比较 `total_changes()`（含触发器写入）与 `sync_journal` 行数，本次只能是「1 行规则包 + 至多 1 行同步捕获」；不符则回滚并抛错。
6. **同步执行、立即恢复**：`query_only` 只在这一段同步代码中关闭（sqlite3 同步接口、没有 `await`，界面和同步定时器无法插入其他写入），`finally` 中恢复为 `ON`。

绑定与记课：新增 `requireRecording()`；`RuleSharingService.createInstitution`、`applySwitch` 先检查，只读时抛「开通会员后可用于记课」。原有记课、改参数、建机构路径仍受只读拦截（任务 10 的 `_requireWritable` 与 `assertDatabaseWritable`），本任务没有放宽。

### 13.3 同步行为（不阻塞队列、不重试）

- 保存时同步捕获触发器在 `sync_journal` 记下这一行。
- 非会员期间 `cloud_gate` 的 `syncRecords` 在 `membership.canWrite` 为假时**跳过推送**（只拉取），所以不会收到服务器的 403，也没有重试循环；拉取照常进行。这一行从未推送，不会与云端冲突。
- 重启时 `cloud_gate` 清空日志后用 bootstrap 对账：本机多出、云端没有的这一行按「本机修改」重新排队，不记冲突（基准包中没有该行），所以跨重启仍保留在本机队列中。
- 会员开通后（`canWrite` 为真）下一次同步把它连同其他本机修改一起推送；其他设备随后拉取到。
- 端到端测试在真实服务器上核对：会员到期账号保存后队列中只有这一行；即使强行推送，服务器返回 403 且本机待提交组保留；兑换授权码后同一操作推送成功，另一台设备 bootstrap 拿到该版本与分享码。

### 13.4 界面

导入对话框：

| 情况 | 提示 | 「加入我的规则包」 | 「新建机构」「切换」 |
|---|---|---|---|
| 会员 | — | 可用 | 可用 |
| 未开通会员（`canRecord` 为假或本机只读且服务器确认非会员） | 「会员未开通或已到期：可以加入我的规则包并试算，开通会员后可用于记课。」 | 可用（只读期间走 13.2 的例外） | 禁用，按钮文字为「新建机构（开通会员后可用于记课）」「开通会员后可用于记课」 |
| 只读但服务器确认是会员（同步原因） | 「当前资料为只读……」 | 禁用 | 禁用 |

加入成功的提示末尾追加「开通会员后可用于记课」。

### 13.5 改动文件（修订）

| 文件 | 改动 |
|---|---|
| `app_flutter/lib/domain/salary_framework/rule_sharing.dart` | `ruleShareMemberRecordingMessage`；`canSaveShare`；只读期间的单表写入例外；`requireRecording`、`createInstitution`；`applySwitch` 先检查 |
| `app_flutter/lib/modules/tutoring/ui/rule_share_dialogs.dart` | 未开通会员可加入；新建机构与切换禁用并显示原因；同步原因只读时的提示 |
| `app_flutter/test/rule_sharing_test.dart` | 改写会员到期用例；新增「例外的拒绝条件」用例 |
| `app_flutter/test/rule_share_ui_test.dart` | 改写非会员界面用例；新增同步原因只读用例 |
| `app_flutter/test/rule_share_e2e_test.dart`、`server/tool/rule-share-e2e-server.mjs` | 增加会员到期账号（附授权码）与 13.3 的同步流程 |

### 13.6 修订后的验证

```
app_flutter> flutter analyze（本任务 5 个文件） → No issues found!
app_flutter> flutter analyze                     → 146 issues（本任务文件 0 条；与上一轮相同）
app_flutter> flutter test test/rule_sharing_test.dart test/rule_share_ui_test.dart → +14: All tests passed!
app_flutter> flutter test                        → +468 ~6 -1（唯一失败为任务 14 的 ai_rule_authoring_test.dart 编译错误：
              第 64 行 '"$schema"' 未转义，报 Undefined name 'schema'；属于并发任务进行中的文件，本任务未改）
端到端：node tool/rule-share-e2e-server.mjs + flutter test test/rule_share_e2e_test.dart → +1: All tests passed!（临时目录已删除）
server> npm test                                 → tests 84, pass 84, fail 0
```

新增 / 改写的测试覆盖：

- 会员到期（只读）时保存成功：`query_only` 写后仍为 ON；只有 `user_rule_packages` 与 `sync_journal` 各多 1 行，其他所有表行数不变；队列中只有这一张表；只读期间其他表的写入仍被拒绝；新建机构与 `requireRecording` 抛「开通会员后可用于记课」，机构表不变。
- 拒绝条件：服务器确认是会员但本机只读（同步原因）；有同步冲突；规则包表上有未知触发器；冒用同步触发器名称夹带对其他表的写入时行数不符，整体回滚、恢复只读、其他表不变。
- 界面：非会员可试算、可加入（只读不变、导入确认已调用）、新建机构按钮禁用并显示原因；同步原因只读时加入按钮禁用并提示只读。
- 端到端：见 13.3。
