import {test} from 'node:test';
import assert from 'node:assert/strict';
import {generateKeyPairSync} from 'node:crypto';
import {existsSync, mkdtempSync, readFileSync, rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {createService} from '../src/server.mjs';
import {createAdministrator} from '../src/admin-web.mjs';
import {createRuleSigner, createRuleVerifier, verifyOfficialPackage} from '../src/rule-signing.mjs';
import {createRuleCatalog, assignmentMonth} from '../src/rule-catalog.mjs';
import {installReviews, reviewCatalog, saveSharedReview, listSharedReviews} from '../src/reviews.mjs';

const sampleFile = new URL('../../rule-packs/gate-samples/official-grade-hourly.ttmrule', import.meta.url);
const userSampleFile = new URL('../../rule-packs/gate-samples/gate-grade-hourly.ttmrule', import.meta.url);
const noSamples = !existsSync(sampleFile) && '仓库外（例如 Docker 镜像）没有 rule-packs，跳过';
const officialText = existsSync(sampleFile) ? readFileSync(sampleFile, 'utf8') : '';
const withVersion = version => officialText.replace('"version": "1.0.0"', `"version": "${version}"`);
const packageId = 'official.sample.grade-hourly';
const newKey = () => generateKeyPairSync('ed25519').privateKey.export({type: 'pkcs8', format: 'pem'});
const monthInput = {period: {key: '2026-11'}, timezone: 'Asia/Shanghai', students: {s1: {gradeKey: 'junior_high'}},
  lessons: [{id: 'n1', studentId: 's1', type: 'regular', minutes: 120, date: '2026-11-02', utc: '2026-11-02T02:00:00Z'},
    {id: 't1', studentId: 's1', type: 'trial', minutes: 40, date: '2026-11-08', utc: '2026-11-08T02:00:00Z'}]};

async function start({key = newKey(), directory = mkdtempSync(join(tmpdir(), 'ttm-rule-catalog-')), clock = {now: Date.UTC(2026, 10, 15, 4)}, rate} = {}) {
  const service = createService({directory, clock: () => clock.now, ruleSigningKey: key, ...(rate ? {ruleCatalogRate: rate} : {})});
  await new Promise(resolve => service.server.listen(0, '127.0.0.1', resolve));
  const base = `http://127.0.0.1:${service.server.address().port}`;
  let cookie = '', csrf = '';
  async function call(path, body, extra = {}) {
    const res = await fetch(base + path, {method: body ? 'POST' : 'GET', headers: {'X-TTM-Protocol': '2026-12-06', 'X-TTM-Platform': 'windows', 'X-TTM-Client-Now':String(clock.now),'X-TTM-Server-Seen':String(clock.now),...(body ? {'Content-Type': 'application/json', 'X-CSRF-Token': csrf} : {}), Cookie: cookie, ...extra}, body: body ? JSON.stringify(body) : undefined});
    return {status: res.status, data: await res.json(), headers: res.headers};
  }
  if (!service.db.prepare("SELECT 1 FROM administrators WHERE username='owner'").get()) await createAdministrator(service.db, 'owner', 'long-admin-password');
  const login = await call('/admin/api/login', {username: 'owner', password: 'long-admin-password'});
  assert.equal(login.status, 200);
  cookie = login.headers.get('set-cookie').split(';')[0]; csrf = login.data.csrf;
  const admin = (name, body, extra) => call(`/admin/api/rules/${name}`, body, extra);
  let phone = 13900000000 + Math.floor(Math.random() * 9e7);
  const register = async name => (await call('/v1/register', {phone: String(++phone), realName: name, email: `${name}-${phone}@example.com`, password: 'long-user-password'})).data;
  const audits = action => service.db.prepare('SELECT target,note FROM admin_audit WHERE action=? ORDER BY created,rowid').all(action);
  // 目录与规则包接口需要登录：默认用一个普通账号读取。
  const reader = await register('目录读者');
  const client = (path, token = reader.token) => call(path, undefined, {Authorization: `Bearer ${token}`, Cookie: ''});
  return {service, base, call, client, reader, admin, register, audits, directory, clock,
    close: async ({keep = false} = {}) => { await service.close(); if (!keep) rmSync(directory, {recursive: true, force: true}); }};
}
const revisionRow = (userId, version, id = `rev-${userId.slice(0, 8)}`) => ({id, institution_id: 'inst-default', package_id: packageId, version, package_source: 'official',
  content_hash: 'a'.repeat(64), params_snapshot: '{}', reason: '', created_at: '2026-11-01'});
const syncRecord = (db, userId, table, row) => db.prepare('INSERT INTO sync_records(user_id,table_name,record_key,version,payload) VALUES(?,?,?,?,?)').run(userId, table, JSON.stringify([row.id]), 1, JSON.stringify(row));

test('official catalog flow: institution, upload, checks, trial, publish, client verification, retire, download by version', {skip: noSamples}, async () => {
  const t = await start();
  const {admin, client, audits, service} = t;
  try {
    const create = {name: '测试官方机构', id: 'test-inst', showInReviews: false};
    assert.equal((await admin('institutions', create, {'X-CSRF-Token': 'bad'})).status, 403);
    assert.equal((await admin('institutions', create, {'Sec-Fetch-Site': 'cross-site'})).status, 403);
    assert.equal((await admin('institutions', create, {Origin: 'https://evil.example'})).status, 403);
    assert.equal((await admin('institutions', create, {Cookie: ''})).status, 401);
    assert.equal((await admin('institutions', create)).status, 200);
    assert.equal((await admin('institutions', {...create, id: 'other-inst', name: ' 测试官方机构 '})).status, 409);
    assert.deepEqual(audits('create-official-institution').map(a => a.target), ['test-inst']);

    const user = await admin('packages/save', {text: readFileSync(userSampleFile, 'utf8'), officialInstitutionId: 'test-inst'});
    assert.equal(user.data.saved, false);
    assert.match(user.data.message, /official\./);
    const broken = await admin('packages/save', {text: '{"format":', officialInstitutionId: 'test-inst'});
    assert.equal(broken.data.saved, false);
    assert.ok(broken.data.report.problems.length > 0);
    assert.equal((await admin('packages/save', {text: officialText, officialInstitutionId: 'missing'})).status, 400);

    const saved = await admin('packages/save', {text: officialText, officialInstitutionId: 'test-inst', notes: '首个版本'});
    assert.equal(saved.status, 200);
    assert.equal(saved.data.saved, true);
    assert.equal(saved.data.accepted, true, saved.data.report?.aiText);
    assert.deepEqual(saved.data.report.gates.map(g => g.gate), ['format', 'tests', 'translation', 'semantic']);
    assert.match(saved.data.report.gates[2].text, /超过 60 小时的部分每小时加 8 元/);
    assert.equal(audits('save-rule-draft').length, 1);

    const trial = await admin('trial', {id: packageId, version: '1.0.0', stage: 'month', input: monthInput});
    assert.equal(trial.data.ok, true);
    assert.equal(trial.data.result.summary.total, '190.00');
    assert.deepEqual(trial.data.result.sessions.lessons.map(l => [l.lessonId, l.total]), [['n1', '160.00'], ['t1', '30.00']]);
    assert.equal(trial.data.result.period.lines[0].lineId, 'overtime_bonus');
    assert.equal((await admin('trial', {id: packageId, version: '1.0.0', stage: 'nope', input: {}})).status, 400);

    assert.deepEqual((await client('/v1/rule-catalog')).data.packages, []);
    assert.equal((await client(`/v1/rule-packages/${packageId}/1.0.0`)).status, 404, '草稿不公开');

    const publish = {id: packageId, version: '1.0.0', updatePolicy: 'optional', note: '上线'};
    assert.equal((await admin('packages/publish', publish, {'X-CSRF-Token': 'bad'})).status, 403);
    assert.equal((await admin('packages/publish', {...publish, updatePolicy: 'sometimes'})).status, 400);
    const published = await admin('packages/publish', publish);
    assert.equal(published.status, 200, published.data.message);
    const signing = (await admin('signing')).data;
    assert.equal(published.data.signingKeyId, signing.keyId);
    assert.equal(audits('publish-rule-package').length, 1);
    assert.match(audits('publish-rule-package')[0].note, /可选更新/);

    // 发布后不可修改、不可删除、不可重复发布。
    const row = service.db.prepare('SELECT * FROM rule_packages WHERE id=?').get(packageId);
    assert.equal(row.status, 'published');
    for (const sql of ["UPDATE rule_packages SET content='{}'", "UPDATE rule_packages SET update_policy='required'", "UPDATE rule_packages SET version='1.0.1'", 'DELETE FROM rule_packages']) {
      assert.throws(() => service.db.prepare(sql).run(), /不可修改|不可删除/, sql);
    }
    assert.equal((await admin('packages/save', {text: officialText, officialInstitutionId: 'test-inst'})).status, 409);
    assert.equal((await admin('packages/delete-draft', {id: packageId, version: '1.0.0'})).status, 409);
    assert.equal((await admin('packages/publish', publish)).status, 409);
    assert.deepEqual({...service.db.prepare('SELECT content,content_hash,signature FROM rule_packages WHERE id=?').get(packageId)}, {content: row.content, content_hash: row.content_hash, signature: row.signature});

    // 客户端：从目录取摘要与签名，按版本下载内容并验签。
    const catalog = (await client('/v1/rule-catalog')).data;
    assert.equal(catalog.format, 'ttm-rule-catalog-v1');
    assert.ok(catalog.institutions.some(i => i.id === 'test-inst' && i.showInReviews === false));
    assert.equal(catalog.packages.length, 1);
    assert.equal(catalog.packages[0].officialInstitutionId, 'test-inst');
    assert.equal(catalog.packages[0].contentHash, row.content_hash);
    assert.deepEqual(catalog.revokedKeyIds, []);
    const download = (await client(`/v1/rule-packages/${packageId}/1.0.0`)).data;
    const verifier = createRuleVerifier({trustedKeys: [{publicKey: signing.publicKey, status: 'active'}], revokedKeyIds: download.revokedKeyIds});
    assert.deepEqual(verifyOfficialPackage({content: download.content, contentHash: download.contentHash, packageId, version: '1.0.0', signatures: download.signatures}, verifier), {keyId: signing.keyId, status: 'active'});
    assert.deepEqual(download.signatures, catalog.packages[0].signatures);

    // 下架：要原因、写日志；目录不再列出，但仍可按版本号下载并验签。
    assert.equal((await admin('packages/retire', {id: packageId, version: '1.0.0'})).status, 400);
    service.db.exec("CREATE TRIGGER reject_retire_audit BEFORE INSERT ON admin_audit WHEN NEW.action='retire-rule-package' BEGIN SELECT RAISE(ABORT,'test failure'); END");
    assert.equal((await admin('packages/retire', {id: packageId, version: '1.0.0', reason: '规则有误'})).status, 500);
    assert.equal(service.db.prepare('SELECT status FROM rule_packages WHERE id=?').get(packageId).status, 'published', '日志失败时下架一并回滚');
    service.db.exec('DROP TRIGGER reject_retire_audit');
    assert.equal((await admin('packages/retire', {id: packageId, version: '1.0.0', reason: '规则有误'})).status, 200);
    assert.deepEqual(audits('retire-rule-package').map(a => a.note), ['规则有误']);
    assert.equal((await admin('packages/retire', {id: packageId, version: '1.0.0', reason: '再次'})).status, 409);
    assert.deepEqual((await client('/v1/rule-catalog')).data.packages, []);
    const retired = await client(`/v1/rule-packages/${packageId}/1.0.0`);
    assert.equal(retired.status, 200);
    assert.equal(retired.data.status, 'retired');
    assert.equal(retired.data.content, download.content);
    assert.ok(verifyOfficialPackage({content: retired.data.content, contentHash: retired.data.contentHash, packageId, version: '1.0.0', signatures: retired.data.signatures}, verifier));
    assert.throws(() => service.db.prepare('DELETE FROM rule_packages').run(), /不可删除/);
    assert.equal((await client(`/v1/rule-packages/${packageId}/9.9.9`)).status, 404);
    assert.equal((await client('/v1/rule-packages/user.x/1.0.0')).status, 404);

    const detail = (await admin(`package?id=${packageId}&version=1.0.0`)).data;
    assert.deepEqual(detail.events.map(e => e.action), ['publish', 'retire']);
    assert.equal(detail.check.accepted, true);
    const list = (await admin('packages')).data.rows;
    assert.equal(list[0].status, 'retired');
    assert.equal(list[0].signatures, 1);
  } finally { await t.close(); }
});

test('publishing fails with a clear message when no production signing key is configured', {skip: noSamples}, async () => {
  const saved = process.env.TTM_RULE_SIGNING_KEY_FILE;
  delete process.env.TTM_RULE_SIGNING_KEY_FILE;
  const t = await start({key: null});
  try {
    const signing = (await t.admin('signing')).data;
    assert.equal(signing.configured, false);
    assert.equal((await t.admin('packages/save', {text: officialText, officialInstitutionId: 'wenxiaoxing'})).data.accepted, true);
    const result = await t.admin('packages/publish', {id: packageId, version: '1.0.0', updatePolicy: 'optional'});
    assert.equal(result.status, 409);
    assert.match(result.data.message, /尚未配置规则签名密钥（TTM_RULE_SIGNING_KEY_FILE）/);
    assert.equal(t.service.db.prepare('SELECT status FROM rule_packages WHERE id=?').get(packageId).status, 'draft');
    assert.equal(t.audits('publish-rule-package').length, 0);
    assert.equal((await t.admin('packages/resign-all', {})).status, 409);
    assert.deepEqual((await t.client('/v1/rule-catalog')).data.packages, []);
  } finally {
    if (saved != null) process.env.TTM_RULE_SIGNING_KEY_FILE = saved;
    await t.close();
  }
});

test('key revocation and append-only re-signing keep published content and original signature (D46)', {skip: noSamples}, async () => {
  const oldKey = newKey(), newKeyPem = newKey();
  const first = await start({key: oldKey});
  const directory = first.directory;
  let second;
  try {
    await first.admin('packages/save', {text: officialText, officialInstitutionId: 'wenxiaoxing'});
    assert.equal((await first.admin('packages/publish', {id: packageId, version: '1.0.0', updatePolicy: 'optional'})).status, 200);
    const original = first.service.db.prepare('SELECT content,content_hash,signature,signing_key_id FROM rule_packages').get();
    const oldSigner = createRuleSigner(oldKey), newSigner = createRuleSigner(newKeyPem);
    assert.equal((await first.admin('signing/revoke', {keyId: oldSigner.keyId, reason: '密钥泄露'}, {'X-CSRF-Token': 'bad'})).status, 403);
    assert.equal((await first.admin('signing/revoke', {keyId: 'not-a-key', reason: '密钥泄露'})).status, 400);
    const revoked = await first.admin('signing/revoke', {keyId: oldSigner.keyId, reason: '密钥泄露'});
    assert.equal(revoked.data.unsigned, 1);
    assert.equal((await first.admin('signing/revoke', {keyId: oldSigner.keyId, reason: '重复'})).status, 409);
    assert.deepEqual(first.audits('revoke-rule-signing-key').map(a => a.target), [oldSigner.keyId]);
    const afterRevoke = (await first.client('/v1/rule-catalog')).data;
    assert.deepEqual(afterRevoke.revokedKeyIds, [oldSigner.keyId]);
    assert.deepEqual(afterRevoke.packages[0].signatures, [], '目录只下发有效签名');
    assert.equal((await first.admin('packages/resign', {id: packageId, version: '1.0.0'})).data.message.includes('已作废'), true);
    await first.admin('packages/save', {text: withVersion('1.1.0'), officialInstitutionId: 'wenxiaoxing'});
    assert.equal((await first.admin('packages/publish', {id: packageId, version: '1.1.0', updatePolicy: 'optional'})).status, 409, '已作废的密钥不能再发布');
    assert.throws(() => first.service.db.prepare('DELETE FROM rule_signing_key_revocations').run(), /不能撤回/);
    await first.close({keep: true});

    // 部署人员换上新密钥后重启，补签所有失去有效签名的版本。
    second = await start({key: newKeyPem, directory});
    const resigned = await second.admin('packages/resign-all', {});
    assert.deepEqual(resigned.data.resigned, [{id: packageId, version: '1.0.0', keyId: newSigner.keyId}]);
    assert.deepEqual((await second.admin('packages/resign-all', {})).data.resigned, []);
    assert.equal((await second.admin('packages/resign', {id: packageId, version: '1.0.0'})).status, 409);
    assert.deepEqual(second.service.db.prepare('SELECT content,content_hash,signature,signing_key_id FROM rule_packages WHERE version=?').get('1.0.0'), original);
    assert.throws(() => second.service.db.prepare("UPDATE rule_package_signatures SET signature='x'").run(), /只能追加/);
    assert.throws(() => second.service.db.prepare('DELETE FROM rule_package_signatures').run(), /只能追加/);
    assert.throws(() => second.service.db.prepare("INSERT INTO rule_package_signatures VALUES(?,'1.1.0','ed25519:0000000000000000','x',1,'t')").run(packageId), /已发布/);
    assert.equal(second.audits('resign-rule-package').length, 1);

    const download = (await second.client(`/v1/rule-packages/${packageId}/1.0.0`)).data;
    assert.deepEqual(download.signatures.map(s => s.keyId), [newSigner.keyId]);
    const client = createRuleVerifier({trustedKeys: [{publicKey: newSigner.publicKey, status: 'active'}, {publicKey: oldSigner.publicKey, status: 'retired'}]}).withRevocations(download.revokedKeyIds);
    assert.deepEqual(verifyOfficialPackage({...download, packageId, version: '1.0.0'}, client), {keyId: newSigner.keyId, status: 'active'});
    const detail = (await second.admin(`package?id=${packageId}&version=1.0.0`)).data;
    assert.deepEqual(detail.signatures.map(s => [s.keyId, s.revoked]), [[oldSigner.keyId, true], [newSigner.keyId, false]]);
    assert.equal((await second.admin('packages/publish', {id: packageId, version: '1.1.0', updatePolicy: 'optional'})).status, 200, '新密钥可以继续发布');
  } finally {
    if (second) await second.close(); else await first.close();
  }
});

test('required updates are assigned automatically on first read, frozen per account across devices; version rules gate publishing', {skip: noSamples}, async () => {
  // 北京时间 11 月 30 日 20:00；之后前进 6 小时跨入 12 月（管理员会话 8 小时内有效）。
  const t = await start({clock: {now: Date.UTC(2026, 10, 30, 12)}});
  const {admin, call, client, register, service, clock} = t;
  try {
    const [a, b, c, d] = [await register('甲'), await register('乙'), await register('丙'), await register('丁')];
    syncRecord(service.db, a.userId, 'institution_rule_revisions', revisionRow(a.userId, '1.0.0'));
    service.db.prepare('INSERT INTO snapshots VALUES(?,?,?)').run(b.userId, 1, JSON.stringify({format: 'teacher-time-manager-datapack', version: 2, tables: {institution_rule_revisions: [revisionRow(b.userId, '1.0.0')]}, files: {}}));
    service.db.prepare('INSERT INTO snapshots VALUES(?,?,?)').run(c.userId, 1, JSON.stringify({format: 'teacher-time-manager-datapack', version: 2, tables: {institution_rule_revisions: []}, files: {}}));

    await admin('packages/save', {text: officialText, officialInstitutionId: 'wenxiaoxing'});
    assert.equal((await admin('packages/publish', {id: packageId, version: '1.0.0', updatePolicy: 'optional'})).data.assigned, undefined);

    const lower = await admin('packages/save', {text: withVersion('0.9.0'), officialInstitutionId: 'wenxiaoxing'});
    assert.equal(lower.data.saved, true);
    assert.equal(lower.data.accepted, false);
    assert.ok(lower.data.report.problems.some(p => p.code === 'E_VERSION_NOT_NEWER'), lower.data.report.aiText);
    const rejected = await admin('packages/publish', {id: packageId, version: '0.9.0', updatePolicy: 'optional'});
    assert.equal(rejected.status, 422);
    assert.match(rejected.data.message, /未通过发布检查/);
    assert.equal((await admin('packages/delete-draft', {id: packageId, version: '0.9.0'})).status, 200);

    await admin('packages/save', {text: withVersion('1.1.0'), officialInstitutionId: 'wenxiaoxing'});
    const published = await admin('packages/publish', {id: packageId, version: '1.1.0', updatePolicy: 'required'});
    assert.equal(published.status, 200, published.data.message);
    assert.equal(published.data.assigned, undefined, '发布时不批量分配');
    const assignments = () => Object.fromEntries(service.db.prepare("SELECT user_id,effective_month FROM account_rule_assignments WHERE version='1.1.0'").all().map(r => [r.user_id, r.effective_month]));
    assert.deepEqual(assignments(), {});
    assert.match(t.audits('publish-rule-package')[1].note, /必须更新（账号首次读取时自动分配生效月）/);

    // 甲的电脑和手机在 11 月同时第一次读取分配：只写一次，两台读到同一生效月。同一账号不能同时有两台电脑会话。
    const a2 = (await call('/v1/login', {identifier: a.profile.phone, password: 'long-user-password'}, {'X-TTM-Platform': 'android', Cookie: ''})).data.token;
    const rowsOf = response => response.data.rows.map(r => [r.packageId, r.version, r.effectiveMonth, r.updatePolicy]);
    const readAs = (token, platform) => call('/v1/rule-assignments', undefined, {Authorization: `Bearer ${token}`, Cookie: '', 'X-TTM-Platform': platform});
    const both = await Promise.all([readAs(a.token, 'windows'), readAs(a2, 'android')]);
    for (const response of both) assert.deepEqual(rowsOf(response), [[packageId, '1.1.0', '2026-11', 'required']]);
    assert.deepEqual(assignments(), {[a.userId]: '2026-11'});
    assert.equal((await call('/v1/rule-assignments')).status, 401);
    assert.deepEqual((await client('/v1/rule-assignments', c.token)).data.rows, [], '没有引用该规则包的账号不分配');

    // 跨入 12 月：甲的任何设备仍读到 11 月；乙（整包快照账号）12 月才第一次读取目录，生效月为 12 月。
    clock.now += 6 * 3600000;
    assert.deepEqual(rowsOf(await readAs(a2, 'android')), [[packageId, '1.1.0', '2026-11', 'required']]);
    assert.deepEqual(rowsOf(await readAs(a.token, 'windows')), [[packageId, '1.1.0', '2026-11', 'required']]);
    assert.equal((await client('/v1/rule-catalog', b.token)).status, 200);
    assert.deepEqual(assignments(), {[a.userId]: '2026-11', [b.userId]: '2026-12'});
    // 丁之后才开始引用该规则包（计薪组），按版本下载时自动分配。
    syncRecord(service.db, d.userId, 'salary_group_rule_revisions', {...revisionRow(d.userId, '1.0.0'), group_id: 'g1'});
    assert.equal((await client(`/v1/rule-packages/${packageId}/1.1.0`, d.token)).status, 200);
    assert.deepEqual(assignments(), {[a.userId]: '2026-11', [b.userId]: '2026-12', [d.userId]: '2026-12'});
    for (const token of [a.token, b.token, d.token, c.token]) await client('/v1/rule-catalog', token);
    assert.equal(service.db.prepare('SELECT count(*) n FROM account_rule_assignments').get().n, 3, '重复读取不新增');

    // 后台手动分配仍可用（覆盖自动分配的时机），只给尚未分配的已引用账号，写日志。
    const e = await register('戊');
    syncRecord(service.db, e.userId, 'institution_rule_revisions', revisionRow(e.userId, '1.0.0'));
    assert.equal((await admin('packages/assign', {id: packageId, version: '1.1.0'}, {'X-CSRF-Token': 'bad'})).status, 403);
    const manual = await admin('packages/assign', {id: packageId, version: '1.1.0'});
    assert.deepEqual([manual.data.assigned, manual.data.effectiveMonth], [1, '2026-12']);
    assert.equal(assignments()[a.userId], '2026-11');
    assert.equal(t.audits('assign-rule-package').length, 1);
    assert.throws(() => service.db.prepare("UPDATE account_rule_assignments SET effective_month='2027-01'").run(), /不可修改/);
    assert.equal((await admin('packages/assign', {id: packageId, version: '1.0.0'})).status, 409, '可选更新不分配');
    assert.equal(assignmentMonth(Date.UTC(2026, 10, 30, 17)), '2026-12', '按北京时间确定月份');
  } finally { await t.close(); }
});

test('usage counts separate active, legacy or rolled back, and ever-referenced accounts', async () => {
  const t = await start();
  const {admin, register, service} = t;
  try {
    const db = service.db;
    db.prepare("INSERT INTO rule_packages(id,version,official_institution_id,language,content,content_hash,signature,signing_key_id,status,update_policy,created) VALUES(?,?,'wenxiaoxing',1,'{}',?,'','','draft','optional',1)").run(packageId, '1.0.0', 'a'.repeat(64));
    db.prepare("INSERT INTO rule_packages(id,version,official_institution_id,language,content,content_hash,signature,signing_key_id,status,update_policy,created) VALUES(?,?,'wenxiaoxing',1,'{}',?,'','','draft','optional',2)").run(packageId, '1.1.0', 'b'.repeat(64));
    const account = async (name, {calcMode = 'rules', state = null, accountState = null, versions = ['1.0.0'], snapshot = false}) => {
      const user = await register(name);
      const rows = {
        salary_institutions: [{id: 'inst-default', name: '文小星', calc_mode: calcMode}],
        institution_rule_revisions: versions.map((version, i) => revisionRow(user.userId, version, `rev-${i}`)).map((r, i) => ({...r, created_at: `2026-11-0${i + 1}`})),
        rule_migration_state: [...(state ? [{id: 'inst', scope_type: 'institution', scope_id: 'inst-default', status: state}] : []),
          ...(accountState ? [{id: 'account', scope_type: 'account', scope_id: '', status: accountState}] : [])],
      };
      if (snapshot) db.prepare('INSERT INTO snapshots VALUES(?,?,?)').run(user.userId, 1, JSON.stringify({format: 'teacher-time-manager-datapack', version: 2, files: {}, tables: rows}));
      else for (const [table, list] of Object.entries(rows)) for (const row of list) syncRecord(db, user.userId, table, row);
    };
    await account('在用', {state: 'active'});
    await account('在用快照', {snapshot: true});
    await account('旧算法', {calcMode: 'legacy'});
    await account('暂留旧算法', {state: 'legacy_retained'});
    await account('部分回退', {state: 'partial_rollback'});
    await account('账号回退', {accountState: 'rolled_back'});
    await account('已升级', {versions: ['1.0.0', '1.1.0']});
    const rows = (await admin('packages')).data.rows;
    const usage = version => rows.find(r => r.version === version).usage;
    assert.deepEqual(usage('1.0.0'), {active: 2, inactive: 4, total: 7});
    assert.deepEqual(usage('1.1.0'), {active: 1, inactive: 0, total: 1});
    assert.deepEqual((await admin(`package?id=${packageId}&version=1.0.0`)).data.usage, {active: 2, inactive: 4, total: 7});
  } finally { await t.close(); }
});

test('catalog endpoints require login and are rate limited per account', async () => {
  const t = await start({rate: {catalog: 3, packages: 2}});
  try {
    assert.equal((await t.call('/v1/rule-catalog', undefined, {Cookie: ''})).status, 401);
    assert.equal((await t.call('/v1/rule-packages/official.a/1.0.0', undefined, {Cookie: ''})).status, 401);
    assert.equal((await t.call('/v1/rule-catalog', undefined, {Authorization: `Bearer ${'0'.repeat(64)}`})).status, 401);
    for (let i = 0; i < 3; i++) assert.equal((await t.client('/v1/rule-catalog')).status, 200);
    assert.equal((await t.client('/v1/rule-catalog')).status, 429);
    const other = await t.register('另一账号');
    assert.equal((await t.client('/v1/rule-catalog', other.token)).status, 200, '限流按账号计算');
    assert.equal((await t.client('/v1/rule-packages/official.a/1.0.0')).status, 404);
    assert.equal((await t.client('/v1/rule-packages/official.a/1.0.0')).status, 404);
    assert.equal((await t.client('/v1/rule-packages/official.a/1.0.0')).status, 429);
    t.clock.now += 15 * 60000 + 1;
    assert.equal((await t.client('/v1/rule-catalog')).status, 200);
  } finally { await t.close(); }
});

test('official institution admin: rename keeps review data, review directory toggles, disabled institutions reject new drafts', async () => {
  const t = await start();
  const {admin, call, client, register, service} = t;
  try {
    const user = await register('评价');
    const reviews = () => call('/v1/review-institutions', undefined, {Authorization: `Bearer ${user.token}`});
    const before = (await reviews()).data.rows;
    assert.deepEqual(before.map(r => r.name), ['文小星', '睿学']);
    const rename = {id: 'wenxiaoxing', name: '文小星教育', note: '机构更名'};
    assert.equal((await admin('institutions/update', rename, {'X-CSRF-Token': 'bad'})).status, 403);
    assert.equal((await admin('institutions/update', {...rename, note: ''})).status, 400);
    assert.equal((await admin('institutions/update', {...rename, name: '睿学教育'})).status, 409, '不能占用其他机构的别名');
    assert.equal((await admin('institutions/update', rename)).status, 200);
    const renamed = (await reviews()).data.rows;
    assert.deepEqual(renamed.map(r => [r.id, r.name]), [[before[0].id, '文小星教育'], [before[1].id, '睿学']]);
    await call('/v1/review-staff', {institutionName: '文小星', name: '老师', role: 'consultant'}, {Authorization: `Bearer ${user.token}`});
    assert.equal(service.db.prepare('SELECT institution_id FROM review_staff').get().institution_id, before[0].id, '旧名称仍映射到同一机构');
    assert.equal((await admin('institutions/update', {id: 'ruixue', showInReviews: false, note: '暂停评价'})).status, 200);
    assert.deepEqual((await reviews()).data.rows.map(r => r.name), ['文小星教育']);
    assert.equal((await call(`/v1/reviews?institutionId=${before[1].id}&role=consultant`, undefined, {Authorization: `Bearer ${user.token}`})).status, 403);
    assert.equal((await admin('institutions', {name: '新机构', id: 'new-inst', showInReviews: true})).status, 200);
    assert.deepEqual((await reviews()).data.rows.map(r => [r.name, r.count]), [['文小星教育', 0], ['新机构', 0]]);
    assert.equal((await admin('institutions/update', {id: 'new-inst', status: 'retired', note: '停止合作'})).status, 200);
    assert.equal((await admin('packages/save', {text: '{}', officialInstitutionId: 'new-inst'})).status, 400);
    assert.equal((await client('/v1/rule-catalog')).data.institutions.find(i => i.id === 'new-inst').status, 'retired');
    assert.deepEqual(t.audits('update-official-institution').map(a => a.target), ['wenxiaoxing', 'ruixue', 'new-inst']);
    assert.ok(t.audits('update-official-institution')[0].note.includes('改名「文小星」→「文小星教育」'));
  } finally { await t.close(); }
});

test('review directory output is unchanged after official institutions replace the hard-coded names', () => {
  const db = new DatabaseSync(':memory:');
  try {
    db.exec(`PRAGMA foreign_keys=ON; CREATE TABLE users(id TEXT PRIMARY KEY); INSERT INTO users VALUES('u1'),('u2'),('u3');
      CREATE TABLE review_institutions(id TEXT PRIMARY KEY,name TEXT NOT NULL,name_key TEXT UNIQUE NOT NULL);
      INSERT INTO review_institutions VALUES('i1','文小星','文小星'),('i2','睿学教育','睿学教育'),('i3','私课','私课');`);
    installReviews(db);
    const staff = db.prepare("INSERT INTO review_staff VALUES(?,?,?,?,'consultant','approved','',1,1)");
    const review = db.prepare("INSERT INTO shared_staff_reviews VALUES(?,?,?,?,?,'consultant',?,'评价',1,?)");
    const moderation = db.prepare('INSERT INTO review_moderation VALUES(?,?,?,1)');
    staff.run('s1', 'i1', '张老师', '张老师'); staff.run('s2', 'i2', '李老师', '李老师'); staff.run('s3', 'i3', '王老师', '王老师');
    [['r1', 'i1', 'u1', '张老师', 9, 'approved'], ['r2', 'i1', 'u2', '张老师', 6, 'approved'], ['r3', 'i1', 'u3', '张老师', 2, 'pending'],
      ['r4', 'i2', 'u1', '李老师', 8, 'approved'], ['r5', 'i3', 'u1', '王老师', 10, 'approved']].forEach(([id, inst, user, name, rating, status], i) => {
      review.run(id, inst, user, name, name, rating, i + 2); moderation.run(id, status, '');
    });
    // 改动前 reviews.mjs 的目录查询原文，用于对比。
    const legacy = db.prepare(`SELECT i.id,CASE WHEN i.name_key='睿学教育' THEN '睿学' ELSE i.name END name,count(r.id) count,round(avg(r.rating),1) average FROM review_institutions i LEFT JOIN shared_staff_reviews r ON r.institution_id=i.id AND EXISTS(SELECT 1 FROM review_staff s WHERE s.institution_id=r.institution_id AND s.name_key=r.staff_key AND s.role=r.role AND s.status='approved') AND EXISTS(SELECT 1 FROM review_moderation m WHERE m.review_id=r.id AND m.status='approved') WHERE i.name_key IN ('文小星','睿学','睿学教育') GROUP BY i.id ORDER BY i.name`).all();
    assert.deepEqual(reviewCatalog(db), legacy);
    assert.deepEqual(legacy.map(r => [r.id, r.name, r.count, r.average]), [['i1', '文小星', 2, 7.5], ['i2', '睿学', 1, 8]]);
    installReviews(db);
    assert.deepEqual(reviewCatalog(db), legacy, '重复安装不变');
    assert.equal(db.prepare('SELECT count(*) n FROM review_institutions').get().n, 3, '已有睿学教育时不再新建睿学');
    for (const name of ['睿学', '睿学教育']) saveSharedReview(db, 'u2', {institutionName: name, name: '李老师', role: 'consultant', rating: 7, scoreScale: 10, comment: name}, 100);
    assert.equal(db.prepare("SELECT count(*) n FROM shared_staff_reviews WHERE institution_id='i2' AND user_id='u2'").get().n, 1, '两个名称写入同一评价机构');
    assert.throws(() => saveSharedReview(db, 'u2', {institutionName: '私课', name: '王老师', role: 'consultant', rating: 7, scoreScale: 10, comment: 'x'}, 100), /仅内置机构/);
    assert.throws(() => listSharedReviews(db, 'u1', {institutionId: 'i3', role: 'consultant'}), /仅内置机构/);
    assert.equal(listSharedReviews(db, 'u1', {institutionId: 'i1', role: 'consultant'}).summary.count, 2);

    const catalog = createRuleCatalog({db});
    const ctx = {actor: 't', audit: () => {}, alive: () => {}};
    assert.throws(() => catalog.updateInstitution({id: 'ruixue', name: '文小星', note: 'x'}, ctx), /同名/);
  } finally { db.close(); }
});

test('calculation groups and ledger trace are read-only views over the account synced records', async () => {
  const t = await start();
  const {admin, register, service} = t;
  try {
    const synced = await register('同步');
    const packed = await register('快照');
    const db = service.db;
    db.prepare("INSERT INTO sync_accounts VALUES(?,'g',0)").run(synced.userId);
    syncRecord(db, synced.userId, 'salary_institutions', {id: 'inst-a', name: '文小星 · 一对一', calculation_group_id: 'grp', calc_mode: 'rules', official_institution_id: 'wenxiaoxing'});
    syncRecord(db, synced.userId, 'salary_calculation_groups', {id: 'grp', name: '文小星合并', official_institution_id: 'wenxiaoxing', archived: 0, created_at: '2026-11-01', updated_at: '2026-11-01'});
    syncRecord(db, synced.userId, 'salary_group_membership_events', {id: 'm1', group_id: 'grp', institution_id: 'inst-a', action: 'join', effective_from: '2026-11-01', reason: ''});
    syncRecord(db, synced.userId, 'institution_rule_revisions', revisionRow(synced.userId, '1.0.0', 'rev-1'));
    const entry = (id, extra) => ({id, source_type: 'session', source_id: 'lesson-1', calculation_scope: 'institution', scope_id: 'inst-a', period_key: '2026-11', line_id: 'regular',
      entry_kind: 'normal', amount_fen: 16000, revision_id: 'rev-1', status: 'confirmed', reverses_entry_id: null, reason: '', calculation_hash: `calc-${id}`, output_hash: `out-${id}`,
      confirmed_at: '2026-11-02', settled_at: null, created_at: `2026-11-0${id.slice(-1)}`, ...extra});
    syncRecord(db, synced.userId, 'salary_ledger_entries', entry('e1'));
    syncRecord(db, synced.userId, 'salary_ledger_entries', entry('e2', {entry_kind: 'reversal', amount_fen: -16000, reverses_entry_id: 'e1', reason: '纠错'}));
    syncRecord(db, synced.userId, 'salary_ledger_entries', entry('e3', {amount_fen: 15000}));
    syncRecord(db, synced.userId, 'salary_ledger_entries', entry('e4', {source_id: 'lesson-2', amount_fen: 8000}));
    syncRecord(db, synced.userId, 'salary_period_records', {id: 'p1', calculation_scope: 'institution', scope_id: 'inst-a', period_type: 'calendar_month', period_key: '2026-11', period_start: '2026-11-01', period_end: '2026-12-01',
      period_timezone: 'Asia/Shanghai', line_id: 'overtime_bonus', line_label: '超课时奖励', settlement: 'lock_on_settle', amount_fen: 0, revision_id: 'rev-1', status: 'locked', snapshot: '{}', calculation_hash: 'calc-p1', locked_at: '2026-12-01', settled_at: null, created_at: '2026-12-01', updated_at: '2026-12-01'});
    const phone = db.prepare('SELECT phone FROM account_profiles WHERE user_id=?').get(synced.userId).phone;

    const groups = (await admin(`account-groups?account=${phone}`)).data;
    assert.equal(groups.source, 'record-sync');
    assert.deepEqual(groups.groups.map(g => [g.id, g.members.map(m => m.action), g.currentInstitutions.map(i => i.id)]), [['grp', ['join'], ['inst-a']]]);
    const ledger = (await admin(`account-ledger?account=${synced.userId}&q=lesson-1`)).data;
    assert.equal(ledger.chains.length, 1);
    assert.deepEqual(ledger.chains[0].entries.map(e => [e.id, e.entry_kind, e.reversed_by]), [['e1', 'normal', 'e2'], ['e2', 'reversal', null], ['e3', 'normal', null]]);
    assert.equal(ledger.chains[0].netFen, 15000);
    assert.equal(ledger.revisions['rev-1'].packageId, packageId);
    assert.equal((await admin(`account-ledger?account=${synced.userId}&q=out-e4`)).data.chains[0].sourceId, 'lesson-2');
    assert.equal((await admin(`account-ledger?account=${synced.userId}`)).data.total.chains, 2);
    assert.equal((await admin(`account-ledger?account=${synced.userId}&q=calc-p1`)).data.periodRecords[0].status, 'locked');
    for (const path of ['account-ledger', 'account-groups', 'ledger/update']) assert.equal((await admin(path, {id: 'e1', amount_fen: 1})).status, 404, '没有修改金额的接口');

    db.prepare('INSERT INTO snapshots VALUES(?,?,?)').run(packed.userId, 1, JSON.stringify({format: 'teacher-time-manager-datapack', version: 2, files: {}, tables: {salary_ledger_entries: [entry('e9', {source_id: 'lesson-9'})]}}));
    const fromSnapshot = (await admin(`account-ledger?account=${packed.userId}`)).data;
    assert.deepEqual([fromSnapshot.source, fromSnapshot.chains[0].sourceId], ['snapshot', 'lesson-9']);
    assert.equal((await admin('account-ledger?account=missing')).status, 404);
  } finally { await t.close(); }
});

test('admin rule pages are CSP compliant static assets', async () => {
  const t = await start();
  try {
    const html = await fetch(`${t.base}/admin/`);
    assert.match(html.headers.get('content-security-policy'), /script-src 'self'/);
    const page = await html.text();
    assert.match(page, /<script src="\/admin\/rules\.js" defer><\/script>/);
    assert.ok(!/<script(?![^>]*\bsrc=)[^>]*>/.test(page), '没有内联脚本');
    const script = await fetch(`${t.base}/admin/rules.js`);
    assert.equal(script.status, 200);
    const source = await script.text();
    for (const pattern of [/\son[a-z]+="/, /\sstyle="/, /eval\(/, /new Function/]) assert.ok(!pattern.test(source), `admin-rules.js 不得包含 ${pattern}`);
  } finally { await t.close(); }
});
