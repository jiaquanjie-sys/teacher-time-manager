# Codex 阶段工作归档（2026-09～2026-11）

| 项 | 内容 |
|----|------|
| 归档日期 | 2026-11-01 |
| 归档人 | Cursor（用户回归后整理） |
| 工作区 | `D:\teacher-time-manager` |
| 版本快照 | `app_flutter/pubspec.yaml` → **0.2.34+35** |
| 正式 API | `app_flutter/config/production.json` → `https://api.teacherdesk.top` |
| Git | **当前工作区无 `.git`**，无法按 commit 追溯；以下依据磁盘代码、`docs/`、`packaging/` 发布说明与测试结果 |

---

## 1. 产品形态变化（一句话）

从 **单机本地优先（SQLite + 可选离线授权）** 演进为 **账号 + 云端 + 按记录增量同步** 的联网桌面主线，并增加 **Node 服务端、管理后台、会员、机构评价、安卓只读配套端、应用内增量更新** 等能力；Flutter 桌面仍是唯一可编辑产品端（符合 `legacy-desktop-frozen` 规则）。

---

## 2. 时间线（按主题，非完整 changelog）

### 2026-09：逻辑审计与辅导/课表底层修复

- 执行文档：[2026-09-logic-audit-fix.md](2026-09-logic-audit-fix.md)（课次 occurrence、记课/取消、月视图 meta、下一项任务、数据包等批次修复）。
- 状态：文档标记 **已实现**；以该文件为「Cursor 早期阶段」基线。

### 2026-10-11：全量代码审查 + P1/P2 修复

- 审查：[2026-10-11-code-audit.md](2026-10-11-code-audit.md)
- 修复：[2026-10-11-code-audit-fixes.md](2026-10-11-code-audit-fixes.md)
- 要点：Excel 覆盖导入事务、数据包 v2、迁移 runner 部分列已存在时继续执行、AI 批量排课事务、计薪取消后重算、打包脚本安全等；回归测试迁入 `audit_regressions_test.dart` / `audit_boundaries_test.dart`。

### 2026-10-11～12：云端上线与账号体系

- 服务器部署：[../server-deployment-2026-10-11.md](../server-deployment-2026-10-11.md)（`api.teacherdesk.top`、systemd、每日备份）。
- 云端会员：[../cloud-membership.md](../cloud-membership.md)（兑换码、30 天体验、只读到期界面、离线宽限等）。
- **0.2.15** 单机→云端自动迁移与管理员数据申请：[../cloud-data-migration-2026-10-12.md](../cloud-data-migration-2026-10-12.md)
- **0.2.16** 手机号/姓名/邮箱多标识登录：[../phone-accounts-2026-10-12.md](../phone-accounts-2026-10-12.md)
- **0.2.17** 管理员壁纸库：[../managed-wallpapers-2026-10-12.md](../managed-wallpapers-2026-10-12.md)
- 管理后台首发：[../admin-release-20261011.md](../admin-release-20261011.md)

### 2026-10-12～13：资料合并、直接 .ttmpack、完整性净化

- **0.2.18** 合并课次关联：[../merge-relations-fix-2026-10-13.md](../merge-relations-fix-2026-10-13.md)
- **0.2.19** 客户端直接导入导出 `.ttmpack`：[../direct-data-pack-2026-10-13.md](../direct-data-pack-2026-10-13.md)（后续云端版以管理员申请为主，见 0.2.15 文档）
- **0.2.20** 关联完整性审查与自动净化：[../data-integrity-audit-2026-10-13.md](../data-integrity-audit-2026-10-13.md)（服务端 `data_cleanup_events`、杜老师样包验证记录）

### 2026-10-12～24：交互与发布能力

- 机构/社交评价、目录、审核等发布说明：`docs/review-*-release-2026-10-12.md`、`docs/review-moderation-release-2026-10-11.md`
- 课表拖拽快捷键、鸽子课等：`docs/agenda-drag-shortcuts-release-2026-10-12.md`、`docs/no-show-lesson-release-2026-10-12.md`
- **应用内更新**：[../in-app-updates.md](../in-app-updates.md)（`ttm_updater.exe`、签名包、后台草稿发布）
- 缺陷修复：`docs/fixes/xls-long-cell-20261016.md`、`agenda-popover-20261017.md`、`wallpaper-update-package-20261024.md`
- **安卓只读端**：[../ANDROID.md](../ANDROID.md)、[../ANDROID-VALIDATION.md](../ANDROID-VALIDATION.md)

### 2026-10-29 及以后：同步与编辑保护（由方案到落地）

- **方案原文**：[../sync-editing-redesign-2026-10-29.md](../sync-editing-redesign-2026-10-29.md)（文档开头仍写「非实现完成报告」，供理解决策背景）。
- **当前代码已具备**：`/v2/sync/bootstrap|push|pull`、`RecordSyncStore`、`cloud_gate.dart` 内队列推送、冲突向导 `sync_conflict_guide.dart`；`docs/release-notes.txt` 与 `packaging/before-silent-sync-20261029-*` 表明 **静默同步/编辑保护改造已发布迭代**。
- **0.2.28～0.2.34** 小版本说明见 `packaging/release-0.2.28-notes.txt` … `release-0.2.34-notes.txt`（设置页滚动、只读库写入报错、在线更新路径等）。

---

## 3. 仓库结构（Codex 阶段新增/强化）

| 路径 | 作用 |
|------|------|
| `server/` | Node API、会员、快照/迁移、记录同步、壁纸、更新包、管理端、测试（15 个 `test/*.test.mjs`） |
| `app_flutter/lib/app/cloud_gate.dart` | 登录、工作区、记录同步主循环 |
| `app_flutter/lib/domain/services/record_sync_store.dart` | 本地同步状态与 outbox |
| `app_flutter/lib/domain/services/cloud_membership.dart` | 会员状态 |
| `app_flutter/lib/domain/services/legacy_cloud_migration.dart` | 旧单机目录首次迁移 |
| `app_flutter/lib/domain/services/offline_lease.dart` | 离线续签/宽限 |
| `app_flutter/lib/domain/services/app_update.dart` | 应用内更新 |
| `app_flutter/lib/mobile/` | 安卓配套（只读同步） |
| `app_flutter/config/production.json` | 正式云端地址（构建读取） |
| `packaging/` | 发布前快照、更新签名私钥目录、各版本 release notes、诊断用净化包等 |
| `tools/generate_cloud_pack_schema.py` | 客户端迁移变更后同步服务端包校验结构（见 0.2.15 文档） |
| `migrations/047～049` | 机构人员评价、内置机构、课表交互/快捷键等（manifest 已登记至 **049**） |

仍保留：`migrations/` + `src/modules/*/migrations/` 双路径清单、`release/license-issuer/` 离线授权工具（与云端会员并行存在）。

---

## 4. 数据与运行约定（回归后必读）

1. **产品只改 Flutter**（`app_flutter/`）；`src/` 仅 SQL 迁移路径，见 `.cursor/rules/legacy-desktop-frozen.mdc`。
2. **改库**：根 `migrations/` + `manifest.json` → 同步 `app_flutter/assets/project_root/migrations/` → **对实库执行**（`C:\Users\Administrator\Documents\TeacherTimeManager\` 或账号缓存 `accounts/.../data.db`），见 `apply-db-migrations-live.mdc`。
3. **联网构建**：默认 `production.json`；本地调试可 `--dart-define=TTM_CLOUD_URL=http://127.0.0.1:8080`（见 `docs/cloud-deployment.md`）。
4. **无 Git**：建议尽快 `git init` 或恢复远程仓库，否则无法 diff Codex 期与回归后改动。

---

## 5. 验证状态（归档日实测）

| 项 | 结果 |
|----|------|
| Flutter `flutter test` | **381 通过，2 跳过**（`~2` 为需显式环境变量的集成项，与历史文档一致） |
| Node `server` `node --test` | **退出码 0**（全量测试文件见 `server/test/`） |
| 客户端 schema | `schema_version` 迁移链至 manifest 末项 **049** |
| 数据包格式 | `dataPackVersion = 2`（`app_flutter/lib/domain/models/data_pack.dart`） |

---

## 6. 文档索引（按用途）

| 用途 | 入口 |
|------|------|
| 总索引 | [docs/README.md](../README.md) |
| 本地优先（历史决策） | [LOCAL-FIRST.md](../LOCAL-FIRST.md) |
| 云端部署与本地联调 | [cloud-deployment.md](../cloud-deployment.md) |
| 会员与发码 | [cloud-membership.md](../cloud-membership.md) |
| 应用内更新流程 | [in-app-updates.md](../in-app-updates.md) |
| 同步改造决策背景 | [sync-editing-redesign-2026-10-29.md](../sync-editing-redesign-2026-10-29.md) |
| Agent 专项 | 本目录 `2026-09-*`、`2026-10-11-*` |
| 各版本发布细节 | `docs/*-2026-10-*.md`、`packaging/release-0.2.*-notes.txt` |

---

## 7. 已知边界与遗留（Codex 文档中已声明）

- **整库快照时代**（15s 定时上传）的问题已在记录同步架构中替换；旧文档描述可能与现网行为不一致，以代码与最新 release notes 为准。
- **历史脏数据**：0.2.20 起净化逻辑防新脏数据；**不会自动批量改写** 线上旧快照，需用户重新登录/上传触发（见 data-integrity 文档）。
- **异地灾备**：服务器备份仍在单机磁盘，文档多次提醒需额外异地拷贝。
- **工作区杂项**：根目录存在 `_tmp_*.py`、`_verify_*.py` 等临时脚本；`packaging/` 体积大且含签名私钥相关路径，**勿提交公网、勿进安装包**（审查修复记录已强调）。
- **`sync-editing-redesign-2026-10-29.md`**：保留为产品/协议设计参考；实现进度以 `record-sync.mjs`、`cloud_gate.dart` 及 0.2.28+ 发布说明为准。

---

## 8. 建议的后续动作（可选）

1. 恢复 **Git 远程** 并打 tag `v0.2.34`，便于与你回归后的 Cursor 改动对比。
2. 核对 **生产服务器** 当前部署 SHA 是否与最后一次 `packaging/*-baseline.json` / 部署脚本记录一致。
3. 若继续只读安卓或小程序，以 [ANDROID.md](../ANDROID.md) 为范围边界，避免在 `src/` 恢复 Web 前端。

---

*本文件为汇总归档，细节以所链接的原始发布/审计文档为准。*
