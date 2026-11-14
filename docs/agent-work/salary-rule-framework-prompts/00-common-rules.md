# 00 通用约束（每个任务都要一起发给 AI）

你正在实现「计薪规则框架化（规则包）」项目中的一个独立任务。本文件是所有任务共用的约束；具体要做什么，以随后附上的任务文件为准。

## 一、权威依据

- 设计方案：`docs/salary-rule-framework-design-2026-11-02.md`（第七版）。
- 方案第一节的全部决策（D1 起，以方案中最新编号为准）是已确认的产品决策，不得自行改变。
- 现状盘点报告：`docs/agent-work/salary-framework-01-inventory.md`（旧算法位置、同步现状、实库快照），实现前先读相关部分。
- 本任务文件与方案有冲突时，以方案为准，并在回复中指出冲突。
- 遇到方案没有写清、必须自行决定才能继续的问题：**停下来列出可选做法和影响，等用户确认**，不要猜。

## 二、项目硬性规则

1. **产品只改 Flutter 桌面端**：`app_flutter/`。不要恢复或新建 Tauri / Vue 前端，不引入 WebView。
2. **`src/` 只保留迁移 SQL**：新业务代码不得写进 `src/`。
3. **不修改、不构建安卓端**：可以保证已安装的安卓版兼容，但不改安卓代码，也不构建 APK。
4. **合并到当前最新版**：在现有代码上改，沿用正式联网配置和现有启动路径；不得另建修复版、临时版或分叉版本。
5. **未经用户明确指示，不打包、不发布更新包、不部署服务器。**
6. **偏离方案先确认**：方案已于 2026-11-03 确认（第七版），按任务文件实施；如需偏离方案或任务文件，先向用户确认再改代码。
7. 默认用中文回复。代码风格、命名、注释密度与周围代码保持一致；注释只写代码本身表达不出的约束。

## 三、数据库改动规则（涉及表结构时必须一次做完）

实库是**正在登录使用的账号工作区库**（以 `.cursor/rules/apply-db-migrations-live.mdc` 中的路径为准）：`C:\Users\Administrator\Documents\TeacherTimeManager\accounts\da009163d04b000dff3814590b9af35771a5893619f46390237d16d6eff8eee1\8cef77ca-ffa3-498e-bff0-39a7728ce92a\data.db`。根目录的 `Documents\TeacherTimeManager\data.db` 是联网前的旧单机库，不要修改。热重载、热重启都不会运行迁移。

1. 在仓库根 `migrations/` 新增 `0xx_*.sql`（当前最新为 `049`，按顺序递增），并登记到 `migrations/manifest.json`。
2. 把同名 SQL 和 manifest 同步到 `app_flutter/assets/project_root/migrations/`。
3. **立即对实库执行**该 SQL，并写入 `schema_version`。多句 `ALTER` 逐句执行。
4. 用 `PRAGMA table_info(...)` 和 `SELECT version FROM schema_version` 核对每一列、每一张表和版本号都已存在。
5. 实库核对通过后，才能让代码查询新表、新列。
6. 执行实库变更前先备份实库文件。

## 四、计薪核心原则（任何任务都不得违反）

- 软件不内置任何机构的计薪算法；金额全部由规则包计算（D1、D2）。
- 规则包是声明式 JSON，不执行代码、不联网、不读写文件、不读取当前时间。
- 已结算、已锁定的薪资记录不可原地修改或删除；纠错、规则升级和回退只能追加冲销或调整记录（D29）。
- 规则和参数的每次修改都新增不可变修订和生效事件，不覆盖历史（D27）。
- 客户端金额只是预览；服务器用同版本引擎权威复算并确认（D33）。
- 金额计算禁止使用二进制浮点；舍入、空值、档位边界等语义以方案第五节第四部分为准（D35）。
- 不出现任何「启学」相关内容；该机构不在本次范围。

## 五、验证要求

按改动范围运行，并在回复中贴出结果摘要：

- Flutter（在 `app_flutter/` 下，Flutter 路径 `D:\flutter\bin\flutter.bat`）：`flutter analyze`、`flutter test`；涉及界面或运行行为时执行 `flutter build windows --release`，并通过项目根目录的 `启动桌面测试版.vbs`（运行 `app_flutter\build\windows\x64\runner\Release\teacher_time_manager.exe`）验证实际运行版本。
- 服务端（在 `server/` 下，Node `>=24.16 <25`）：`npm test`。
- 规则引擎：Dart 测试和服务端测试必须跑同一批规则样例（`rule-packs/`）。
- 涉及数据库：贴出实库 `PRAGMA table_info` 与 `schema_version` 核对结果。
- 测试失败不得跳过、删除或弱化断言来“通过”；如属已有失败，说明证据。

## 六、完成后的交付

1. 简要说明完成了什么、改了哪些文件、没有做什么。
2. 列出验证命令和结果。
3. 列出发现的方案问题或遗留风险（没有就写“无”）。
4. 在 `docs/agent-work/` 新增本任务的工作记录（文件名形如 `salary-framework-NN-简短名称.md`），并在 `docs/agent-work/README.md` 的表格中登记。
