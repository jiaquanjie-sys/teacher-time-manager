// 客户端规则缓存端到端测试用的本机服务器（任务 10）。
//
// 用临时数据目录和临时生成的 Ed25519 测试签名密钥（经 TTM_RULE_SIGNING_KEY_FILE 读取）启动真实服务，
// 通过后台接口发布 rule-packs/official/ 的 4 份官方规则包和一份文小星 1.0.1 必须更新（只改说明），注册一个账号，
// 并让该账号引用文小星 1.0.0（模拟已同步的规则修订），使必须更新得到服务器分配的生效月。
// 把 {base, token, publicKey, keyId} 写入 <临时目录>/e2e.json 并打印该路径；
// 按 Ctrl+C、在临时目录创建 stop 文件或运行满 15 分钟后停止服务并删除临时目录。
// 测试密钥只存在于临时目录，不进入任何配置。
//
//   node tool/rule-catalog-e2e-server.mjs
//   （另一终端）$env:TTM_RULE_E2E_CONFIG='<打印的路径>'; flutter test test/rule_catalog_e2e_test.dart
import {generateKeyPairSync} from 'node:crypto';
import {existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createService} from '../src/server.mjs';
import {createAdministrator} from '../src/admin-web.mjs';
import {createRuleSigner} from '../src/rule-signing.mjs';

const root = new URL('../../rule-packs/official/', import.meta.url);
const directory = mkdtempSync(join(tmpdir(), 'ttm-rule-e2e-'));
const keyFile = join(directory, 'rule-signing-test-key.pem');
const pem = generateKeyPairSync('ed25519').privateKey.export({type: 'pkcs8', format: 'pem'});
writeFileSync(keyFile, pem, {mode: 0o600});
process.env.TTM_RULE_SIGNING_KEY_FILE = keyFile;
const {keyId, publicKey} = createRuleSigner(pem);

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
// 在临时目录里创建 stop 文件也会停止；最长运行 15 分钟，保证临时目录一定被清理。
const started = Date.now();
setInterval(() => {
  if (existsSync(join(directory, 'stop')) || Date.now() - started > 15 * 60000) shutdown();
}, 500);

async function main() {
  await new Promise(resolve => service.server.listen(0, '127.0.0.1', resolve));
  const base = `http://127.0.0.1:${service.server.address().port}`;
  let cookie = '', csrf = '';
  async function call(path, body, extra = {}) {
    const res = await fetch(base + path, {method: body ? 'POST' : 'GET',
      headers: {...(body ? {'Content-Type': 'application/json', 'X-CSRF-Token': csrf} : {}), Cookie: cookie, ...extra},
      body: body ? JSON.stringify(body) : undefined});
    const data = await res.json();
    if (res.status >= 400) throw new Error(`${path} ${res.status} ${data.message ?? JSON.stringify(data)}`);
    return {data, headers: res.headers};
  }
  await createAdministrator(service.db, 'owner', 'long-admin-password');
  const login = await call('/admin/api/login', {username: 'owner', password: 'long-admin-password'});
  cookie = login.headers.get('set-cookie').split(';')[0];
  csrf = login.data.csrf;
  await call('/admin/api/rules/institutions', {name: '通用规则', id: 'generic', showInReviews: false});

  const text = name => readFileSync(new URL(`${name}.ttmrule`, root), 'utf8');
  async function publish(content, officialInstitutionId, updatePolicy = 'optional') {
    const saved = await call('/admin/api/rules/packages/save', {text: content, officialInstitutionId});
    if (!saved.data.accepted) throw new Error(saved.data.report?.aiText ?? saved.data.message);
    const {id, version} = JSON.parse(content);
    await call('/admin/api/rules/packages/publish', {id, version, updatePolicy, note: '端到端测试'});
  }
  await publish(text('official.wenxiaoxing-parttime'), 'wenxiaoxing');
  await publish(text('official.ruixue'), 'ruixue');
  await publish(text('official.grade-hourly'), 'generic');
  await publish(text('official.grade-hourly-overtime'), 'generic');
  // 只改说明文字：金额算法不变，按版本规则升修订号。
  await publish(text('official.wenxiaoxing-parttime')
    .replace('"version": "1.0.0"', '"version": "1.0.1"')
    .replace('"description": "文小星兼职计薪。', '"description": "1.0.1 更新说明：补充计算说明文字。文小星兼职计薪。'), 'wenxiaoxing', 'required');

  const user = (await call('/v1/register', {phone: '13912345678', realName: '端到端', email: 'e2e@example.com', password: 'long-user-password'})).data;
  const revision = {id: 'rev-e2e', institution_id: 'inst-default', package_id: 'official.wenxiaoxing-parttime', version: '1.0.0',
    package_source: 'official', content_hash: 'a'.repeat(64), params_snapshot: '{}', reason: '', created_at: '2026-11-01'};
  service.db.prepare('INSERT INTO sync_records(user_id,table_name,record_key,version,payload) VALUES(?,?,?,?,?)')
    .run(user.userId, 'institution_rule_revisions', JSON.stringify([revision.id]), 1, JSON.stringify(revision));

  const config = join(directory, 'e2e.json');
  writeFileSync(config, JSON.stringify({base, token: user.token, publicKey, keyId}));
  console.log(config);
}
main().catch(error => { console.error(error); shutdown(); });
