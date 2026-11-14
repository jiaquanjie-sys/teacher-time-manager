# 测试界面

## 正式服务器联网测试

在项目根目录执行 `node server/deploy/preview-server.mjs`，打开 http://127.0.0.1:8092 。关闭进程即停止服务；仅监听本机，不部署到公网。

页面真实连接 https://api.teacherdesk.top ，可注册、登录、查看会员、兑换授权码、保存和恢复测试笔记。使用专门的测试账号；注册创建真实账号，兑换实际消耗授权码。密码和会话令牌不保存到本机文件或浏览器存储。刷新页面需重新登录。

已有桌面资料的账号仅查看，禁止保存测试笔记。出现版本冲突时先备份文本，再点重新读取，防止覆盖其他设备更新。测试笔记不是桌面完整资料包，请勿把测试账号作为日常排课账号。

`membership-preview.html` 是原有纯模拟界面；`cloud-live-test.html` 是真实联网测试入口，不提供完整排课功能。

## 桌面正式地址

已添加 `app_flutter/config/production.json`。以后需要启动桌面开发版时，在 app_flutter 目录使用 `flutter run -d windows --dart-define-from-file=config/production.json`；发布构建同样传入此配置。当前仅保存配置，未执行 Flutter 编译，已有 exe 不会因此自动更换服务器。
