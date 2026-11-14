# 0.2.38：修复同步冲突确认时的只读数据库错误

日期：2026-11-07，Asia/Shanghai。

## 问题与修复

用户更新正式版后，在“处理冲突”中选择本机版本并确认，触发 `attempt to write a readonly database`，失败语句为写入 `salary_write_guard.maintenance`。

原因：启动时存在冲突，工作台使用 `PRAGMA query_only=ON` 保护数据库；冲突选择调用 `RecordSyncStore.choose` 的原子事务，事务需要写入薪资维护保护标记，但该按钮没有像其他同步写入路径一样临时允许写入。

- `sync_conflict_guide.dart`：先核对账号可写权限，再仅在同步选择的同步事务期间临时关闭 query_only；无论成功或异常，都在 finally 恢复原值。事务失败时不清掉冲突，不重置用户选中的卡片。
- `cloud_gate.dart`：处理完最后一条冲突后，如果原来因冲突被阻塞，重新执行正常启动/联网校验流程。避免全部选择云端、没有待上传记录时，一直停在只读状态。
- 维护保护仍由原 `SalaryWriteGuard` 保存点恢复；未全局解除只读保护，未绕过会员权限，未改动薪资、迁移规则或替用户选择本机/云端版本。

## 验证

- `flutter test --no-pub test/cloud_workspace_test.dart test/sync_conflict_guide_test.dart test/record_sync_store_test.dart`：**39 项全部通过**。
- 新增回归覆盖：只读冲突中保留本机、保留云端；成功后恢复 query_only 与 salary maintenance；失败回滚、保留选择及冲突；会员只读不解除保护。
- 工作台回归补充完整流程：冲突启动只读 → 选择云端 → 确认 → 返回工作台 → 恢复可编辑；验证云端删除正确应用。
- 改动范围静态分析：0 error、0 warning，4 条原有 info。
- 服务端同步版本兼容测试：**4/4 通过**。现有版本协商按不高于客户端版本的最新已知结构封顶，0.2.38 正常使用结构52，无需修改或重新部署服务端业务。
- `build-updatable.ps1`：最终 Windows Release 构建成功，正式接口仍为 `https://api.teacherdesk.top`。
- 已通过原 `启动桌面测试版.vbs` 启动最新构建。新进程位于 `D:\teacher-time-manager\app_flutter\build\windows\x64\runner\Release\teacher_time_manager.exe`，正常响应；实际构建标记为 0.2.38 / 39。

## 正式发布

- 版本 **0.2.38 / build 39**，包为 `packaging/TeacherTimeManager-0.2.38.ttmupdate`，99 个文件，由原软件更新密钥签名。
- 使用正式后台登录、CSRF、草稿分块上传、发布接口及操作审计完成发布；发布前启动正式数据库备份并确认成功。
- 正式公开更新接口已返回 0.2.38 / 39，`forceInstall=true`，`minimumSyncVersion=null`。原4份官方规则包、规则签名密钥及 2027-02-07 兼容期继续沿用。
- 发布后更新签名通过；当前 Release 目录全部99个文件均与签名清单一致，exe、app.so、updater 三个核心文件经正式公开下载后的 SHA-256 校验通过，Range 断点续传返回206。
- 用户正式安装目录仍沿用 `C:\Users\Administrator\AppData\Local\Programs\TeacherTimeManager`，通过原软件内更新流程获取修复，无需另装分叉版本。
- 当前8条冲突应继续由用户逐项确认；本次没有自动处理正式账号冲突，也没有直接改写用户数据库。

用户操作：先点击冲突窗口“稍后处理”，进入设置的软件更新，下载安装 **0.2.38** 并重启，然后继续处理冲突。
