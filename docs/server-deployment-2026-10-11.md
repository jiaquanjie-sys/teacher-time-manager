# 服务器部署记录

日期：2026-10-11（北京时间）

- 公网IP：47.95.156.46
- 系统：Ubuntu 24.04.5 LTS，2核约2GB内存，40GB磁盘
- 计划正式API地址：`https://api.teacherdesk.top`
- 当前状态：正式 HTTPS 已上线，Caddy 转发至服务器 `127.0.0.1:8080`，后端端口不直接公开。

## 已完成

- Node.js 24.16.0，官方分发包SHA256校验通过。
- 源码部署至 `/opt/teacher-time-cloud/current`；仅上传package.json、src与test，不包含本机用户数据、授权码原码、登录私钥。
- 使用独立系统账号 `teacher-time-cloud` 运行，systemd服务名 `teacher-time-cloud`，已设开机自启。
- 生产数据库目录 `/var/lib/teacher-time-cloud`，仅运行账号可访问。
- 每日北京时间03:10执行数据库备份，目录 `/var/backups/teacher-time-cloud`，保留约14天；定时器 `teacher-time-backup.timer` 已启用。
- 手动执行备份成功，备份 `PRAGMA quick_check` 返回ok。
- 实际服务器5组测试通过：账号隔离、持久化、授权码单次与并发兑换、续费、到期拒绝写入、停用、30天免费体验幂等、每日到期提醒。
- 经SSH加密转发，本机 `http://127.0.0.1:18080/health` 返回 `{"ok":true}`。该通道仅供内部测试，依赖本机转发进程，不是公网地址。
- 未编译桌面程序或安装包。

## 公网验收（17:42 北京时间）

- 用户确认备案完成，A记录生效，80和443已放行。
- Let's Encrypt 正式证书签发成功，Caddy管理自动续期；HTTP自动跳转HTTPS。
- 本机经标准TLS证书校验访问 `https://api.teacherdesk.top/health`，返回200和 `{"ok":true}`。
- 正式域名实测：注册、自动领取30天会员、登录、云端保存、再次登录恢复、旧版本写入拒绝、退出后令牌失效，全部通过。
- 留有一个无真实用户资料的随机验收账号 `deployment-ca39954b-f716-4d22-a5d0-6ff00cd5aac5@deployment-test.invalid`，仅含测试标记，所有测试会话已退出，密码未保存。
- 验收脚本：`server/deploy/smoke-https.mjs`（每次运行创建新测试账号，不应频繁重复执行）。

## 尚未完成

- 桌面端正式服务地址配置与后续发布（按用户要求，当前不编译）。
- 异地备份：当前定时备份仍在同一台服务器上，不能防范整台服务器数据丢失。
- 本机旧资料和测试授权码没有自动迁移到服务器。

## 管理

在服务器执行：

```sh
systemctl status teacher-time-cloud
journalctl -u teacher-time-cloud --since today
systemctl start teacher-time-backup.service
systemctl list-timers teacher-time-backup.timer
cd /opt/teacher-time-cloud/current
runuser -u teacher-time-cloud -- env DATA_DIR=/var/lib/teacher-time-cloud /opt/node-v24.16.0-linux-x64/bin/node src/admin.mjs users
```

管理授权码时必须设置上述DATA_DIR，避免误用源码目录下的空数据库。发码原码输出文件应写入受保护目录，不能放在公开网站路径。

参考：[阿里云ICP备案要求（包括API）](https://help.aliyun.com/zh/icp-filing/basic-icp-service/user-guide/icp-filing-application-overview)。
