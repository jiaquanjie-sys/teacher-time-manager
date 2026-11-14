# 0.2.41 / build 57 发布

2026-11-08，沿用当前最新版正式联网构建（https://api.teacherdesk.top），既有测试启动路径不变。Release 主程序 ProductVersion / FileVersion 均为 0.2.41+57；本轮界面调整此前已完成 37 项相关测试、静态检查和实际运行核验。

## 发布内容

- 壁纸覆盖侧边栏底层；圆形图标底色保持不透明，周围区域随外观设置调整。
- 首页任务及辅导统计卡片统一透明度。
- 授权管理账号用户问题排查入口，独立资料副本编辑，不回写用户资料。
- 完整安装说明更新为 0.2.41，安装包剔除编译中间文件。

## 产物

- 更新包：packaging/TeacherTimeManager-0.2.41.ttmupdate，50,860,144 字节，SHA256 b35333f77cd3cd99febe49620945816021481be61ae121b67f78d87f508b9eef。
- 完整安装包：app_flutter/installer/output/TeacherTimeManager-Setup-0.2.41.exe，18,256,652 字节，SHA256 94d13be0d6d2465b11ab1368e9544ef241c8dbb7f2efb73836948896850bd3e9。
- 官网 https://teacherdesk.top/ 的 Windows 下载指向 /download/TeacherTimeManager-Setup-0.2.41.exe。安卓下载及 Caddy 配置未改动。

## 发布检查

服务器备份 Result=success、ExecMainStatus=0，服务及备份定时器均 active；上传文件 SHA256 检查通过。更新发布明确 forceInstall=false、minimumSyncVersion=null。未变更规则包版本及兼容期。

公网验证记录：packaging/phase2-production-verification/update-download-verification-57.json、packaging/installer-download-verification-57.json。
官网旧页面备份：服务器 /root/teacherdesk-index-before-0.2.41.html；旧版本安装包保留。
