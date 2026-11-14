// 规则包分享端到端测试用的本机服务器（任务 15）。
//
// 用临时数据目录启动真实服务，注册分享者与导入者两个账号（各自首次登录获赠 30 天会员），
// 以及一个会员已到期的账号（附一个未使用的授权码），
// 把 {base, sharer, importer, lapsed:{…, code}} 写入 <临时目录>/e2e.json 并打印该路径；
// 按 Ctrl+C、在临时目录创建 stop 文件或运行满 15 分钟后停止服务并删除临时目录。
//
//   node tool/rule-share-e2e-server.mjs
//   （另一终端）$env:TTM_RULE_SHARE_E2E_CONFIG='<打印的路径>'; flutter test test/rule_share_e2e_test.dart
import {existsSync, mkdtempSync, rmSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createService} from '../src/server.mjs';
import {issueCodes} from '../src/membership.mjs';

const directory = mkdtempSync(join(tmpdir(), 'ttm-rule-share-e2e-'));
const service = createService({directory: join(directory, 'data')});
let closed = false;
async function shutdown() {
  if (closed) return;
  closed = true;
  await service.close();
  rmSync(directory, {recursive: true, force: true});
  process.exit(0);
}
process.on('SIGINT', shutdown);
process.on('SIGTERM', shutdown);
const started = Date.now();
setInterval(() => {
  if (existsSync(join(directory, 'stop')) || Date.now() - started > 15 * 60000) shutdown();
}, 500);

async function main() {
  await new Promise(resolve => service.server.listen(0, '127.0.0.1', resolve));
  const base = `http://127.0.0.1:${service.server.address().port}`;
  async function register(phone, realName) {
    const res = await fetch(`${base}/v1/register`, {method: 'POST', headers: {'Content-Type': 'application/json'},
      body: JSON.stringify({phone, realName, email: `${phone}@example.com`, password: 'long-user-password'})});
    const data = await res.json();
    if (res.status >= 400) throw new Error(`register ${res.status} ${data.message}`);
    return {token: data.token, userId: data.userId, phone, realName};
  }
  const sharer = await register('13911110001', '分享者');
  const importer = await register('13911110002', '导入者');
  // 会员已到期的账号，另备一个授权码供测试中途开通会员。
  const lapsed = await register('13911110003', '未开通会员者');
  service.db.prepare('UPDATE memberships SET expires=? WHERE user_id=?').run(Date.now() - 1, lapsed.userId);
  lapsed.code = issueCodes(service.db, {days: 30, count: 1, note: '分享端到端测试', now: Date.now()})[0].code;
  const config = join(directory, 'e2e.json');
  writeFileSync(config, JSON.stringify({base, directory, sharer, importer, lapsed}));
  console.log(config);
}
main().catch(error => { console.error(error); shutdown(); });
