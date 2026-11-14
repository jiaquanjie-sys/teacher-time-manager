# 任务 04：服务端引擎与双端一致性 · 工作记录

| 项 | 内容 |
|---|---|
| 日期 | 2026-11-04 |
| 依据 | `docs/salary-rule-framework-design-2026-11-02.md`（第七版）第四节 4.1、第十三节；决策 D33、D35、D41～D43；任务 03 工作记录第八、九、十节 |
| 范围 | `server/` 新增引擎封装、构建脚本与测试；`packages/salary_rules/` 新增 JS 入口与对照工具（不改引擎语义） |
| 未改动 | `server/src/server.mjs`、`record-sync.mjs`、`data-transfers.mjs`、`data-pack-*`、`sync-schema.*`、`updates.mjs`、`app_flutter/`、数据库、`src/`、方案文档、`docs/agent-work/README.md`；未打包、未部署 |
| 引擎版本 | `salary_rules@1.0.0`，规则语言 `language: 1`，Dart SDK 3.13.0 编译 |

---

## 一、结果摘要

1. `dart compile js` 方案可行，**不需要另写 JS 引擎**：编译产物在 Node v24.16.0 的独立 vm 上下文中加载，48 个共享请求的响应与 Dart VM **逐字节一致**。
2. 产物 `server/src/vendor/salary-rules.js`（236,005 字节）与清单随仓库提交，Docker 构建不需要 Dart SDK。
3. 构建可复现：连续两次构建，产物、清单、对照文件三个文件的 SHA-256 均不变。
4. 新鲜度检查：引擎源码改了而没有重新构建时，`npm test` 失败，并列出变化的文件；仓库外（Docker 镜像布局）带说明跳过。
5. 服务端 `npm test`：**46 项全部通过**（其中新增 10 项）；引擎 `dart test`：**175 项全部通过**，`golden-hashes.json` 未变。

---

## 二、构建流水线

```
packages/salary_rules/bin/salary_rules_js.dart   JS 入口：把 handleJsonRequest 挂到全局 salaryRulesHandleJsonRequest
        │  dart compile js -O2 --no-source-maps
        ▼
server/src/vendor/salary-rules.js                编译产物（提交）
server/src/vendor/salary-rules.manifest.json     引擎版本、Dart SDK、产物与源码 SHA-256（提交）
server/test/fixtures/salary-engine-dart-responses.json   Dart VM 对照结果（提交，测试用）
```

命令（在 `server/` 下）：

```powershell
npm run build:salary-engine -- --dart D:\flutter\bin\dart.bat
# 等价于 node tool/build-salary-engine.mjs --dart <dart>；也可设环境变量 DART
```

脚本 `server/tool/build-salary-engine.mjs` 依次执行：

1. `dart --version` 记录 SDK 版本；`dart pub get --offline`。
2. `dart compile js -O2 --no-source-maps` 编译到临时目录。不生成 source map，产物里没有本机路径。
3. 由 Node 生成全部共享请求文本（见第五节），写入临时文件；`dart run tool/dump_responses.dart` 用 **Dart VM** 执行同一批请求文本。
4. 用新产物执行同一批请求，与 Dart VM 响应逐字节比较。**任一不同即报错退出，不写入任何文件。**
5. 再算一次源码哈希，确认构建期间源码没有变化，然后写入产物、清单和对照文件。

清单内容（节选）：

```json
{
  "engine": "salary_rules", "version": "1.0.0", "language": 1,
  "engineId": "salary_rules@1.0.0", "dartSdk": "3.13.0",
  "compile": "dart compile js -O2 --no-source-maps bin/salary_rules_js.dart",
  "artifact": {"file": "salary-rules.js", "bytes": 236005, "sha256": "5b28370d…a69320bc"},
  "sources": {"sha256": "36e1993b…26aa48b453", "files": [25 个文件逐个的 SHA-256]}
}
```

源码哈希的范围是 `pubspec.yaml`、`bin/salary_rules_js.dart` 和 `lib/**/*.dart`。换行统一为 LF 后再计算，避免不同检出方式误报过期。

---

## 三、新鲜度检查

`server/test/salary-engine.test.mjs` 中：

| 测试 | 仓库内 | 仓库外（Docker 镜像） |
|---|---|---|
| 产物 SHA-256、字节数与清单一致；引擎上报版本与清单一致；对照文件与清单属于同一次构建 | 执行 | 执行 |
| 清单的源码哈希等于当前 `packages/salary_rules` 源码哈希，`pubspec.yaml` 版本等于清单版本 | 执行；不一致时列出变化文件，并给出重新构建命令 | 跳过，说明「仓库外没有 packages/salary_rules 与 rule-packs/samples」 |
| 共享请求清单和每个请求文本的哈希与对照文件一致（样例或上限用例改了也要重建） | 执行 | 跳过 |

已实测：

- 临时在 `bin/salary_rules_js.dart` 末尾加一行注释，测试失败，提示「引擎源码已变化（bin/salary_rules_js.dart），请在 server/ 下运行 … 重新生成引擎产物」。改回后通过。
- 只复制 `package.json`、`src/`、`test/`、`tool/` 到临时目录模拟镜像：4 项按说明跳过，6 项通过；只有 `src/` 时也能 `import` 封装并取得 `engineInfo()`。

另外，封装首次加载产物时也会校验产物 SHA-256 和引擎版本与清单一致，不一致直接报错，不会带着不匹配的产物运行。

---

## 四、服务端封装 `server/src/salary-engine.mjs`

产物在 `vm.createContext({})` 的独立上下文中执行（只补一个 `self = globalThis`），不污染服务器全局对象。首次调用时才加载，之后复用。

| 导出 | 说明 |
|---|---|
| `requestEngine(request)` | 同步。请求为对象或 JSON 文本，返回 `{ok: true, result}` 或 `{ok: false, error: {code, message, path, via, aiText}}` |
| `handleEngineText(text)` | 同步，JSON 文本进、规范化 JSON 文本出 |
| `calculate(op, {package, params, input, options})` | 同步。`op` 限 `session`、`sessions`、`period`、`periodFor`、`obligations`，其他阶段抛 400 / `E_REQUEST` |
| `checkPackage(pkg)`、`runPackageTests(pkg)` | 同步；对应引擎的 `check`、`runTests` |
| `engineInfo()` | `{engine, version, language, engineId, artifactSha256, sourceSha256}` |
| `engineManifest()` | 读取清单 |
| `parseEngineJson(text)` | 无损解析：JS 数字表示不了的十进制保留为 `JSON.rawJSON`，再序列化时原样写回 |
| `createEngineWorker({timeoutMs = 10000, maxQueue = 32})` | 异步。在工作线程中执行，返回 `{request(req, {timeoutMs}), calculate(op, req, {timeoutMs}), close()}` |
| `createCalculationLimiter({max = 120, windowMs = 60000, clock, maxKeys = 10000})` | 按账号限流，见第六节 |

要点：

- **精确数字**：引擎返回的 JSON 数字都是精确十进制。封装用 Node 24 的 reviver 源文本和 `JSON.rawJSON` 解析，不会转成二进制浮点（D35）。调用方传精确数字时，用字符串或 `JSON.rawJSON('95.15')`。
- **资源上限与步数预算都在引擎内执行**（第七节已逐项验证 JS 中同样生效）。调用方只能通过 `options.stepBudget` 调低预算；超过 200,000 时引擎报 `E_SCHEMA`。
- **工作线程**：每次只派发一个请求，超时就终止线程，以 503 / `E_TIMEOUT` 拒绝，下一个请求重新启动线程。队列满时返回 503 / `E_BUSY`；`close()` 以 `E_ENGINE_EXIT` 拒绝未完成的请求。线程已 `unref()`，不阻止进程退出。这一层只用于服务器自我保护，不产生计算结果。
- 本任务**不新增接口**，也不接入 `server.mjs`，由任务 07、09 使用。

---

## 五、一致性测试

共享请求由 `server/tool/salary-engine-shared.mjs` 生成，构建脚本和测试共用：

| 类别 | 数量 | 内容 |
|---|---|---|
| 规则包内置测试 | 6 | `rule-packs/samples/*.ttmrule` 各一次 `runTests` |
| 用例 | 34 | 5 个 `*.cases.json` 的全部用例，请求的组装方式与 Dart `test/support.dart` 相同（28 个成功，其中 26 个带哈希；6 个预期报错） |
| 资源上限 | 8 | 见第七节 |

`server/test/salary-engine.test.mjs` 的 10 项测试：

| # | 测试 | 比对 |
|---|---|---|
| 1 | 产物与清单 | SHA-256、字节数、引擎版本 `salary_rules@1.0.0` |
| 2 | 新鲜度 | 见第三节 |
| 3 | 与 Dart VM 逐字节一致 | 48 个请求的响应 SHA-256 与对照文件全部相同 |
| 4 | 用例结果与黄金哈希 | `expect` 子集比对（与 Dart 的 `matchSubset` 规则相同）；**26 条 `calculationHash` / `outputHash` 与 `rule-packs/samples/golden-hashes.json`（Dart 测试用的同一文件）逐条相同**，没有遗漏或多余条目；6 个预期报错的错误码与路径前缀相同 |
| 5 | 内置测试 | 6 份样例规则包的内置测试在 Node 中全部通过 |
| 6 | 错误逐字相同 | 14 个失败请求（6 个样例 + 8 个上限）的 `code`、`message`、`path`、`via`、`aiText` 与 Dart VM 完全相同 |
| 7 | 资源上限 | 见第七节 |
| 8 | 封装接口 | 95.15 元/小时 × 1.5 小时 = 142.73（精确舍入）；默认参数 135.00；`check`；非法阶段、非法 JSON、未知操作；无损解析 |
| 9 | 工作线程 | 结果与同步调用相同；队列上限；超时后终止，下一个请求正常；关闭时拒绝未完成请求 |
| 10 | 限流 | 见第六节 |

**结果：Dart 与 Node 没有任何差异。**

---

## 六、按账号限流

`createCalculationLimiter` 采用固定窗口：每个账号在 `windowMs` 内累计成本不超过 `max`。

- `take(accountId, cost = 1)`：返回剩余额度；超限抛 429 / `E_RATE_LIMIT`，`retryAfter` 为距窗口结束的秒数。**被拒绝的请求不占用额度。**
- `cost` 可按工作量计，例如批量复算按课次数计；必须是 1～`max` 的整数，否则抛 400 / `E_RATE_COST`。
- 条目数达到 `maxKeys` 时清理过期账号；`remaining(accountId)` 和 `size` 供监控。
- 错误对象带 `status`，与 `server.mjs` 现有错误处理（`error.status ?? 500`）兼容。
- 测试覆盖：额度累计、拒绝不占额度、账号隔离、`retryAfter`、窗口重置、非法成本、过期清理。

---

## 七、资源上限在 JS 中的验证

| 用例 | 结果（Dart 与 Node 相同） |
|---|---|
| 规则包 256 KB 以上 | `E_LIMIT_SIZE`：规则包大小 256.1 KB，超过上限 256 KB |
| 5,001 个表达式节点 | `E_LIMIT_NODES`，定位 `/session/regular/amount/+/4999` |
| 嵌套 33 层 | `E_LIMIT_DEPTH` |
| 51 档 | `E_LIMIT_TIERS` |
| 夹具 `repeat` 10001 | `E_SCHEMA`，`/fixtures/many/repeat`：必须是 1～10000 的整数 |
| 2,000 节课、`options.stepBudget` 1000 | `E_STEP_BUDGET`：计算步数超过上限 1000 |
| 10,000 节课 × 每项约 21 个节点，默认预算 | `E_STEP_BUDGET`：计算步数超过上限 200000 |
| `options.stepBudget` 200001 | `E_SCHEMA`，`/options/stepBudget` |

另外验证了不调低预算时，2,000 节课的请求正常算出 2000.00。

---

## 八、部署说明

已写入 `docs/cloud-deployment.md` 的「服务器部署 → 计薪规则引擎（服务端 JS 产物）」：

- 产物随仓库提交；`Dockerfile` 原有的 `COPY src ./src` 会一并带上 `src/vendor/`，不需要改 Dockerfile，镜像里也不需要 Dart。
- 引擎源码或样例改动后，先在开发机运行 `npm run build:salary-engine -- --dart …`，再运行 `npm test`，然后上传 `server/`。
- 部署前核对三处引擎版本一致：清单的 `engineId`、`packages/salary_rules/pubspec.yaml` 的 `version`、`golden-hashes.json` 的 `engine`。**当前均为 `salary_rules@1.0.0`。** 容器内可用 `node --input-type=module -e "import('./src/salary-engine.mjs').then(m=>console.log(m.engineInfo()))"` 核对。

---

## 九、改动文件

| 文件 | 改动 |
|---|---|
| `packages/salary_rules/bin/salary_rules_js.dart` | 新增：JS 入口，只做转接 |
| `packages/salary_rules/tool/dump_responses.dart` | 新增：用 Dart VM 执行请求文件，供构建脚本生成对照结果 |
| `server/src/salary-engine.mjs` | 新增：引擎加载与封装、工作线程、限流 |
| `server/src/salary-engine-worker.mjs` | 新增：工作线程入口 |
| `server/src/vendor/salary-rules.js` | 新增：编译产物 |
| `server/src/vendor/salary-rules.manifest.json` | 新增：产物清单 |
| `server/tool/build-salary-engine.mjs` | 新增：构建脚本 |
| `server/tool/salary-engine-shared.mjs` | 新增：源码哈希、共享请求清单（构建与测试共用） |
| `server/test/salary-engine.test.mjs` | 新增：10 项测试 |
| `server/test/fixtures/salary-engine-dart-responses.json` | 新增：Dart VM 对照结果 |
| `server/package.json` | 新增脚本 `build:salary-engine`；`npm test` 不变 |
| `server/.gitignore` | 原有 `*.json` 规则会忽略清单与对照文件，增加两条放行规则 |
| `docs/cloud-deployment.md` | 新增「计薪规则引擎（服务端 JS 产物）」一节 |

引擎 `lib/` 没有任何改动；`dart analyze` 无问题，黄金哈希不变。

---

## 十、验证

```
packages/salary_rules> dart analyze   → No issues found!
packages/salary_rules> dart test      → 00:00 +175: All tests passed!（golden-hashes.json 的 SHA-256 前后相同）
server> npm test                      → tests 46, pass 46, fail 0, skipped 0
server> npm run build:salary-engine -- --dart D:\flutter\bin\dart.bat（连续两次）
        → 共享请求 48 个，JS 与 Dart VM 响应逐字节一致
        → salary-rules.js 5B28370D…、manifest 24C8ED88…、对照文件 4C1D56FF… 两次完全相同
```

---

## 十一、待确认问题与遗留风险

1. **限流与超时的初值**：限流默认每账号每分钟成本 120，工作线程超时默认 10 秒、队列上限 32。这些都是初值，任务 07 接入接口时按实际复算规模确定。超时属于服务器自我保护，返回 503，不是计算结果，也不写入任何记录。
2. **输入大小**：引擎限制规则包大小（256 KB）和步数，但不限制输入里的课次数量（夹具除外）。接口层应沿用 `server.mjs` 现有的请求体上限；批量复算是否另设课次上限，由任务 07 决定。
3. **Dart SDK 版本**：产物字节取决于 SDK 版本，清单记录为 3.13.0。换 SDK 后重建，产物可能不同；但构建脚本和测试会逐字节核对 Dart VM 与 JS 的响应，语义差异无法漏过。
4. **与通用约束的冲突**：`00-common-rules.md` 第六部分要求在 `docs/agent-work/README.md` 登记，本次任务指令明确不改该文件，因此**没有登记**。
5. **已有的 `.gitignore` 问题**：`server/.gitignore` 的 `*.json` 同样会忽略已有的 `src/sync-schema.json`、`src/data-pack-relations.json`、`src/data-pack-tables.json` 和 `test/fixtures/orphan-pack.json`。本次只放行了自己新增的两个文件，其他文件不在本任务范围。当前目录不是 git 仓库，暂不影响。
