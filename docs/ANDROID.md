# 安卓配套端

安卓端与 Windows 共用 `app_flutter`、账号、日程计算和正式云端。第一版只读取业务资料，不上传快照、不编辑排课。

## 已实现范围

- 日程页默认周视图，固定周一到周日七列；可切日视图、左右换周、点日期定位、回到今天。
- 全部 / 学校课 / 辅导课按稳定类型筛选，不改源数据。学校课蓝色，辅导课绿色，并带类型文字。
- 课程按真实开始和结束时间定位。相交课程并排，过密时显示“还有 N 项”。跨午夜只计一次课酬。
- 详情展示班级、地点、机构、已保存的节次、学期周次、状态和本次预计课酬。没有可信金额时显示待核算，不用 ¥0 代替。
- 课酬复用电脑端已经算好的单次金额。全职或阶梯等不能拆到单次的规则单独提示，不平均摊进每一节课。学校课目前没有单次课酬规则，显示待核算。
- 金额可以隐藏。时段只露出一部分的课仍按完整课酬计一次。
- 本地 SQLite 快照及展示缓存，断网可查看。默认同步当前周和后续八周；查看更远日期时用本机资料补齐。没有缓存时提示尚未缓存，不显示成没有课。
- 默认提前 10 分钟提醒，可选择 0/5/10/30 分钟。仅安排未来七天、最多 300 条系统提醒。查看更远日期不扩大提醒窗口。
- 同步后重建提醒：取消旧任务，更新改期任务，排除已完成及跳过任务。
- 原生安卓桌面小组件支持日视图和周视图。每张卡片单独保存模式、跟随今天或固定日期、课程筛选；金额默认隐藏。周视图始终七天。空间不足时显示七天概览，不改成五天。
- 前台启动/恢复及每分钟检查版本；WorkManager 每 15 分钟请求后台同步，实际时间由系统决定。
- 可选 FCM 数据推送，收到变更提示后提交后台同步工作。未配置或没有 Google 服务时继续使用通用同步。
- 凭据使用系统安全存储，缓存按服务器和账号隔离，退出清理系统提醒和小组件。

支持目标：Android 7.0（API 24）及以上；构建目标 API 36。当前 Flutter 工具链最低要求 API 24，最终 APK 元数据已核对。实际兼容性还需实机验证，尤其各厂商的省电策略。

## 构建

正式地址只读取 `app_flutter/config/production.json`，与桌面一致。

```powershell
cd app_flutter
powershell -File tool/build-android.ps1
```

产物：`app_flutter/build/app/outputs/flutter-apk/app-release.apk`。包含 ARM32、ARM64、x86_64。

本机正式签名：`android/teacher-time-release.jks` 与 `android/key.properties`，均被 Git 忽略。务必安全备份二者；失去密钥后无法覆盖升级已安装版本。禁止把服务端私钥、Firebase 服务账号密钥放进 APK。

开发工具位于项目根 `.android-sdk/`，由 Flutter 配置引用；该目录不纳入源码。

Windows 仍使用原有 `installer/pack.ps1`、正式云端配置和启动路径。

## 推送配置

普通 APK 不依赖 Firebase 配置即可运行。FCM 即时推送需要同一个 Firebase 项目的 Android 应用配置和服务端服务账号，以及手机具备可用 Google Play 服务与网络。

创建被 Git 忽略的 `config/push.local.json`：

```json
{
  "TTM_FIREBASE_APP_ID": "Firebase Android App ID",
  "TTM_FIREBASE_API_KEY": "Firebase API key",
  "TTM_FIREBASE_SENDER_ID": "Messaging sender ID",
  "TTM_FIREBASE_PROJECT_ID": "Firebase project ID"
}
```

Android 包名为 `top.teacherdesk.teacher_time_manager`。构建：

```powershell
powershell -File tool/build-android.ps1 -PushConfig config/push.local.json
```

Gradle 同时生成 Firebase 原生资源，确保应用进程被回收后 FCM 也能初始化。只有用户登录后才请求推送设备标识。

服务端设置 `FCM_SERVICE_ACCOUNT_FILE` 指向服务器可读的服务账号 JSON，再重启现有服务。使用 HTTP v1 API 与短期 OAuth 凭据，固定连接 Google 官方端点，不接受客户端指定推送地址。

推送注册：`POST /v1/mobile/push`；注销：`DELETE /v1/mobile/push`；版本检查：`GET /v1/mobile/state`。全部需要现有 Bearer 会话。

设备最多每账号十个，注册绑定当前会话；撤销、过期、退出的会话不再接收推送。服务端每 15 秒检查变化，合并版本并在失败后退避重试。FCM 消息仅含类型和版本，不含姓名、任务内容及地点。普通优先级推送也可能受省电策略延迟。

当前交付未配置 Firebase 项目及服务账号，因此**即时推送链路未启用，不能宣称已实测送达**。界面会说明实际状态。国内厂商通道尚未接入，需要相应开发者账号和应用登记；通用后台同步不等同于厂商即时推送。

## 验收

1. 同账号电脑修改、上传成功后，手机刷新内容一致。
2. 断网重开手机应用仍能查看最近缓存，并显示同步失败与最后成功时间。
3. 新建/改期/删除/完成任务后，系统提醒没有残留或重复。
4. 通知拒绝和精确闹钟未授权时不崩溃，设置页显示权限状态。
5. 锁屏、重启、覆盖升级后验证提醒；强制停止后需重新打开应用。
6. 添加两张小组件，分别设成日视图和周视图；周视图仍是七天。默认不显示金额，打开后预览与桌面一致。缩放后仍可点进对应课程；课程已删除时提示失效。
7. 换账号/退出后，小组件与提醒不显示上一账号的课程、学生或金额。
8. 推送配置齐全后，实测电脑变更、手机后台接收、拉取新资料以及提醒更新。

服务器发布使用项目现有 SSH 工具、备份服务与回滚流程；`server/deploy/mobile-release.sh` 记录本次部署步骤。
