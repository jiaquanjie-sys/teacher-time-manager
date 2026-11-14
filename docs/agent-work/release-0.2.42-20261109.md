# 0.2.42 / build58 发布

2026-11-09，经用户要求发布新版。沿用原启动路径和正式联网配置 https://api.teacherdesk.top。修复内容见 salary-projection-fix-20261109.md；仅将已验证的 build58 版本号由本机 0.2.41 提升至正式 0.2.42，重新构建。

## 发布产物

- packaging/TeacherTimeManager-0.2.42.ttmupdate：50,876,892 字节，SHA256 b791e98a48b8b696cc479dd4a8282f5e972137deb5a61d332243ec6083c1a457。
- app_flutter/installer/output/TeacherTimeManager-Setup-0.2.42.exe：18,256,490 字节，SHA256 c4283afe608d8090a52f5ac5d7854021e413ac07d97f46e23c5c2b565c9b8299。
- 官网 Windows 链接已更新：https://teacherdesk.top/download/TeacherTimeManager-Setup-0.2.42.exe。安卓下载与 Caddy 配置未改。

## 检查

完整 Flutter 回归 540 通过、9 跳过，另 1 项首页错误提示界面测试通过。重新构建成功，原 Release 路径实际运行 PID29108，Responding=true，ProductVersion=0.2.42+58。

发布前服务器备份 Result=success、ExecMainStatus=0，健康检查正常，应用、Caddy 和备份定时器均 active。服务器上传文件 SHA256 检查通过。

正式发布明确 forceInstall=false、minimumSyncVersion=null。规则包版本、签名公钥及兼容期不变。未静默修改任何用户价格；源账号已有缺价配置仍需核对参数后预览并保存。副本 11443.91 的结果不作为自动回写源账号的依据。

公网验证记录：packaging/phase2-production-verification/update-download-verification-58.json、packaging/installer-download-verification-58.json。旧官网页面备份 /root/teacherdesk-index-before-0.2.42.html，旧安装包保留。
