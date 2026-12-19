# 基础框架拆分与 GitHub 首发 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans 按任务实施。只读调查和独立审查可以并行，共用文件的修改顺序执行。步骤采用复选框记录真实完成情况。

**Goal:** 从当前最新版拆出可以独立构建的基础框架，保持正式软件同源运行，完成向 `jiaquanjie-sys/teacher-time-manager` 发布源码所需的验证、说明和授权准备。

**Architecture:** 保持现有 Flutter 工程和业务实现，采用“共享基础实现 + 正式装配 + 公开装配”。通过少量接口分离登录与同步、基础记课与高级计薪、公共页面与高级界面；首版采用静态模块组合，不建设动态插件平台。通过逐文件公开清单导出干净仓库，不直接公开当前工作仓库及其历史。

**Tech Stack:** Flutter / Dart / SQLite / Windows。当前锁文件要求 Dart >=3.11.0、Flutter >=3.38.4；实施时记录实际 SDK 版本，沿用当前锁定依赖，不按旧 README 的 Flutter 3.24 下限构建。

**Spec:** [GitHub 首发范围](../specs/2026-12-18-github-first-release-scope.md)；[完整产品边界](../specs/2026-12-18-framework-feature-boundaries-draft.md)。发生冲突时，以用户最新“首版只拆现有代码，除必要适配外暂不新增”以及首发范围为准。

本文件是实施方案。本次只创建方案文档，未修改程序、运行构建、创建 GitHub 仓库或推送源码。以下检查均为未来执行项。

## Global Constraints

- 基于当前最新版和实际工作区，包括已有未提交修改；不得用旧提交覆盖最新工作，不执行清理、重置或将其他人的修改一并提交。
- 正式程序保留 `app_flutter/lib/main.dart`、正式联网配置和现有启动路径。公开入口共用同一份业务实现，不复制成独立维护的产品。
- 保留首次联网登录；不得清空云地址、伪造会员或把现有总写入开关直接设为允许。公开基础与正式云工作区的接线可以不同。
- 公开基础编译不得依赖未公开的高级源码。正式版继续装配原有高级实现，当前高级功能行为不能因公开范围缩小而丢失。
- 现有数据库表、字段、记录 ID、JSON 格式和迁移顺序保持兼容；不为了拆分另起一套业务数据库。高级功能未装配时保留其数据。
- 已保存的历史工资不得因为缺少高级实现而被重算、清零或替换。首版不新增下月 15 日自动确认、补发界面或新的结算制度。
- 免费基础数据本地保存，公开装配不自动启动业务数据云恢复、上传或同步；正式装配保留现有同步及冲突保护。
- 首版不实现完整插件市场、动态加载、套餐、付费离线规则或新的自动备份任务。已经存在的能力保留，未实现的产品规则继续留在完整方案中。
- 版本默认非强制更新，不设置最低同步版本。GitHub 源码发布不触发软件内更新、服务端部署或官网安装包替换。
- 项目采用附商业限制的源码公开模式，不宣称符合 OSI 开源定义。独立插件可收费，教师开展有偿教学不受禁止。

## Review Focus

1. **当前工作区不是干净基线：** 导出必须包含应公开的最新内容；不得漏掉未跟踪的必要源码，也不得把未审核文件自动纳入。由任务 1、6 验证。
2. **隐藏的私有依赖：** 公共页面、登录文件、构造函数默认值、资源和 path 依赖都可能拉入高级实现。必须在只有公开文件的目录构建，不能依赖运行时隐藏按钮或编译器裁剪。由任务 2—6 验证。
3. **账号与会员混淆：** 首次未登录不能进入；账号验证成功且没有付费资格时，基础本地操作应可用；正式工作区的同步与更新保护继续有效。由任务 2、7 验证。
4. **历史工资与高级旧数据：** 缺少规则包仍能读取原金额和明细；未支持的新计算不能悄悄套基础价格；只读查询不能修改数据库。由任务 3、7 验证。
5. **公开资料与数据兼容：** 部署文件、真实资料、配置秘密、旧 Git 历史不能混入；迁移不能因删掉高级目录而缺失；第三方许可必须保留。由任务 1、6、7 验证。

## 首发交付范围

| 交付 | 首版包含 | 首版不据此新增 |
|---|---|---|
| 基础框架 | 现有学生与班级、手动及重复排课、记课、简单固定单价计薪、基础汇总、必要设置、现有本地数据管理 | 新的产品流程或收费限制 |
| 正式软件 | 同一基础实现，加回现有高级计薪、学校课表、导入、评价、云服务等原有功能 | 把现有功能全部改成安装包式插件 |
| 扩展位置 | 页面注册、必要业务接口、正式模块的静态接入 | 对外承诺稳定插件 SDK、热安装或插件市场 |
| GitHub 仓库 | 审核后的基础源码、公开构建入口、必要资源和迁移、构建说明、许可证 | 服务端运营代码、授权签发工具、用户资料和完整旧历史 |

公开首发以 Windows 源码构建为验收平台；正式 Android 分支保留。这个顺序不意味着把 Android 定为收费产品。

## 文件组织与接口约定

尽量保留现有文件位置。仅将明确的官方实现移入 `app_flutter/lib/official/`；无需为了首发把全部代码再搬成多个 Dart 包。最终公开文件以任务 1 建立、任务 6 验证的逐文件清单为准。

| 新增或调整位置 | 职责 |
|---|---|
| `app_flutter/lib/app/workspace_access.dart` | 公共本地操作权限接口；不包含会员算法 |
| `app_flutter/lib/app/account_session.dart` | 已验证账号与本地会话状态；不承载云业务同步 |
| `app_flutter/lib/app/cloud_gate.dart` | 保留真实登录和账号补全；移出云工作区实现 |
| `app_flutter/lib/official/cloud_workspace.dart` | 原 `CloudWorkspace`、同步保护及官方账号工作区上下文 |
| `app_flutter/lib/app/workspace_composition.dart` | 启动后所需的基础工作区上下文与装配接口 |
| `app_flutter/lib/app/public_composition.dart`、`lib/official/official_composition.dart` | 分别装配基础功能和现有正式功能 |
| `app_flutter/lib/main_public.dart`、`lib/app/desktop_bootstrap.dart` | 公开构建入口和共用桌面启动逻辑；原 `main.dart` 仍为正式入口 |
| `app_flutter/lib/app/feature_module.dart` | 内部静态页面与嵌入区注册，不处理插件包安装 |
| `app_flutter/lib/domain/ports/salary_operations.dart` | 记课需要的计薪操作及写入保护接口 |
| `app_flutter/lib/domain/models/salary_summary.dart` | 从既有实现移出的工资结果 DTO，不导入规则引擎 |
| `app_flutter/lib/domain/services/basic_salary.dart`、`basic_salary_operations.dart` | 从现有算法提取的简单计价及基础接线 |
| `app_flutter/lib/domain/services/salary_history_reader.dart` | 已存金额和明细的只读查询 |
| `app_flutter/lib/official/salary/official_salary_operations.dart` | 调用现有高级算法、规则和官方一致性处理 |
| `tools/public-export.json`、`tools/export-public-framework.ps1` | 公开白名单、依赖检查和导出 |
| `packaging/public-framework/` | 公开 README、许可、pubspec、配置模板；不存第二套业务源码 |

公共接口采用以下约定，实施者不得在公共默认实现中偷偷导入官方代码：

```dart
abstract interface class WorkspaceAccess {
  bool get canWrite;
  String? get denialMessage;
  void assertCanWrite();
}

abstract interface class WorkspaceComposition {
  Widget buildWorkspace(BuildContext context, WorkspaceContext workspace);
}

// WorkspaceContext 字段：BootstrapSuccess bootstrap、
// AccountSession account、DesktopCapability desktop。
// AccountSession 字段：String accountId、CloudClient client、
// VoidCallback logout、bool hasVerifiedLogin。

class AppRoute {
  const AppRoute({required this.section, required this.builder});
  final AppSection section;
  final WidgetBuilder builder;
}

abstract interface class SalaryWritePolicy {
  void beforeSessionWrite({required String classId, String? sessionId,
      required List<String> utcTimes, required bool touchesCompleted});
  void afterSessionWrite(String sessionId);
  void beforeSessionDelete(String sessionId);
}

abstract interface class SalaryOperations {
  T runConsistent<T>(String nowIso, T Function() action);
  void syncSession({required TutoringSession session,
      required TutoringClass tutoringClass, required String nowIso});
  MonthSalarySummary loadMonthSummary(String yearMonth);
}
```

`WorkspaceContext`、`AccountSession` 在表中对应文件定义，所有构造参数必填。`AppRoute` 在 `feature_module.dart` 定义。`SalaryHistoryReader(AgendaRepository repo).readMonth(String yearMonth)` 返回共享的 `MonthSalarySummary`，不接受可执行计薪回调。`SalaryOperations` 的实例持有对应工作区的仓库，不通过可变全局变量切换实现。

## Task 1：建立基线和公开范围清单

**Files:** 创建 `docs/architecture/framework-boundaries.md`、`tools/public-export.json`；记录实施基线到不公开的 `docs/agent-work/framework-first-release-baseline.md`。此任务不移动代码。

**Consumes:** 当前实际工作区和两份规格。**Produces:** 文件分类、最新内容指纹、正式启动基线、公开候选清单。

- [ ] 记录 `git status --short`、当前 HEAD、实际 SDK、`pubspec.yaml` 版本和锁文件；涉及本轮文件保存 SHA256，区分既有修改与本轮修改。不将日志、配置秘密或真实业务记录写入报告。
- [ ] 将入口、UI、服务、仓库、SQL、assets、path 依赖分类为 public / official / exclude。清单逐文件记录 `source`、`destination`、`sha256`、`license`、`reason`；目录通配符不能作为最终公开授权。
- [ ] 从预定公开入口跟踪 import/export/part、资源引用、原生构建引用和本地依赖。发现 private 依赖列为需拆项，不能通过放宽公开范围让检查通过。
- [ ] 逐条核对 `migrations/manifest.json`、`src/modules/*/migrations/` 与 `app_flutter/assets/project_root/`。当前为 000—063 共 64 条；执行时以最新清单为准。DDL、兼容修正与必要种子分别标记；不得仅凭“高级功能不用”删除 SQL。
- [ ] 用现有合成测试数据记录拆分前学生、排课、简单计薪和历史读取结果。已有失败记录为基线问题，不能把它们当作拆分成功；阻断首发主流程的失败才纳入必要修复。

**完成条件：** 每个拟公开文件有来源和理由；每个未公开依赖有对应拆分任务。当前工作区中的新增文件不能因为不在 HEAD 中而遗漏。

## Task 2：拆开账号验证、本地访问和正式云工作区

**Files:** 修改 `lib/app/{cloud_gate,app,app_services}.dart`；创建 `lib/app/{workspace_access,account_session,workspace_composition}.dart`、`lib/official/{cloud_workspace,official_workspace_access}.dart`（以上均在 `app_flutter/` 下）。保留 `lib/data/remote/{cloud_client,remembered_login}.dart` 的现有协议。

**Consumes:** Task 1 的分类。**Produces:** 上述账号、访问和装配接口；正式云工作区从公共登录文件移出。

- [ ] 先将 `CloudWorkspace` 及依赖高级功能的上下文原样移入官方目录；逐一更新正式调用者，保留生命周期、恢复、上传、冲突与更新保护。登录文件不能反向 export 官方实现。
- [ ] 公共账号上下文仅传递账号、客户端及退出操作。基础页面的本地编辑检查改用 `WorkspaceAccess`；正式实现完整委托原 `LicenseService` 和现有数据写入保护，不把 `canWrite` 改成恒真。
- [ ] 公开装配基于真实登录成功识别账号，不以会员 `expiresAt`、`active` 或 `suspended` 判断免费基本操作。现有这些字段属于会员状态，未发现独立账号封禁字段，不能自行捏造其语义。
- [ ] 公开本地工作区不挂载 `CloudWorkspace`，不发送业务恢复、上传、记录同步或数据包请求。登录客户端与通用 HTTPS 传输可以公开；这不要求公开服务端实现。
- [ ] 为保证首次登录后本地使用不被旧付费租约锁住，必要适配限定为复用现有安全存储，按服务地址和账号记录真实登录成功的状态。首次没有记录必须联网；普通断网和重启不按会员期限锁基础操作；主动退出清除该账号本地会话资格。短期令牌到期可触发联网凭据刷新，但不能自动撤销已验证的本地基础资格；网络错误或泛化的未授权响应不能直接解释为账号停用。账号异常仅按服务端已有明确语义处理，不新增封禁协议或后台。不得保存明文密码或仅凭业务数据目录存在就认定登录过。
- [ ] 以上仅供公开本地装配；不借此改造正式付费离线政策、设置虚假到期日或上线全量开放收费开关。

**Tests:** 新增 `app_flutter/test/framework_account_access_test.dart`。断言：无已验证状态且断网不能首次进入；真实登录成功但会员过期仍可本地新增课程；已登录断网并重启后基础可写；短期令牌到期不撤销本地基础资格；退出后不能直接复用状态；伪造业务目录不能解锁；公开装配的业务上传/恢复调用计数为 0。复用 `cloud_login_options_test.dart`、`phone_accounts_ui_test.dart`、`cloud_workspace_test.dart`、`login_readonly_regression_test.dart` 验证正式行为未被放宽。

**Run:** 在 `app_flutter` 执行 `flutter test test/framework_account_access_test.dart test/cloud_login_options_test.dart test/phone_accounts_ui_test.dart test/cloud_workspace_test.dart test/login_readonly_regression_test.dart`。全部通过，且公开登录文件没有高级导入，才继续。

## Task 3：分离简单计薪、高级计薪和历史读取

**Files:** 修改 `lib/data/repositories/agenda_repository.dart`、`lib/domain/services/{tutoring_commands,tutoring_service,grade_salary,session_salary_sync}.dart`；创建上述 salary 接口、DTO、基础实现、历史读取与官方实现文件；相应修改 `lib/domain/salary_framework/rules_framework.dart` 的 DTO 引用。

**Consumes:** 现有模型、仓库、锁定状态和 Task 2 工作区装配。**Produces:** 公共仓库不再导入高级计薪实现，正式算法经明确注入调用。

- [ ] 从 `grade_salary.dart` 提取现有 `roundMoney`、`resolveHourlyRate`、自定义时薪校验及普通课 `时薪 × 分钟 / 60` 计算至 `basic_salary.dart`。保留现有舍入与无效值语义。`StudentHourBonusRule`、阶梯、底薪、转化奖励、规则包处理不进入基础算法；现有正式调用通过原路径兼容导出纯函数并继续使用高级逻辑。
- [ ] 从 `tutoring_service.dart`、`rules_framework.dart` 移出 `MonthSalarySummary`、`RulesSessionSalary`、`RulesRedemptionSalary` 等展示 DTO，保留字段和序列化语义。DTO、纯格式和存储字段可以共享，规则执行器不能随它们被导入。
- [ ] `AgendaRepository(Database db, {required SalaryWritePolicy salaryWritePolicy})` 保留现有 CRUD 方法签名。将 `assertLegacyRecordingOpen`、规则可编辑检查及盖章委托给 policy；官方实现原样执行，公共实现保留数据库只读、固定记录及已有删除保护。所有构造点显式选择，不设置默默放行的默认 policy。
- [ ] `TutoringCommands` 与 `TutoringService` 构造函数增加必填 `SalaryOperations salary`，保留原 `clock` 参数；逐一更新现有调用和测试。现有 `withSalaryConsistency` 与 `syncSessionSalaryRecord` 的高级一致性处理移入官方实现，基础实现只处理支持的普通课和本次操作，不运行全量奖励修复。
- [ ] 基础配置遇到已有高级机构或规则课次时，允许保留业务事实和读取已存结果；不按基础算法给高级课次重新定价，不伪造 0。尚无结果保持现有未计算语义；不得擅自修改机构规则以使其“兼容”。
- [ ] 实现 `SalaryHistoryReader.readMonth`：提取已有账本、冲销、调整和期间读取逻辑，按原机构归属聚合；读取已保存的金额及解释明细。不能调用 `preview()`，也不能调用可能回退计算的 `withRulesRecords(compute:false)`。固定部分进入纯读取路径，不作为当前规则的重算输入。
- [ ] 基础与正式 `loadMonthSummary` 均合并固定部分的只读结果与仍需处理的非固定部分。本次接线涉及的官方一致性处理、奖励修复及调整建议入口，也必须排除按现有状态已固定的机构月份，不再送入重算或重新定价。处理同月其他未固定机构不能触发固定机构重算；不新增自动封账日期、不补造旧完成状态、不改变未确认时的可见金额。

**Tests:** 新增 `framework_basic_salary_test.dart`、`framework_salary_history_test.dart`。固定断言：100 元/小时 × 90 分钟 = 150 元；0 时薪合法，负数/NaN/Infinity 按原校验拒绝；已有高级工资 8,600 元在缺包和单价改为 999 后仍为 8,600，原明细相同、计薪回调 0 次、数据库行及金额无变化；有冲销/调整的合成样本与拆分前一致且不重复计入。共享读取在 `PRAGMA query_only=ON` 下可执行。另在官方一致性流程测试中覆盖 A 机构已固定、B 机构未固定的同月样本：处理 B 后 A 的计薪调用为 0，原金额、明细不变，未新增针对 A 的重算调整建议。

**Run:** `flutter test test/framework_basic_salary_test.dart test/framework_salary_history_test.dart test/tutoring_service_test.dart test/tutoring_commands_test.dart test/legacy_salary_regression_test.dart test/rules_pipeline_test.dart test/salary_ledger_core_test.dart test/institution_complex_salary_test.dart`。基础不导入高级包，正式未固定部分的计算结果保持一致；固定部分按只读要求验证，不保留旧的重算调整行为。

## Task 4：将现有页面改为静态装配，切开页面内部依赖

**Files:** 修改 `lib/app/{shell,routes,animated_sidebar,app_services}.dart`；创建 `lib/app/{feature_module,public_composition}.dart`、`lib/official/official_composition.dart`。修改 `lib/modules/{home,settings,stats,tutoring}/ui/` 中实际引用高级实现的文件，重点为 `home_page.dart`、`settings_page.dart`、`stats_page.dart`、`tutoring_page.dart`、`institution_salary_panel.dart`。

**Consumes:** Tasks 2—3 接口。**Produces:** 同一基础页面可由公开或正式装配使用；正式导航顺序、页面及后台任务维持原状。

- [ ] `AppShell` 接收 `List<AppRoute>` 和公共工作区依赖，删除对学校课表、导入、评价及高级初始化的直接导入。保留 `AppSection` 已有值、文案和持久化索引；曾保存的页面未注册时回到首页，不崩溃。
- [ ] 将课程库、官方规则缓存、规则同步、自动分类和高级外观恢复初始化移入官方装配；通知和基础提醒保留。初始化与 dispose 必须对应，账号切换不可保留上一个账号的任务。
- [ ] 提取现有页面中的高级小部件至 `lib/official/ui/`，通过页面 builder/可选嵌入区接回，而非用 `if (false)` 保留私有导入。基础页的学生、课程、备注和固定薪资显示直接复用现有实现。
- [ ] 内部页面扩展约定为 `List<Widget> Function(BuildContext context, AgendaRepository repo)` 的 settings/tutoring 嵌入区，以及已有 `AppRoute` 页面 builder；具体高级表单由官方小部件自己维护。基础表单中的 `CustomFieldDecl` 等规则类型改为普通字段值 DTO 或交给官方嵌入区，不将规则 SDK 暴露到基础签名。
- [ ] 对首页周/月视图、统计来源、设置面板做同样的依赖闭包检查。学校表的数据结构可因旧数据兼容保留，但生成、解析和专用编辑仍留原官方模块；不要把公共日历中的已保存安排删掉。
- [ ] 正式装配登记现有全部入口；公开装配登记首页、基础辅导、基础统计、设置、提醒。不注册空壳高级菜单，不在首版加入插件中心页面。

**Tests:** 新增 `framework_composition_test.dart`：公开页面可添加学生、排课、记课；缺高级模块可显示既有工资；不存在的保存路由回首页；未注册模块的初始化次数为 0。复用 `sidebar_menu_test.dart`、`home_refresh_scope_test.dart`、`agenda_click_recovery_test.dart`、`tutoring_projection_warning_test.dart`、`stats_center_test.dart`，验证正式入口顺序与基础交互。

**Run:** 在 `app_flutter` 执行 `flutter test test/framework_composition_test.dart test/sidebar_menu_test.dart test/home_refresh_scope_test.dart test/agenda_click_recovery_test.dart test/tutoring_projection_warning_test.dart test/stats_center_test.dart`。旧正式页面不能因为从公共 shell 移出而失去入口；关闭高级入口也不能隐藏普通课或历史工资。

## Task 5：增加同源公开构建入口

**Files:** 修改 `app_flutter/lib/{main.dart,app/app.dart}`；创建 `app_flutter/lib/main_public.dart`、`app_flutter/lib/app/desktop_bootstrap.dart`、`packaging/public-framework/{pubspec.yaml,analysis_options.yaml,config/client.example.json}`。检查 `app_flutter/windows/CMakeLists.txt` 和 `app_flutter/third_party/sqlite-autoconf-3520000/` 的真实构建引用。

**Consumes:** Task 4 两套装配。**Produces:** 公开入口可独立编译，正式入口未换路径。

- [ ] 把两入口确需共用的桌面启动和更新回执代码提取为 `Future<void> runDesktopWorkspace(WorkspaceComposition composition)`；正式 `main.dart` 保留 Android 分支和原行为。公开入口只调用公共装配，不导入移动端或官方装配。
- [ ] 公开入口必须提供合法的官方服务地址，缺失时显示配置错误，不能回退免登录。公开配置仅包含明确审核的非秘密客户端字段；不得原样复制 `config/production.json`。账号口令不写进任何构建配置。
- [ ] 公开 pubspec 从实际闭包生成并固定依赖，删除私有 `salary_rules` path 依赖和无用资源，但保留真实使用的 Flutter、本地存储、登录安全存储、通知、文件选择等依赖。不能依据“最小库清单”漏掉界面使用的包。
- [ ] 公开 lockfile 在公开清单解析后生成，保持已复用依赖版本；不为本次拆分顺带升级第三方包。CMake 使用随公开源码带齐、保留许可的 SQLite 来源，不能依赖开发者机器上的私有目录。
- [ ] 正式运行仍从原入口装配全功能；公开入口不生成另一个官网安装包，不维护第二份学生、排课或计薪实现。

**Tests:** 新增 `framework_entrypoint_test.dart`：缺服务地址不能绕过登录；公共入口不得引用 `lib/official`、高级引擎或移动端；正式入口仍保留更新回执和 Android 分支。在 `app_flutter` 执行 `flutter test test/framework_entrypoint_test.dart`。资源/原生文件闭包在任务 6 检查、任务 7 实际构建验证，不能仅靠文本检查宣称成功。

## Task 6：生成干净公开仓库并补齐发布文件

**Files:** 实现 `tools/export-public-framework.ps1`、完善 `tools/public-export.json`；新增 `tools/tests/public-export.tests.ps1`；创建 `packaging/public-framework/{README.md,LICENSE,THIRD_PARTY_NOTICES.md,BUILDING.md,.gitignore}`。

**Consumes:** Tasks 1—5 的最新公开闭包。**Produces:** 独立暂存目录、可重复导出报告、公开文件和授权材料。

- [ ] 导出命令约定为 `pwsh -File tools/export-public-framework.ps1 -Manifest tools/public-export.json -Destination <新暂存目录> -DryRun -VerifyClosure`；正式导出去掉 `-DryRun`。逐文件核对指纹，拒绝清单外依赖、越界路径、符号链接越界和目的路径重复。目录非空直接停止，不能递归清空用户目录。
- [ ] 输出至工作区内全新 `output/public-framework-<执行批次>/`，不复制旧 `.git`。源码文件原样复制，公开模板只覆盖清单明确列出的文档、pubspec 和配置；不对业务源码做字符串删改来凑出可编译版本。
- [ ] 逐条审核迁移与资源后纳入清单，保持所需 schema 和历史修正语义。SQL 若包含不能公开的真实资料或私有规则种子，必须先把该部分从共享迁移源分离为官方初始化并验证旧库兼容，不能简单删除或在导出时静默替换整条迁移。原数据库升级路径不得因此失效。
- [ ] 公开源和 assets 内的迁移必须匹配；公开构建只带资源也应可以启动。排除 `server/`、`tools/license-keys/`、`tools/licenses/`、`release/license-issuer/`、部署包、诊断记录、工作报告、数据库、备份、日志、`.env`、私有配置及历史 Git 数据；必要的公开密码学公钥单独审核，不能把公钥误当成私钥一律删除。
- [ ] 审核源码与资源中可能的秘密和个人资料，扫描报告只含路径、行号及类别，不打印匹配值；无匹配不等于完成人工审核。保留 SQLite、autosetup、tea 等实际随包内容的许可；excel2003 若不被公共依赖使用则不带入，若带入必须保留 MIT LICENSE。
- [ ] LICENSE 落实已定限制：框架及修改版不得由第三方收费销售；对外分发框架修改需提供相应源码；禁止第三方经营基于框架的收费云同步/备份；允许独立插件收费、允许教师有偿教学；官方额外商业授权以自身及贡献代码实际权利为限。不得把这些限制加到第三方依赖原许可上，不擅自增加尚未决定的“禁止修改登录”条款。
- [ ] README 明确“源码公开，附使用限制”、已含功能、Windows 构建、官方登录服务依赖和首发未实现项。保留原作者与依赖归属；不写“插件系统已完成”“全部新离线/计薪规则已上线”。
- [ ] `public-export.tests.ps1` 使用合成目录验证：越界路径、清单外 Dart 导入、缺失资产、未审核配置、非空目标均拒绝；合法清单导出后文件指纹一致。该测试不读取真实凭据。

**完成条件：** 在不访问原工作区、不通过符号链接引用私有目录的情况下，暂存目录包含完整构建输入；对外许可证和资源来源已核对。仅新增 `.gitignore` 不算清除了已跟踪资料或旧历史。

## Task 7：验证公开构建及正式运行版本

**Files:** 仅按结果修复前述受影响文件；验证记录写入不公开的 `docs/agent-work/framework-first-release-verification.md`。不改生产数据、不发布软件更新。

- [ ] 公开暂存目录中执行 `flutter pub get`、`flutter analyze` 和被清单纳入的基础测试。复制必要测试及合成 fixture，不复制会访问正式服务或真实账号的探针。公开清单中的 SDK 条件与实际 lockfile 一致。
- [ ] 在暂存目录的 `app_flutter` 执行 `flutter build windows --release -t lib/main_public.dart --dart-define-from-file=config/client.json`。`client.json` 由公开样例和审核后的公开服务地址准备，不能要求访问原私有仓库才能构建。
- [ ] 执行公共迁移兼容检查：新库完整初始化；已有结构的合成旧库升级后学生、课程、已存工资和金额不丢失；source/assets 两种 MigrationSource 得到一致 schema。给定已应用版本不得重复执行迁移或改变固定金额。
- [ ] 在正式 `app_flutter` 运行受影响测试及 `flutter analyze`；用 `D:/flutter/bin/flutter.bat build windows --release --dart-define-from-file=config/production.json` 构建现有正式入口。不使用会改版本代码的 `tool/build-updatable.ps1` 作为本轮验证，不输出配置内容，不加 verbose。
- [ ] 实际启动本次正式构建产物，记录产物路径、版本和运行进程，核对启动/登录、现有菜单、历史工资读取；用合成测试账号或隔离资料验证编辑流程，不在真实老师账本里新增测试课。无法验证的真实服务环节如实标为未验证，不能直接宣布验收通过。
- [ ] 公共运行验证首次登录、基础学生/排课/记课、150 元简单计薪样例、重新打开后的本地资料；记录没有业务上传请求。高级功能未装配不得导致基础软件启动失败或修改已有高级数据。
- [ ] 若共享改动影响移动入口或协议，补做现有 Android 相关测试及无发布构建；不顺带替换官网或推送更新。所有失败按“既有失败 / 本轮回归 / 环境缺失”记录并处理阻断项。

**首发验收：** 公开目录独立构建通过；基础主流程可用；正式最新版构建并实际启动；历史金额和数据兼容检查通过；公开审核无未处理阻断项。没有达标就继续修复，不能用“目录已拆好”代替完成。

## Task 8：发布到 GitHub 并核对远端内容

**Target:** 用户提供的账号 `jiaquanjie-sys`，仓库名 `teacher-time-manager`；目标地址仅在实际创建成功后作为已存在链接交付。

**Consumes:** Task 7 验收通过的公开快照与最终许可。**Produces:** 实际公开仓库链接、提交编号及发布核对结果。

- [ ] 优先使用可用 GitHub 集成；当前机器未发现 `gh`，实施时可配置 CLI 或使用已登录浏览器。核实登录身份具有该账号发布权限，不在聊天里索取令牌。
- [ ] 检查同名仓库是否存在。若不存在，创建目标仓库；若已有内容，先读取并比对用途，不覆盖已有仓库、不强推。处理目标冲突时只询问这一实际冲突，不重开产品设计讨论。
- [ ] 只在全新、已审核的公开暂存目录初始化 Git，显式添加清单内文件，核对暂存清单后提交；不改变原完整工作仓库的 remote，不将原 `.git` 历史推送到公共仓库。
- [ ] 推送与已审查快照一致的源码，按用户目标公开。设置与实际范围一致的简介，不把未完成能力写进仓库介绍；首发不附带未经本轮构建验证的安装包。
- [ ] 从远端重新读取文件清单与提交编号，核对 LICENSE、README、构建入口及公开清单的文件指纹；确认没有官方私有目录、配置秘密或真实数据。发布流程到此结束，不调用生产部署脚本。

## 执行顺序与停止扩大范围的规则

顺序为 `1 → 2/3 → 4 → 5 → 6 → 7 → 8`。任务 2、3 的只读调查可并行；实施中涉及共同仓库和公共 DTO 时顺序合并，避免互相覆盖。采用当前会话主执行、阶段审查的方式，不要求用户选择开发技术流程。

每个任务结束：只审查本轮差异、运行该任务相关检查、记录结果，再继续。基线尚有其他工作的文件不整文件混合提交；GitHub 首发使用审核后的当前源码快照。新增事项只有在“阻止公开独立构建、阻止现有基础主流程、会破坏已有数据、导致敏感资料或无权素材公开”四类情况中才纳入本轮，其余记入后续清单。

## 方案自检记录

- 首发范围分别映射到启动/账号（任务 2）、业务/薪资（任务 3）、界面/模块（任务 4）、独立入口（任务 5）、公开文件和许可（任务 6）、运行验证（任务 7）、实际发布（任务 8）。
- 仅为公开本地装配解开旧付费写入限制属于必要适配；没有设计新的收费系统或自动延长正式商业权益。
- 学校课表和组卷保留现有实现，不冒充已完成动态插件；公开客户端与私有服务端之间的运行依赖写入 README。
- 首次登录、旧数据、已存工资、正式启动路径和当前未提交工作都设置了明确检查；15 日自动固定及补发 UI 不混入首发。
- 所有新增工具、接口、测试和公开文件在本文件中均为计划；本次未执行这些步骤。
