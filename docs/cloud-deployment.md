# 桌面软件云端账号：当前实现与上线步骤

## 已实现

桌面客户端仍使用现有 Flutter 界面和本机数据库。启用云端构建后，启动先注册或登录，读取该账号的云端数据，再进入工作台。账号密码使用 scrypt 加盐摘要存储；服务端只保存会话令牌摘要，会话有效期24小时，退出后撤销。不同用户的资料按服务端认证账号隔离，接口不接受客户端指定其他用户ID。

服务器保存完整业务数据包，包含排课、课程、学生、工资、反馈、学习、健身、设置、通知规则与任务、教材和壁纸。模型API密钥、现有授权文件不随数据包上传；换设备后这些本机配置需要重新设置。原本机资料不自动归属任何账号：先在旧版导出数据包，登录后在设置中导入，再点击“立即保存”。

账号缓存目录为原数据目录下 `accounts/<服务器来源摘要>/<账号ID>/`。退出账号不删除缓存；登录密码与会话令牌不写入缓存。共享电脑仍需使用独立操作系统账号保护本机文件。

修改每15秒自动上传，也可点击“立即保存”，退出账号会尝试上传。强制关机或关闭窗口前尚未上传的修改仅保留本机，换设备前应确认“已保存到云端”。网络失败会显示状态并保留本机修改，下次同账号登录会尝试上传。登录读取失败时不进入工作台。

保存采用版本比较，另一设备抢先保存会拒绝陈旧上传，保留本机修改。此版是整包保存，适合依次换设备使用；不提供同时编辑的自动合并或工作台打开后的实时云端拉取。遇到冲突先从设置导出本机资料，再退出登录，以云端版本重新进入后手动处理；启动时发现本机未上传资料且云端已有新版则暂停进入，并显示待保留目录，需管理员协助处理，不能直接删除目录。

云端保留最近最多5个历史包，用于管理员恢复；历史并不能代替独立备份。客户端导入前另有数据库备份。单包最大20MiB，壁纸也计入。

## 本地验证

要求 Node.js 24（已在24.16.0验证，无第三方Node依赖）。

```powershell
cd D:\teacher-time-manager\server
node --test test/service.test.mjs
node src/server.mjs
```

服务默认只监听本机 `127.0.0.1:8080`。另开终端：

```powershell
cd D:\teacher-time-manager\app_flutter
flutter run -d windows --dart-define=TTM_CLOUD_URL=http://127.0.0.1:8080
```

不传 `TTM_CLOUD_URL` 仍为原本机版本。仅本机开发地址可使用HTTP，远端必须HTTPS。测试账号和资料与真实用户数据分开。

## 服务器部署

尚未实际部署：当前没有服务器、域名和管理访问方式。先准备一台 Linux 服务器、可解析到服务器的域名或子域名，安装 Docker Engine 与 Compose。初期少量用户可按2核、2GB内存、40GB磁盘做容量起点；实际容量取决于账号数、壁纸和保存频率，需上线压测后调整。

将本仓库的 `server/` 目录上传至服务器（不上传桌面用户数据、私钥和本机授权签发工具）。在目录里将 `.env.example` 复制为 `.env`，填写真实 `CLOUD_DOMAIN`。开放服务器80/443端口，保持8080仅在容器内部使用。

```sh
docker compose up -d --build
docker compose logs --tail=100
```

代理负责HTTPS和证书续期，API和数据库保存在Docker命名卷。不要使用 `docker compose down -v`，它会删除数据卷。`REGISTRATION_OPEN=false` 可暂停新用户注册。应用的数据库在API容器 `/data/cloud.sqlite`，运行中的数据库应使用内置备份工具，而非只复制主文件遗漏WAL日志。

```sh
docker compose exec api node src/backup.mjs /data/cloud-backup.sqlite
docker compose cp api:/data/cloud-backup.sqlite ./cloud-backup.sqlite
```

备份含用户资料与密码摘要，应限制访问并复制到服务器以外的位置。正式开放前配置每日备份、保留策略、告警，并演练停服务后从备份恢复整个 `/data/cloud.sqlite`（清理旧WAL/SHM须在停服务后执行）。当前没有自动异地备份任务，不能把历史包当作已具备灾备。

检查 `https://你的域名/health` 返回 `{"ok":true}`，验证两个不同账号相互看不到资料，再验证同账号跨两台电脑恢复。最后打包指向正式地址的桌面安装程序：

```powershell
cd D:\teacher-time-manager\app_flutter
.\installer\pack.ps1 -CloudUrl https://你的域名
```

尚未构建或分发正式云端安装包，也未验证真实服务器TLS、容器启动和外网访问。

### 计薪规则引擎（服务端 JS 产物）

服务器的计薪复算、后台试算和预检使用 `server/src/vendor/salary-rules.js`。它由 `packages/salary_rules`（与桌面客户端同一份 Dart 源码）经 `dart compile js -O2 --no-source-maps` 编译而成，**随仓库提交**，Docker 构建不需要 Dart SDK。`server/src/vendor/salary-rules.manifest.json` 记录引擎版本、Dart SDK 版本、产物 SHA-256 和所用引擎源码的 SHA-256。

引擎源码或 `rule-packs/samples/` 有任何改动后，先在开发机重新生成，再上传 `server/`：

```powershell
cd D:\teacher-time-manager\server
npm run build:salary-engine -- --dart D:\flutter\bin\dart.bat
npm test
```

脚本先用 Dart VM 和编译出的 JS 跑全部共享请求（规则包内置测试、`*.cases.json` 用例和资源上限用例），响应逐字节一致才写入产物、清单和 `server/test/fixtures/salary-engine-dart-responses.json`。忘记重新生成时，`npm test` 会报「引擎源码已变化」或「请求已变化」并失败。同一 Dart SDK 版本下重复生成，结果逐字节相同。

部署前确认三处引擎版本一致：清单的 `engineId`、桌面客户端所用 `packages/salary_rules/pubspec.yaml` 的 `version`、`rule-packs/samples/golden-hashes.json` 的 `engine`（当前均为 `salary_rules@1.0.0`）。服务器运行后也可在容器里核对：

```sh
docker compose exec api node --input-type=module -e "import('./src/salary-engine.mjs').then(m=>console.log(m.engineInfo()))"
```

## 会员与购买授权码

云端版已实现账号会员与授权码兑换，取代本机授权文件；原离线版仍保留旧授权方式。注册成功不等于付费开通。管理员发码、停用与测试步骤见 [云端会员说明](cloud-membership.md)。尚未接入在线支付或付款后自动发码。

会员期限由服务器记录；兑换码使用高强度随机值，服务器只保存摘要，兑换事务保证只能使用一次；客户端登录后读取当前账号权益。换设备后的权益跟随账号，无需再导入本机授权文件。已有授权用户可由管理员按购买情况补发兑换码，本次没有作废原离线授权。

自动在线支付另需支付渠道和商户资质、服务端下单、签名验签的支付回调、金额/订单校验、幂等开通、退款和会员撤销。不可信任客户端自行报告“支付成功”。无需一开始接付费短信登录，邮箱作为登录名即可；当前邮箱尚未验证，也没有自助找回密码，公开运营前需要补齐邮箱验证与密码重置、用户条款和隐私说明。

服务器是必要基础，但服务器本身不会完成收款、发码和会员权限。应先选择会员周期、价格、是否允许多设备同时使用和支付渠道，再实施收费逻辑。费用包括服务器、域名、异地备份/邮件以及支付通道手续费；本文不把促销价当作续费预算，购买前需以供应商实际报价为准。

## 验证记录（2026-10-11）

- Flutter完整测试：259项通过，1项真实用户数据库检查按默认配置跳过。
- 服务端测试：4组通过，覆盖账号与云端保存、会员兑换、续费、到期、停用、并发兑换、授权码撤销和服务端写入权限。
- 新增客户端及测试静态检查：无诊断。
- 安装脚本语法检查通过；当前机器未找到Docker，未运行容器部署，未生成正式安装包。

## 技术资料

- Node内置SQLite与备份API：https://nodejs.org/download/release/latest-v24.x/docs/api/sqlite.html
- Caddy自动HTTPS：https://caddyserver.com/docs/quick-starts/https
