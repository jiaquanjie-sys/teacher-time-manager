# 后台上线记录（2026-10-11）

- 入口：https://api.teacherdesk.top/admin/
- 代码审查修复：密码变更后阻止并发旧凭证登录及二次改密；会员状态使用服务器时间；异步列表采用请求序号避免旧响应覆盖新筛选；生成原码后立即显示，避免列表刷新失败导致结果暂时不可见。
- 本地与服务器各运行6项自动化测试，全部通过。包含普通用户权限隔离、CSRF、审计失败回滚、并发改密、会话失效及原有客户端功能。
- 上线前已执行现有数据库备份服务，结果 success。
- 旧代码归档：`/opt/teacher-time-cloud/before-admin-20261011-103257.tar`。
- 数据库 `PRAGMA quick_check` 返回 ok。
- 公网检查：health、HTML、JS、CSS均200；管理员登录及总览、用户、授权码、审计接口均200；Cookie含 Secure 和 HttpOnly；退出后原会话401。
- 首次管理员凭据保存于本地 `server/data/admin-initial-credentials.json`，目录已被版本控制忽略。本文不包含密码。
- 本次未对线上用户会员、授权码、云端快照执行业务变更。管理员首次创建及验证登录已记录。
- 本轮未执行浏览器交互自动化；页面资源与管理接口已通过HTTPS验证。

回退代码时将归档解压回 `/opt/teacher-time-cloud/current` 并重启 `teacher-time-cloud`。新增数据库表兼容旧服务；不要用旧数据库覆盖上线后产生的用户数据。
