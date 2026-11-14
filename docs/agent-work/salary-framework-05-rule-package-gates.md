# 任务 05：规则包格式、签名与四道把关 · 工作记录

| 项 | 内容 |
|---|---|
| 日期 | 2026-11-05（同日按用户对第十五节问题的答复修订，见第十六节） |
| 依据 | 方案（第七版）第七节（格式与其他约定）、第八节（来源）、第十节（四道把关）、第十一节（AI 制作）、第十三节（签名与 JSON 安全）；决策 D3、D4、D34、D35、D41～D43；任务 03、04、06 工作记录 |
| 范围 | `packages/salary_rules/`（引擎新增把关、覆盖、回译、试算、语义测试集、身份、版本、规范化）；`rule-packs/schema/`、`rule-packs/gate-samples/`；`server/`（签名模块、共享请求、测试、重建 JS 产物）；`app_flutter/`（一个签名校验服务与测试，未接入界面） |
| 未改动 | 数据库与迁移、实库、界面、`src/`、方案文档、`docs/agent-work/README.md`（按本次指令不登记）；未打包、未发布、未部署、未改安卓 |
| 引擎版本 | 仍为 `salary_rules@1.0.0`、规则语言 1；计算语义不变；修订后只有全职能力样例因补写 `mode` 而改变 3 条黄金哈希（第十六节） |

---

## 一、结果摘要

1. 定义了 `.ttmrule` 的正式 JSON Schema（`rule-packs/schema/ttmrule.schema.json`），Dart 测试逐项核对它与引擎结构检查一致，并用 Schema 校验全部 9 份样例规则包。
2. 四道把关做成一个流水线：Dart `runGates(...)`，JSON 入口 `{"op": "gate"}`。冒充官方、签名未通过、重复键、危险键名、非法 Unicode、超大数字、指数数字、循环引用、白名单外运算、缺少测试、测试不符、覆盖不足、超限、语言版本过高、版本号不合规的规则包都被拒绝；每个问题都带错误码、JSON Pointer 位置和可直接复制给 AI 的中文。
3. 新增两份能通过全部四道把关的样例（另有一份官方身份版本），并输出完整中文回译，例如「超过 60 小时的部分每小时加 8 元；超过 100 小时的部分每小时再加 12 元」。
4. 平台语义测试集（修订后为 `ttm-semantic-suite@2`，10 项检查）在投稿与官方模式下自动运行，使用规则包必填的 `semanticParams`；已用故意写错的规则包验证能抓住：鸽子课付两倍、课时越长钱越少且出现负数、替代条件过窄导致重复计薪、期间课时增加合计反而减少、把另加奖励误标为替代明细；参数不完整导致某项检查超过 20% 场景被跳过时判为不通过。
5. 修订：期间明细新增 `mode`（`replace` / `add`），声明了替代按课计薪的期间阶段必须逐条写明（第十六节）。
6. 签名：沿用软件更新已用的 Ed25519（服务端 `node:crypto`，客户端 `ed25519_edwards`），支持密钥 ID、轮换（active / retired）和撤销列表。**生产私钥没有生成，也没有写入公钥**，部署步骤见第五节第 6 部分（需要用户操作）。
7. Dart 与 Node 一致：修订后共享请求共 121 个（原有 48 个 + 52 个把关用例 + 9 份规则包各一次完整把关与规范化 + 3 个把关上限用例），JS 产物与 Dart VM 响应**逐字节一致**。原有 48 个请求中，只有全职能力样例的 5 个请求因样例补写 `mode` 而变化，其余 43 个请求与响应不变。
8. 验证（修订后）：引擎 `dart analyze` 无问题、`dart test` 277 项通过；服务端 `npm test` 54 项通过；Flutter `flutter test` 411 通过 3 跳过；第一轮的 `flutter analyze`（145 条原有 info）与 `flutter build windows --release` 结果见第十四节，修订没有改 `app_flutter/lib`。

---

## 二、规则包格式与 JSON Schema

### 2.1 Schema 文件

`rule-packs/schema/ttmrule.schema.json`（JSON Schema 2020-12），供官方文档（任务 14）和 AI 使用。内容：

- 顶层：`format`（常量 `ttm-salary-rule`）、`language`（常量 1）、`id`、`name`、`version`、`source`（`official` / `user`）、`description`、`scope`、`parameters`、`customFields`、`definitions`、`periodDefinition`、`session`、`obligations`、`conversionReward`、`period`、`monthly`、`fixtures`、`tests`、`semanticParams`（修订新增）。期间明细的 `mode` 见第十六节。
- 必填：`format`、`language`、`id`、`name`、`version`、`tests`（至少 1 条、最多 200 条）；`period` 与 `monthly` 不能同时出现；不允许其他字段。
- `$defs`：表达式（白名单运算名、恰好一个键）、档位、参数、列、自定义字段、期间定义、单节课明细、期间明细、`monthly` 明细、替代声明、延迟权益、`conversionReward`、夹具、测试样例。条件约束用 `if/then/else` 表达，例如 `grade_columns` 必须有 `columns`、`fixed_cycle` 必须有 `startDay`、非 `base` 明细必须写 `reason`、`mode: replace` 必须写 `replaces`、非立即兑现的权益必须写 `maxPerEvent`。
- Schema 无法表达的词法约束（数字写法、重复键、危险键名、非法 Unicode）写在 `description` 中，由引擎解析器执行。

### 2.2 与引擎一致的保障（`test/schema_test.dart`）

- 顶层字段集合 = `RulePackage.topLevelKeys`；表达式运算名 = 引擎白名单 `ruleOps`；参数类型、列类型、自定义字段类型与归属、明细类型、结算方式、期间类型、星期、单节课分支、权益字段、权益事件、五项生命周期处理的可选值，全部与引擎常量逐项相等。
- `id`、`version`、标识符、`lineId` 四个正则：用一组正反例同时测 Schema 与引擎，结论必须相同。
- 9 份样例规则包（`samples/` 6 份、`gate-samples/` 3 份）全部通过 Schema 和引擎加载。
- 10 个反例（缺 tests、多余字段、两段版本号、id 含冒号、source 非法、period 与 monthly 并存、未知运算、明细缺 line、扣款无原因、fixed_cycle 缺开账日）Schema 与第一道把关**都**拒绝。
- 校验器是测试内的最小实现（`test/schema_validator.dart`，只支持本 Schema 用到的关键字），没有新增依赖。

### 2.3 加载器的格式调整（只影响非法输入）

| 调整 | 原因 |
|---|---|
| 先检查 `format`、`language`，再检查未知字段 | 更高版本规则语言的包可能带新字段，必须提示「请更新软件」（`E_LANGUAGE`），而不是「不认识的字段」 |
| `language` 不是正整数时报 `E_SCHEMA` | 区分「写错了」和「版本太新」 |
| `id` 格式：点分隔、每段以字母或数字开头、只含字母数字下划线连字符、不含冒号、≤128 字符 | 自定义字段稳定 ID 用冒号拼接包 ID（D34） |
| `version`：每段 0～999999999、不带前导零 | 比较版本时按整数比较，且在 JS 中精确 |
| 运算白名单提为常量 `ruleOps`，未知运算的检查移到分派之前 | 供 Schema 核对；错误码与位置不变 |
| 参数类型集合提为常量 `parameterTypes`、`columnTypes` | 供 Schema 核对；错误文字不变 |

`tests` 必填只在把关第一道检查，`RulePackage.load` 仍然允许没有测试：已入库的修订、引擎单元测试和计算路径不受影响。

---

## 三、JSON 安全与规范化

### 3.1 解析器（任务 03 已有，本次确认）

拒绝：重复键（`E_JSON_DUPLICATE_KEY`）、键名 `__proto__` / `constructor` / `prototype`（`E_JSON_DANGEROUS_KEY`）、不成对代理项（`E_JSON_UNICODE`，转义写法和原文写法都检查）、未转义控制字符、指数 / `NaN` / `Infinity` / 正号 / 前导零（`E_NUMBER_FORMAT`）、绝对值 ≥ 10¹⁵ 或小数超过 18 位（`E_NUMBER_RANGE`）、嵌套超过 100 层。错误带行列号，例如「规则包第 1 行第 64 列：对象 / 中键「id」重复」。本次在共享用例中为每一类都加了把关级用例，Dart 与 Node 结论相同。

### 3.2 规范化算法（用于内容摘要和签名）

输入为上述解析器的结果。输出 `canonicalJson(value)`，按 UTF-8 编码后的字节参与哈希与签名：

1. 对象：键按 **UTF-16 码元**升序排列（Dart `String.compareTo` 与 JS 默认排序相同）；无空白；`{"k":v,...}`。
2. 数组：保持原顺序；无空白。
3. 字符串：`"` → `\"`，`\` → `\\`，U+0008 `\b`、U+000C `\f`、U+000A `\n`、U+000D `\r`、U+0009 `\t`；其他小于 U+0020 的字符写 `\u00xx`（小写十六进制）；其余字符（含非 ASCII、U+007F、U+2028/2029、`/`）原样写出，不做 `\u` 转义。
4. 数字：精确十进制的最短写法——去掉多余的尾随零和小数点（`1.50` → `1.5`、`2.0` → `2`、`-0` → `0`），从不使用指数。解析器只接受有限小数，因此不会出现循环小数。
5. `true`、`false`、`null` 原样。

与 RFC 8785（JCS）的区别：数字按精确十进制而不是 ECMAScript 双精度写法（`1000000000000000000000` 不会变成 `1e21`），字符串不转义 U+007F。Dart VM 与 dart2js 产物使用同一份代码，已在 113 个共享请求上逐字节核对。

- **内容摘要** `contentHash = SHA-256(UTF-8(canonicalJson(规则包)))`，即引擎原有的 `RulePackage.digest`，与缩进、换行、键顺序无关（已测试）。
- 新操作 `{"op": "canonical"}` 返回 `{id, version, language, source, canonical, contentHash, computationDigest}`，服务端用它生成要存储与签名的文本。

---

## 四、来源与身份

### 4.1 渠道与身份规则（`identityErrors`，第一道把关的一部分）

| 渠道 `channel` | 含义 | 身份要求 |
|---|---|---|
| `official_catalog` | 服务器官方目录（含本机缓存、换机下载、离线加载） | id 以 `official.` 开头且 `source` 为 `official`；调用方在引擎外验证签名后传 `signatureVerified: true`，否则 `E_SIGNATURE` |
| `admin` | 后台管理员上传 | id 以 `official.` 开头且 `source` 为 `official`，否则 `E_IDENTITY` |
| `authored` | 软件内制作或粘贴（含 AI 生成） | 不得自称官方 |
| `file` | 导入 `.ttmrule` | 不得自称官方 |
| `share` | 分享码导入 | 不得自称官方 |

「自称官方」= id 首段为 `official`（不区分大小写）**或** `source` 为 `official`；从非官方渠道进来一律 `E_IMPERSONATION`，提示「官方规则包只能从服务器官方目录获取。如果这是你自己的规则，请把 source 改为 user，并去掉 id 中的 official 前缀」。`source` 只能是 `official` 或 `user`。

### 4.2 导入身份（纯函数 `resolveImport`，JSON 操作 `identity`）

输入：规则包、渠道（`authored` / `file` / `share`）、本账号已有版本 `existing: [{id, version, contentHash}]`（即 `user_rule_packages` 的行）、`random`（32 位小写十六进制安全随机数，由调用方生成，保证 Dart 与服务端结果相同）。

| 情况 | `action` | 结果 |
|---|---|---|
| `authored`，且 id 不是本账号已有的 `user.<随机>` | `assigned` | 改用 `user.<random>`，提示「已为自制规则包分配 ID …」 |
| 没有同 id 的包 | `new` | 保留原 id |
| 同 id 同版本、内容摘要相同 | `duplicate` | 不重复导入 |
| 同 id、版本高于已有最高版本 | `upgrade` | 作为新版本保存 |
| 同 id，同版本不同内容，或版本不高于已有 | `renamed` | 改用 `user.<random>`，提示「已作为另一份规则包导入（新 ID …），原有规则包不受影响」 |

改了 id 时返回改写后的规范化文本 `content` 和新的 `contentHash`；自定义字段的稳定 ID 随之换到新命名空间（D34），不会与原包的数据混用。缺少 `random`、随机 id 与已有重复时报 `E_REQUEST`。客户端（任务 10）和服务端（任务 09/15）都调用同一个函数。

---

## 五、完整性：摘要与签名

### 5.1 算法与签名声明

- 算法 Ed25519，与软件更新（`server/src/updates.mjs` + `update-public-key.pem`，客户端 `app_update.dart`）和离线授权相同的库：服务端 `node:crypto`，客户端 `ed25519_edwards`。签名密钥**独立**于更新密钥和离线授权密钥。
- 签名对象不是整段内容，而是一份只含 ASCII 字段、键按字母序写出的声明：

```json
{"alg":"ed25519","contentHash":"<64 位十六进制>","format":"ttm-rule-signature-v1","keyId":"ed25519:<16 位十六进制>","packageId":"official.…","version":"1.2.3"}
```

  这样 id、版本、摘要和密钥 ID 都被签名绑定，Dart 与 Node 拼出的字节完全相同（双端测试核对了同一字符串）。只有 `official.` 开头的包能签名。
- 密钥 ID = `ed25519:` + SHA-256(32 字节公钥) 的前 16 位十六进制，由公钥唯一决定，配置写错会直接报错。
- 与任务 06 表结构的对应：`rule_packages.content` 存规范化文本，`content_hash` 存摘要，`signature` 存 base64 签名，`signing_key_id` 存密钥 ID。

### 5.2 服务端模块 `server/src/rule-signing.mjs`（未接入接口，供任务 09/15 使用）

| 导出 | 说明 |
|---|---|
| `createRuleSigner(私钥 PEM)` | 返回 `{keyId, publicKey, sign({packageId, version, contentHash})}`；不会自动生成密钥 |
| `createRuleVerifier({trustedKeys, revokedKeyIds})` | `trustedKeys: [{publicKey, keyId?, status: active|retired}]`；`verify({..., signatures: [{keyId, signature}]})` 任一未撤销的受信任密钥验证通过即可；`withRevocations(ids)` 只能增加撤销 |
| `verifyOfficialPackage(row, verifier)` | 按收到的字节算摘要 → 用引擎确认内容就是规范化文本且 id、版本与声明一致 → 验签；摘要不符或不是规范化文本报 `E_INTEGRITY`，签名问题报 `E_SIGNATURE` |
| `prepareOfficialRelease(text, signer)` | 按官方模式跑完把关（含用规则包 `semanticParams` 运行的平台语义测试集），不通过抛 `E_GATE`（附完整报告），通过后返回可写入 `rule_packages` 的 `content`、`content_hash`、`signature`、`signing_key_id` |
| `ruleSignatureStatement`、`ruleKeyId` | 声明与密钥 ID |

### 5.3 客户端服务 `app_flutter/lib/domain/services/rule_package_signature.dart`

`RulePackageSignatureVerifier.verify(content, packageId, version, contentHash, signatures)`：按收到的 UTF-8 字节算 SHA-256 → 检查受信任公钥是否已配置 → 跳过已撤销和不受信任的密钥 → 验签，返回所用密钥 ID，失败抛带中文原因的 `FormatException`。`withRevocations` 与服务器下发的撤销列表取并集。受信任公钥与内置撤销列表在 `rule_package_trust.dart`，**目前为空**，因此在部署前任何官方包都验证不过（测试已覆盖）。

客户端不依赖引擎，不在这里重新规范化：官方包必须逐字节缓存服务器下发的规范化文本。任务 07/10 接入时，加载规则包后还应核对 `RulePackage.load(content).digest == contentHash`。

### 5.4 轮换与撤销

- **轮换**：新密钥作为 `active` 加入客户端受信任列表并先发布软件；旧密钥改为 `retired`（只验证已发布版本）；服务器改用新密钥签名新版本。
- **撤销**：密钥 ID 写进客户端内置撤销列表（随软件发布）和服务器下发的撤销列表；被撤销密钥签过的内容一律不认，需要用新密钥重新签名（见第十五节待确认问题 1）。

### 5.5 测试密钥

- 服务端测试每次临时生成密钥。
- `server/tool/make-rule-signature-test-fixture.mjs` 生成 `app_flutter/test/fixtures/rule-signature-test.json`：4 把临时测试密钥（active、retired、revoked、不受信任），只写出公钥和签名，私钥不保存；Dart 客户端测试与 Node 测试验证**同一份**文件，结论相同（active、retired 通过；revoked、untrusted 拒绝；内容多一个空格即拒绝）。

### 5.6 生产密钥：**待部署时由用户执行**

本次没有生成或安装任何生产私钥。部署官方规则包功能前需要：

1. 在可信的离线电脑上生成 Ed25519 私钥（PKCS#8 PEM），例如 `node -e "const c=require('crypto');process.stdout.write(c.generateKeyPairSync('ed25519').privateKey.export({type:'pkcs8',format:'pem'}))" > rule-signing-key.pem`。它与更新签名密钥、离线授权密钥必须是三把不同的密钥，不进入仓库。
2. 把私钥放到服务器数据目录（权限 0600），由任务 09 的发布接口通过配置（建议环境变量 `TTM_RULE_SIGNING_KEY_FILE`）读取。
3. 用 `createRuleSigner(私钥)` 得到 `keyId` 和 `publicKey`，写入 `rule_package_trust.dart` 的 `trustedRuleSigningKeys`，发布带该公钥的客户端，**之后**才能发布官方规则包。
4. 服务器自身的验签配置（`createRuleVerifier`）使用同一公钥。

---

## 六、四道把关流水线

### 6.1 入口

- Dart：`runGates(规则包文本或对象, {mode, channel, signatureVerified?, params?, previous?, trial?})`。
- JSON：`{"op": "gate", "package": ..., "input": {...}}`；服务端通过 `requestEngine` / `createEngineWorker` 调用同一份编译产物。

| 输入 | 说明 |
|---|---|
| `mode` | `user`（自制、文件、分享码）、`submission`（投稿审核）、`official`（后台、官方目录） |
| `channel` | 见第四节；`official` 模式只能配 `official_catalog` / `admin`，反之亦然，否则请求错误 `E_REQUEST` |
| `signatureVerified` | 官方目录渠道由调用方在引擎外验签后填写 |
| `params` | 试算用的参数（不填用默认值）。修订后平台语义测试集只用规则包自己的 `semanticParams` |
| `previous` | 同一规则包的上一版本；填写时检查版本规则 |
| `trial` | `{"stage", "input"}`；填写时执行试算 |

### 6.2 输出

```json
{
  "accepted": true,
  "mode": "user", "channel": "file",
  "package": {"id", "name", "version", "language", "source", "scope", "contentHash", "computationDigest", "nodeCount"},
  "gates": [
    {"gate": "format", "title": "第一道：格式与静态检查", "status": "passed", "errors": []},
    {"gate": "tests", "status": "passed", "results": [...], "coverage": {"passed", "required", "covered", "items": [...]}, "errors": []},
    {"gate": "translation", "status": "passed", "lines": [...], "text": "...", "errors": []},
    {"gate": "semantic", ...仅 submission / official},
    {"gate": "version", ...仅提供 previous 时},
    {"gate": "trial", ...仅提供 trial 时}
  ],
  "problems": [{"code", "message", "path", "via", "aiText", "gate"}],
  "aiText": "规则包「…」未通过检查，共 N 个问题，请逐条修改后重新提交：\n1. 规则包错误（E_…），位置 …：…"
}
```

- `accepted` = 没有任何问题。格式、测试与覆盖、语义测试集（需要时）、版本规则（需要时）都是阻断项；试算失败只报告、不阻断（试算数据由用户输入）。
- 第一道尽量一次列出多个问题：解析或加载失败、身份问题、缺少测试、某个阶段没有测试（`E_TESTS_STAGE`）会同时报告，方便一次交给 AI 修改。规则包无法加载时，后两道标为 `skipped`。
- 每个问题的 `aiText` 形如「规则包错误（E_TEST_FAILED），位置 /tests/0：测试样例「年级时薪：高一 90 分钟 = 150」未通过：「正式课」预期 160，实际 150」。

### 6.3 第一道检查项

JSON 安全（第三节）→ 来源与身份（第四节）→ 大小上限 → 引擎全部静态检查（白名单、引用存在、循环引用、作用域、档位、生命周期声明、lineId 唯一、节点数、嵌套、档位数、年级行数、字段数、测试条数）→ `tests` 必填且每个阶段至少一条测试。

---

## 七、覆盖检查（第二道）

跑测试时引擎记录实际走到的分支和边界（`CoverageRecorder`，只记录，不改变结果、步数和哈希，已测试），再与规则包结构对照（`coverageItems`）：

| 要求 | 何时适用 | 缺少时的提示（节选） |
|---|---|---|
| 每个 `if` 的每个分支（含否则） | 所有 `if` | 「条件分支（if），缺少……：第 1 个条件成立」 |
| 每个 `case` 的每个匹配值和默认分支 | 所有 `case` | 「匹配「trial」」「默认分支（都不匹配）」 |
| `is_empty` 为空与不为空（空值情况） | 所有 `is_empty` | 「值为空」 |
| 明细 `when`、替代声明 `when`、权益创建 `when` 的成立与不成立 | 写了 `when` 时 | 「条件不成立（不输出该明细）」 |
| 每个档位边界的低于、等于、高于 | `tiered`、`tier_pick`、`segmented`（按区间起点）、`allocate`（按各组总数量） | 「数值恰好等于边界 60」 |
| 每个单节课分支至少一条测试 | 声明了的分支 | 「单节课试听课分支……至少一条走到该分支的测试」 |
| 期间阶段：至少一条期间测试；有课次恰好落在期间第一天或最后一天；有课次落在期间之外 | 有期间阶段 | 「课次落在期间之外（应被排除）」 |
| 延迟权益：创建、兑现；分多期时部分兑现；声明期限时到期作废 | 每个权益模板 | 「到期作废（30 天后仍有剩余）」 |
| 同一时刻的课：一条 sessions 测试中同一学生两节课 UTC 时间相同 | 规则读取 `student.priorRegularHours*` | 「同一学生有两节课的 UTC 开始时间完全相同」 |

档位边界的约定：

- 要求的边界取规则包自己的档位（字面量或参数默认值的每个 `from` 和 `to`）；参数没有默认值时，取测试实际用到的边界。按边界值而不是档序号记录，测试可以用别的参数。
- 边界不大于 0，或连续区间语义（`tier_pick`、`allocate`）的第一档下界，不要求「低于」（这些值要么不可能、要么本身就是报错）。

覆盖不到的定义（没有被引用的 `definitions`）也会报缺少，提示中可以据此删除无用定义。方案第七节示例原包只有两条测试，按此检查会列出 10 条缺项（已作为共享用例）。

---

## 八、中文回译（第三道）

`translatePackage(package)` 直接从编译后的表达式树逐节点生成中文，结果只由内容决定（定义按名称排序，单节课分支按固定顺序，数组保持原顺序），规范化前后结果相同（已测试）。结构：

1. 抬头：名称、ID、版本、规则语言、来源（官方 / 非官方）、机构级或计薪组级；作者说明原文另列，并注明「不参与计算」。
2. 一、参数：类型、精度、上下限、选项、默认值（年级表逐行、档位逐档）。
3. 二、自定义字段：归属、类型、稳定字段 ID。
4. 三、公共定义：`〔定义 名称〕 = …`。
5. 四、单节课：四个分支逐一说明（未声明的分支写明后果，例如「未声明鸽子课分支：任何课型的鸽子课都没有薪资」）；每条明细写 lineId、类型、金额表达式、输出条件、原因、附带数据和舍入方式。
6. 五、延迟权益：创建事件与条件、权益值、兑现时机与期数、计价依据（origin / current）、期限、五项生命周期处理。
7. 六、期间汇总：期间类型、半开区间、时区、宽限天数、替代按课计薪的条件与明细、每条期间明细与结算方式。
8. 七、测试样例清单。

表达式翻译要点：数据用中文名（`lesson.hours` → 课时（小时）），集合汇总内用「该课次的……」，课型、试听类型的取值带中文（「正式课（regular）」），算术用 + − × ÷ 并用括号分组，`lookup` 写成「年级表「…」中当前年级的「…」（没有该年级或未填写时报错）」；`tiered` 先写正式语义，再按默认档位展开成「超过 X 小时的部分每小时（再）加 Y 元」，单位由取值表达式（课时 / 分钟）和档位字段类型（金额）推断，推断不出时写「每单位」。

示例（`gate-samples/gate-grade-hourly.ttmrule`，节选）：

```
〔定义 hourly〕 = 如果 学生自定义时薪 为空，则 年级表「年级价格表」中当前年级的「正式课时薪」（hourly）（没有该年级或未填写时报错）；否则 学生自定义时薪。
鸽子课分支（适用于标记为鸽子课的任何课型）输出：
  · 明细「鸽子课」（lineId no_show，普通明细，不得为负）金额 = 按 课型 取值：为 试听课（trial） 时 0；其他值时 这节课按本课型正常上课的金额 × （参数「鸽子课计薪比例」 ÷ 100），最终按四舍五入（远离零）取整到分。
· 明细「超课时奖励」（lineId overtime_bonus，普通明细，不得为负）金额 = （对 当月课次 中满足〔（该课次的课型 ＝ 正式课（regular）） 且 （该课次的是否鸽子课 为否） 且 （该课次的学生自定义时薪 为空）〕的各项，求 该课次的课时（小时） 之和） 按 档位参数「超课时奖励档位」 累进计算（仅超出部分：……）；按默认档位：超过 60 小时的部分每小时加 8 元；超过 100 小时的部分每小时再加 12 元，最终按四舍五入（远离零）取整到分；结算方式：结算后锁定。
```

也可单独调用 `{"op": "translate"}`，返回 `{lines, text}`。

---

## 九、试算（第四道）

`runTrial(engine, {"stage", "input"})`，JSON 操作 `trial`（或在 `gate` 中传 `trial`）。`stage` 为 `session`、`sessions`、`period`、`periodFor`、`obligations` 时直接调用引擎对应阶段；`month` 用某个期间的真实课次试算：

1. 全部课次按全序计价键累计计价（`sessions`，期间外的课只参与累计）；
2. 每节课的明细金额作为已确认的 `lines` 交给期间阶段；
3. 合计 = 期间内单节金额 − 被期间替代的单节明细 + 期间明细，返回 `sessions`、`period` 两段原始结果和 `summary {lessonCount, perLessonTotal, replacedTotal, periodTotal, total, totalFen}`。

共享用例：5 节初中 2 小时 + 1 节自定义时薪 + 1 节试听 + 1 节上月课，档位改为「5 小时起每小时 10 元」，合计 1130 + 50 = 1180.00。

---

## 十、平台语义测试集

### 10.1 机制

- 版本 `ttm-semantic-suite@1`，场景与判定写在引擎里（`lib/src/semantic_suite.dart`），随引擎编译进服务端产物：服务端 Docker 镜像里没有 `rule-packs/`，放在引擎中才能保证两端是同一套、并受产物新鲜度检查约束。场景或判定变化时提高版本号并重建产物。
- 不需要规则包自带测试：用参数（修订后：把关中用规则包的 `semanticParams`，单独调用 `semanticSuite` 时依次取请求 `params`、`semanticParams`、默认值）和平台生成的场景运行规则，检查与具体机构无关的不变量。年级取参数中年级表的年级（最多 4 个），档位边界取参数与字面量档位。
- 场景中出现缺少数据、查表缺项等错误只算「该场景不适用」并计入 `skipped`；出现负数基础明细、除零、溢出、递归、超出步数预算、档位落空、分配区间未覆盖则判为规则缺陷。
- 模式：`user` 不运行；`submission`、`official` 运行且必须通过。也可单独调用 `{"op": "semanticSuite", "params": ...}`。

### 10.2 检查项

| id | 内容 |
|---|---|
| `deterministic` | 同一输入重复计算结果相同；批量课次倒序、期间课次换顺序结果相同；权益事件一次处理与分两批（带上次快照）处理结果相同 |
| `non_negative_base` | 常见输入下普通明细不出现负数 |
| `no_runtime_faults` | 常见输入下不出现除零、溢出、递归、超出步数预算、档位落空 |
| `session_monotonic_duration` | 其他条件相同时，课时（转化奖励课为奖励课时）更长，单节金额不变少 |
| `no_show_not_above_normal` | 鸽子课金额不超过同一节课正常上课的金额 |
| `same_instant_consistency` | 同一时刻的两节课与相隔一分钟（先后顺序不变）的两节课金额相同（D30） |
| `period_partition` | 2026～2028 年逐段取日期：期间包含该日、与前后期间首尾相接；滚动期间长度正确；期间第一天与最后一天的课计入，前一天和结束日的课排除 |
| `period_monotonic_hours` | 正式课课时在档位边界前后取点（−1、等于、+1）递增时，期间合计不变少 |
| `replace_no_double_pay` | 有替代按课计薪时：没被替代、仍按课拿钱的课，去掉后不应改变替代用的期间明细 |
| `obligation_conservation` | 已兑现数量 + 剩余数量 = 权益总量，且不为负 |

每项结果为 `passed`、`failed`、`not_applicable`（修订后另有 `inconclusive`，见第十六节），并给出场景数、跳过数和最多 5 条失败说明（带可复制给 AI 的场景输入），例如：「平台语义测试「鸽子课金额不超过同一节课正常上课的金额」未通过：鸽子课 100 元高于正常上课的 50 元；场景输入 {…}」。

官方样例通过全部适用项；任务 03 的全职能力样例（替代按课计薪）也通过 `replace_no_double_pay`。在 Node 中官方模式完整把关约 1.2 秒，用户模式约 0.1～0.3 秒。

---

## 十一、版本规则

- `PackageVersion.parse`、`compareVersions`：按整数逐段比较（`1.10.0 > 1.9.0`）。
- **金额算法摘要** `computationDigest`：去掉只影响身份、文案和测试的内容后的规范化 SHA-256。去掉的是：顶层 `id`、`name`、`version`、`description`、`source`、`tests`、`fixtures`、`semanticParams`（修订新增）；参数、列、档位字段、自定义字段的 `label` 与 `description`；明细显示名 `line` 和文字形式的 `reason`；权益的 `description`。其余（表达式、参数类型与默认值、上下限、期间定义、结算方式、lineId 等）都算金额算法。
- `checkVersionChange(上一版, 新版)`（JSON 操作 `versionCheck`，或在 `gate` 中传 `previous`）：
  - id 不同 → `E_VERSION_ID`；
  - 内容变了但版本号没变或变低 → `E_VERSION_NOT_NEWER`；
  - 只升修订号但金额算法摘要变了 → `E_VERSION_BUMP`（「改金额算法必须升主版本或次版本（例如 1.1.0），只改文案才升修订号」）；
  - 返回 `bump`（major / minor / patch / none / downgrade）、`contentChanged`、`computationChanged` 和两版摘要。

---

## 十二、新增的 JSON 操作

`handleJsonRequest` 新增 `gate`、`canonical`、`translate`、`identity`、`versionCheck`、`trial`、`semanticSuite`，原有操作的请求与响应不变。服务端通过既有的 `requestEngine` / 工作线程使用，没有新增 HTTP 接口。

---

## 十三、改动文件

| 文件 | 改动 |
|---|---|
| `packages/salary_rules/lib/src/gates.dart` | 新增：四道把关流水线、`canonicalForm` |
| `…/coverage.dart`、`coverage_recorder.dart` | 新增：覆盖要求与运行记录 |
| `…/translate.dart` | 新增：中文回译 |
| `…/trial.dart` | 新增：试算与月度合计 |
| `…/semantic_suite.dart` | 新增：平台语义测试集 |
| `…/identity.dart` | 新增：渠道、身份检查、导入身份 |
| `…/versioning.dart` | 新增：版本比较、金额算法摘要、版本规则 |
| `…/expr.dart` | 节点保存子节点 `children`；`if`、`case`、`is_empty`、四种档位积木加覆盖记录钩子（只在测试覆盖时生效） |
| `…/calculator.dart` | 可选 `coverage`；统一 `newContext`；记录分支、期间边界、同一时刻、替代条件 |
| `…/obligations.dart`、`lines.dart`、`test_runner.dart` | 记录权益动作、明细与权益 `when`；`runPackageTests` 可传 `coverage`；新增 `testStageOf` |
| `…/package.dart` | 先查格式与语言；id 与版本格式；保存已编译定义 |
| `…/compiler.dart`、`params.dart` | 白名单与类型集合提为常量；暴露已编译定义 |
| `…/api.dart`、`lib/salary_rules.dart` | 新操作与导出 |
| `packages/salary_rules/test/gates_test.dart`、`schema_test.dart`、`schema_validator.dart` | 新增 88 项测试 |
| `rule-packs/schema/ttmrule.schema.json` | 新增：JSON Schema |
| `rule-packs/gate-samples/gate-grade-hourly.ttmrule`、`official-grade-hourly.ttmrule`、`gate-cumulative.ttmrule`、`gate.cases.json` | 新增：通过全部把关的样例与 44 个共享把关用例 |
| `server/src/rule-signing.mjs` | 新增：签名、验签、整行校验、发布准备 |
| `server/src/vendor/salary-rules.js`、`salary-rules.manifest.json`、`server/test/fixtures/salary-engine-dart-responses.json` | 重新构建（产物 330,461 字节，SHA-256 `bf548741…`；源码 SHA-256 `75687844…`，33 个文件） |
| `server/tool/salary-engine-shared.mjs` | 共享请求加入把关用例、每份规则包的把关报告与规范化结果、把关上限用例 |
| `server/tool/make-rule-signature-test-fixture.mjs` | 新增：生成客户端签名测试样例（临时测试密钥） |
| `server/test/rule-gates.test.mjs`、`engine-match.mjs` | 新增 8 项测试；`matchSubset` 移到共用文件 |
| `server/test/salary-engine.test.mjs` | 改用共用 `matchSubset`；请求数断言改为「非把关请求仍为 48 个」 |
| `app_flutter/lib/domain/services/rule_package_signature.dart`、`rule_package_trust.dart` | 新增：官方规则包签名校验服务与受信任公钥（空） |
| `app_flutter/test/rule_package_signature_test.dart`、`test/fixtures/rule-signature-test.json` | 新增 4 项测试与样例 |

---

## 十四、验证

以下为第一轮结果；修订后的结果见第十六节第 6 部分。

```
packages/salary_rules> dart analyze   → No issues found!
packages/salary_rules> dart test      → 00:01 +263: All tests passed!（原 175 项 + 新增 88 项；golden-hashes.json SHA-256 前后相同）
server> npm run build:salary-engine -- --dart D:\flutter\bin\dart.bat
        → 已生成 salary_rules@1.0.0（Dart 3.13.0），产物 330461 字节
        → 共享请求 113 个，JS 与 Dart VM 响应逐字节一致
        → 原有 48 个请求：请求哈希与响应哈希全部与重建前相同
server> npm test                      → tests 54, pass 54, fail 0, skipped 0（原 46 + 新增 8）
app_flutter> flutter analyze          → 145 issues found（全部为原有 info，新文件 0 条）
app_flutter> flutter test             → +411 ~3: All tests passed!（原 407 + 新增 4，跳过 3）
app_flutter> flutter build windows --release --dart-define=TTM_CLOUD_URL=https://api.teacherdesk.top
        → √ Built build\windows\x64\runner\Release\teacher_time_manager.exe
```

关于构建：构建时用户正在运行该目录下的测试版（PID 42780，13:57 启动），按指令没有结束进程，也没有启动新版本。构建成功，但新增服务尚未被任何界面或业务代码引用，编译后被裁剪，`data/app.so`（13:48）和 exe（11-04 23:22）都没有被重写，正在运行的测试版不受影响；构建结束后该进程仍在运行。接入界面后（任务 10）再构建时，需要先退出正在运行的版本。

---

## 十五、偏离、待确认问题与遗留风险

### 偏离与实现约定

1. **`docs/agent-work/README.md` 未登记**：通用约束要求登记，本次指令明确不改该文件。
2. **`tests` 必填放在把关第一道**，`RulePackage.load` 仍允许没有测试（理由见 2.3）。
3. **语义测试集放在引擎代码中**，没有放 `rule-packs/semantic-suite/`（理由见 10.1；任务指令允许「或类似位置」）。
4. **试算失败不阻断把关**；版本检查只在提供上一版本时执行。
5. 客户端签名服务按收到的字节核对摘要，不重新规范化（见 5.3）。

### 待确认问题（第一轮提出；用户已于 2026-11-05 全部答复，落实见第十六节）

1. **撤销后的重新签名放在哪里**：任务 06 的触发器禁止修改已发布行的 `signature` / `signing_key_id`。可选：
   - A. 新增追加式表 `rule_package_signatures(id, version, key_id, signature, created)`，验证时接受其中任一未撤销签名（推荐，需迁移，任务 09 做）；
   - B. 用新密钥发布新的修订号版本（只改版本号，金额算法摘要不变），但仍引用旧版本的历史修订无法再验证；
   - C. 放宽触发器，允许为已发布行追加签名（破坏「发布后不可变」）。
   验证器已支持一份包带多个签名，三种做法都能接上。
2. **服务器下发的撤销列表是否需要签名**：目前设计为随官方目录经 HTTPS 下发、只取并集（只能减少信任）。如需防止中间人「多撤销」导致官方包暂时不可用，可另设根密钥签名撤销列表。
3. **`replace_no_double_pay` 对通用 `period` 写法的口径**：`monthly` 简写能区分 `mode: replace` 的明细；通用写法无法区分，目前把全部普通明细都当作替代用明细，混合「替代 + 另加奖励」的官方包可能被误报。可选：A. 保持；B. 规则语言增加明细级标记（属于规则语言变更）；C. 通用写法下只做报告不阻断。
4. **语义测试集使用的参数**：默认值不完整（例如年级表默认为空）的包，大部分场景会被跳过但仍可能判为通过。可选：要求官方与投稿审核必须提供有代表性的 `params`，或跳过比例超过阈值时判为不通过。
5. **覆盖检查对用户包的严格程度**：目前三种模式都必须满足全部覆盖要求（方案第十节）。如果老师自制规则时觉得负担过重，可改为用户模式只提示、不阻断。
6. **自制渠道的 ID**：AI 生成后粘贴的规则包，除非 id 已是本账号自己的 `user.<随机>`，一律分配新 ID（方案「id 由软件生成」）。请确认。

### 遗留风险

- 生产签名密钥与客户端公钥尚未配置（第五节第 6 部分），在此之前客户端不会接受任何官方规则包。
- 签名模块和把关接口尚未接入服务端 HTTP 接口与后台（任务 09/15）；客户端服务尚未接入官方目录下载与缓存（任务 10）。
- 引擎版本号仍为 1.0.0：新增的是把关与工具操作，计算结果没有变化；如果以后修改语义测试集的判定，需要同时提高 `semanticSuiteVersion`（修订时已提高到 2）。
- `rule-signing.mjs` 是新文件，`server/deploy/` 中按文件名列清单的旧脚本不会带上它（`Dockerfile` 复制整个 `src/` 会带上）。

---

## 十六、修订记录（2026-11-05，按第十五节答复）

### 16.1 用户决定与落实

| # | 问题 | 用户决定 | 落实 |
|---|---|---|---|
| 1 | 撤销后的重新签名 | 方案 A：新增追加式签名表 | **不在本任务**，由协调方安排到任务 09（含迁移）。验证器已支持一份包带多个签名，接上即可 |
| 2 | 撤销列表 | 保持现状：经 HTTPS 下发、只取并集、不签名 | 无改动 |
| 3 | `replace_no_double_pay` 的口径 | 方案 B：规则语言增加期间明细级标记 | **已改**，见 16.2 |
| 4 | 语义测试集的参数 | 官方包与投稿包必须提供代表性参数；跳过比例超过阈值即不通过 | **已改**，见 16.3 |
| 5 | 用户包的覆盖检查 | 保持阻断 | 无改动 |
| 6 | 粘贴 / AI 生成包的 ID | 确认：除本账号自己的 `user.<随机>` 外一律分配新 ID | 无改动 |

### 16.2 期间明细的 `mode`

语法与 `monthly` 简写一致：期间明细（`period.lines[*]`）可写 `"mode": "replace"` 或 `"mode": "add"`。

- `replace`：这条金额用来**替代**被替代的单节明细（全职底薪、全职阶梯）。
- `add`：在按课计薪之外**另加**的钱（全勤奖、超课时奖励），可以统计已经按课计薪的课。

校验规则（第一道把关与 JSON Schema 一致）：

| 期间阶段 | 要求 | 错误 |
|---|---|---|
| 声明了 `period.replaces`（替代按课计薪） | **每条**期间明细都必须写 `mode`，并且至少一条为 `replace` | `E_SCHEMA`，位置 `/period/lines/<i>/mode` 或 `/period/lines` |
| 没有 `period.replaces` | `mode` 可省略，按 `add`；写 `replace` 报错 | `E_SCHEMA`「mode 为 replace 的期间明细需要在 period.replaces 中声明……」 |
| `monthly` 简写 | 不变：`mode` 默认 `add`，`replace` 必须带本条的 `replaces` | 原有错误 |

选择「声明了替代时必填」的理由：替代模式下漏写一条就无法判断这笔钱是不是重复发放，必须由作者明确；没有替代时所有期间明细天然都是另加的钱，强制填写只增加负担。

其他落实：

- 引擎：`LineDecl.mode`（未写为 null）与 `effectiveMode`（默认 `add`）；`check` 操作的期间明细摘要增加 `mode`。**计算结果不变**，期间明细的输出 JSON 也不变（不输出 `mode`），所以其他样例的哈希不受影响。
- 平台语义测试集 `replace_no_double_pay` 精确使用标记：只把 `mode` 为 `replace` 的期间明细当作替代金额；没被替代、仍按课拿钱的课，去掉后不得改变这些明细的合计；`add` 明细是另加的钱，不参与比较。失败提示中给出改法：「替代声明的 when 应覆盖这些明细统计的全部课次；如果这条明细本来就是在按课计薪之外另加的钱，请把它的 mode 改为 add」。
- 中文回译：每条期间明细写明「方式：替代按课计薪（被替代的单节明细不再发放，改发这条金额）」或「方式：在按课计薪之外另加」。
- JSON Schema：`$defs/lineMode`；`periodLine.mode`；`period` 上的 `if/then/else` 约束（有 `replaces` 时每条必须有 `mode` 且 `contains` 一条 `replace`，否则不能写 `replace`）；测试内的校验器补了 `contains`。
- 样例：`samples/capability-wenxiaoxing-fulltime.ttmrule` 的两条期间明细补写 `"mode": "replace"`（不补写就无法通过新的结构检查）。

**黄金哈希变化（26 条中 3 条）**：全职能力样例补写 `mode` 后，规则包内容摘要变化；`calculationHash` 包含规则包摘要，`outputHash` 又包含 `calculationHash`，所以该样例 3 个带哈希的用例两项哈希都变了：

- `capability-wenxiaoxing-fulltime.cases.json#替代按课计薪：列出被期间金额替代的正式课；阶梯明细逐段可见`
- `…#规则包没有声明鸽子课处理：正式课鸽子课不产生薪资`
- `…#规则包没有声明鸽子课处理：试听课鸽子课同样不产生薪资`

这 3 个用例的预期金额、替代清单和阶梯分段仍然全部通过，说明只是规则包文本变了，计算结果没变。其余 23 条哈希不变。已用 `dart run tool/update_golden_hashes.dart` 重新生成，Node 测试读取同一文件核对通过。原有 48 个共享请求中，变化的是该样例的 5 个：`runTests`、上述 3 个用例，以及 `check` 用例（请求文本变化，且摘要多了 `mode`）。

新增共享用例：通用 `period` 写法下「替代明细 + 统计全部课次的另加奖励」通过重复计薪检查（旧的启发式会误报）；把同一条奖励标成 `replace` 则判为重复计薪；缺 `mode`、没有 `replace` 明细、无替代声明却写 `replace` 三种结构错误。

### 16.3 平台语义测试参数 `semanticParams`

- **位置**：规则包顶层新字段 `semanticParams`，写法与 `params` 相同，加载时按 `parameters` 声明逐项校验，错误位置写成 `/semanticParams/...`。只用于平台语义测试集，**不参与计薪**，也不计入金额算法摘要（改它不需要升主 / 次版本），但计入内容摘要和签名。选顶层字段而不是复用某条测试的参数：测试样例常常故意用边界参数，不一定有代表性；单独字段也方便审核人一眼看到。
- **必填**：投稿与官方模式下缺少时第一道之后的语义测试集直接判为不通过，错误码 `E_SEMANTIC_PARAMS`，提示「官方规则包和投稿规则包必须在顶层 semanticParams 中提供一套有代表性的参数（……年级表至少写一个年级并填满每一列……）」。用户模式不要求。
- **使用**：把关中只用 `semanticParams`；`gate` 请求的 `params` 只用于试算。单独调用 `semanticSuite` 时依次取请求 `params`、`semanticParams`、默认值。`prepareOfficialRelease` 去掉了 `params` 选项。
- **跳过阈值**：任一适用的检查，有**超过 20%** 的场景因缺少数据被跳过（包括全部被跳过），该项状态为 `inconclusive`，整体不通过，错误码 `E_SEMANTIC_COVERAGE`，位置 `/semanticParams`，并按次数列出最多 5 条跳过原因，例如「平台语义测试「单节课：……金额不会变少」有 48/72 个场景（66%）因缺少数据被跳过，超过上限 20%，结论不可靠。请在 semanticParams 中提供完整、有代表性的参数……跳过原因：E_LOOKUP_MISSING 年级表「grades」中年级「junior_high」的「trial」列没有填写（48 次）」。按每项检查而不是整体计算比例：期间连续性检查有数百个场景，整体比例会把其他检查全部被跳过的情况冲淡。规则缺陷类错误（负数、除零、溢出等）仍算失败，不算跳过。
- 语义测试集版本提高到 `ttm-semantic-suite@2`（判定规则变化）。
- 样例：三份 `gate-samples/*.ttmrule` 都加了 `semanticParams`。这三份是本任务新增的样例，没有黄金哈希；内容摘要变化已更新到共享用例。共享用例覆盖：缺少 `semanticParams`、年级表缺列导致超过 20% 跳过、`semanticParams` 含未声明的参数。
- 已知限制：平台场景不填写自定义字段，大量依赖自定义字段的规则包可能因跳过过多而不通过，需要以后为场景补字段值（可在 `semanticParams` 旁增加字段示例值，属于后续改进）。

### 16.4 改动文件（修订）

| 文件 | 改动 |
|---|---|
| `packages/salary_rules/lib/src/lines.dart` | `lineModes`、`LineDecl.mode` / `effectiveMode`；期间明细允许 `mode` |
| `…/package.dart` | 期间阶段 `mode` 校验；`semanticParams` 字段、校验与保存 |
| `…/semantic_suite.dart` | 版本 2；按 `mode` 判断替代明细；跳过原因统计、20% 阈值、`inconclusive`；默认使用 `semanticParams` |
| `…/gates.dart` | 投稿 / 官方模式要求 `semanticParams` 并用它运行语义测试集 |
| `…/translate.dart` | 期间明细写明方式；列出 `semanticParams` |
| `…/versioning.dart` | 金额算法摘要排除 `semanticParams` |
| `…/api.dart` | `check` 摘要带 `mode` |
| `packages/salary_rules/test/gates_test.dart`、`schema_test.dart`、`schema_validator.dart` | 新增 3 项单元测试、3 个 Schema 反例、`contains` 支持 |
| `rule-packs/schema/ttmrule.schema.json` | `semanticParams`、`lineMode`、期间 `mode` 约束 |
| `rule-packs/samples/capability-wenxiaoxing-fulltime.ttmrule`、`golden-hashes.json` | 补写 `mode`；3 条哈希更新 |
| `rule-packs/gate-samples/*.ttmrule`、`gate.cases.json` | `semanticParams`；共享把关用例 44 → 52 |
| `server/src/rule-signing.mjs` | `prepareOfficialRelease` 去掉 `params` |
| `server/src/vendor/*`、`server/test/fixtures/salary-engine-dart-responses.json` | 重新构建（产物 336,939 字节，SHA-256 `d0b92989…`；源码 SHA-256 `58f5d87a…`，33 个文件） |
| `app_flutter/test/fixtures/rule-signature-test.json` | 按更新后的官方样例重新生成（临时测试密钥）；`app_flutter/lib` 未改 |

### 16.5 待确认问题

无。

### 16.6 修订后的验证

```
packages/salary_rules> dart analyze   → No issues found!
packages/salary_rules> dart test      → 00:01 +277: All tests passed!（第一轮 263 + 修订新增 14，其中共享把关用例 8 个）
server> npm run build:salary-engine -- --dart D:\flutter\bin\dart.bat
        → 已生成 salary_rules@1.0.0（Dart 3.13.0），产物 336939 字节
        → 共享请求 121 个，JS 与 Dart VM 响应逐字节一致
server> node tool/make-rule-signature-test-fixture.mjs → 已写入测试签名样例（cca7f2f3…）
server> npm test                      → tests 54, pass 54, fail 0
app_flutter> flutter test             → +411 ~3: All tests passed!
```

修订没有改 `app_flutter/lib`，只重新生成了测试样例，因此没有重新执行 `flutter analyze` 和 `flutter build windows`；正在运行的测试版（PID 42780）未受影响，也没有被结束。
