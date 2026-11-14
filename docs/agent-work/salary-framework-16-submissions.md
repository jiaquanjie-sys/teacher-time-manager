# 任务 16（第一部分）：规则包投稿审核 · 工作记录

| 项 | 内容 |
|---|---|
| 日期 | 2026-11-05 |
| 依据 | 方案（第七版）第八节第一部分（投稿）、第十节、第十三节、第十四节（投稿审核）；决策 D3、D46～D48、D53、D60；任务 05、09、10、14、15 工作记录 |
| 范围 | 只做任务 16 第一部分（投稿审核，第 1～4 条）。**第二部分（旧算法移除）没有做** |
| 新增文件 | 服务端模块、后台页面脚本、服务端测试、客户端领域服务、客户端界面、客户端测试（第十一节） |
| 未改动 | `server.mjs`、`admin-web.mjs`、`admin.html`、`admin-app.js`、`admin-style.css`、`rule-catalog-store.mjs`、`admin-rules.mjs`（任务 11 并发修改中，接线由协调方按第九节加入）；`packages/salary_rules`、迁移、`sync-schema`、客户端数据库、`institution_salary_panel.dart`、方案文档、`docs/agent-work/README.md`（按指令不登记）；未打包、未发布、未部署、未生成密钥 |
| 结果 | 服务端新增 6 项测试全部通过；全量 90 项中 89 项通过，唯一失败来自任务 11 的结构 52（第十二节）。客户端新增 10 项测试全部通过；`flutter analyze` 145 条与基线相同，新文件 0 条 |
| 修订 | 2026-11-05 按用户对第十三节五个问题的答复修订：新增投稿者撤回（第 2 条）、采纳后提示改用官方规则包（第 4 条）；第 3 条（采纳时新建建议的机构）与现有官方草稿和发布流程冲突，未实现，待确认，见第十四节 |
| 再修订 | 2026-11-05 协调方决定按方案 A 实现第 3 条（允许本任务改 `rule-catalog.mjs` 两处）；撤回的投稿继续计入 24 小时与累计次数。见第十五节 |

---

## 一、结果摘要

1. 用户可以把「我的规则包」中的一份规则包投稿为官方规则包：填写说明，选择对应的官方机构，或建议新增机构。服务器只接收规则包本身、说明和对应机构，带参数、课时等其他字段直接拒绝。
2. 投稿先过**投稿模式**把关（格式、测试与覆盖、中文回译、平台语义测试集，必须有 `semanticParams`，D47）。不通过的不能投稿，并给出可复制给 AI 的中文原因；冒充官方的规则包同样拒绝。客户端在提交前用本机引擎执行同一检查。
3. 状态：已提交（`submitted`）→ 审核中（`in_review`）→ 已驳回（`rejected`，原因必填，投稿者可见）或已采纳（`accepted`）。投稿者在客户端「规则包投稿」中看到状态与结果；有结果、尚未查看时显示通知，点「知道了」后标记已读（没有邮件）。
4. 后台「投稿审核」页：队列、详情（规则包全文、投稿说明、投稿者、对应机构、投稿模式检查结果与中文回译）、开始审核（重新检查）、重新检查、试算器、生成官方草稿、采纳并发布、驳回。
5. 采纳时**复用官方规则包原有流程**：先用**新的官方 ID** 生成官方草稿（`catalog.saveDraft`，官方模式检查），再发布（`catalog.publish`：重新检查、规范化、签名、自检验签）。投稿内容和投稿者本机的规则包都不改变。服务器没有配置签名密钥时，发布按原有逻辑返回 409 `E_SIGNING_KEY_MISSING`，投稿保持审核中。
6. 每个写操作都在 `BEGIN IMMEDIATE` 事务中同时写业务数据与操作日志；生成草稿、发布与投稿状态变化在**同一个事务**中提交（第五节）。
7. 每个账号的投稿有数量与频率限制（第七节）。
8. D55：服务器没有声明规则框架时，客户端投稿入口置灰并显示与规则机构入口相同的原因；服务器支持框架但没有投稿接口时提示「云端服务暂不支持规则包投稿，升级后可用」。

---

## 二、流程

### 2.1 投稿者（客户端）

1. 机构面板 →「投稿为官方」（接线见 9.6）→ 投稿中心：列出「我的规则包」（自制、导入、分享来的版本），每项显示是否已投稿及状态，「投稿为官方」按钮。
2. 投稿对话框：自动用本机引擎执行投稿模式检查。
   - 通过：显示「本机投稿检查已通过」和可展开的中文回译。
   - 不通过：显示原因（例如缺少 `semanticParams`），提交按钮不可用，并提示把说明交给 AI 修改后重新导入。
3. 选择对应机构：下拉框列出启用中的官方机构（来自服务器）；或选「目录中没有，建议新增机构」并填写名称。填写投稿说明（必填，最多 2000 字）。
4. 「提交投稿」：只上传 `user_rule_packages.content`（规范化文本）、说明和机构。成功后显示「已投稿，等待管理员审核」。
5. 「我的投稿」列出状态、对应机构、投稿日期；驳回时显示原因，采纳时显示官方规则包 ID 与版本。有结果尚未查看的显示「新」标记和「知道了」。
6. 机构面板上的 `RuleSubmissionNotice` 显示未读结果，例如「你的投稿「…」1.0.0 已被采纳，管理员已发布为官方规则包 official.… 1.0.0」。

### 2.2 管理员（后台）

1. 「投稿审核」默认列出待处理（已提交、审核中）的投稿；可按投稿 ID、规则包 ID / 名称、投稿者手机号 / 姓名 / 账号 ID、官方 ID 查询，按状态筛选，每页 50 条。
2. 「审核详情」：投稿说明、投稿者、对应机构、审核人；投稿模式检查的各道结果、问题列表、可复制给 AI 的说明、中文回译；规则包全文；操作记录。
3. 「开始审核」：用当前引擎重新执行投稿模式检查，状态改为审核中，记录审核人。
4. 审核中：
   - 「重新检查」：重新执行投稿模式检查并保存结果。
   - 「试算」：用投稿内容按 `month`、`session` 等任意阶段试算（复用官方试算器，不写库）。
   - 「生成官方草稿」：选择官方机构，填写新的官方 ID（`official.` 开头）、版本号（默认沿用投稿版本）、可选的名称与版本说明 → 显示官方模式检查结果。可以重复生成；改了 ID 或版本号时替换原草稿。建议新增机构的投稿，需先在「官方机构」页新增机构。
   - 「采纳并发布」：选择可选更新或必须更新、填写发布说明 → 发布并采纳。
   - 「驳回」：填写原因（投稿者可见）；已生成、仍是草稿的官方版本一并删除。
5. 采纳后，新的官方规则包出现在「规则包」页和客户端官方目录中，与后台直接上传的官方规则包完全相同（签名、下架、补签、必须更新分配、使用人数都照常）。

---

## 三、数据表（服务端，`installRuleSubmissions` 安装步骤，`CREATE IF NOT EXISTS`，只新增）

需在 `installRuleCatalog` 之后执行（外键引用 `official_institutions`）。没有客户端迁移。

### 3.1 `rule_submissions`

| 列 | 说明 |
|---|---|
| `id` | UUID |
| `user_id` | 投稿者；`users` 外键 `ON DELETE CASCADE`（注销账号时随之删除） |
| `package_id`、`version`、`name` | 投稿规则包的原 ID、版本与名称 |
| `content`、`content_hash` | 引擎规范化文本与 SHA-256（与客户端 `user_rule_packages` 的摘要相同） |
| `computation_digest` | 金额算法摘要，后台用来核对官方版本与投稿的金额算法一致 |
| `description` | 投稿说明（NFC，保留全角标点与换行） |
| `official_institution_id` / `proposed_institution` | 对应的官方机构，或建议新增的机构名称，二选一（CHECK 约束） |
| `status` | `submitted` / `in_review` / `rejected` / `accepted` |
| `reject_reason`、`reviewer`、`decided_at` | 驳回原因（驳回时必填）、审核人、结案时间 |
| `official_package_id`、`official_version` | 挂在投稿上的官方草稿 / 已发布版本（采纳时必填） |
| `report`、`checked_at` | 最近一次投稿模式检查报告与时间 |
| `created`、`updated`、`seen_at` | 时间；`seen_at` 为投稿者查看结果的时间 |

触发器：

- `rule_submissions_content_fixed`：投稿者、规则包 ID、版本、名称、内容、摘要、说明、对应机构、创建时间**任何时候都不能修改**。
- `rule_submissions_decided_final`：已驳回、已采纳的投稿，状态、原因、审核人、官方版本、检查报告、结案时间都不能再改；只允许更新 `seen_at`。

### 3.2 `rule_submission_events`

`(id, submission_id, action, actor, note, created)`；`action` 为 `submit` / `review` / `recheck` / `prepare` / `accept` / `reject`；只能追加（触发器禁止 UPDATE），随投稿级联删除。投稿者的操作记为 `submitter`，管理员记管理员账号名。

---

## 四、接口

### 4.1 客户端（需要登录；错误带 `code`）

| 方法与路径 | 请求 | 说明 |
|---|---|---|
| `GET /v1/rule-submissions` | — | `{format:"ttm-rule-submissions-v1", rows, institutions:[{id,name}], limits:{pending, perDay, total}}`；`rows` 每项：`id, packageId, version, name, contentHash, status, description, institution{id,name}\|null, proposedInstitution, rejectReason?, officialPackage?{id,version}, created, updated, decidedAt, unseen`。不回传规则包全文，不返回审核人 |
| `POST /v1/rule-submissions` | `{content, description, officialInstitutionId?, proposedInstitution?}` | 投稿，201。请求体上限 1 MB，规则包不超过 256 KB |
| `POST /v1/rule-submissions/<id>/seen` | `{}` | 标记审核结果已读；只能标记自己的投稿 |

错误码：`E_SUBMISSION_FIELDS`（多余字段，400）、`E_IMPERSONATION`（422）、`E_GATE`（422，附中文原因）、`E_SIZE`（413）、`E_SUBMISSION_DUPLICATE`（同一内容正在审核或已被采纳，409）、`E_SUBMISSION_LIMIT` / `E_SUBMISSION_RATE`（429）、`E_SUBMISSION_NOT_FOUND`（404）。

### 4.2 后台（`/admin/api/rules/submissions*`，复用后台登录、CSRF、`Sec-Fetch-Site` 与 `Origin` 检查）

| 方法与路径 | 作用 | 操作日志 action |
|---|---|---|
| `GET submissions?q=&status=&page=` | 队列；`status` 可为 `open`（待处理）或四种状态之一，留空为全部 | — |
| `GET submissions/detail?id=` | 详情：内容、检查报告、事件、挂着的官方版本（`catalog.getPackage` 的结果：状态、官方模式检查报告、签名等） | — |
| `POST submissions/review {id}` | 开始审核（先重新检查） | `review-rule-submission` |
| `POST submissions/recheck {id}` | 重新执行投稿模式检查 | `recheck-rule-submission` |
| `POST submissions/trial {id, stage, input, params?}` | 试算（不写库） | — |
| `POST submissions/prepare {id, officialInstitutionId, packageId, version?, name?, notes?}` | 生成官方草稿 | `save-rule-draft` + `prepare-rule-submission`（同一事务） |
| `POST submissions/accept {id, updatePolicy, note?}` | 采纳并发布 | `publish-rule-package` + `accept-rule-submission`（同一事务） |
| `POST submissions/reject {id, reason}` | 驳回（原因 1～500 字） | `reject-rule-submission` |

这些路径以 `/admin/api/rules/` 开头，沿用后台对规则路径 1 MB 的请求体上限。

---

## 五、采纳 → 发布的路径

### 5.1 生成官方草稿

1. 校验：投稿处于审核中；官方 ID 符合 `official(.段)+`、不超过 128 字符；版本号为三段式；名称可选。
2. **新 ID 检查**（事务外先查一次，事务内再查一次）：`rule_packages` 中已有该 ID 的任何行，除非都是本投稿自己挂着的草稿，否则 409 `E_SUBMISSION_ID_TAKEN`；另一份未结案或已采纳的投稿挂着同一 ID 也拒绝。
3. 改写身份：`rewriteOfficialIdentity` 逐字扫描规范化文本的顶层成员，只替换 `id`、`source`（改为 `official`）、可选的 `version` 与 `name`，其余成员按原文逐字保留（不经过 `JSON.parse` 再序列化，避免改变超出双精度的十进制数字）。自定义字段的稳定 ID 随新官方 ID 换到新命名空间（D34），新官方包没有任何用户数据，不受影响。
4. 调用 `catalog.saveDraft({officialInstitutionId, text, notes, replace?})`：官方模式检查（格式、身份、测试与覆盖、回译、语义测试集）。`replace` 用于改了 ID 或版本号时删除原来挂着的草稿。
5. 关联：把包装过的 `ctx` 传给 `saveDraft`——`alive` 在事务开头再次核对投稿状态与新 ID；`audit` 收到 `save-rule-draft` 时，在**同一事务**中把草稿挂到投稿上、追加 `prepare` 事件、写 `prepare-rule-submission` 日志。规则包无法加载等情况下 `saveDraft` 不保存，也就不会挂上。

### 5.2 采纳并发布

1. 投稿必须处于审核中，且挂着官方版本。
2. 挂着的版本是草稿：调用 `catalog.publish({id, version, updatePolicy, note})`，即原有发布流程（重新检查含语义测试集、规范化、摘要、Ed25519 签名、自检验签）。同样包装 `ctx`：`alive` 核对投稿仍在审核中、挂的版本未变；`audit` 收到 `publish-rule-package` 时在**同一事务**中把投稿改为已采纳、追加 `accept` 事件、写 `accept-rule-submission` 日志。任何一步失败（包括日志写入失败）整体回滚：规则包仍是草稿，投稿仍在审核中（已测试）。
3. 挂着的版本已在「规则包」页单独发布：只在本模块事务中记录采纳（日志注明「该版本已在「规则包」页发布」）。
4. 挂着的版本已被删除或改了版本号：409，提示重新生成草稿；已下架：409。
5. **没有签名密钥**：`catalog.publish` 先检查签名器，返回 409 `E_SIGNING_KEY_MISSING`「服务器尚未配置规则签名密钥（TTM_RULE_SIGNING_KEY_FILE）……」，不进入事务；投稿保持审核中、草稿不变、没有任何发布或采纳日志（已测试）。生产密钥的配置步骤见 `server/README-admin.md`「规则签名密钥」。

### 5.3 原用户包不变

- 服务器从不修改 `rule_submissions.content`（触发器保证），测试核对采纳后内容、摘要、原 ID 与投稿时逐字相同。
- 投稿者本机的 `user_rule_packages` 从不被服务器触碰；投稿者的机构继续使用自己那份规则包，不会自动换成官方包。
- 测试核对：官方版本 `source=official`、ID 为新官方 ID，**金额算法摘要与投稿相同**；客户端官方目录列出该版本，按版本下载后用发布密钥验签通过。

---

## 六、审计

| 步骤 | 记录 |
|---|---|
| 投稿 | `rule_submission_events.submit`（投稿者） |
| 开始审核 / 重新检查 | 事件 + 后台日志 `review-rule-submission` / `recheck-rule-submission`，备注含检查是否通过 |
| 生成官方草稿 | 原有 `save-rule-draft` + 事件 `prepare` + `prepare-rule-submission`（备注：官方版本与检查结论），同一事务 |
| 采纳 | 原有 `publish-rule-package`（更新策略、摘要、密钥 ID）+ 事件 `accept` + `accept-rule-submission`（备注：官方 ID@版本、更新策略），同一事务 |
| 驳回 | 事件 `reject` + `reject-rule-submission`（备注：原因；如删除了草稿，注明删除的版本） |

所有后台写操作都在事务内先调用 `alive()` 确认管理员会话仍有效（检查耗时较长，期间会话可能失效）。

---

## 七、限制（`defaultSubmissionLimits`，`createRuleSubmissions({limits})` 可调）

| 项 | 初值 | 超限 |
|---|---|---|
| 同时待处理（已提交、审核中） | 3 | 429 `E_SUBMISSION_LIMIT` |
| 24 小时内新投稿 | 5 | 429 `E_SUBMISSION_RATE` |
| 账号累计投稿 | 50 | 429 `E_SUBMISSION_LIMIT` |
| 每 15 分钟提交投稿（含未通过检查的提交，限制引擎负载） | 10 | 429 |
| 每 15 分钟查看我的投稿 / 标记已读 | 120 | 429 |

数量与 24 小时频率在事务内按数据库统计；15 分钟窗口沿用 `server.mjs` 的按账号内存限流（`rate`）。同一内容正在审核或已被采纳时不能重复投稿；被驳回后可以重新投稿。

---

## 八、后台「投稿审核」页面

- 脚本 `server/src/admin-rule-submissions.js`（由 `/admin/rule-submissions.js` 提供），复用 `admin-app.js` 与 `admin-rules.js` 的工具函数（`api`、`table`、`row`、`escape`、`date`、`pager`、`message`、`run`、`pre`、`problemsHtml`、`trialHtml`、`trialTemplates`、`parseJson`、`reasonPrompt`、`rulePolicy`、`ruleStatus`），必须在这两个脚本之后加载。
- 事件处理全部在脚本中赋值；按钮用 `data-submission-view` 和元素 ID，不与 `admin-app.js` 全局点击处理用到的 `data-*` 冲突；没有内联脚本、`on*=`、`style=`、`eval`、`new Function`（测试静态检查）。所有输出转义。
- 采纳前有确认框（更新策略与「发布后不能修改」）；驳回用必填原因输入框。

---

## 九、接线（由协调方加入；本任务没有改这些文件）

### 9.1 `server/src/server.mjs`

```js
import { installRuleSubmissions, createRuleSubmissions, createRuleSubmissionRoutes } from './rule-submissions.mjs';

// createService 的参数中增加：ruleSubmissionLimits = {}
// ruleSubmissionLimits：覆盖 rule-submissions.mjs 的 defaultSubmissionLimits（投稿数量、频率）。

// installRuleSharing(db); 之后：
  installRuleSubmissions(db);

// const ruleSharing = createRuleSharing(...); 之后，并把 ruleSubmissions 传给后台：
  const ruleSubmissions = createRuleSubmissions({ db, clock, engine: ruleEngine, catalog: ruleCatalog, rate, limits: ruleSubmissionLimits });
  const ruleSubmissionRoutes = createRuleSubmissionRoutes(ruleSubmissions);
  const adminHandler = createAdminHandler(db, clock, updates, { ruleCatalog, ruleSharing, ruleSubmissions });

// 请求处理中，rate(`user:${id}`, 300); 之后（例如紧挨 `const share = /^\/v1\/rule-shares…/` 之前）：
      // Rule package submissions: owner only; content limited to the package itself.
      const submission = await ruleSubmissionRoutes({ path, method: req.method, userId: id, body: maximum => authenticatedBody(req, maximum) });
      if (submission !== undefined) return send(submission.status, submission.body);
```

可选：`createService` 的返回值加上 `ruleSubmissions`，便于以后的 HTTP 测试。错误响应已有的 `E_` 错误码附带逻辑无需改动。

### 9.2 `server/src/admin-web.mjs`

```js
import { createRuleSubmissionAdminRoutes } from './rule-submissions.mjs';

export function createAdminHandler(db, clock, updates, { ruleCatalog = null, ruleSharing = null, ruleSubmissions = null } = {}) {
  // …
  const ruleRoutes = createRuleAdminRoutes(ruleCatalog, ruleSharing);
  const submissionRoutes = createRuleSubmissionAdminRoutes(ruleSubmissions);

// assets 中增加：
  '/admin/rule-submissions.js': ['admin-rule-submissions.js','text/javascript'],

// 把原来的 ruleRoutes 调用改为（投稿路由必须在 ruleRoutes 之前：ruleRoutes 对不认识的 /admin/api/rules/* 返回 404）：
      const routeInput = { path, method: req.method, url, body, ctx: { actor: session.username, audit: (action,target,note) => audit(session.username,action,target,note), alive } };
      const submissionResult = await submissionRoutes(routeInput);
      if (submissionResult !== undefined) return send(200,submissionResult);
      const ruleResult = await ruleRoutes(routeInput);
      if (ruleResult !== undefined) return send(200,ruleResult);
```

请求体上限无需改：路径以 `/admin/api/rules/` 开头，已是 1 MB。

### 9.3 `server/src/admin.html`

- `<head>` 中、`/admin/rule-shares.js` 之后：`<script src="/admin/rule-submissions.js" defer></script>`
- 导航「分享管理」之后：`<button data-view="rule-submissions">投稿审核</button>`

### 9.4 `server/src/admin-app.js`

```js
// render() 中，在 view.startsWith('rule-') 分支之前：
  if(view==='updates'){ await renderUpdates(); }else if(view==='rule-submissions'){ await renderRuleSubmissions(current,version); }else if(view.startsWith('rule-')){ await renderRules(current,version); }else if(view==='overview'){

// 操作日志 labels 中增加：
'review-rule-submission':'开始审核投稿','recheck-rule-submission':'重新检查投稿','prepare-rule-submission':'投稿生成官方草稿','accept-rule-submission':'采纳投稿','reject-rule-submission':'驳回投稿'
```

`renderRuleSubmissions` 自己设置标题「投稿审核」。`admin-style.css` 无需改动（只用已有样式类）。

### 9.5 `server/README-admin.md`（建议增加一节）

「规则包投稿」：说明投稿模式检查、状态、采纳流程（新官方 ID → 草稿 → 发布，需要签名密钥）、驳回、限制和三个客户端接口，可直接取本记录第二、四、五、七节。

### 9.6 客户端 `app_flutter/lib/modules/tutoring/ui/institution_salary_panel.dart`

```dart
import 'package:teacher_time_manager/modules/tutoring/ui/rule_submission_dialogs.dart';

// 标题行 Wrap 中，「规则包分享」按钮之后：
Tooltip(
  message: rulesSupported ? '' : rulesUnsupportedReason,
  child: TextButton.icon(
    onPressed: rulesSupported
        ? () async {
            await showRuleSubmissionCenter(context, widget.service.repo.db);
            widget.onChanged();
          }
        : null,
    icon: const Icon(Icons.outbox_outlined),
    label: const Text('投稿为官方'),
  ),
),

// 不支持时的说明文字改为：
'「加入官方机构」「新建规则机构」「规则包分享」「投稿为官方」「计薪组」：$rulesUnsupportedReason'

// RuleShareUpdateNotice 之后：
if (rulesSupported) RuleSubmissionNotice(db: widget.service.repo.db),
```

如需从分享中心的「我的规则包」直接投稿某一项：`showRuleSubmitDialog(context, db, package)`（`package` 为 `UserRulePackage`）。

---

## 十、客户端

文件：

- `lib/domain/salary_framework/rule_submissions.dart`：`RuleSubmissionClient`（`mine` / `submit` / `markSeen`，用现有 `CloudClient`）、`RuleSubmissionSummary`、`RuleSubmissionList`、`RuleSubmissionFailure`（404「接口不存在」→ `unsupported`）、`RuleSubmissionService`（D55 判定、可投稿的规则包、本机投稿模式检查、按内容摘要找到某个本机规则包的投稿记录）。
- `lib/modules/tutoring/ui/rule_submission_dialogs.dart`：`showRuleSubmissionCenter`、`showRuleSubmitDialog`、`RuleSubmissionNotice`。

D55 与可用性：

| 情况 | 表现 |
|---|---|
| 服务器未声明规则框架（`RulesInstitutionService.frameworkSupported` 为假） | 入口置灰，显示 `rulesUnsupportedReason`，与规则机构、分享入口相同 |
| 未登录云端账号 | 「请登录云端账号后使用规则包投稿」 |
| 服务器支持框架但没有投稿接口 | 「云端服务暂不支持规则包投稿，升级后可用」 |
| 通知组件不可用或请求失败 | 不显示 |

客户端没有新表，也没有写本机数据库：投稿只读取 `user_rule_packages`。投稿**不要求会员**（与 D60「发布分享不要求会员」一致，见第十三节问题 1）。

---

## 十一、改动文件

| 文件 | 说明 |
|---|---|
| `server/src/rule-submissions.mjs`（新） | 安装步骤（两张表与触发器）、投稿、我的投稿、标记已读、后台队列 / 详情 / 开始审核 / 重新检查 / 试算 / 生成官方草稿 / 采纳 / 驳回、身份改写、客户端与后台路由表 |
| `server/src/admin-rule-submissions.js`（新） | 后台「投稿审核」页面脚本 |
| `server/test/rule-submissions.test.mjs`（新） | 6 项测试 |
| `app_flutter/lib/domain/salary_framework/rule_submissions.dart`（新） | 客户端接口、模型与本机检查 |
| `app_flutter/lib/modules/tutoring/ui/rule_submission_dialogs.dart`（新） | 投稿中心、投稿对话框、结果通知 |
| `app_flutter/test/rule_submission_test.dart`（新） | 10 项测试 |
| `docs/agent-work/salary-framework-16-submissions.md`（新） | 本记录 |

---

## 十二、测试与结果

```
server> node --test test/rule-submissions.test.mjs → tests 6, pass 6, fail 0
server> npm test                                   → tests 90, pass 89, fail 1（基线 84 + 本任务 6）
app_flutter> flutter analyze lib/domain/salary_framework/rule_submissions.dart lib/modules/tutoring/ui/rule_submission_dialogs.dart
                                                   → No issues found!
app_flutter> flutter analyze                       → 145 issues found（与基线相同；本任务文件 0 条）
app_flutter> flutter test test/rule_submission_test.dart → +10: All tests passed!
app_flutter> flutter test                          → +483 ~6 -3（本任务 10 项均通过）
```

**并发任务造成的失败（不是本任务改动）**：

- 服务端 `sync-schema.test.mjs`「headers negotiate a schema no higher than the app version whitelist」：预期 51、实际 52。`server/src/sync-schema.json` 在 21:55 新增了结构 52（`student_institution_events`，D56）与应用版本 `0.2.37`，属于任务 11 正在进行的改动，测试尚未同步。
- 客户端 `salary_framework_schema_test.dart` 三项（「a fresh database reaches schema 51…」「upgrading from schema 49…」「data packs carry framework tables…」）：预期结构 51，实际 52。原因是任务 11 在 21:55 新增了 `migrations/052_student_institution_events.sql`。

服务端测试覆盖：

| 测试 | 覆盖 |
|---|---|
| 身份改写 | 只替换顶层 `id` / `source` / `version` / `name`，18 位小数、嵌套的 `id` 与 `source`、带转义引号的字符串逐字保留；没有 `source` 时补上；6 种非法文本都返回 422 `E_REWRITE` |
| 路由表 | 只认领自己的路径（`/v1/rule-shares`、`/admin/api/rules/packages` 等返回 undefined，交给原有路由）；未知动作与方法 404；未启用时 404 |
| 完整流程（经本地包装服务器的真实 HTTP 客户端接口 + 直接调用后台函数） | 多余字段 400 且不写库；未登录 401；机构二选一、机构不存在、建议名称与官方机构别名重名（「睿学教育」→ 提示已有「睿学」）、空说明；冒充官方 422 `E_IMPERSONATION`；缺 `semanticParams` 422 `E_GATE`；保存规范化文本与摘要、说明保留全角标点与换行、检查报告含语义测试集；重复投稿 409；我的投稿只看到自己的、不含全文、带机构列表；后台队列、查询、详情与回译；未审核不能生成草稿；开始审核写日志、不能重复；试算 `month` 合计 190.00；重新检查；**已被官方包占用的 ID 409**；非官方 ID、错误版本号 400；未生成草稿不能采纳；生成草稿（官方模式四道检查通过、`source=official`、新 ID、改名、版本说明、两条日志）；改版本号重新生成替换原草稿；另一份投稿不能用同一 ID；**采纳日志写入失败时发布与采纳整体回滚**；采纳（发布日志 + 采纳日志）；客户端目录列出新官方包并验签通过；官方版本金额算法摘要与投稿相同；投稿内容不变；结案后不能再采纳 / 驳回，触发器禁止改结案状态与内容，事件只能追加；未读标记、他人不能标记（404）、多余字段 400、标记后消失；驳回原因必填、驳回删除挂着的草稿并写日志、投稿者看到原因；两份投稿的完整事件序列；注销账号时投稿与事件级联删除，官方包不受影响 |
| 没有签名密钥 | 可以生成草稿并通过检查；采纳返回 409 `E_SIGNING_KEY_MISSING`，提示 `TTM_RULE_SIGNING_KEY_FILE`；投稿仍在审核中、草稿仍是草稿、没有发布与采纳日志 |
| 限制 | 待处理上限、24 小时上限（跨天后恢复）、累计上限；15 分钟提交次数（含被拒绝的提交）超限 429；另一账号不受影响 |
| CSP | 页面脚本无 `on*=`、`style=`、`eval`、`new Function` |

客户端测试覆盖：本机投稿模式检查（通过并有回译；缺 `semanticParams` 不通过；官方包 `E_IMPERSONATION`）；摘要解析、结果文字、未读筛选；旧服务器 404 报「不支持投稿」、其他错误保留状态码、未登录提示；D55 入口置灰；未登录置灰；投稿对话框（检查通过、未选机构和说明时按钮禁用、选择机构、只上传规则包内容 + 说明 + 机构、成功提示）；建议新机构投稿；检查未通过时显示给 AI 的说明且不能提交；投稿中心（我的规则包标出已投稿状态、驳回原因、官方 ID、「知道了」标记已读）；结果通知（只显示未读、标记后消失、D55 不支持时不显示）。

**构建与实际运行版本**：本任务的界面尚未接入任何页面（等待协调方按 9.6 接线），编译时会被裁剪，构建出的程序与当前版本没有差别，因此本次没有执行 `flutter build windows`，也没有结束或启动正在运行的测试版。接线后需要构建，退出旧进程后用 `启动桌面测试版.vbs` 打开验证。实库账号连接的正式服务器尚未声明框架结构，入口会按 D55 置灰并显示原因。

---

## 十三、待确认问题与遗留风险

### 待确认问题（第一轮；用户已于 2026-11-05 答复，见第十四节）

以下几项方案没有写明，第一轮按括号中的做法实现：

1. **投稿是否要求会员**（当前不要求）：与 D60「发布分享不要求会员」一致。如需要求，只在 `submit` 中加一次 `requireMembership`。
2. **投稿者能否撤回**（当前不能）：同时待审核上限为 3 份，管理员驳回后才能腾出名额。如允许撤回，需要新增 `withdrawn` 状态和一个客户端接口。
3. **建议新增机构**（当前由管理员先在「官方机构」页手动新增，再生成草稿）：没有做「采纳时自动新建机构」，避免一次操作同时改机构目录和规则包。
4. **采纳后投稿者自己的机构**（当前不变）：投稿者的机构仍用自制规则包，不自动改为官方包，也不提示改用。是否在通知中加「改用官方规则包」入口，需要确认。
5. **官方包是否署名投稿者**（当前不署名）：官方规则包内容中的 `description` 是投稿者写的规则包说明，但不包含投稿者的姓名或账号。
6. **投稿把关的渠道**：引擎投稿模式需要一个用户渠道，这里用 `share`（与分享一致，表示「上传到服务器的用户规则包」）。各用户渠道的身份检查相同，不影响结果。

### 遗留风险

- 生产签名密钥与客户端受信任公钥尚未配置，配置前采纳会在发布这一步被拒绝（第五节第 2 部分第 5 条）。
- 管理员在「规则包」页直接编辑挂在投稿上的草稿（同 ID、同版本）后再采纳，发布的是编辑后的内容。详情页按官方版本检查报告中的金额算法摘要标出「金额算法与投稿一致 / 不同」，但不阻止发布（只改文案、修正测试等合理修改也会改变内容）。
- 后台详情调用 `catalog.getPackage`，其中统计使用人数会扫描已同步账号的修订；投稿官方版本还是草稿时数据量很小，影响不大。
- `server/deploy/` 中按文件名列清单的旧脚本不会带上新文件 `rule-submissions.mjs`、`admin-rule-submissions.js`（`Dockerfile` 复制整个 `src/` 会带上）。
- 本任务未在 `docs/agent-work/README.md` 登记（按指令不改该文件）。
- 第二部分（旧算法移除）未开始，需等兼容期结束并由用户明确指示。

---

## 十四、修订记录（2026-11-05，按第十三节答复）

### 14.1 用户决定与落实

| # | 问题 | 用户决定 | 落实 |
|---|---|---|---|
| 1 | 投稿是否要求会员 | 不要求 | 不改 |
| 2 | 投稿者能否撤回 | 可以撤回待审核、审核中的投稿；结案后不能撤回；腾出名额；写入投稿操作记录；客户端按钮需确认 | **已实现**，见 14.2 |
| 3 | 采纳时新建建议的机构 | 采纳时可勾选「同时新建建议的官方机构」，用 `rule-catalog.mjs` 原有的新建机构函数，与采纳同一事务并写日志；不勾选且目标机构不存在时拒绝采纳 | **未实现**：与现有官方草稿和发布流程冲突，需要确认做法，见 14.4 |
| 4 | 采纳后投稿者自己的机构 | 客户端提示把仍在使用投稿规则包的机构改用新的官方规则包，不自动更改；尽量复用官方更新流程 | **已实现**，见 14.3 |
| 5 | 官方包是否署名投稿者 | 不署名 | 不改 |

协调方已按第九节完成接线（`server.mjs`、`admin-web.mjs`、`admin.html`、`admin-app.js`、机构面板「投稿为官方」与 `RuleSubmissionNotice`，并新增 `server/test/rule-submission-routes.test.mjs`）。本次只改本任务自己的文件。

### 14.2 撤回（第 2 条）

- 接口：`POST /v1/rule-submissions/<id>/withdraw`，请求体 `{}`（多余字段 400）。由 `createRuleSubmissionRoutes` 处理（路由正则增加 `withdraw`），协调方已有的转发无需改动。
- 规则：只能撤回自己的投稿（他人 404）；只有已提交、审核中可以撤回，结案（已采纳、已驳回、已撤回）后 409；按「查看我的投稿」的额度限流。
- 结果：状态改为 `withdrawn`（结案，触发器禁止再改），`decided_at` 与 `seen_at` 同为撤回时间，所以不会出现「未读结果」；投稿操作记录追加 `withdraw`（操作人 `submitter`）。
- 挂在投稿上、仍是草稿的官方版本一并删除（与驳回相同），避免管理员之后在「规则包」页把投稿者已撤回的内容单独发布；删除写在撤回事件的说明中。撤回是投稿者的操作，不写后台操作日志，**不需要新增操作日志名称**。
- 与管理员并发：采纳的发布事务内会再次核对投稿仍在审核中；投稿者先撤回时采纳被拒绝（409 `E_SUBMISSION_STATE`），没有任何发布（已测试）。
- 名额：撤回后不再占用「同时待审核」名额（3 份），同一内容可以重新投稿。「24 小时 5 份」与「累计 50 份」仍把撤回的投稿计算在内，防止反复投稿、撤回占用引擎资源；如需撤回也退还这两项，请告知。
- 后台：状态与操作记录显示「投稿者已撤回」「投稿者撤回」，筛选下拉增加该状态；撤回后详情页不再出现审核操作。
- **表结构升级**：第一版的两张表把状态与动作写在 CHECK 约束中，不含撤回。`installRuleSubmissions` 启动时检测到旧表，会在一个事务中重建两张表（临时关闭外键检查，逐行复制、编号不变，复制后执行 `foreign_key_check`，再恢复外键检查），之后照常建索引与触发器。新库直接建新表；重复安装不变（已测试）。
- 客户端：「我的投稿」中未结案的投稿显示「撤回」，确认框说明「撤回后管理员不再审核，也不能恢复；需要时可以重新投稿。你自己的规则包不受影响」；状态显示「已撤回」。

### 14.3 采纳后提示改用官方规则包（第 4 条）

- 哪些机构：本机规则模式、当前绑定**非官方**规则包、规则包 ID 与投稿相同（任意版本）的机构（`RuleSubmissionService.switchCandidates`）。只在投稿已采纳时出现。
- 提示位置：
  - 机构面板通知（`RuleSubmissionNotice`）：未读的采纳结果后面加上「你的机构「…」仍在使用投稿的规则包，可以改用官方规则包（不会自动更改）」和「改用官方规则包」按钮；
  - 「规则包投稿 → 我的投稿」：已采纳且还有这类机构时，一直显示「你有 N 个机构仍在使用投稿的规则包……」和「改用官方规则包」（标记已读后也保留）。
- 改用流程 `showRuleSubmissionSwitchDialog`：列出这些机构（当前来源 → 官方 · 名称 版本）。每个机构点「改用」后打开**官方更新对话框** `RuleUpdateDialog`（与官方「可选更新」完全相同：下载并验签官方规则包、显示回译差异、沿用现有参数并用默认值预填新参数、选择「从本月 1 日起 / 从今天起」、预览金额变化后确认写入新修订）。规则包取官方目录中该官方 ID 的**最新**版本（`catalog.latest`）。
- 取不到官方规则包（未联网、目录中没有、官方规则缓存未就绪、客户端尚未配置签名公钥）时，说明原因并引导「联网后重试，或稍后在机构的「规则设置」中查看官方更新」，「改用」按钮不可用，不改动任何机构。
- 从不自动更改：用户关闭对话框或在官方更新对话框中选「暂不更新」，机构保持原规则（已测试）。
- `RuleSubmissionNotice` 新增可选参数 `onChanged`，有机构完成改用后调用。**建议协调方**在机构面板把接线改为 `RuleSubmissionNotice(db: widget.service.repo.db, onChanged: widget.onChanged)`，改用后立即刷新机构列表（不改也能用，只是列表要等下次刷新）。
- 说明：改用只改变机构的计薪规则（新增规则修订与生效事件），不改变机构身份（不会自动关联官方机构的 `official_institution_id`）。

### 14.4 第 3 条（采纳时新建建议的机构）：本轮未实现（协调方随后选定方案 A，已实现，见第十五节）

**冲突**：现有官方规则包流程要求机构先存在，且在发布事务开始之前就检查机构：

1. `catalog.saveDraft` 要求草稿所属的官方机构已存在且启用（「请选择官方机构」），`rule_packages.official_institution_id` 也有外键。所以「建议新增机构」的投稿在生成官方草稿时，草稿就必须挂到一个已存在的机构上。
2. `catalog.publish` 在进入事务之前（签名所需的引擎检查是异步的，在事务之前完成）检查所属机构是否启用。机构如果在发布事务内才新建，这一步已经先失败了。
3. 不能为了等引擎而把事务跨过异步等待：服务器所有请求共用一个数据库连接，跨等待持有事务会把其他请求的写入混进来。

因此只改本任务的文件，做不到「新建机构与采纳在同一事务」。可选做法：

| 方案 | 做法 | 影响 |
|---|---|---|
| A（推荐） | 协调方在 `rule-catalog.mjs` 做两处小改动：① `saveDraft` 允许调用方声明「机构待新建」时草稿暂不挂机构（`official_institution_id` 为空，外键允许）；② `publish` 把「所属官方机构已停用」检查移到事务内 `alive()` 之后（机构已知时事务外仍可先快速检查）。本模块在发布事务的 `alive` 钩子中，用以保存点包装数据库的目录实例调用原有 `createInstitution`（原有日志 `create-official-institution`），把草稿挂到新机构，然后发布、采纳，全部在同一事务；不勾选且目标机构不存在时拒绝采纳并说明 | 完全符合用户决定；需要改协调方负责的文件，并补测试 |
| B | 不改 `rule-catalog.mjs`：把「同时新建建议的机构」的勾选放到「生成官方草稿」这一步，先用原有函数新建机构（独立事务，写日志），再在该机构下保存草稿；采纳流程不变 | 新建机构与采纳不在同一事务；之后驳回或撤回时，新建的机构会保留（可在「官方机构」页停用） |
| 维持现状 | 管理员先在「官方机构」页新增机构，再生成草稿 | 已实现，不需要改动 |

请选择 A、B 或维持现状；选 A 时我会给出 `rule-catalog.mjs` 两处改动的具体代码，由协调方合入后我再接上本模块与测试。

### 14.5 改动文件（修订）

| 文件 | 改动 |
|---|---|
| `server/src/rule-submissions.mjs` | `withdrawn` 状态与 `withdraw` 动作；`withdraw`；路由增加 `withdraw`；旧表重建升级；驳回 / 撤回共用删除草稿 |
| `server/src/admin-rule-submissions.js` | 撤回的状态与操作名称 |
| `server/test/rule-submissions.test.mjs` | 新增 2 项（撤回、旧表升级），路由表测试增加撤回 |
| `app_flutter/lib/domain/salary_framework/rule_submissions.dart` | 「已撤回」；`withdraw`；`switchCandidates`、`switchOffer` |
| `app_flutter/lib/modules/tutoring/ui/rule_submission_dialogs.dart` | 撤回按钮与确认框；「改用官方规则包」提示与 `showRuleSubmissionSwitchDialog`（复用 `RuleUpdateDialog`）；通知增加 `onChanged` |
| `app_flutter/test/rule_submission_test.dart` | 新增 5 项 |

### 14.6 修订后的验证

```
server> node --test --test-name-pattern="withdraw|rebuilt|route tables" test/rule-submissions.test.mjs → tests 3, pass 3
server> npm test                     → tests 96, pass 96, fail 0（协调方接线后 94 + 本次新增 2）
app_flutter> flutter analyze（本任务 2 个文件） → No issues found!
app_flutter> flutter analyze         → 145 issues found（与基线相同；本任务文件 0 条）
app_flutter> flutter test test/rule_submission_test.dart → +15: All tests passed!
app_flutter> flutter test            → +498 ~7 -1
app_flutter> flutter test test/cloud_workspace_test.dart → +24: All tests passed!
```

全量 `flutter test` 唯一失败是 `cloud_workspace_test.dart`「migration startup handles 此账号已完成首次单机迁移……」在清理临时目录时报「另一个程序正在使用此文件」（Windows 文件占用，`PathAccessException`），与本任务无关；单独运行该文件 24 项全部通过。

新增测试覆盖：

- 服务端「撤回」：待审核上限占满；管理员生成草稿后，他人撤回 404、带多余字段 400；撤回成功（状态、不出现未读）；挂着的官方草稿被删除；事件序列 `submit → review → prepare → withdraw`（投稿者），说明中写明删除的草稿；结案后不能再撤回、开始审核、生成草稿、采纳、驳回，触发器禁止改状态；腾出名额后同一内容可以重新投稿，仍受上限约束；后台按「已撤回」筛选；生成草稿后、采纳前撤回，采纳被拒绝且没有发布日志。
- 服务端「旧表升级」：按第一版结构建表并写入投稿与两条事件 → 安装后表允许撤回、外键检查恢复、行与编号不变、可以写入撤回与新事件（编号接着原来的继续）、触发器仍然有效、重复安装不变、注销账号时仍级联删除。
- 客户端：可改用的机构（只在已采纳、同一规则包 ID、非官方时出现）；改用沿用可选更新流程并取目录中的最新版本，目录中没有时不提供；不会自动更改机构。撤回（结案的不显示按钮、取消不撤回、确认后撤回并显示「已撤回」）。「我的投稿」提示改用，取不到官方规则包时说明原因、按钮不可用、机构不变。改用对话框打开官方更新对话框（标题「自己的机构：更新到 1.1.0（可选更新）」），选「暂不更新」后机构不变。通知中写明可以改用的机构名称并提供按钮。

### 14.7 待确认问题

1. 第 3 条按方案 A、B 还是维持现状实施（14.4）。
2. 撤回后「24 小时 5 份」「累计 50 份」是否也退还（目前只退还同时待审核名额，14.2）。

---

## 十五、再修订（2026-11-05，协调方决定）

### 15.1 决定

| 问题 | 决定 | 落实 |
|---|---|---|
| 第 3 条做法（14.4） | 方案 A：本任务修改 `server/src/rule-catalog.mjs` 两处（只在投稿路径允许草稿暂不挂机构；把机构启用检查移到发布事务内），采纳时勾选新建，机构、挂机构、发布、采纳、日志同一事务 | **已实现**，见 15.2～15.4 |
| 撤回后的 24 小时与累计次数（14.7 第 2 条） | 继续计入（防止反复投稿、撤回） | 维持现状，测试已覆盖（15.5） |

协调方已把机构面板接线改为 `RuleSubmissionNotice(db: ..., onChanged: widget.onChanged)`。

### 15.2 `rule-catalog.mjs` 的两处改动

1. **`saveDraft(input, {audit, alive, pendingInstitution = false})`**：新增的 `pendingInstitution` 是**上下文**参数，不是请求体字段。后台 `packages/save` 由 `admin-web.mjs` 构造上下文 `{actor, audit, alive}`，请求体无法设置它，所以只有投稿审核模块在服务器内部能用。为真且没有选择机构时，草稿的 `official_institution_id` 存为空（外键允许空值），跳过「请选择官方机构」「该官方机构已停用」两项检查；其余检查与写入不变。不传时与原来完全相同。
2. **`publish`**：草稿已有机构时，事务外的快速检查原样保留（同样的错误、同样在签名之前）。另在事务内 `alive()` 和「草稿未被修改」检查之后，再检查一次所属机构是否存在且启用：没有机构时为「该草稿还没有所属的官方机构，不能发布」，已停用时为原有的「所属官方机构已停用，不能发布」。普通规则包的发布流程、错误、日志都不变；唯一差别是检查期间（约 1 秒）机构如果被停用，现在会在事务内拒绝，而不是照常发布。
3. 原有 `rule-catalog.test.mjs` 10 项、`rule-submission-routes.test.mjs` 与全量服务端测试全部通过，测试文件没有任何改动。

### 15.3 生成官方草稿

- 后台「生成官方草稿」的机构下拉框，在投稿建议了新机构时多一项「建议新增的机构「…」（采纳时新建）」，默认选中；也可以改选已有机构。
- 选这一项时，本模块以 `pendingInstitution: true` 调用 `saveDraft`，草稿暂不挂机构；投稿事件与 `prepare-rule-submission` 日志注明「所属机构待采纳时新建：「…」」。
- 投稿没有建议新机构却不选机构，仍是 400「请选择官方机构」。
- 没有机构的草稿在「规则包」页也能看到，但从那里单独发布会被拒绝（「该草稿还没有所属的官方机构」）。只能通过投稿采纳并勾选新建；也可以在「规则包」页编辑时给它选一个已有机构。

### 15.4 采纳时新建机构（同一事务）

请求 `POST /admin/api/rules/submissions/accept` 新增字段：`createInstitution`（布尔）、`institutionName`（默认用投稿建议的名称）、`institutionId`（可选，留空自动生成 `inst-<随机>`）、`showInReviews`（默认否）。后台采纳表单在草稿暂无机构时显示勾选框「同时新建建议的官方机构（不勾选将拒绝采纳）」以及名称、ID、是否进入评价目录。

| 情况 | 结果 |
|---|---|
| 草稿暂无机构，未勾选 | 409 `E_SUBMISSION_NO_INSTITUTION`：「投稿建议新增的官方机构「…」还不存在：请勾选「同时新建建议的官方机构」后采纳，或先在「官方机构」页新增该机构，再重新生成官方草稿并选择它」 |
| 草稿已有机构，却勾选了新建 | 400：「该官方草稿已属于官方机构，不需要新建机构……」 |
| 名称与已有机构或别名重复、ID 已存在或格式不对 | 发布前先检查并给出原因（与「官方机构」页新增时的提示相同）；事务内由新建机构函数再检查一次 |
| 勾选并通过 | 见下文 |

勾选时的执行顺序：

1. 先完成原有发布流程的事务外部分：签名密钥检查、官方模式重新检查、规范化、签名、自检验签。
2. 进入发布事务。在事务开头的 `alive()` 钩子中，再次核对投稿仍在审核中、挂的草稿没变。
3. 用 `rule-catalog.mjs` **原有的 `createInstitution`** 新建机构。本模块持有一个同库的目录实例，它的事务语句被映射为保存点（`SAVEPOINT` / `RELEASE` / `ROLLBACK TO`），因此原函数的检查和日志 `create-official-institution` 都嵌在发布事务里。
4. 把草稿的 `official_institution_id` 设为新机构。
5. 发布事务内的机构检查通过，发布写入规范化内容和签名，写 `publish-rule-package` 日志。
6. 在同一事务中把投稿改为已采纳，写 `accept-rule-submission` 日志，说明写明「新建官方机构「名称」（ID）」。

任何一步失败都整体回滚：机构不会留下，草稿仍无机构且仍是草稿，投稿仍在审核中，也没有任何日志（已测试：采纳日志写入失败；检查期间有人在「官方机构」页建了同名机构）。

没有引入新的操作日志名称（新建机构沿用已有的「新增官方机构」），所以没有修改 `admin-app.js`。

### 15.5 名额

撤回的投稿仍计入「24 小时 5 份」与「累计 50 份」，只释放「同时待审核 3 份」的名额。测试在撤回两份后，第 4 份投稿因 24 小时上限被拒绝（`E_SUBMISSION_RATE`）。

### 15.6 改动文件（再修订）

| 文件 | 改动 |
|---|---|
| `server/src/rule-catalog.mjs` | `saveDraft` 上下文参数 `pendingInstitution`；`publish` 的机构检查改为「有机构时事务外先查，事务内以最终状态为准」 |
| `server/src/rule-submissions.mjs` | 以保存点包装的目录实例（只用于新建机构）；生成草稿可选「采纳时新建」；采纳时新建机构并挂到草稿上，或拒绝采纳 |
| `server/src/admin-rule-submissions.js` | 草稿机构选项、采纳表单的新建机构勾选框与字段、待新建机构的显示 |
| `server/test/rule-submissions.test.mjs` | 新增 1 项（采纳时新建机构）；撤回测试增加「撤回仍计入 24 小时上限」 |

### 15.7 验证

```
server> node --test test/rule-submissions.test.mjs test/rule-catalog.test.mjs test/rule-submission-routes.test.mjs → tests 20, pass 20
server> npm test                     → tests 97, pass 97, fail 0
app_flutter> flutter analyze         → 145 issues found（与基线相同）
app_flutter> flutter test            → +499 ~7: All tests passed!
```

本次没有改客户端代码。

新增测试「采纳时新建机构」覆盖：

- 生成草稿时选不存在的机构返回 400；选「采纳时新建」后草稿没有机构，且通过官方模式检查；事件与日志说明待新建的机构。
- 普通保存不选机构仍是 400；「规则包」页单独发布没有机构的草稿返回 409，草稿不变。
- 未勾选时拒绝采纳并说明原因；机构 ID 格式不对返回 400；名称与已有机构（睿学）重复返回 409。
- 采纳日志写入失败时，机构、挂机构、发布全部回滚，也没有新建机构的日志。
- 勾选后采纳成功：机构为「新星教育」（`xinxing`，启用，不进入评价目录）；规则包已发布并属于该机构；日志依次为新建机构、发布、采纳，采纳说明写明新建的机构；客户端目录同时出现新机构和新规则包。
- 草稿已有机构时勾选新建返回 400；检查期间别人建了同名机构时，事务内新建失败、整体回滚，没有发布，投稿仍在审核中。

### 15.8 待确认问题

无。
