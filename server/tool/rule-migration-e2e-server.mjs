// 迁移助手端到端演练用的本机服务器（任务 11，开发与测试专用，不是产品代码）。
//
// 用临时数据目录和临时生成的 Ed25519 测试签名密钥启动真实服务，经后台接口发布 rule-packs/official/ 的 4 份官方规则包，
// 注册一个有会员的账号，把 {base, token, userId, publicKey, keyId} 写入 <临时目录>/e2e.json 并打印路径。
// 停止时（Ctrl+C、在临时目录创建 stop 文件、或运行满 20 分钟）打印服务器端核对数字（迁移操作、账本、权益、报告），
// 然后删除整个临时目录。测试密钥只存在于临时目录。
//
//   node tool/rule-migration-e2e-server.mjs
//   （另一终端）$env:TTM_MIGRATION_E2E_CONFIG='<打印的路径>'; $env:TTM_MIGRATION_E2E_DB='<实库副本>';
//              flutter test test/rule_migration_e2e_test.dart
import {generateKeyPairSync} from 'node:crypto';
import {existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createService} from '../src/server.mjs';
import {createAdministrator} from '../src/admin-web.mjs';
import {createRuleSigner} from '../src/rule-signing.mjs';
import {issueCodes, redeemCode} from '../src/membership.mjs';
import {setFrameworkSettings} from '../src/rule-migration.mjs';

const root = new URL('../../rule-packs/official/', import.meta.url);
const directory = mkdtempSync(join(tmpdir(), 'ttm-migration-e2e-'));
const keyFile = join(directory, 'rule-signing-test-key.pem');
const pem = generateKeyPairSync('ed25519').privateKey.export({type: 'pkcs8', format: 'pem'});
writeFileSync(keyFile, pem, {mode: 0o600});
process.env.TTM_RULE_SIGNING_KEY_FILE = keyFile;
const {keyId, publicKey} = createRuleSigner(pem);

// 演练控制（任务 12）：测试写入 <临时目录>/control.json {"now": ISO 时间, "compatibilityEndsOn": "YYYY-MM-DD" | null}
// 即可把服务器时钟拨到兼容期结束之后、设定兼容期结束日期；每 500 毫秒读取一次，处理后改名为 control.done.json。
let clockOffset = 0;
const clock = () => Date.now() + clockOffset;
const service = createService({directory: join(directory, 'data'), clock});
let closed = false;
let userId = null;
function applyControl() {
  const file = join(directory, 'control.json');
  if (!existsSync(file)) return;
  try {
    const control = JSON.parse(readFileSync(file, 'utf8'));
    if (typeof control.now === 'string') clockOffset = Date.parse(control.now) - Date.now();
    if ('compatibilityEndsOn' in control) setFrameworkSettings(service.db, {compatibilityEndsOn: control.compatibilityEndsOn}, 'e2e', clock());
    writeFileSync(join(directory, 'control.done.json'), JSON.stringify({...control, appliedAt: new Date(clock()).toISOString()}));
  } catch (error) {
    writeFileSync(join(directory, 'control.done.json'), JSON.stringify({error: String(error?.message ?? error)}));
  }
  rmSync(file, {force: true});
}

function report() {
  if (!userId) return;
  const db = service.db;
  const rows = table => db.prepare('SELECT payload FROM sync_records WHERE user_id=? AND table_name=? AND payload IS NOT NULL').all(userId, table)
    .map(r => JSON.parse(r.payload));
  const ledger = rows('salary_ledger_entries');
  const active = ledger.filter(e => e.entry_kind !== 'reversal' && !ledger.some(x => x.reverses_entry_id === e.id));
  const sum = list => list.reduce((s, e) => s + e.amount_fen, 0);
  const state = rows('rule_migration_state');
  console.log(JSON.stringify({
    operations: db.prepare('SELECT operation_id,kind,status,device,base_state_version FROM rule_migration_operations WHERE user_id=?').all(userId),
    backups: db.prepare('SELECT migration_operation_id,content_hash,key_id FROM migration_backup_refs WHERE user_id=?').all(userId).length,
    reports: db.prepare('SELECT id,result,summary,(details IS NOT NULL) has_details FROM rule_migration_reports WHERE user_id=?').all(userId)
      .map(r => ({id: r.id, result: r.result, full: !!r.has_details, summary: JSON.parse(r.summary)})),
    ledger: {entries: ledger.length, activeEntries: active.length, activeFen: sum(active),
      bySource: Object.fromEntries(['session', 'obligation', 'period'].map(k => [k, sum(active.filter(e => e.source_type === k))]))},
    periodRecords: rows('salary_period_records').map(r => [r.scope_id, r.period_key, r.line_id, r.status, r.amount_fen]),
    obligations: rows('salary_obligations').map(o => [o.id, o.status, o.remaining, o.revision_id]),
    states: state.map(s => [s.scope_type, s.scope_id, s.status, s.effective_from, s.server_revision]),
    institutions: rows('salary_institutions').map(i => [i.id, i.calc_mode, i.official_institution_id ?? null]),
    diagnostics: db.prepare('SELECT kind,detail FROM salary_ledger_diagnostics WHERE user_id=? ORDER BY id DESC LIMIT 5').all(userId),
  }, null, 2));
}

async function shutdown() {
  if (closed) return;
  closed = true;
  try { report(); } catch (error) { console.error(error); }
  await service.close();
  rmSync(directory, {recursive: true, force: true});
  process.exit(0);
}
process.on('SIGINT', shutdown);
process.on('SIGTERM', shutdown);
const started = Date.now();
setInterval(() => {
  if (existsSync(join(directory, 'stop')) || Date.now() - started > 30 * 60000) shutdown();
  else applyControl();
}, 500);

async function main() {
  await new Promise(resolve => service.server.listen(0, '127.0.0.1', resolve));
  const base = `http://127.0.0.1:${service.server.address().port}`;
  let cookie = '', csrf = '';
  async function call(path, body) {
    const res = await fetch(base + path, {method: body ? 'POST' : 'GET',
      headers: {...(body ? {'Content-Type': 'application/json', 'X-CSRF-Token': csrf} : {}), Cookie: cookie}, body: body ? JSON.stringify(body) : undefined});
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
  for (const [name, institution] of [['official.wenxiaoxing-parttime', 'wenxiaoxing'], ['official.ruixue', 'ruixue'],
    ['official.grade-hourly', 'generic'], ['official.grade-hourly-overtime', 'generic']]) {
    const saved = await call('/admin/api/rules/packages/save', {text: text(name), officialInstitutionId: institution});
    if (!saved.data.accepted) throw new Error(saved.data.report?.aiText ?? saved.data.message);
    const {id, version} = JSON.parse(text(name));
    await call('/admin/api/rules/packages/publish', {id, version, updatePolicy: 'optional', note: '迁移演练'});
  }
  const user = (await call('/v1/register', {phone: '13912345601', realName: '迁移演练', password: 'long-user-password'})).data;
  userId = user.userId;
  redeemCode(service.db, userId, issueCodes(service.db, {days: 365})[0].code, Date.now());
  const config = join(directory, 'e2e.json');
  // 拨动时钟后登录会话按服务器时钟过期，测试用这组测试账号重新登录。
  writeFileSync(config, JSON.stringify({base, token: user.token, userId, publicKey, keyId, control: directory,
    login: {phone: '13912345601', password: 'long-user-password'}}));
  console.log(config);
}
main().catch(error => { console.error(error); shutdown(); });
