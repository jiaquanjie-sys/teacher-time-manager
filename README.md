# 教师自我时间管理系统（Teacher Time Manager）

面向高职教师的个人时间管理软件，整合学校周次课表、课外辅导、健身、学习与智能排程。

**当前技术栈**：Flutter（Skia/Impeller 自绘，**无 WebView**）· Dart · SQLite。提供 **Windows 桌面端与安卓配套端**；仓库内预留 `macos/`。详见 [`docs/tech-stack.md`](docs/tech-stack.md) 与 [`docs/ANDROID.md`](docs/ANDROID.md)。

旧 Tauri + Vue 源码已移出仓库，备份见本机 `D:\ttm-legacy-backup.zip`。说明见 [`docs/LEGACY.md`](docs/LEGACY.md)。

## 快速开始（Windows）

```powershell
cd app_flutter
flutter pub get
flutter run -d windows
```

Release 与安装包：

```powershell
cd app_flutter
powershell -File installer\pack.ps1
```

完整说明：[`app_flutter/README.md`](app_flutter/README.md) · [`app_flutter/installer/README.md`](app_flutter/installer/README.md)。

数据目录：`%USERPROFILE%\Documents\TeacherTimeManager\data.db`。

## 仓库结构

```
teacher-time-manager/
├── app_flutter/           # 当前实现（Flutter Desktop）
│   ├── lib/               # Dart 业务与 UI
│   ├── windows/           # 一期正式构建
│   ├── macos/             # 二期预留
│   └── installer/         # Windows 安装包（Inno Setup）
├── migrations/            # 全局 migration 清单
├── src/modules/*/migrations/  # 历史模块 SQL（manifest 路径，非业务代码）
├── docs/                  # 规格与样例
│   ├── modules/           # 各模块 RULES + ARCHITECTURE
│   └── samples/           # 课表导入样例
├── tools/                 # 授权密钥与样例 license
└── release/license-issuer/  # 生成授权文件（保留）
```

## 九大模块

| 编号 | 规格文档 | 当前实现 |
|------|----------|----------|
| 01 用户设置 | [`docs/modules/01-user-settings/`](docs/modules/01-user-settings/) | `app_flutter/lib/modules/settings/` |
| 02 学校课表 | [`docs/modules/02-school-schedule/`](docs/modules/02-school-schedule/) | `app_flutter/lib/modules/schedule/` |
| 03 课外辅导 | [`docs/modules/03-tutoring/`](docs/modules/03-tutoring/) | `app_flutter/lib/modules/tutoring/` |
| 04 健身运动 | [`docs/modules/04-fitness/`](docs/modules/04-fitness/) | 规则对照；独立 UI 后续 |
| 05 学习时间 | [`docs/modules/05-study-time/`](docs/modules/05-study-time/) | 规则对照；独立 UI 后续 |
| 06 任务导入 | [`docs/modules/06-task-import/`](docs/modules/06-task-import/) | `app_flutter/lib/modules/import_tasks/` |
| 07 智能排程 | [`docs/modules/07-scheduling-engine/`](docs/modules/07-scheduling-engine/) | 规则对照；引擎后续 |
| 08 提醒通知 | [`docs/modules/08-notifications/`](docs/modules/08-notifications/) | `app_flutter/lib/modules/notifications/` |
| 09 统计报表 | [`docs/modules/09-statistics/`](docs/modules/09-statistics/) | `app_flutter/lib/modules/stats/` + `home/` |

## 开发文档

安卓配套端的功能、构建、签名、推送配置与验收说明见 [安卓配套端](docs/ANDROID.md)。

服务器网页管理后台已提供用户与会员管理、授权码生成导出、统计总览及审计日志。启动和管理员创建步骤见 [后台管理说明](server/README-admin.md)。

| 文档 | 说明 |
|------|------|
| [**docs/README.md**](docs/README.md) | 文档总索引 |
| [技术栈](docs/tech-stack.md) | Flutter 栈与启动命令 |
| [旧栈说明](docs/LEGACY.md) | 备份位置与迁移路径 |
| [本地优先策略](docs/LOCAL-FIRST.md) | 架构决策 |
| [故障排查](docs/troubleshooting.md) | 课时/薪资核对 |

各模块业务规则以 `docs/modules/0X-*/RULES.md` 为准。

## 授权文件

生成工具：`release/license-issuer/`（`run.bat` / `ttm-license-issuer.exe`）。说明见 [`tools/README-license.md`](tools/README-license.md)。

## 部署策略

本地 SQLite 缓存与正式云端账号服务配合使用；Windows 管理资料，安卓端只读同步、查看与提醒。历史本地优先设计见 [`docs/LOCAL-FIRST.md`](docs/LOCAL-FIRST.md)。
