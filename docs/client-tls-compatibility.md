# Windows 客户端 HTTPS 握手兼容修复

在本机复现：Node HTTPS 访问云端成功；Dart 默认握手被重置，显示 `HandshakeException: Connection terminated during handshake`。临时调整服务器 TLS 版本及套件未解决，已恢复原 Caddy 配置并关闭临时调试日志。

将首段 TLS ClientHello 按32字节、5毫秒间隔发送后，Dart 请求返回200。客户端在标准握手失败时重试一次，使用请求范围内的回环字节转发器分段发送首段握手。TLS 仍由 SecureSocket 完成，校验原域名与受信任证书；不接受无效证书，不传输明文 HTTP 凭据。不对业务 HTTP 错误重试。

验证：实际 CloudClient 的 `/health` 返回 ok；使用不存在账号访问登录接口返回401及“邮箱或密码错误”。原登录、会员、同步测试12项通过；新增模拟握手重置测试通过，确认仅重试一次且未发送明文密码。静态分析通过。

已构建连接 `https://api.teacherdesk.top` 的 Debug 客户端，项目根目录“启动桌面测试版.vbs”指向该版本。当前运行中的 Release 程序不被强制关闭。
