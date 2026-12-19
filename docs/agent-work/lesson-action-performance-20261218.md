# 记课完成／取消记课卡顿（2026-12-18）

```yaml
doc_type: implementation_report
topic: lesson_action_smoothness
investigated_at: 2026-12-18T21:10+08:00
status: implemented_frames_not_measured
code_changed: true
migration_changed: false
config_changed: false
version_changed: false
built: true
published: false
live_account_db_mutated_by_agent: false
```

帧耗时、点击到状态的 P50/P95、1000/5000/20000 条课次的增长趋势均为**未测**。下文不把结构改动写成已经达到方案里的毫秒目标。

## 结论

1. 点击记课或取消后，界面先把该课块画成处理中，事务提交后再画成已完成或待上课，随后才异步刷新当前可见的周或月。侧栏保留原数字，并显示「统计更新中」。
2. 规则计算从界面 isolate 挪到 `Isolate.run`。同一数据库同时只跑一个计算，另保留一个待算版本。结算优先于写账，写账优先于预估。过期结果不发布、不写账。
3. 原先 400 毫秒后在界面线程上执行的薪资定时器已去掉。向导里的同步 `ClientPayroll.run` 仍留在非点击路径。
4. 试听补奖励不再按每条试听课重新列出全部课次。事务仍是同步 SAVEPOINT，定价捕获、课次变更、奖励和薪资校验仍在同一事务里。
5. 没有采集 Profile 帧，也没有在隔离库上跑 1000/5000/20000 条课次。因此方案表里的 P95 目标全部记为未测。

## 环境

| 字段 | 值 |
|---|---|
| 操作系统 | Windows 10.0.26100 |
| 分支 | `main`（工作区原有未提交改动保留，未另建分支） |
| 源码版本 | `pubspec.yaml` `0.2.50+66` |
| 运行程序 | `D:\teacher-time-manager\app_flutter\build\windows\x64\runner\Release\teacher_time_manager.exe` |
| 进程 | PID 9492，由 `D:\teacher-time-manager\启动桌面测试版.vbs` 启动 |
| 构建标记 | `data/update-version.json`：`0.2.50` / build `66` |
| 云端 | `build-updatable.ps1` 默认 `https://api.teacherdesk.top`，未改 |
| 发布 | 未上传更新，未生成官网安装包 |

## 已测

| 命令 | 结果 |
|---|---|
| `flutter test test/home_refresh_scope_test.dart` | 通过，5 项。周操作不构建月，月操作不构建周，初次只构建可见视图，过期请求被拒绝，改范围刷新焦点和假日、不刷新侧栏 |
| `flutter test test/salary_compute_coordinator_test.dart` | 通过，7 项。迟到写账不覆盖更新账，预估不写账，结算不被更新的预估冲掉，关闭工作区取消等待者，写账失败保留旧结果并只重试一次，同版本预估/写账/结算都完成，worker 与进程内引擎哈希一致且不接收 Database |
| `flutter test test/tutoring_commands_test.dart`（与上两项一起跑） | 通过。含完成课结算后取消会冲销、待上课程删除 |
| `flutter analyze` 上述改动文件 | 无错误。修掉 `home_dashboard_service.dart` 的重复 import。其余为原有 info |
| `tool/build-updatable.ps1` | 成功，约 54 秒的 Windows Release。编译前结束的是同一 Release 路径上的旧进程 |

未跑：课表聚合全套、同步捕获、薪资引擎全套、奖励与撤销全套、`flutter analyze` 整个 `app_flutter`。这些保持未测，不能从本次三项测试推断它们全部通过。

## 未测

| 项目 | 状态 |
|---|---|
| Profile 下 UI/Raster 帧、点击后 2 秒长帧 | 未测 |
| 固定数据上每场景至少 30 次的 P50/P95 | 未测 |
| 点击至首次反馈、事务提交、最终状态、统计稳定 | 未测 |
| 1000 / 5000 / 20000 条课次的隔离库 | 未测 |
| 读取与跨 isolate 传输的分段耗时 | 未测 |
| 滚动位置、选中、反馈弹窗、批量选择是否被刷新重置 | 未测 |
| 旧/新事务的课次、奖励、金额、冲销逐字段差异 | 未测 |
| 真实账号上的记课点击 | 未测。启动只核对了进程路径和构建号，没有对实库做记课或批量操作 |

诊断挂钩已接上，但没有样本，所以没有基线表。`LessonTrace` 用同一次操作的 `operationId` 记录阶段和阶段间隔毫秒，写入现有 `WorkspaceDiagnostics.event`，不记录学生或规则正文。

## 改动要点

- 首页只构建当前可见的周或月。另一视图标成过期，切换时再读。同一次刷新共用 `HomeRefreshSnapshot`。周和月的待上课预估分开缓存，不把预估写进账本。
- `computeSalaryState` 在 worker 里跑。展示路径在延迟区内读已发布结果或入队，不再在点击栈上同步 `preview()`。未进入该区的测试仍走原来的同步 `preview()`。
- 源数据版本是输入表的行数加 `updated_at`（没有该列则用 rowid）的哈希，并带上时区。义务表算进版本。写账之后把已发布版本改成写账后的版本，避免派生写入把自己再次触发。
- 单次记课和取消在事务成功后 `ClientPayroll.schedule`。批量、撤销和重做走随后的 `_reload`，由 `ensureBaseline` 按新版本入队。业务命令本身不合并。
- 弹窗抛错时不再把已经提交的课次画回旧状态。
- `repairMissingConversionRewards` 只加载一次课次并按班级索引。操作后的第二次定价捕获和外层 `reconcileExpand` 保留。
- 规则迁移向导和回滚向导仍调用同步 `ClientPayroll.run`。

## 已知限制

- 事务本身仍在界面 isolate 上同步执行。`Future.delayed(Duration.zero)` 只为了先画出「处理中」，不是性能修复。课次很多时，事务和快照 SQL 仍可能卡住界面。这一点未测。
- 侧栏和辅导页在延迟区内最多重读 3 次。若补奖励每次都改动 `updated_at`，一次刷新会多走几遍。未测它是否幂等。
- 月视图没有周课块那种「处理中」底色。
- 统计页和报表仍按默认参数同步计算，不在这次点击路径上。
- 预估失败会留下上次已发布的数字，界面没有单独的「可重试」提示。
- 与原引擎的金额、权益、账本差异只在协调器测试的空状态哈希上对过，没有用真实规则包做逐项对照。
- 本次审查由实现者自查，没有另开独立审查。
