# 2026-11-08 只读恢复、中文错误代码与另存规则包（本机预览）

用户授权按诊断方案修复；要求以后错误中文+代码，另存自制规则不得改变官方身份，并恢复文小星官方绑定。当前0.2.40/build48，沿用正式联网配置及原Release/VBS，不发布；后续发布默认非强制更新约定保留。

## 修复

- HolidayCalendarRepository.checkedDate/syncedAt纯查询，不补写默认行；写入口统一检查数据库写权限。
- 节假日服务在请求前检查权限；先收集所有年份结果，再经最终权限检查用保存点一次提交全部年份和检查标记。中途变只读不落库，任一年失败回滚全部。后台失败不占当天检查额度；只读解除后会重新检查。
- 工作台发布稳定权限变化通知，设置页更新保存按钮状态；初始化失败时才重试读取，避免在权限变化时覆盖用户未保存草稿。保留同步/会员只读保护，不全局关闭query_only。
- 统一userErrorMessage，常见SQLite、网络/HTTP、超时、文件权限、输入格式、业务错误显示中文+稳定代码；不直接展示SQL、异常堆栈、令牌与私有路径。设置、首页、辅导、规则包、账号、评价、迁移回退、更新等报错入口分批接入。
- SQL读写分类代码例如DB_8，账号/同步只读READ_ONLY，网络NETWORK_CONNECTION，业务沿用已有代码。冲突失败仍验证事务回滚及query_only、salary维护保护恢复，未弱化保护断言。
- 旧“复制为自制规则包”更名“另存为自制规则包”。只保存独立副本，不再调用机构绑定apply/生效差异流程；原官方规则身份、官方更新、生效事件和计价不变。
- 副本默认参数保存当前表单值；原包测试样例显式带原默认输入，原预期输出与测试覆盖不变，副本继续通过用户包把关。以后使用副本须独立明确绑定。

## 用户文小星恢复

- 本机只读查证：机构inst-1794043641833-9cca0f官方机构ID仍wenxiaoxing，2026-11-08 01:51Z新增修订将绑定切到user.dc721d5d8d1cf623178bbd8812136a84。
- 使用已有验签缓存，取最近官方official.wenxiaoxing-parttime@1.0.0，保留当前参数；调用正常preview：课次差异0、期间差异0、deltaFen0，单课生效2026-11-01。
- 一致性备份：当前账号recovery/before-official-restore-1794104109965/data.db。
- 经RulesInstitutionService.apply追加修订恢复官方绑定，reason记录用户要求；没有改写原修订/删记录/伪造官方包。自制副本保留；验证salary_records逐字段一致、ledger行数不变、user_rule_packages数量不变。
- 工具app_flutter/tool/restore_official_wenxiaoxing_test.dart默认只预览；仅明确TTM_RULE_RESTORE_COMMIT=1才执行。本次已按用户授权执行并验证。

## 验证与审批说明

- 原故障复现转为test/login_readonly_regression_test.dart，覆盖有/无默认行、只读连接、请求期间变只读、统一颜色保存守卫、跨年原子回滚、登录只读解除后保存能力恢复；test/user_error_test.dart验证中文代码和敏感信息不泄露。
- 另存回归验证官方修订ID和生效事件数不变，副本参数可重新加载；显式另行绑定自制包的旧功能继续保留。
- 广泛目录正则替换的第二批脚本被自动审批以影响范围大为由拒绝。已采用逐文件、逐入口的apply_patch审查修改；未扩大权限或绕过拒绝。

## 最终结果

- 最终全量串行527通过、9个外部环境用例跳过、0失败；全项目静态检查无error/warning。新增跨年份回滚、请求前只读阻止及中文错误敏感信息测试通过。
- 先前两条回归失败已查明：一条旧只读提示前缀已保持兼容；另一条原本断言英文SQL触发器错误choice failed，现改断言中文DB代码且英文原文不显示。事务回滚、选择保留、query_only和salary_write_guard原断言全部保留。
- 最终0.2.40/build48原Release构建成功，原VBS启动进程24408，实际路径核验正确且Responding=True。未签发更新包或上传发布，默认非强制更新约定不变。
- 程序正常联网同步后，本机sync_base已记录恢复修订package_source=official，sync_journal待同步数量0。文小星当前official.wenxiaoxing-parttime，云端确认已收到。
- 原tool/login_readonly_diagnostic_test.dart为build47故障历史复现；修复后的有效回归为test/login_readonly_regression_test.dart，不再要求历史复现仍显示错误。
