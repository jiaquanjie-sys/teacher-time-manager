# 登录慢原因核查（只诊断，未改业务逻辑）

2026-11-10，本机正式配置 build58。源账号 SQLite 只读在线备份；本地对账和计算在 packaging/login-perf 下独立备份进行。服务器以 readOnly:true 打开数据库，仅 SELECT 并构造等价响应，未调用业务写接口、未改用户数据、未发布版本。未读取密码或会话令牌。

## 结果

### 传输规模与服务端

CloudWorkspace.start 在每次重新连接时顺序 GET /v1/snapshot（使用 revision，整份 pack 已下载但未使用），再 POST /v2/sync/bootstrap。bootstrap 返回 basePack、pack、全量 records；即使账号未变化也不走增量启动。随后客户端重置本地同步基准并逐条对账。

服务器当前资料只读构造，使用当前 schema 视图，首次及重复测量：

| 账号前缀 | revision | snapshot 字节 | bootstrap 字节（未计少量 columns 元数据） | records | snapshot 构造 | bootstrap 构造 |
|---|---:|---:|---:|---:|---:|---:|
| 8cef77ca | 3637 | 1736565 | 5233118 | 3053 | 41ms | 92—110ms |
| fc729d66 | 141 | 1025868 | 3078234 | 1153 | 27—28ms | 39—41ms |

生产 Caddy 的 API 站点无 encode 指令，Node send 直接 JSON.stringify 后发送，无 Content-Encoding。客户端每次请求独立 HttpClient 并 close(force:true)，没有跨请求连接复用。账号权限、离线租约和其他启动请求进一步增加请求数。

离线 gzip 计算：8cef 的 snapshot 190427 字节，bootstrap 579761 字节；两者合计约 0.77MB，相对当前约 6.97MB 减少约 89%。这是压缩体积测算，不是已部署优化后的时延承诺。

### 本机网络

- curl health：TLS 完成 0.396s，首字节 0.442s，总计 0.442s。
- 公开安装包 Range 0—1048575（1MiB）：TLS 0.385s，首字节 0.423s，总计 1.796s，平均约 583768 bytes/s。公共静态文件只作当时路径吞吐参考，不能直接等同用户登录 JSON 的精确速率。
- 实际 Dart CloudClient 请求 health：150、131、132ms。此次没有复现数十秒 TLS 异常；不将历史偶发超时归因排除。

### 本地数据处理

同一份源库一致性备份，Flutter test/JIT 下首轮、热轮测量（不是发布版端到端跟踪）：

| 阶段 | 8cef | fc729 |
|---|---:|---:|
| 登录前导出 | 78—171ms | 52—60ms |
| 登录前摘要 | 69—84ms | 40—43ms |
| 全量对账（无远端变化，合成同内容响应） | 171—201ms | 84—86ms |
| 登录后再次导出 | 74—77ms | 50—53ms |
| 登录后摘要 | 67—68ms | 39—40ms |
| 冷规则预览 | 87—280ms | 3—5ms |
| 首页月统计 | 137—186ms | 23—24ms |

本地记录数量与服务器并不完全一致（备份先后及按支持字段过滤），对账测试用于定位数量级，不宣称重演全部远端冲突/变更场景。

### 现有真实诊断日志

8cef build58：
- 2026-11-09 23:12:32.983 本地工作台打开，到首次 sync.applied 17.226 秒。
- 2026-11-10 09:57:15.290 本地工作台打开，到首次 sync.applied 17.172 秒。

日志没有 start 每个阶段及解除只读的时间，因此上述是打开到首次同步完成的跨度，不能精确称为输入密码到可编辑的时间；足以与大量全量传输的数量级交叉印证。规则缓存同步在 AppShell post-frame 后台执行；bootstrap 本身不执行薪资重算，pull 才可能按需补算，当前测试没有把服务器规则重算认定为主因。

## 判断和优先顺序

主要瓶颈：每次启动重复下载完整资料，bootstrap 又重复携带两份 pack 加全部记录，API 尚未压缩。次要开销：每个请求重新连接、串行控制请求、全量导出/摘要/对账。

下一步优先评估 API gzip/连接复用、用轻量 revision 查询替代首次完整 snapshot、已有 generation/cursor 的账号走安全增量启动。保留首次初始化、代次变化、缺失基准、冲突恢复的全量回退，不通过跳过历史校验来破坏同步一致性。日期分层适用于确实昂贵的按需预估阶段，但不是目前第一优先项。

测量入口：app_flutter/tool/login_performance_probe_test.dart；输出 packaging/login-perf/measurements.json 与 probe.log；服务器脚本 server/deploy/login-perf-readonly.mjs。
