# 教师自我时间管理 · Flutter Desktop

一期只验收 **Windows**；仓库内同时保留 `macos/`，代码经 `AppPaths` 适配双端。界面为 Flutter 自绘，**禁止 WebView / HTML 内嵌**。

## 环境

- Flutter 3.24+（stable），需启用 Desktop：`flutter config --enable-windows-desktop`
- Windows 需安装 Visual Studio 2022（含「使用 C++ 的桌面开发」）
- 国内镜像（可选）：

```
set PUB_HOSTED_URL=https://pub.flutter-io.cn
set FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn
```

## 启动（Windows）

在本目录执行：

```
flutter pub get
flutter run -d windows
```

Release / 安装包：

```
flutter build windows --release
powershell -File installer\pack.ps1
```

Windows 安装策略见 [`installer/README.md`](installer/README.md)：版本 **0.2.30**，卸载项与旧 Tauri **0.1.17** 分离；**不依赖 WebView2**；数据仍接管 `%USERPROFILE%\Documents\TeacherTimeManager\data.db`。请勿与旧 Tauri 版同时打开同一库。

## macOS 工程

`macos/` 随仓库提供，用于二期。本机可检查工程完整性：

```
flutter build macos
```

一期不要求签名、公证或 UI 打磨。macOS 默认数据目录为 `~/Library/Application Support/TeacherTimeManager/`；若已存在 `~/Documents/TeacherTimeManager/data.db`（从 Windows 拷贝），则优先使用该路径。

## 迁移资源

SQL 与 `manifest.json` 从仓库根复制到 `assets/project_root/`（相对路径与旧 Tauri 打包一致）。更新根目录 `migrations/` 后，在本目录执行：

```
powershell -File tool/sync_migrations.ps1
```

开发期会优先读 monorepo 根目录的最新 manifest；安装包使用 assets。

## 插件（已确认 windows + macos）

| 能力 | 包 |
|------|-----|
| 路径 | `path` + `path_provider`（仍由 `AppPaths` 包装 Documents 特例） |
| SQLite | `sqlite3` + `sqlite3_flutter_libs` |
| 窗口 | `window_manager`（经 `DesktopCapability` 门面；首页不直接引用） |
| 文件对话框 | `file_picker` 11.x（静态 `FilePicker.pickFiles` / `saveFile`） |
| 通知 | `local_notifier`（windows + macos；失败 no-op） |
| 授权校验 | `crypto` + `ed25519_edwards`（纯 Dart） |

最小化 / 被遮挡后回到前台时，`AppSurfaceLifecycle` 会强制补一帧，避免 GPU 表面休眠后不刷新。界面为 Flutter 自绘，**无 WebView**。

## SQLite 原生库

`sqlite3_flutter_libs` 默认从 sqlite.org 下载 amalgamation。本仓库在 `third_party/sqlite-autoconf-3520000/` 预置同版本源码；Windows 构建通过 `FETCHCONTENT_SOURCE_DIR_SQLITE3` 使用本地目录。macOS 构建仍走插件的 Swift Package（`CSQLite`），需能访问 GitHub。
