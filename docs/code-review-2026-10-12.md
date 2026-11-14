# 桌面端及服务器代码审查（2026-10-12）

后续状态：下述六项问题已修复，服务器已更新；详见 [修复上线记录](review-fixes-release-2026-10-12.md)。本文保留审查时的发现，复现入口现已转为正确行为回归测试。

本轮审查本地 Flutter 和 server/src 源码，重点检查近期交互功能与排课、权限、数据生命周期的连接处；未修改业务实现、部署或生产数据库。服务器复现使用临时目录，Flutter 复现使用内存 SQLite。源码审查不代表已验证线上部署版本与本地完全一致，也不代表已穷尽所有缺陷。

## 已确认的问题

### 1. [P1] 单次课程跨日期移动后，撤销留下重复课程

位置：app_flutter/lib/modules/home/ui/home_page.dart:499–504。

首页撤销仍传原始 occurrenceDate、原始 sessionId（模板课首次移动时为空）和 occurrenceKey。第一次移动已改变 once 模板的日期与课次 key。撤销目标日期与传入日期相同，updateOccurrenceTime 不再回滚模板，并创建另一条原日期课次。

复现：8 月 10 日 09:00 单次课拖到 8 月 11 日 14:00，再执行首页撤销同样的参数；周视图同时出现 10 日和 11 日两节。

建议：移动操作保存完整的模板、指定日期列表和课次前后快照，撤销原子恢复；不要用原始显示块再调用一次正向调课函数代替恢复。

### 2. [P1] 移动多日期排课中的一节会改变其他日期的时间

位置：app_flutter/lib/domain/services/tutoring_commands.dart:514–530。

dates 类型跨日期移动调用 updateScheduleTimes 改写整个排课的 start_time、end_time。未拖动的日期随后也使用新时间。

复现：8 月 10、17 日均为 09:00–10:00，只将 10 日一节移动到 11 日 14:00–15:00；17 日也变为 14:00–15:00。

建议：单次拖动保留模板时间，以课次覆盖记录表达目标时间；指定日期列表变更与课次覆盖必须在同一事务中完成。

### 3. [P1] 排课冲突检查遗漏独立课次和调课后的实际时间

位置：app_flutter/lib/domain/services/agenda_conflict.dart:80–98。

冲突收集仅遍历 tutoringSchedules 展开项，以 occ.start/end 计占用；sessions 只用于排除跳过或跨日调课，未收集独立 session，也没有用同日调时后的实际起止。新复制的正式课就是无 linkedScheduleId 的独立 session，因此进入了首页却不进入此冲突检查。

复现：创建 10 日 14:00–15:00 独立待上课次，再通过 TutoringService.upsertSchedule 创建同一时间的课，成功保存。

建议：统一生成实际课次占用，包含独立课次、试听、同日和跨日调整，并去重；排课表单、AI 和首页使用同一来源。

### 4. [P1] 学校课调整未进入 AI 及手动排课冲突检查

位置：app_flutter/lib/domain/services/ai_schedule_context.dart:785–797、tutoring_service.dart:205–206。

只有首页与下一任务应用 school_agenda_overrides；AI 和手动排课仍读取原 schedule_entries。移走的原时间被当作忙碌，新时间被当作空闲，复制的学校课也被遗漏。

复现：学校课从 10 日 09:00 拖到 11 日 14:00，AI 返回 11 日没有学校课占用，手动排入 11 日 14:00–15:00 也成功。

建议：学校课实际发生时间统一解析后提供给所有占用检查入口。

### 5. [P1] 撤销登录后已开始读取正文的请求仍可写入服务器

位置：server/src/server.mjs:102、151–161。

token 仅在读取请求正文之前通过 user(req) 校验。快照提交事务重新验证会员状态，却不再检查 session 是否仍存在或已过期。后台撤销登录或重置密码删除 session 后，暂停在正文读取处的上传依旧可以提交。

复现：隔离服务注册账号，PUT 快照先写入首个字节；删除其全部 sessions 后发送剩余正文，收到 HTTP 200、快照 revision=1。

建议：在 await body 后、事务写入前再次验证同一 token 的会话状态。对其他包含异步正文读取的写接口和管理员操作采用同一策略。

### 6. [P2] 删除学校课程后已移动课次仍作为幽灵任务保留

位置：app_flutter/lib/data/repositories/agenda_repository.dart:368–379、domain/services/agenda_edit_service.dart:70–75。

课程级联删除只清理 schedule_entries 和 courses。覆盖记录中的 courseId 放在 JSON 内，没有外键，渲染时也不检查课程存在，删除后仍被追加到首页。该课块的颜色等操作还引用已经不存在的 courseId。

复现：学校课程新增一条，拖到其他日期，再级联删除课程；courses 已空，但周视图仍有这节课。

建议：为调整记录增加可关联的课程/来源字段，并明确课程或原排课删除、取消时的清理规则；至少在同一事务清理关联覆盖记录。

## 验证和复现文件

- 现有服务器测试：9 项全部通过。
- 现有 Flutter 回归测试：292 项通过，1 项按默认规则跳过；日志 code-review-flutter-tests-2026-10-12.log。
- Flutter 定向复现：5 项全部重现上述桌面端缺陷。
- 服务器定向复现：撤销会话后上传依旧成功。
- app_flutter/tools/review_findings_2026_10_12_test.dart：断言当前缺陷表现，仅作复现，不属于正常回归 test/ 目录；修复时应改为正确行为断言并纳入回归。
- tools/review-server-probe-2026-10-12.mjs：仅访问自己启动的临时服务，打印复现结果。

运行：

```powershell
cd D:/teacher-time-manager/app_flutter
D:/flutter/bin/flutter.bat test --no-pub tools/review_findings_2026_10_12_test.dart
cd D:/teacher-time-manager
& 'C:/Program Files/nodejs/node.exe' tools/review-server-probe-2026-10-12.mjs
```

建议优先修复 1、2，避免继续产生错误课次；同时处理 5 的会话撤销边界，再统一 3、4 的占用模型及 6 的数据清理。
