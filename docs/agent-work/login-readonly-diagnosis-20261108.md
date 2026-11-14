# 登录只读错误诊断（2026-11-08，未修改业务代码）

## 已复现的直接原因

当前设置页 `_reload()` 无条件读取 `_holidayCalendar.syncedAt`（settings_page.dart:200）。该 getter 进入 HolidayCalendarRepository.syncedAt（22行），先调用 `_ensureDefaultRow`（82行），无条件执行：

```sql
INSERT OR IGNORE INTO user_preferences (id) VALUES ('default')
```

登录缓存可见后、云端快照及同步基准校验完成前，CloudWorkspace.start 会启用 `PRAGMA query_only=ON`（cloud_gate.dart:691—695）。在这个窗口进入设置，上述本意为“读取同步时间”的函数进行了写操作，被SQLite拒绝，产生与截图完全相同的code 8和Causing statement。

默认行已经存在也会失败。SQLite会先检查写权限；OR IGNORE只处理记录冲突，不会让INSERT变为只读操作。复现覆盖默认行存在和不存在两种情况。

## 完整页面复现与残留问题

工具：app_flutter/tool/login_readonly_diagnostic_test.dart，执行：

```powershell
cd D:\teacher-time-manager\app_flutter
flutter test --no-pub tool/login_readonly_diagnostic_test.dart --reporter=expanded --file-reporter json:build/login-readonly-diagnostic.json
```

1. 独立内存库加载当前完整迁移；使用测试云端与真实CloudWorkspace/AppShell建立一次缓存。
2. 再次打开工作台，使用Completer暂停 `/v1/snapshot` 响应，确认query_only=1。
3. 在同步未完成时进入设置，页面出现包含同一INSERT SQL的红色报错。
4. 放行云端请求，确认query_only恢复为0。
5. 设置页红色报错仍存在。测试对此有明确断言。

设置页只在init/用户操作时重新加载，未在数据库只读转可写时自动重试或清除这一错误。因此“临时只读阶段的一次错误”会看起来像持续故障。此次测试没有自动恢复到设置页（日志Settings page restored on login=false），是登录后立即进入设置触发；不将“无需任何点击会自动报错”当作已经验证的结论。

## 当前同一SQL全部入口排查

| 入口 | 保护与复现结果 | 与登录截图关系 |
|---|---|---|
| HolidayCalendarRepository.syncedAt | 无只读保护，读取先INSERT；query_only下必现 | 设置页加载的直接入口 |
| HolidayCalendarRepository.checkedDate | 无只读保护，读取先INSERT；query_only下必现 | 每日节假日检查也能触发 |
| HolidayCalendarRepository.markChecked | 先INSERT后UPDATE；网络请求后权限可能已变只读 | 异步复现已验证同一SQL错误 |
| UserSettingsRepository.ensureDefaultRow | 先查query_only，再查记录是否存在 | 正常query_only场景不报错；已经验证 |
| UserSettingsRepository.ensureDefaultPreferences | 写入前assertDatabaseWritable | 正常query_only场景为友好AppException，不是截图原始SQLite错误；已经验证 |
| AgendaRepository.updateCompletedBlockColors | 先INSERT，再UPDATE；仓储层未检查只读 | 手动改已记课统一颜色时也可出现同一SQL；已直接复现，但非自动登录调用 |

代码中相同INSERT文本共4处：UserSettingsRepository两处、HolidayCalendarRepository一处、AgendaRepository一处。Holiday的同一helper有以上3条调用路线。

## 进入只读状态的条件

以下条件均可使无保护的节假日读取入口失败，不意味着每一种条件都曾在用户本机发生：

- 已有缓存先显示、云端快照/同步校验未完成：代码明确设置query_only=ON；已通过真实工作台流程复现。
- 会员权限尚未确认、到期/无写权限：start/memberChanged/finally根据membership.canWrite设置只读；入口相同。
- 同步冲突、同步失败后只看缓存、恢复流程：blocked/authRequired/viewCache等分支保留或开启只读；入口相同。
- 异步节假日检查开始时可写，接口响应回来前切为只读：测试暂停fetcher后切换query_only，空年份数据最终markChecked时复现同一SQL。若返回有效节假日，则可能更早在replaceYear的BEGIN IMMEDIATE/DELETE处报另一条只读错误。
- 底层数据库连接本身为只读（与PRAGMA不同）：临时文件以OpenMode.readOnly打开时query_only仍为0，但同一INSERT仍报code8，测试已验证。现有正式打开函数使用普通sqlite3.open，并未主动指定readOnly；本次没有证据说明用户截图由Windows权限或文件属性造成，未擅自更改权限。

后台自动节假日检查的异常在AppShell._checkHolidayCalendar中被catch忽略，不直接弹截图横幅；设置页 `_reload` 和手动更新的catch则会把异常放到 `_error` 横幅。不能把后台静默失败直接当成可见报错的调用栈。

## 本机只读核验与排除范围

- 当前实际进程为原Release路径，build47。
- 当前账号默认user_preferences记录数量1，排除了“本机缺少默认设置行”是必要条件。
- SQLite PRAGMA quick_check=ok、schema54；未发现结构损坏证据。该检查不能排除所有操作系统权限或磁盘瞬态问题。
- 一般偏好读取的ensureDefaultRow有只读判断，直接复现中正常返回默认/已存偏好；该入口不是此次正常query_only复现的失败点。
- 本次未改真实账号数据库、权限、会员/同步状态；未修改业务源码、版本或重新构建/发布。只增加可重复诊断测试及本文档。

## 验证结果

6项诊断测试全部通过（预期的只读错误由测试捕获并验证code/SQL），包括2种默认行状态、底层只读连接、异步权限切换、其他同SQL入口对照、完整缓存登录页面复现。机器可读输出位于app_flutter/build/login-readonly-diagnostic.json。

修复应优先保证“读取不写库”、写操作检查执行时权限，并在登录只读解除后让设置页恢复加载；不应全局关闭只读保护，也不需要删除数据库或重装。
