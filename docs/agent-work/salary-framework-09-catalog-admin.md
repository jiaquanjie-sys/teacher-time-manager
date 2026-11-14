# 任务 09：官方目录接口与后台管理 · 工作记录

| 项 | 内容 |
|---|---|
| 日期 | 2026-11-05 |
| 依据 | 方案（第七版）第九节 9.2、第十二节第 5～6 条、第十三节、第十四节；决策 D3、D7、D16、D25、D46～D48；任务 01、04、05、06 工作记录 |
| 范围 | `server/` 服务端：官方机构、评价目录改造、规则包草稿 / 发布 / 下架 / 补签 / 分配、试算器、计薪组与账本只读页、公开目录接口、后台页面与说明文档、测试 |
| 未改动 | `app_flutter/`、`src/`、客户端迁移与实库、`packages/salary_rules`、`rule-packs/`、`server/src/vendor/`、`record-sync.mjs`、方案文档、`docs/agent-work/README.md`（按本次指令不登记）；未打包、未部署、未生成生产密钥 |
| 结果 | 第一轮 `npm test` 63 项全部通过；按用户答复修订后见第十三节（本任务 10 项全部通过，另有 4 项为任务 08 进行中的失败） |
| 修订 | 2026-11-05 按用户对第十二节四个问题的答复修订，见第十三节；以下各节已同步更新 |

---

## 一、结果摘要

1. 官方机构可在后台新增、改名、停用 / 启用，设置是否进入评价目录；首次启动自动建立「文小星」「睿学」（旧名「睿学教育」为别名）。
2. `reviews.mjs` 不再写死机构名：评价目录读取 `show_in_reviews=1` 的官方机构，已有评价数据按名称映射，目录输出与改动前逐字段相同（测试用改动前的查询原文对比）。
3. 规则包后台：上传 `.ttmrule` 或在线编辑 JSON，保存时由服务端引擎（工作线程）按官方模式做三道检查，另含平台语义测试集与版本规则；状态为草稿、已发布、已下架。
4. 发布：重新跑完检查（含 `semanticParams` 语义测试集）→ 规范化 → 摘要 → 用配置的签名密钥签名 → 自检验签，选择可选更新或必须更新；发布后内容、版本号、摘要、更新策略不可修改、不可删除。**没有配置签名密钥时发布失败并给出明确提示**。
5. D46：新增只能追加的签名表，密钥作废后用新密钥补签；目录只下发未作废的签名和作废名单，规则包内容与原签名不变。
6. 必须更新：自动分配。账号在发布后第一次读取目录、规则包或分配时，服务器为它引用过的规则包写入一次 `effective_month`（当时的北京时间月份），之后不变，同一账号的其他设备读到同一值；后台保留「立即手动分配」作为覆盖手段（写日志）。
7. 下架要原因、写日志；已下架版本仍可按版本号下载；已发布或已下架版本不能删除。
8. 试算器、计薪组查看、账本与计算追踪三个页面；后两者只读，数据来自账号已同步的记录，没有任何修改金额的接口。
9. 客户端接口 `GET /v1/rule-catalog`、`GET /v1/rule-packages/<id>/<version>`、`GET /v1/rule-assignments` 都需要登录，目录与下载按账号限流。
10. 规则包列表分别显示「正在使用 / 旧算法或已回退 / 曾引用」账号数。
11. 所有写操作复用后台登录、CSRF、来源检查，并在 `BEGIN IMMEDIATE … COMMIT` 中写操作日志；前端为独立脚本，符合现有 CSP（无内联脚本、无内联样式）。

---

## 二、接口

### 2.1 客户端接口

| 接口 | 登录 | 限流（每账号 / 15 分钟） | 说明 |
|---|---|---|---|
| `GET /v1/rule-catalog` | 是（Bearer） | 600 次 | `{format:"ttm-rule-catalog-v1", institutions:[{id,name,status,showInReviews}], packages:[{id,version,officialInstitutionId,name,language,contentHash,updatePolicy,publishedAt,size,signatures:[{keyId,signature}]}], revokedKeyIds:[...]}`；只列已发布未下架的版本；签名只含未作废密钥 |
| `GET /v1/rule-packages/<id>/<version>` | 是（Bearer） | 1200 次 | 上述摘要字段 + `status`（`published` / `retired`）、`retiredAt`、`content`（规范化文本）、`signatures`、`revokedKeyIds`；草稿、不存在、id 或版本格式不对都返回 404 |
| `GET /v1/rule-assignments` | 是 | 沿用登录用户的通用限流 | 本账号的必须更新分配：`{rows:[{packageId,version,effectiveMonth,assignedAt,updatePolicy,status}]}` |

三个接口未登录或会话无效时返回 401。读取目录、按版本下载、读取分配都会先为该账号执行一次必须更新自动分配（第六节）。客户端按版本下载后，用 `verifyOfficialPackage(内容, 受信任公钥 + 作废名单)` 即可验签（测试中按客户端流程完整验证）。

### 2.2 后台接口（`/admin/api/rules/*`）

| 方法与路径 | 作用 | 操作日志 action |
|---|---|---|
| `GET institutions` / `POST institutions` / `POST institutions/update` | 机构列表 / 新增 / 改名、启停、评价目录（需填原因） | `create-official-institution`、`update-official-institution` |
| `GET packages` / `GET package?id=&version=` | 规则包列表（检查结果、签名数、使用人数、分配数）/ 详情（内容、检查报告、回译、签名、事件、分配） | — |
| `POST packages/save` | 保存草稿并检查（可带 `replace` 替换改了版本号的原草稿） | `save-rule-draft` |
| `POST packages/delete-draft` | 删除草稿（非草稿 409） | `delete-rule-draft` |
| `POST packages/publish` | 发布（`updatePolicy` 必选 `optional` / `required`） | `publish-rule-package` |
| `POST packages/assign` | 必须更新的手动分配（可选覆盖：不等账号首次读取，立即为已引用、未分配的账号写入本月） | `assign-rule-package` |
| `POST packages/retire` | 下架（必须填原因） | `retire-rule-package` |
| `POST packages/resign` / `POST packages/resign-all` | 用当前密钥补签单个版本 / 所有已失去有效签名的版本 | `resign-rule-package` |
| `GET signing` / `POST signing/revoke` | 签名密钥状态（密钥 ID、公钥、是否作废、作废名单）/ 作废密钥 | `revoke-rule-signing-key` |
| `POST trial` | 试算（不写库） | — |
| `GET account-groups?account=` / `GET account-ledger?account=&q=` | 计薪组 / 账本只读查看 | 只读，不记日志 |

请求体上限：规则路径 1 MB（规则包本身不超过 256 KB）。

---

## 三、后台页面与流程

左侧新增五个页面（`admin.html` 导航 + 新脚本 `admin-rules.js`）：

1. **官方机构**：新增表单（名称、可选 ID、是否进入评价目录）；表格列出 ID、名称、状态、评价目录、曾用名 / 别名、规则包数量；每行可改名、切换评价目录、停用 / 启用，均要求填写原因。
2. **规则包**：
   - 「签名密钥」卡片：显示当前密钥 ID 和公钥（未配置时显示红字提示）；作废密钥表单；「为失去有效签名的版本补签」；作废名单。
   - 编辑器：选择官方机构 → 上传 `.ttmrule` 或粘贴 / 编辑 JSON → 「保存草稿并检查」，下方显示各道检查状态、问题列表、可复制给 AI 的修改说明和中文回译。
   - 列表：按机构、规则包、版本排列，显示状态、更新策略、检查结果、签名数、「正在使用 / 旧算法或回退 / 曾引用」账号数、已分配数、发布与下架时间；草稿可「编辑 / 发布 / 删除草稿」，已发布可「下架 / 立即手动分配（必须更新）/ 用当前密钥补签」；「详情」展开三项使用人数、检查报告、签名（标注已作废）、事件、分配与规范化内容。
3. **规则试算器**：选择规则包版本（含草稿）、阶段（`month`、`session`、`sessions`、`period`、`periodFor`、`obligations`），填写输入与可选参数；`month` 显示合计、每节课明细、期间明细，并可展开原始结果（含计算哈希与使用的数据）。
4. **计薪组查看**：输入账号 ID / 手机号 / 邮箱，列出计薪组、当前机构条目、加入 / 移出历史、组级规则修订与生效事件。
5. **账本与计算追踪**：同样按账号查看，可按来源 ID、规则修订、结果哈希、明细 ID 检索；按来源（`source_type:source_id`）聚合原记录、冲销、调整，标出「冲销 X / 被 X 冲销」、规则包与版本、结果哈希和净额；下方列出期间锁定记录。

验收流程（自动化测试覆盖）：创建机构 → 上传 → 校验 → 试算 → 发布 → 客户端从目录取摘要、按版本下载并验签 → 下架后仍可按版本获取并验签。

页面在本机临时服务（临时数据目录、临时测试密钥）中实际打开核对过：规则包列表与详情、编辑保存后的检查报告、试算结果、账本链与期间记录均正常渲染。说明：所用内嵌浏览器不会把脚本或点击事件派发给页面处理函数（连新建按钮的 `onclick` 都不触发，原有「总览」导航同样如此），因此页面切换和提交是在页面里直接调用 `render()` / 表单处理函数完成的；按钮行为由接口测试覆盖。

---

## 四、数据表（服务端，`rule-catalog-store.mjs` 的安装步骤，`CREATE IF NOT EXISTS`，无客户端迁移）

| 表 | 用途 | 约束 |
|---|---|---|
| `rule_package_signatures(package_id, version, key_id, signature, created, created_by)` | D46 补签 | 主键 `(package_id, version, key_id)`；外键到 `rule_packages`；触发器禁止 UPDATE / DELETE；只能为非草稿版本插入 |
| `rule_signing_key_revocations(key_id, reason, revoked_at, revoked_by)` | 密钥作废名单 | 禁止修改、禁止删除（只增不减） |
| `rule_package_events(id, package_id, version, action, reason, actor, created)` | 发布、下架、补签、分配事件 | 只追加 |
| `rule_package_checks(package_id, version, accepted, report, checked_at)` | 草稿最近一次检查报告（发布时更新为发布时的报告） | 随草稿删除级联删除；发布以发布时重新检查为准 |
| `official_institution_aliases(name_key, official_institution_id, created)` | 评价按名称映射：曾用名、别名 | `name_key` 唯一 |
| `rule_catalog_schema(version)` | 种子只建一次的标记 | — |
| `review_institutions.official_institution_id`（新列，`reviews.mjs` 安装时按需 `ALTER`） | 评价机构归属官方机构 | 索引 `idx_review_institutions_official` |

既有表的使用：

- `rule_packages`（任务 06）：草稿行的 `content` 为管理员提交的原文、`content_hash` 为规范化摘要、`signature` / `signing_key_id` 为空串；发布时在同一 UPDATE 中写入规范化内容、签名、策略、`published_at`，之后由任务 06 的触发器保证不可修改、不可删除，只能 `published → retired`。
- `account_rule_assignments`（任务 06）：`INSERT OR IGNORE`，已有行的 `effective_month` 由触发器禁止修改。

种子：首次安装时在 `official_institutions` 建 `wenxiaoxing`（文小星）、`ruixue`（睿学），别名 `文小星`、`睿学`、`睿学教育`；若已有同名机构则只补别名。种子只运行一次，之后的改名、停用不会被重建覆盖。

---

## 五、签名与补签

- 发布：`prepareOfficialReleaseAsync`（`rule-signing.mjs` 新增，与原同步版本共用字段生成逻辑）在工作线程中执行官方模式把关（带上一发布版本做版本规则检查）和规范化，再用签名器签名；写库前用该密钥公钥自检验签。
- 密钥来源：`createService({ruleSigningKey})`（测试传临时密钥）；未传时 `loadRuleSigner()` 读取环境变量 `TTM_RULE_SIGNING_KEY_FILE` 指向的 PKCS#8 PEM。未配置、文件无效、或当前密钥已作废时，发布与补签返回 409，提示「服务器尚未配置规则签名密钥（TTM_RULE_SIGNING_KEY_FILE）……见 server/README-admin.md」或「当前配置的签名密钥已作废」。错误信息不含密钥内容。
- 作废：后台写入作废名单（不可撤回），并提示多少个版本已失去有效签名。目录与按版本下载只返回未作废的签名，同时下发作废名单；客户端取并集（D46，不另行签名）。
- 补签：部署人员换上新密钥并重启后，单个或批量补签；新签名追加到 `rule_package_signatures`，原 `rule_packages` 行（内容、摘要、原签名、原密钥 ID）不变（测试逐字段核对）。补签前核对 `SHA-256(content) = content_hash`。

---

## 六、必须更新的分配逻辑

按用户答复（2026-11-05）改为**自动分配**，发布时不再批量分配：

- **触发时机**：账号在必须更新版本发布后第一次调用 `GET /v1/rule-catalog`、`GET /v1/rule-packages/<id>/<version>` 或 `GET /v1/rule-assignments` 时（`ensureAccountAssignments`）。三者都需要登录，客户端检查更新必然经过其中之一。
- **分配对象**：已发布（未下架）、`update_policy=required`、该账号尚未分配的版本，且账号引用过该规则包（任意版本）。引用判断：逐条同步记录中的 `institution_rule_revisions` / `salary_group_rule_revisions` 的 `package_id`；未启用逐条同步的账号读整包快照中的同名表；以及该账号已有同一规则包其他版本的分配。所以账号「第一次引用」该规则包（例如之后才把绑定同步上来）后的下一次读取同样会分配。
- **生效月**：分配时服务器时间的北京时间月份（`assignmentMonth`），即账号开始使用该版本的月份。写入后由 `INSERT OR IGNORE` 和任务 06 的触发器冻结，不再改变。
- **多设备一致**：分配在 `BEGIN IMMEDIATE` 事务中写入，每个账号每个版本只有一行；同一账号的多台设备同时读取，只有一次写入生效，其余读到同一行；之后无论哪台设备、在哪个月读取，都返回第一次确定的月份（测试：两台设备并发读取得到同一个 2026-11，跨入 12 月后两台仍读到 2026-11；12 月才第一次读取的账号得到 2026-12）。
- **后台手动分配（保留为覆盖手段）**：「立即手动分配」不等账号读取，为当前已引用、尚未分配的账号写入本月；已有分配不变；写事件和操作日志。正常情况下不需要使用。
- 任务 07 的服务器复算如需在账号未读取前就知道分配，可调用导出的 `ruleCatalog.ensureAccountAssignments(userId)`，结果与客户端读取时相同。

---

## 七、评价目录迁移

- `reviews.mjs` 删除写死的 `('文小星','睿学','睿学教育')`：
  - 目录：`review_institutions JOIN official_institutions ON official_institution_id AND show_in_reviews=1`，名称取官方机构名，`id` 仍是评价机构 ID（客户端不变），排序 `o.name, i.name`。
  - 提交评价、申请人员：名称（NFKC、去空白、小写）先匹配进入目录的官方机构名称，再匹配别名；同一官方机构有多条评价机构记录时，优先名称完全相同的一条（与原来「睿学 / 睿学教育」的选择规则一致）。
  - 列表、审核队列、审核：只接受进入目录的官方机构下的评价。
  - 错误文字保持原样（如「仅内置机构支持评价」）。
- 安装：`installReviews` 先调用 `installRuleCatalog`（种子），按需加列，再按别名把已有评价机构关联到官方机构；每个进入目录但没有评价机构记录的官方机构补建一条，使无评价的机构也出现在目录中（与原来补建文小星、睿学一致）。
- 后台改名：旧名称写入别名，旧客户端按旧名提交仍进入同一机构，评价数据不变；目录显示新名称。
- 对比测试：在含「文小星」「睿学教育」「私课」三条评价机构及已审核、待审核评价的库上，`reviewCatalog` 与改动前查询原文的结果逐项相等；重复安装不变；已有「睿学教育」时不新建「睿学」；按「睿学」「睿学教育」提交写入同一机构。原有评价、后台、社交测试全部通过。

---

## 八、安全

- 后台：沿用 `admin-web.mjs` 的登录会话、`X-CSRF-Token`、`Sec-Fetch-Site` 与 `Origin` 检查、JSON 内容类型；规则路由通过 `createRuleAdminRoutes` 挂入，写操作在 `rule-catalog.mjs` 中 `BEGIN IMMEDIATE … COMMIT`，事务内先确认会话仍有效（检查耗时较长，期间会话可能失效）再写库与操作日志；日志失败整体回滚（测试用触发器验证下架回滚）。
- 引擎：检查、规范化与试算在工作线程执行（超时 60 秒、队列 8），不阻塞 HTTP；引擎自带资源上限与步数预算。
- 前端：`admin-rules.js` 为静态脚本，事件处理函数全部在脚本中赋值，没有内联脚本、`on*=` 属性或 `style=` 属性，符合现有 `script-src 'self'; style-src 'self'`（测试做了静态检查）；输出全部转义。
- 客户端目录接口：需要有效的用户会话（Bearer），无令牌或令牌无效返回 401；按账号限流（目录 600 次、下载 1200 次 / 15 分钟）；草稿不公开。
- 账本页只读：没有任何修改金额的接口（测试确认对这些路径的 POST 返回 404）。

---

## 九、生产密钥（待用户 / 部署人员执行）

本次**没有生成或配置任何生产私钥**。在此之前：后台可保存草稿、检查、试算，但发布与补签被拒绝；客户端受信任公钥列表为空，不接受任何官方规则包。步骤已写入 `server/README-admin.md`「规则签名密钥」：

1. 离线生成 Ed25519 私钥（与更新签名密钥、离线授权密钥不同）；
2. 放入服务器数据卷（权限 0600），为 `api` 服务设置 `TTM_RULE_SIGNING_KEY_FILE`（`compose.yaml` 需加一行环境变量，本次未改）；
3. 重启后在后台核对密钥 ID、复制公钥写入客户端 `rule_package_trust.dart`，**先发布带公钥的客户端，再发布官方规则包**；
4. 泄露时先作废、再换密钥、再补签。

---

## 十、改动文件

| 文件 | 改动 |
|---|---|
| `server/src/rule-catalog.mjs`（新） | 官方机构、规则包草稿 / 发布 / 下架 / 补签 / 作废 / 分配、试算、公开目录、按版本下载、账号分配、计薪组与账本只读视图 |
| `server/src/admin-rules.mjs`（新） | 后台规则路由表 |
| `server/src/admin-rules.js`（新） | 后台五个页面的前端脚本 |
| `server/src/rule-catalog-store.mjs` | 新增签名、作废、事件、检查、别名、种子标记表与种子 |
| `server/src/rule-signing.mjs` | `loadRuleSigner`、`prepareOfficialReleaseAsync`；原 `prepareOfficialRelease` 行为不变 |
| `server/src/reviews.mjs` | 评价目录改为读取官方机构；`ensureReviewInstitutions`；`review_institutions.official_institution_id` |
| `server/src/server.mjs` | 引擎工作线程、签名器、目录实例；目录与下载路由（修订后移到登录校验之后，按账号限流，`ruleCatalogRate` 选项）；`/v1/rule-assignments`；关闭时停止工作线程；客户端地址取值提为 `peerAddress`。协调方加入的 `/v2/salary/*` 三个路由、`configureSalaryLedger` 等导入和 10 分钟薪资巡检均保持原样 |
| `server/src/admin-web.mjs` | `createAdminHandler(db, clock, updates, {ruleCatalog})`；挂载规则路由；`/admin/rules.js` 静态资源；规则路径请求体上限 1 MB |
| `server/src/admin.html`、`admin-app.js`、`admin-style.css` | 导航、脚本引用、操作日志中文名、页面样式 |
| `server/README-admin.md` | 「官方机构与规则包」与「规则签名密钥」说明；评价机构描述 |
| `server/test/rule-catalog.test.mjs`（新） | 10 项测试，见第十一节与第十三节 |
| `server/test/rule-framework-schema.test.mjs` | 任务 06 的测试插入了名为「文小星」的官方机构，与新种子的唯一名称冲突，改为「测试官方机构」；断言未改 |

Task 07 新增的 `salary-ledger*.mjs` 与 `test/fixtures/salary-ledger/` 不是本任务改动；它按 `status IN ('published','retired')` 读取 `rule_packages.content` 并核对规范化摘要，与本任务写入的规范化内容一致。`server.mjs` 中三个规则目录接口都在登录校验之后。

---

## 十一、测试与结果

第一轮：

```
server> npm test
ℹ tests 63
ℹ pass 63
ℹ fail 0
```

修订后的结果见第十三节。新增 `test/rule-catalog.test.mjs`（第一轮 9 项；「必须更新」「限流」两项在修订中改写，另加「使用人数」一项）：

| 测试 | 覆盖 |
|---|---|
| 完整流程 | CSRF 错误 / 跨站 / 外部 Origin 返回 403，无会话 401；新增机构与重名 409；非官方 id、无法解析、机构不存在不保存；三道检查 + 语义测试集通过并含中文回译；试算 `month` 合计 190.00、每节课明细；发布前目录为空、草稿 404；错误 CSRF 拒绝发布；发布写日志；发布后改内容 / 策略 / 版本、删除、重复保存、删除草稿、重复发布全部失败且行不变；客户端从目录取摘要、按版本下载并验签；下架缺原因 400、日志失败回滚、成功写日志、重复下架 409、目录不再列出、按版本仍可下载并验签；事件链 |
| 无签名密钥 | 签名状态未配置；发布 409 且提示 `TTM_RULE_SIGNING_KEY_FILE`；仍为草稿、无发布日志；补签 409 |
| D46 | 作废写日志、重复 409、格式错误 400；作废后目录签名为空、作废名单下发；作废密钥不能补签或发布；作废记录不能删除；换新密钥重启后批量补签、重复补签为空 / 409；原行逐字段不变；签名表不能改、不能删，草稿不能插签名；客户端信任新钥、旧钥作废时验签通过；之后可继续发布 |
| 必须更新（修订后） | 低版本草稿因 `E_VERSION_NOT_NEWER` 检查不通过、发布 422；发布时不分配；同一账号两台设备并发首次读取只写一行、都得到 2026-11；未登录 401；无关账号不分配；跨入 12 月后两台设备仍为 2026-11；整包快照账号 12 月首次读目录得到 2026-12；之后才引用的账号按版本下载时自动分配；重复读取不新增；手动分配只给未分配的已引用账号并写日志；触发器禁止修改；可选更新不能分配；北京时间月份边界 |
| 使用人数（修订新增） | 在用、在用快照、旧算法、暂留旧算法、部分回退、账号回退、已升级七种账号：1.0.0 为正在使用 2、旧算法或回退 4、曾引用 7；1.1.0 为 1 / 0 / 1；详情接口相同 |
| 登录与限流（修订后） | 无令牌、无效令牌 401；目录与按版本下载超限 429；另一账号不受影响；窗口过后恢复 |
| 机构管理 | 改名（CSRF、缺原因、占用别名 409）；改名后目录显示新名称且 ID 不变、旧名称仍映射；移出评价目录后不显示、读取评价 403；新机构进入目录（零评价也显示）；停用后不能新增草稿、目录标记 retired；日志 |
| 评价目录不变 | 与改动前查询原文逐项相等、重复安装不变、不新建重复机构、两个名称写入同一机构、私课拒绝 |
| 只读视图 | 逐条同步来源的计薪组与成员历史；账本按来源聚合原记录 / 冲销 / 调整、被冲销关系、净额、规则修订；按结果哈希和期间计算哈希检索；快照来源；没有修改金额的接口；账号不存在 404 |
| CSP | 页面无内联脚本；`admin-rules.js` 无 `on*=`、`style=`、`eval`、`new Function` |

规则引擎产物新鲜度测试本次通过（任务 08 运行期间未见产物变化导致的失败）；本任务没有重建产物。

---

## 十二、待确认问题与遗留风险

### 第一轮提出的问题（用户已于 2026-11-05 全部答复，落实见第十三节）

1. 目录接口是否需要登录 → **需要登录**。
2. 停用机构是否同时移出评价目录 → **两项保持分开**（不改）。
3. 必须更新的分配是否自动进行 → **自动分配**。
4. 使用人数 → **分三项显示**。

### 待确认问题

无。

### 遗留风险

- 生产签名密钥与客户端受信任公钥尚未配置（第九节），在此之前官方规则包不可发布、客户端也不会接受。
- `compose.yaml` 尚未加入 `TTM_RULE_SIGNING_KEY_FILE`；部署时需要补上。`api` 服务内存上限 512 MB，规则检查使用额外的引擎工作线程（官方模式一次检查约 1.2 秒），大量并发保存时排队，超出队列返回 503。
- 账本与计算追踪页读取逐条同步记录；任务 07 的服务器账本如果以后改存到独立表，需要把 `frameworkRows` 的数据源换过去。
- `server/deploy/` 中按文件名列清单的旧脚本不会带上新文件 `rule-catalog.mjs`、`admin-rules.mjs`、`admin-rules.js`（`Dockerfile` 复制整个 `src/` 会带上）。
- 本任务未在 `docs/agent-work/README.md` 登记（按指令不改该文件）。
- 自动分配在客户端每次读取目录时执行一次检查：只有存在该账号尚未分配的必须更新版本时才查询引用；未启用逐条同步的账号此时会解析其整包快照中的两张修订表，读取频率受账号限流约束。

---

## 十三、修订记录（2026-11-05，按第十二节答复）

### 13.1 用户决定与落实

| # | 问题 | 用户决定 | 落实 |
|---|---|---|---|
| 1 | 目录接口是否需要登录 | 需要登录 | `GET /v1/rule-catalog`、`GET /v1/rule-packages/<id>/<version>` 移到 `server.mjs` 登录校验（`user(req)`）之后；限流键从客户端地址改为账号（`rule-catalog:<账号>`、`rule-package:<账号>`），额度不变。无令牌或令牌无效返回 401 |
| 2 | 停用机构与评价目录 | 保持两项独立控制 | 不改代码。停用只影响新增规则包与目录中的 `status`；是否进入评价目录只由 `show_in_reviews` 决定 |
| 3 | 必须更新的分配 | 自动：账号发布后第一次读取（或第一次引用该规则包）时分配一次，生效月冻结为开始使用该版本的北京时间月份，同一账号其他设备读到同一值 | 见第六节。发布时不再批量分配；`catalog`、`packageVersion`、`accountAssignments` 都先执行 `ensureAccountAssignments`；后台「补充分配」改为「立即手动分配」，作为覆盖手段保留，并写事件与操作日志 |
| 4 | 使用人数 | 分别显示正在使用、旧算法或已回退、曾引用 | 见 13.2 |

### 13.2 使用人数的口径与数据来源

数据来源：账号已同步到服务器的框架资料。启用逐条同步的账号（有 `sync_accounts` 或 `sync_records` 行）读 `sync_records`，否则读整包快照 `snapshots.payload.tables`。使用的表：

- `institution_rule_revisions`、`salary_group_rule_revisions`（`package_source='official'`）：账号引用了哪些规则包版本；
- `salary_institutions.calc_mode`：机构当前是 `rules` 还是 `legacy`；
- `rule_migration_state`：账号（`scope_type='account'`）、机构（`institution`）、计薪组（`group`）的迁移状态。

每个账号按以下规则归类后，再按规则包版本汇总账号数：

| 项 | 含义 |
|---|---|
| 曾引用（`total`） | 账号任一修订引用过该版本 |
| 正在使用（`active`） | 某机构或计薪组的**最新**一条官方修订是该版本，且：机构 `calc_mode='rules'`（计薪组不看此项）；该机构或计薪组的迁移状态不是 `rolled_back`、`partial_rollback`、`legacy_retained`；账号级迁移状态不是 `rolled_back` |
| 旧算法或已回退（`inactive`） | 某机构或计薪组的最新官方修订是该版本，但不满足「正在使用」 |

一个账号同时有正在使用和未使用的机构时，只计入「正在使用」。已升级到更高版本的账号，对旧版本只计入「曾引用」。列表接口返回 `usage: {active, inactive, total}`，详情接口同样返回；页面列「正在使用 / 旧算法或回退 / 曾引用」。

### 13.3 改动文件（修订）

| 文件 | 改动 |
|---|---|
| `server/src/server.mjs` | 目录与下载路由移到登录之后、按账号限流；`ruleCatalog.catalog(id)`、`packageVersion(…, id)`。协调方加入的 `/v2/salary/settle`、`/v2/salary/corrections/confirm`、`/v2/salary/status`、`configureSalaryLedger` 等导入和薪资巡检未改动 |
| `server/src/rule-catalog.mjs` | `ensureAccountAssignments`、`accountPackageIds`；发布不再分配；`assign` 改为手动覆盖；`accountUsage` / `usageCounts` 三项口径；`frameworkRows` 改为内部函数（判断逐条同步也看 `sync_records`） |
| `server/src/admin-rules.js` | 列表三项使用人数与已分配数；详情显示使用人数；发布确认文字；「立即手动分配」需要确认 |
| `server/README-admin.md` | 接口需要登录、按账号限流；自动分配；使用人数口径 |
| `server/test/rule-catalog.test.mjs` | 目录读取改为带登录令牌；改写「必须更新」（自动分配、并发两台设备、跨月不变、整包快照账号、之后才引用的账号、重复读取不新增、手动分配覆盖）；改写限流为「需要登录 + 按账号限流」（无令牌 / 无效令牌 401、另一账号不受影响）；新增「使用人数」（在用、在用快照、旧算法、暂留旧算法、部分回退、账号回退、已升级七种账号） |

### 13.4 修订后的验证

```
server> node --test test/rule-catalog.test.mjs
ℹ tests 10
ℹ pass 10
ℹ fail 0

server> npm test
ℹ tests 76
ℹ pass 72
ℹ fail 4
```

4 项失败都来自任务 08 进行中的工作，与本任务无关：

- `salary-engine.test.mjs`「artifact is fresh」「every shared request gives the same response bytes as the Dart VM」：提示「引擎源码已变化（lib/salary_rules.dart、lib/src/api.dart、lib/src/package.dart、lib/src/versioning.dart、lib/src/explain.dart），请重新生成引擎产物」；
- `salary-official.test.mjs`（任务 08 新增）两项：新官方规则包带有顶层字段 `explain`，而尚未重建的引擎产物报「规则包中有不认识的字段「explain」」（`E_SCHEMA`）。

按指令没有重建 `server/src/vendor/salary-rules.js`。修订过程中有一次完整运行出现大量文件级失败，原因是并发代理正在写 `record-sync.mjs` 与引擎产物；单独重跑与再次完整运行都已恢复，只剩上述 4 项。
