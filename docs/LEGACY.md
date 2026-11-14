# 旧栈说明（LEGACY）

> **2026-09**：仓库已清理为 Flutter 主线。原 Tauri + Vue 源码、`node_modules`、历史安装包与 agents 任务卡已移出。

## 备份位置

本机备份压缩包：

`D:\ttm-legacy-backup.zip`

内含（节选）：`src/`（完整旧前端）、`src-tauri/`（不含 `target`）、`scripts/`、`docs/agents/`、根目录 npm/vite 配置、0.1.x 安装包等。  
`node_modules` 未打入包（体积过大）；若需恢复旧前端，解压后在备份目录执行 `npm ci`。

## 仓库内仍保留的「src」含义

`migrations/manifest.json` 仍引用历史相对路径：

`src/modules/<模块>/migrations/*.sql`

这些目录**只有迁移 SQL**，不是 Vue 业务代码。请勿再往其中加前端。  
运行时以 `app_flutter/assets/project_root/` 中的副本为准；改 SQL 后用 `app_flutter/tool/sync_migrations.ps1` 同步。

## 授权工具（保留）

| 路径 | 说明 |
|------|------|
| `release/license-issuer/` | 生成 `.ttmlic` 授权文件 |
| `release/ttm-license-issuer.zip` | 签发工具打包 |
| `tools/license-keys/`、`tools/licenses/` | 密钥与样例 license |

## 禁止

- 恢复旧 Tauri/Vue 作为产品主线
- 新 UI 引入 WebView / HTML 内嵌
- 与旧安装包**同时**打开同一 `Documents/TeacherTimeManager/data.db`

## 版本

| | 旧栈（备份中） | 当前 |
|--|------|------|
| 版本 | 0.1.x | **0.2.30+** |
| 壳 | Tauri + WebView2 | Flutter Desktop |
| 数据 | `Documents/TeacherTimeManager/` | **同一目录** |
