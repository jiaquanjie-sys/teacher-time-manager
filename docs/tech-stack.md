# 技术栈

> **当前桌面端**：Flutter Desktop（禁用 WebView）。旧 Tauri + Vue 源码已备份移出，见 [`LEGACY.md`](LEGACY.md)。

## 选型

| 层级 | 技术 | 说明 |
|------|------|------|
| 桌面壳 | **Flutter Desktop** | Windows 一期验收；`macos/` 工程预留。界面自绘，无 WebView2 |
| 业务语言 | **Dart** | `app_flutter/lib/`（domain + data + UI）；默认不用 FFI |
| 路由 / 壳 | Flutter Navigator + 侧栏壳 | 首页 / 辅导 / 课表 / 设置 / 导入 / 提醒 / 统计 |
| 数据库 | **SQLite** | 单库 `data.db`，经 `sqlite3` + `sqlite3_flutter_libs` |
| 路径 | `AppPaths` | Windows：`Documents/TeacherTimeManager/`（与旧版一致） |
| 安装包 | Inno Setup 或便携 zip | `app_flutter/installer/`；卸载项与旧版 0.1.x 分离 |

## 环境要求

- Flutter 3.24+（stable），启用 Desktop：`flutter config --enable-windows-desktop`
- Windows：**Visual Studio 2022**（「使用 C++ 的桌面开发」）
- 国内镜像（可选）：`PUB_HOSTED_URL` / `FLUTTER_STORAGE_BASE_URL` 见 `app_flutter/README.md`

## 启动命令

```powershell
Set-Location D:\teacher-time-manager\app_flutter
flutter pub get
flutter run -d windows
```

Release 与安装包：

```powershell
Set-Location D:\teacher-time-manager\app_flutter
powershell -File installer\pack.ps1
```

测试：

```powershell
Set-Location D:\teacher-time-manager\app_flutter
flutter test
```

## 目录约定

```
app_flutter/
├── lib/ … windows/ macos/ installer/ test/
migrations/                 # manifest.json
src/modules/*/migrations/   # 历史模块 SQL 路径（非 Vue）
docs/modules/ samples/
tools/                      # 授权相关
release/license-issuer/     # 生成授权文件
```

文档索引见 [`docs/README.md`](README.md)。实现细节见 [`app_flutter/README.md`](../app_flutter/README.md)。

## 数据目录

Windows：`%USERPROFILE%\Documents\TeacherTimeManager\data.db`  
日志：`%USERPROFILE%\Documents\TeacherTimeManager\logs\app.log`  
升级备份（有待应用迁移时）：`data.db.bak-yyyyMMdd-HHmmss`

macOS（二期默认）：`~/Library/Application Support/TeacherTimeManager/`；若已存在 `~/Documents/TeacherTimeManager/data.db` 则优先使用。

## 旧栈

完整源码与历史安装包见本机备份 `D:\ttm-legacy-backup.zip`，说明见 [`LEGACY.md`](LEGACY.md)。
