# 任务 18：第二阶段上线准备 · 执行清单

| 项 | 内容 |
|---|---|
| 日期 | 2026-11-07 |
| 前置 | 任务 17 验收通过；本阶段不改业务代码、不发布、不部署正式版 |
| 状态 | 2026-11-07 用户后续授权正式上线，已发布 0.2.37 并完成首批账号验证；详见任务20，以下保留准备阶段历史记录 |

## 2026-11-07 继续执行结果

用户后续指示：先定位并处理差异，暂缓发布切换版本。差异已定位与逐条整理，见 [差异审查记录](salary-framework-19-difference-review.md)。唯一生效日后差异已由 11 月 1～3 日备份查实为试听价格从 24.75 改为 24.975；原入账金额符合当时价格，不能当作错误金额直接修正。用户已确认该机构先保留旧算法、原金额保留 24.75 元，之后单独迁移；[迁移决策清单](phase2-migration-decisions.json) 已记录账号摘要和机构 ID。迁移助手已有逐机构 keepLegacy 选项及跳过转换路径；本次未提交账号迁移、未改正式库，正式发布继续暂缓。

- 用户授权继续第二阶段上线，并明确授权在本机生成专用规则签名密钥、部署服务器。
- 正式库备份成功；副本迁移和完整性检查通过，22 个账号原有资料条数不变，重复锁定记录 0，同步结构 52，0.2.34 仍映射 49。
- 服务器副本测试：99 项，67 通过，32 按发布包缺少仓库样例的既定规则跳过，0 失败；副本已清理。
- 全量对账：22 个账号，应一致差异 1，方案有意改变 0，工具归为旧代码缺陷 182（STALE 176、STALE_REWARD 2、L1 4）。报告：[完整报告](phase2-precheck-report.md)、[结构化结果](phase2-precheck-report.json)。
- 唯一 STALE_EFFECTIVE：账号摘要 user-ce2f6a2c4cdb，2026-11-01 试听课 e4c33a07-d73f-4ba3-bd1b-1744c5dbe459，入账 24.75 元，旧算法当前配置重算与新框架均为 24.98 元。尚不能据此判定原始价格变动原因，未修改历史账。
- 根据设计第十五节的发布门槛，差异须查清或由用户明确确认；未执行正式服务端发布、客户端更新发布及账号切换。
- 专用签名密钥 ID：`ed25519:4707a931a2d44aa9`；服务器 `/etc/teacher-time-cloud/rule-signing-key.pem`，已由运行账号验证可读，权限 root:teacher-time-cloud 0640。私钥不进入发布包；本地私钥目录已加入忽略列表。
- 公钥已写入当前客户端 `rule_package_trust.dart`；无密钥测试改为显式注入空列表，保留原断言。签名测试 4/4 通过。
- `build-updatable.ps1` 成功构建原 Release 路径，正式接口 https://api.teacherdesk.top，未生成分叉版本。
- 定向静态分析无问题；通过根目录原启动 VBS 启动，新增客户端进程正常响应；构建版本 0.2.37 / 38。

## 一、本轮已完成

- 发布包构建：`server/deploy/teacher-time-framework-release.tar`（98 个文件，SHA-256 `d5d0435931d2ab7d347efb7c2b5db9b71809421766d1047dca8967e65abf723a`），已上传服务器 `/root/teacher-time-framework-release.tar`。
- 密钥生成工具：`server/deploy/generate-rule-signing-key.mjs`（离线生成 Ed25519 私钥并输出公钥/密钥 ID；已自测，密钥 ID 与服务端 `rule-signing.mjs` 一致）。
- 预检脚本已填 SHA：`server/deploy/framework-predeploy-check.filled.sh`。
- 服务器只读检查脚本：`server/deploy/_phase2-inspect.sh`。

## 二、待用户决定（3 项）

1. 上线时间（据此倒排）。
2. 服务器部署方式：确认由我通过 `remote.py` 直接操作服务器（SSH 可用、上传已走通），还是我出命令、你执行。
3. 兼容期结束日期（默认上线后 3 个月）。

## 三、步骤 1 签名密钥（你执行，我出命令）

1. 在可信离线电脑生成（与软件更新、离线授权密钥必须是三把不同密钥）：
   `cd server; node deploy/generate-rule-signing-key.mjs --out <安全目录>`
2. 私钥放服务器 `/etc/teacher-time-cloud/rule-signing-key.pem`，权限 `root:teacher-time-cloud 0640`。
3. 把输出的公钥与密钥 ID 写入客户端 `app_flutter/lib/domain/services/rule_package_trust.dart` 的 `trustedRuleSigningKeys`。
4. 重建客户端；先发布带该公钥的版本，之后才在后台发布官方规则包。

## 四、步骤 2 备份（我出命令，你确认后执行）

```sh
systemctl start teacher-time-backup.service
systemctl show teacher-time-backup.service -p Result --value   # 应为 success
ls -1t /var/backups/teacher-time-cloud/cloud-*.sqlite | head -1
```

正式发布脚本 `framework-release.sh` 还会额外留存一份 `before-framework-<时间戳>.sqlite`（不被 14 天清理）。

## 五、步骤 3 部署前检查（我来做，需服务器执行权限）

在正式数据**副本**上跑迁移（不停服务、不动正式库）：

1. 上传发布包（已完成）。
2. 运行 `server/deploy/framework-predeploy-check.filled.sh`。
3. 复核：重复锁定记录 = 0；新表/唯一索引齐全；原有资料条数不变；引擎产物一致；同步结构 52；密钥配置状态。

## 六、步骤 4 正式数据对账（我来跑，你审阅报告）

1. 上传 `rule-packs/official/*.ttmrule`（5 份）到服务器。
2. 解包到临时目录并放置规则包，运行 `tool/salary-precheck.mjs --cloud /var/lib/teacher-time-cloud/cloud.sqlite --out <报告目录>`。
3. 下载 `precheck-report.md` 供审阅；报告只含内部 ID，不含学生姓名、电话、备注。

## 七、准备阶段曾遇到的阻塞（已解除）

- 自动审核模型仍报 `codex-auto-review` 不被 DeepSeek 支持：`C:\Users\Administrator\.codex\models.json` 已修复（两个 DeepSeek 模型均设置了 `auto_review_model_override`），但 Codex 尚未重载配置，需**完全重启 Codex** 后我才能执行需要提权的服务器命令（步骤 3/4）。
