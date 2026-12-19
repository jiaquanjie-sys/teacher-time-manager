# Agent / Codex 工作记录

| 文件 | 说明 |
|------|------|
| [2026-11-01-codex-period-archive.md](2026-11-01-codex-period-archive.md) | **总归档**：Codex 阶段联网改造、版本线、目录与验证快照 |
| [2026-09-logic-audit-fix.md](2026-09-logic-audit-fix.md) | 辅导课次 / 薪资 / 数据包逻辑修复任务卡（已实现） |
| [2026-10-11-code-audit.md](2026-10-11-code-audit.md) | 全量审查发现（P1/P2） |
| [2026-10-11-code-audit-fixes.md](2026-10-11-code-audit-fixes.md) | 审查项修复与测试记录 |
| [sync-performance-20261213.md](sync-performance-20261213.md) | 同步性能：当前 0.2.49+65 单条推送耗时、必须等待的操作、未做的受控试验与只读证据 |
| [lesson-action-performance-20261218.md](lesson-action-performance-20261218.md) | 记课完成／取消记课卡顿：先回写界面再增量核算，帧耗时未测 |
| [salary-rule-framework-prompts/](salary-rule-framework-prompts/README.md) | 计薪规则框架：按任务拆分的 AI 工作提示词（00 通用约束 + 01～17 任务） |
| [salary-framework-01-inventory.md](salary-framework-01-inventory.md) | 计薪规则框架任务 01：现状盘点报告（旧算法、同步、实库快照、影响面、待确认问题） |
| [salary-framework-02-sync-negotiation.md](salary-framework-02-sync-negotiation.md) | 计薪规则框架任务 02：同步结构协商、按版本裁剪、字段级合并、触发器重建、最低可同步版本开关 |
| [salary-framework-03-rule-engine.md](salary-framework-03-rule-engine.md) | 计薪规则框架任务 03：纯 Dart 规则引擎（精确数值、积木、三阶段、上限、哈希）与共享样例 |
| [salary-framework-04-server-engine.md](salary-framework-04-server-engine.md) | 计薪规则框架任务 04：服务端加载同源编译引擎、可复现构建、新鲜度检查、双端一致性测试 |
| [salary-framework-05-rule-package-gates.md](salary-framework-05-rule-package-gates.md) | 计薪规则框架任务 05：规则包格式定义、规范化与摘要、Ed25519 签名与密钥轮换、四道把关、覆盖检查、中文回译、平台语义测试集、版本规则 |
| [salary-framework-07-authoritative-calc.md](salary-framework-07-authoritative-calc.md) | 计薪规则框架任务 07：规则模式的客户端预览与服务器权威复算、只追加账本、冲销调整、期间锁定、延迟权益、生效日期、编辑拦截（旧算法路径不变） |
| [salary-framework-08-official-packages.md](salary-framework-08-official-packages.md) | 计薪规则框架任务 08：5 份官方规则包、旧配置转换器、只读预检工具与本机账号预检报告（`salary-framework-08-precheck/`） |
| [salary-framework-09-catalog-admin.md](salary-framework-09-catalog-admin.md) | 计薪规则框架任务 09：官方机构与规则包后台、发布签名与追加补签、必须更新分配、评价目录改读官方机构、规则目录接口 |
| [salary-framework-10-client-rules.md](salary-framework-10-client-rules.md) | 计薪规则框架任务 10：电脑端官方规则缓存与验签、参数表单、生效日期、官方更新、新账号加入机构、计算说明与来源标识、复制为自制规则包 |
| [salary-framework-11-migration-wizard.md](salary-framework-11-migration-wizard.md) | 计薪规则框架任务 11：强制安装与最低可同步版本、迁移助手（备份、副本试算、三类对比、幂等切换、迁移报告）、旧数据包转换、迁移 052；实库副本端到端演练 |
| [salary-framework-12-rollback-compat.md](salary-framework-12-rollback-compat.md) | 计薪规则框架任务 12：回退与部分回退、跨设备回退、再次切换、暂时保留旧算法与后续绑定、旧算法兼容期与强制切换；实库副本端到端演练 |
| [salary-framework-16-submissions.md](salary-framework-16-submissions.md) | 计薪规则框架任务 16 第一部分：规则包投稿、后台投稿审核与采纳发布为官方（旧算法移除未做） |
| [salary-framework-17-acceptance.md](salary-framework-17-acceptance.md) | 计薪规则框架任务 17：第一阶段整体验收与方案对照审查（D1～D64 / R1～R65、全量测试、实库只读核对、两项延后事项复核） |
| [salary-framework-18-golive-prep.md](salary-framework-18-golive-prep.md) | 计薪规则框架任务 18：第二阶段上线准备（签名密钥、备份、副本预检、全量对账）执行清单与命令 |
| [salary-framework-19-difference-review.md](salary-framework-19-difference-review.md) | 第二阶段差异审查：183 项逐条处理、0.23 元价格变更备份证据与已确认的保留旧算法决定 |
| [salary-framework-20-golive.md](salary-framework-20-golive.md) | 正式上线：服务端、Windows 0.2.37、4份签名官方包、首批账号迁移与实际客户端同步验证 |
| [salary-framework-21-conflict-readonly-fix.md](salary-framework-21-conflict-readonly-fix.md) | 正式0.2.38：修复冲突确认只读报错、全部选择云端后恢复编辑，39项回归通过 |
| [salary-framework-22-local-preview.md](salary-framework-22-local-preview.md) | 本机0.2.39预览：旧内置机构删除入口、历史保留、首页新规则薪资明细；未发布 |
| [salary-framework-13-fields-groups.md](salary-framework-13-fields-groups.md) | 计薪规则框架任务 13：规则自定义字段、计薪组与组级计算、学生归类页面 |
| [salary-framework-14-docs-ai.md](salary-framework-14-docs-ai.md) | 计薪规则框架任务 14：官方规则文档（`docs/salary-rules/v1/`）、自动生成与范例测试、「用 AI 制作规则」对话框、三份 AI 验收规则包 |
| [salary-framework-15-sharing.md](salary-framework-15-sharing.md) | 计薪规则框架任务 15：规则包在线分享（分享码、有效期、撤销、新版本）、后台分享管理、客户端分享中心与导入 |
| [salary-framework-06-database-schema.md](salary-framework-06-database-schema.md) | 计薪规则框架任务 06：迁移 050 框架表结构、服务端新表、同步登记与“只同步服务器支持的列”保护；实库迁移待执行 |

更细的版本发布与服务器部署说明在 `docs/` 根目录（文件名多含日期与版本号）。

| [sidebar-codex-preview-20261108.md](sidebar-codex-preview-20261108.md) | Codex风格窄栏导航、悬停标签与过渡动画，本机0.2.40/build45预览 |
| [settings-reorganization-20261108.md](settings-reorganization-20261108.md) | 设置七类分组、默认折叠与状态保留，本机0.2.40/build47预览 |
| [login-readonly-diagnosis-20261108.md](login-readonly-diagnosis-20261108.md) | 登录只读报错完整调用复现、同SQL入口与状态排查，仅诊断未修复 |
| [readonly-saveas-fix-20261108.md](readonly-saveas-fix-20261108.md) | 只读恢复、中文错误代码、另存不改官方身份及文小星官方恢复，build48测试 |
