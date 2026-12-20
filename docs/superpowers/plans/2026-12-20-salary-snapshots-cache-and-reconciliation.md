# 薪资快照、预估缓存与自动核算实施计划

> 业务依据：`docs/superpowers/specs/2026-12-20-salary-snapshots-cache-and-reconciliation-design.md`。第 13 节已确认事项不再讨论。
> 基线：`main` @ `2fc3b80`（已 fetch，与 `origin/main` 一致）。工作分支：`codex/salary-snapshots-cache-and-reconciliation`。
> 本计划授权范围内执行本地代码、测试、构建与本机启动验证。提交、推送、合并、真实账目迁移和发布仍待单独授权。

**Goal:** 记课后立即显示可信金额；非主设备本机计算不阻塞课次同步；完成快照、预估缓存和周期核算可追溯。

**Architecture:** 扩展现有 `SalaryComputeCoordinator`、`RulesFramework`、账本与同步。正式薪资仍只由主设备写入可同步账本；其他设备本机结果不进同步日志。页面读取一致快照，不重新定价已完成课程。

**Tech Stack:** Flutter/Dart、SQLite、现有规则引擎、`server/` Node 同步服务、`app_flutter/tool/build-updatable.ps1`。

## 开工核对（已完成）

- 正式入口：`app_flutter/lib/main.dart`（非 `main_public.dart`）
- 正式构建：`app_flutter/tool/build-updatable.ps1`，默认 `https://api.teacherdesk.top`
- 用户实际启动：开始菜单/桌面快捷方式指向 `C:\Users\Administrator\AppData\Local\Programs\TeacherTimeManager\teacher_time_manager.exe`（0.2.52+69）
- 测试启动器：根目录 `启动桌面测试版.vbs` → `app_flutter\build\windows\x64\runner\Release\teacher_time_manager.exe`
- 当前库 schema 66；最近写入账号库为 `51332793-...`（非规则文件中的旧路径）
- 保留未提交的 `AGENTS.md`、`.cursor/rules/project-delivery-guardrails.mdc` 及既有未跟踪文档

## 阶段 1：记课后 ¥0.00

**证据（只读）：** 账号 `51332793` 非主设备；课次 `77e99cf1-1bd2-447d-be05-51348c57dd19` 于 `2026-12-20T02:51:35Z` 记课完成；本地无 `salary_ledger_entries`、无 `salary_records`；文小星 `calc_mode=rules` 且年级时薪全为 0。首页 `computeSalary: false` 时缺账本会回退 `salaryForSession` → 旧时薪 0 → `¥0.00`。账本计算约 1 秒后发布预览，但非主设备 `ledgerReady` 仍为 false，首页不自动重载。切换周视图会再次加载，此时 published 预览可用，金额出现。服务器账目本次未能登录核对；该课次仍留在本地 `sync_journal`，当日诊断无 sync 事件。零合计账本仅见于已取消课次的正反记录，不是本次合法零值。

**修复：** 规则机构已完成课次缺正式金额时，禁止回退旧时薪 0；有 published 预览则显示本机计算金额；预览发布后即使非主设备也刷新首页。

**验证：** 合成夹具回归；不改真实账。

## 阶段 2–8

按方案第 11 节顺序：拆同步组、稳定课次身份、快照与撤销、四项指标、文件缓存、周期核算、隔离副本迁移。每阶段先补测试再改代码。真实数据迁移另取授权。
