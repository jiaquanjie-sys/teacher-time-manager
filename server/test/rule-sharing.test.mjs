import {test} from 'node:test';
import assert from 'node:assert/strict';
import {existsSync, mkdtempSync, readFileSync, rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createService} from '../src/server.mjs';
import {createAdministrator} from '../src/admin-web.mjs';
import {requestEngine} from '../src/salary-engine.mjs';
import {generateShareCode, normalizeShareCode, formatShareCode, shareExpiry} from '../src/rule-sharing.mjs';

const userFile = new URL('../../rule-packs/gate-samples/gate-grade-hourly.ttmrule', import.meta.url);
const officialFile = new URL('../../rule-packs/gate-samples/official-grade-hourly.ttmrule', import.meta.url);
const noSamples = !existsSync(userFile) && '仓库外（例如 Docker 镜像）没有 rule-packs，跳过';
const userText = existsSync(userFile) ? readFileSync(userFile, 'utf8') : '';
const officialText = existsSync(officialFile) ? readFileSync(officialFile, 'utf8') : '';
const DAY = 86400000;
// 只改说明文字并升修订号：金额算法不变，符合版本规则。
const nextVersion = (version, note = '更新说明') => userText.replace('"version": "1.0.0"', `"version": "${version}"`)
  .replace('"description": "通过全部四道把关的样例', `"description": "${note}。通过全部四道把关的样例`);

async function start({limits} = {}) {
  const directory = mkdtempSync(join(tmpdir(), 'ttm-rule-share-'));
  const clock = {now: Date.UTC(2026, 10, 15, 4)};
  const service = createService({directory, clock: () => clock.now, ...(limits ? {ruleShareLimits: limits} : {})});
  await new Promise(resolve => service.server.listen(0, '127.0.0.1', resolve));
  const base = `http://127.0.0.1:${service.server.address().port}`;
  let cookie = '', csrf = '';
  async function call(path, body, extra = {}, method) {
    const res = await fetch(base + path, {method: method ?? (body ? 'POST' : 'GET'), headers: {'X-TTM-Protocol': '2026-12-06', 'X-TTM-Platform': 'windows', 'X-TTM-Client-Now':String(clock.now),'X-TTM-Server-Seen':String(clock.now),...(body ? {'Content-Type': 'application/json', 'X-CSRF-Token': csrf} : {}), Cookie: cookie, ...extra}, body: body ? JSON.stringify(body) : undefined});
    const text = await res.text();
    return {status: res.status, data: JSON.parse(text), text};
  }
  await createAdministrator(service.db, 'owner', 'long-admin-password');
  const login = await fetch(base + '/admin/api/login', {method: 'POST', headers: {'Content-Type': 'application/json'}, body: JSON.stringify({username: 'owner', password: 'long-admin-password'})});
  cookie = login.headers.get('set-cookie').split(';')[0]; csrf = (await login.json()).csrf;
  let phone = 13800000000 + Math.floor(Math.random() * 9e7);
  const register = async name => {
    const p = String(++phone);
    const user = (await call('/v1/register', {phone: p, realName: name, email: `${name}-${p}@example.com`, password: 'long-user-password'}, {Cookie: ''})).data;
    return {...user, phone: p, name};
  };
  const as = user => (path, body, method) => call(path, body, {Authorization: `Bearer ${user.token}`, Cookie: ''}, method);
  const admin = (name, body, extra) => call(`/admin/api/rules/${name}`, body, extra);
  // 会话 24 小时过期：跨天测试时顺延测试账号的会话。
  const advance = ms => { clock.now += ms; service.db.prepare('UPDATE sessions SET expires=?').run(clock.now + DAY); };
  return {service, base, call, register, as, admin, clock, advance,
    close: async () => { await service.close(); rmSync(directory, {recursive: true, force: true}); }};
}

test('share codes: 100-bit Crockford Base32, tolerant input, expiry options', () => {
  const codes = new Set(Array.from({length: 2000}, generateShareCode));
  assert.equal(codes.size, 2000);
  for (const code of codes) assert.match(code, /^[0-9A-HJKMNP-TV-Z]{20}$/);
  const code = [...codes][0];
  assert.match(formatShareCode(code), /^[0-9A-Z]{5}-[0-9A-Z]{5}-[0-9A-Z]{5}-[0-9A-Z]{5}$/);
  assert.equal(normalizeShareCode(formatShareCode(code).toLowerCase()), code);
  assert.equal(normalizeShareCode(` ${code.slice(0, 10)} ${code.slice(10)} `), code);
  assert.equal(normalizeShareCode('OOOOO-IIIII-LLLLL-00000'), '00000111111111100000');
  assert.equal(normalizeShareCode('UUUUU-UUUUU-UUUUU-UUUUU'), null);
  assert.equal(normalizeShareCode('short'), null);
  const now = Date.UTC(2026, 10, 15, 4);
  assert.equal(shareExpiry({kind: 'days', days: 7}, now), now + 7 * DAY);
  assert.equal(shareExpiry({kind: 'never'}, now), null);
  // 指定日期：北京时间当天结束。
  assert.equal(shareExpiry({kind: 'date', date: '2026-12-31'}, now), Date.UTC(2026, 11, 31, 16));
  for (const bad of [{kind: 'days', days: 10}, {kind: 'date', date: '2026-11-14'}, {kind: 'date', date: '2026-02-30'}, {kind: 'date', date: '2040-01-01'}, {}, null])
    assert.throws(() => shareExpiry(bad, now), e => e.status === 400);
});

test('publish, read without sharer identity, privacy of stored content, import count, impersonation rejected', {skip: noSamples}, async () => {
  const t = await start();
  try {
    const sharer = await t.register('分享者甲');
    const reader = await t.register('导入者乙');
    const a = t.as(sharer), b = t.as(reader);
    // 必须登录。
    assert.equal((await t.call('/v1/rule-shares', {content: userText, expiry: {kind: 'never'}}, {Cookie: ''})).status, 401);
    assert.equal((await t.call('/v1/rule-shares/ABCDE-FGHJK-MNPQR-STVWX', undefined, {Cookie: ''})).status, 401);
    assert.equal((await t.call('/v1/rule-shares', undefined, {Authorization: 'Bearer ' + 'f'.repeat(64), Cookie: ''})).status, 401);

    // 不接受参数、课时、学生资料等任何附带字段。
    const leaking = await a('/v1/rule-shares', {content: userText, expiry: {kind: 'never'}, params: {grades: {senior_1: {hourly: 200}}}, lessons: []});
    assert.equal(leaking.status, 400);
    assert.equal(leaking.data.code, 'E_SHARE_FIELDS');
    assert.equal(t.service.db.prepare('SELECT count(*) n FROM shared_rule_packages').get().n, 0);

    const created = await a('/v1/rule-shares', {content: userText, expiry: {kind: 'days', days: 30}});
    assert.equal(created.status, 201, created.text);
    const share = created.data;
    assert.match(share.code, /^[0-9A-Z]{5}(-[0-9A-Z]{5}){3}$/);
    assert.deepEqual([share.packageId, share.version, share.status, share.importCount, share.expiresAt, share.versions], ['sample.gate.grade-hourly', '1.0.0', 'active', 0, t.clock.now + 30 * DAY, 1]);

    // 服务器保存的是引擎规范化后的规则包本身，与提交时的缩进无关，不含任何个人资料。
    const canonical = requestEngine({op: 'canonical', package: userText}).result;
    const stored = t.service.db.prepare('SELECT * FROM shared_rule_packages').get();
    assert.equal(stored.content, canonical.canonical);
    assert.equal(stored.content_hash, canonical.contentHash);
    const keys = Object.keys(JSON.parse(stored.content));
    for (const k of keys) assert.ok(Object.keys(JSON.parse(userText)).includes(k), `只含规则包字段：${k}`);
    for (const forbidden of ['params', 'lessons', 'students', 'sessions', 'paramsSnapshot', '200']) assert.ok(!keys.includes(forbidden));
    assert.ok(!stored.content.includes('"hourly":200'));

    const read = await b(`/v1/rule-shares/${share.code}`);
    assert.equal(read.status, 200, read.text);
    assert.deepEqual(Object.keys(read.data).sort(), ['canRecord', 'code', 'content', 'contentHash', 'description', 'expiresAt', 'format', 'name', 'own', 'packageId', 'updated', 'version'].sort());
    assert.equal(read.data.format, 'ttm-rule-share-v1');
    assert.equal(read.data.name, '把关样例：年级时薪 + 转化奖励 + 月度超课时');
    assert.match(read.data.description, /^通过全部四道把关的样例/);
    assert.equal(read.data.content, canonical.canonical);
    assert.equal(read.data.own, false);
    assert.equal(read.data.canRecord, true, '新账号首次登录有 30 天会员');
    for (const secret of [sharer.userId, sharer.phone, sharer.name]) assert.ok(!read.text.includes(secret), `不返回分享者身份：${secret}`);
    // 输入时忽略大小写、空白和连字符。
    assert.equal((await b(`/v1/rule-shares/${encodeURIComponent(share.code.replace(/-/g, ' ').toLowerCase())}`)).status, 200);

    // D12：会员到期的账号仍可读取（导入、试算），但 canRecord 为假。
    t.service.db.prepare('UPDATE memberships SET expires=? WHERE user_id=?').run(t.clock.now - 1, reader.userId);
    const expired = await b(`/v1/rule-shares/${share.code}`);
    assert.equal(expired.status, 200);
    assert.equal(expired.data.canRecord, false);

    // 导入次数按账号计一次，分享者自己不计。
    assert.equal((await b(`/v1/rule-shares/${share.code}/import`, {version: '1.0.0'})).status, 200);
    assert.equal((await b(`/v1/rule-shares/${share.code}/import`, {version: '1.0.0'})).status, 200);
    assert.equal((await a(`/v1/rule-shares/${share.code}/import`, {version: '1.0.0'})).status, 200);
    const mine = await a('/v1/rule-shares');
    assert.equal(mine.data.rows.length, 1);
    assert.equal(mine.data.rows[0].importCount, 1);
    assert.equal((await b('/v1/rule-shares')).data.rows.length, 0, '别人的分享不出现在我的列表中');

    // 冒充官方：官方身份的规则包、或把 source 改为 official，一律拒绝。
    const official = await a('/v1/rule-shares', {content: officialText, expiry: {kind: 'never'}});
    assert.equal(official.status, 422);
    assert.equal(official.data.code, 'E_IMPERSONATION');
    const disguised = await a('/v1/rule-shares', {content: userText.replace('"source": "user"', '"source": "official"'), expiry: {kind: 'never'}});
    assert.equal(disguised.data.code, 'E_IMPERSONATION');
    const prefixed = await a('/v1/rule-shares', {content: userText.replace('"id": "sample.gate.grade-hourly"', '"id": "official.fake"'), expiry: {kind: 'never'}});
    assert.equal(prefixed.data.code, 'E_IMPERSONATION');
    // 格式与把关：没有测试样例、测试不符的不能分享；超过 256 KB 拒绝。
    const untested = JSON.parse(userText); delete untested.tests;
    const gate = await a('/v1/rule-shares', {content: JSON.stringify(untested), expiry: {kind: 'never'}});
    assert.equal(gate.status, 422);
    assert.equal(gate.data.code, 'E_GATE');
    assert.equal((await a('/v1/rule-shares', {content: '{"format":', expiry: {kind: 'never'}})).status, 422);
    assert.equal((await a('/v1/rule-shares', {content: ' '.repeat(257 * 1024), expiry: {kind: 'never'}})).status, 413);
    assert.equal((await a('/v1/rule-shares', {content: userText, expiry: {kind: 'days', days: 365}})).status, 400);
    assert.equal(t.service.db.prepare('SELECT count(*) n FROM shared_rule_packages').get().n, 1);
  } finally { await t.close(); }
});

test('expiry, extension, new version notice, revocation and clear messages', {skip: noSamples}, async () => {
  const t = await start();
  try {
    const sharer = await t.register('分享者');
    const reader = await t.register('导入者');
    const other = await t.register('旁人');
    const a = t.as(sharer), b = t.as(reader), c = t.as(other);
    const share = (await a('/v1/rule-shares', {content: userText, expiry: {kind: 'days', days: 7}})).data;
    const path = `/v1/rule-shares/${share.code}`;

    t.advance(8 * DAY);
    const expired = await b(path);
    assert.equal(expired.status, 410);
    assert.equal(expired.data.code, 'E_SHARE_EXPIRED');
    assert.match(expired.data.message, /2026-11-22 到期/);
    assert.equal((await b(`${path}/import`, {version: '1.0.0'})).data.code, 'E_SHARE_EXPIRED');
    assert.equal((await a('/v1/rule-shares')).data.rows[0].status, 'expired');

    // 只有分享者能修改；延长后恢复可用。
    assert.equal((await c(`${path}/expiry`, {expiry: {kind: 'never'}})).status, 404);
    assert.equal((await a(`${path}/expiry`, {expiry: {kind: 'date', date: '2026-11-20'}})).status, 400, '指定日期必须晚于今天');
    const extended = await a(`${path}/expiry`, {expiry: {kind: 'date', date: '2026-12-31'}});
    assert.equal(extended.status, 200);
    assert.equal(extended.data.expiresAt, Date.UTC(2026, 11, 31, 16));
    assert.equal((await b(path)).status, 200);
    assert.equal((await a(`${path}/expiry`, {expiry: {kind: 'never'}})).data.expiresAt, null);
    assert.equal((await b(`${path}/import`, {version: '1.0.0'})).status, 200);

    // 新版本：同一分享码指向新版本；导入过的用户查询状态时看到新版本号。
    const status = async () => (await b('/v1/rule-shares/status', {codes: [share.code, 'ZZZZZ-ZZZZZ-ZZZZZ-ZZZZZ']})).data.rows;
    assert.deepEqual((await status())[0], {code: share.code, status: 'active', packageId: 'sample.gate.grade-hourly', version: '1.0.0', expiresAt: null});
    assert.equal((await status())[1].status, 'missing');
    assert.equal((await c(`${path}/versions`, {content: nextVersion('1.0.1')})).status, 404);
    const sameVersion = await a(`${path}/versions`, {content: nextVersion('1.0.0')});
    assert.equal(sameVersion.status, 422, '内容变了但版本号没变');
    const otherId = await a(`${path}/versions`, {content: nextVersion('1.0.1').replace('"id": "sample.gate.grade-hourly"', '"id": "sample.gate.other"')});
    assert.equal(otherId.status, 422, '新版本必须是同一规则包 ID');
    const updated = await a(`${path}/versions`, {content: nextVersion('1.0.1')});
    assert.equal(updated.status, 200, updated.text);
    assert.deepEqual([updated.data.version, updated.data.versions, updated.data.code], ['1.0.1', 2, share.code]);
    assert.equal((await status())[0].version, '1.0.1');
    const fresh = await b(path);
    assert.equal(fresh.data.version, '1.0.1');
    assert.match(fresh.data.description, /^更新说明/);
    assert.equal((await b(`${path}/import`, {version: '1.0.0'})).data.code, 'E_SHARE_CHANGED');
    assert.equal((await b(`${path}/import`, {version: '1.0.1'})).status, 200);
    assert.equal((await a('/v1/rule-shares')).data.rows[0].importCount, 1, '同一账号导入新版本不重复计数');
    assert.deepEqual(t.service.db.prepare('SELECT version FROM shared_rule_package_versions WHERE code=? ORDER BY created,version').all(share.code.replace(/-/g, '')).map(r => r.version), ['1.0.0', '1.0.1']);
    assert.throws(() => t.service.db.prepare('UPDATE shared_rule_package_versions SET content=? WHERE version=?').run('{}', '1.0.0'), /不可修改/);

    // 撤销后不能再导入；状态不再给出版本；已撤销的分享不能延期或发布新版本。
    assert.equal((await a(`${path}/revoke`, {})).data.status, 'revoked');
    const revoked = await b(path);
    assert.equal(revoked.status, 410);
    assert.equal(revoked.data.code, 'E_SHARE_REVOKED');
    assert.deepEqual((await status())[0], {code: share.code, status: 'revoked'});
    assert.equal((await a(`${path}/expiry`, {expiry: {kind: 'never'}})).status, 409);
    assert.equal((await a(`${path}/versions`, {content: nextVersion('1.0.2')})).status, 409);
    assert.equal((await a(`${path}/revoke`, {})).status, 409);
    // 不存在或格式不对的分享码。
    const missing = await b('/v1/rule-shares/ZZZZZ-ZZZZZ-ZZZZZ-ZZZZZ');
    assert.deepEqual([missing.status, missing.data.code], [404, 'E_SHARE_NOT_FOUND']);
    assert.match((await b('/v1/rule-shares/not-a-code')).data.message, /格式不正确/);
    assert.deepEqual(t.service.db.prepare('SELECT action FROM shared_rule_package_events ORDER BY id').all().map(e => e.action), ['create', 'expiry', 'expiry', 'new_version', 'revoke']);
  } finally { await t.close(); }
});

test('per-account share count, frequency and read limits', {skip: noSamples}, async () => {
  const t = await start({limits: {activeShares: 2, createsPerDay: 3, versionsPerDay: 1, reads: 6, misses: 2}});
  try {
    const sharer = await t.register('限额分享者');
    const a = t.as(sharer);
    const create = () => a('/v1/rule-shares', {content: userText, expiry: {kind: 'never'}});
    const first = (await create()).data, second = (await create()).data;
    const third = await create();
    assert.deepEqual([third.status, third.data.code], [429, 'E_SHARE_LIMIT'], '同时有效的分享码数量');
    await a(`/v1/rule-shares/${first.code}/revoke`, {});
    assert.equal((await create()).status, 201);
    await a(`/v1/rule-shares/${second.code}/revoke`, {});
    const daily = await create();
    assert.deepEqual([daily.status, daily.data.code], [429, 'E_SHARE_RATE'], '24 小时内新建次数');
    t.advance(DAY + 1);
    const latest = await create();
    assert.equal(latest.status, 201);
    assert.equal((await a(`/v1/rule-shares/${latest.data.code}/versions`, {content: nextVersion('1.0.1')})).status, 200);
    const versions = await a(`/v1/rule-shares/${latest.data.code}/versions`, {content: nextVersion('1.0.2')});
    assert.deepEqual([versions.status, versions.data.code], [429, 'E_SHARE_RATE'], '24 小时内新版本次数');

    // 读取：不存在的分享码单独限流（防枚举）；总读取次数按账号限流，另一账号不受影响。
    const guesser = t.as(await t.register('猜码者'));
    assert.equal((await guesser('/v1/rule-shares/ZZZZZ-ZZZZZ-ZZZZZ-ZZZZ1')).status, 404);
    assert.equal((await guesser('/v1/rule-shares/ZZZZZ-ZZZZZ-ZZZZZ-ZZZZ2')).status, 404);
    assert.equal((await guesser('/v1/rule-shares/ZZZZZ-ZZZZZ-ZZZZZ-ZZZZ3')).status, 429);
    const heavy = t.as(await t.register('频繁读取者'));
    for (let i = 0; i < 6; i++) assert.equal((await heavy(`/v1/rule-shares/${latest.data.code}`)).status, 200);
    assert.equal((await heavy(`/v1/rule-shares/${latest.data.code}`)).status, 429);
    const calm = t.as(await t.register('偶尔读取者'));
    assert.equal((await calm(`/v1/rule-shares/${latest.data.code}`)).status, 200);
    t.advance(16 * 60000);
    assert.equal((await heavy(`/v1/rule-shares/${latest.data.code}`)).status, 200, '窗口过后恢复');
    assert.equal((await heavy('/v1/rule-shares/status', {codes: Array(101).fill(latest.data.code)})).status, 400);
  } finally { await t.close(); }
});

test('admin share management: list, detail, take-down with CSRF, reason and audit in one transaction', {skip: noSamples}, async () => {
  const t = await start();
  try {
    const sharer = await t.register('被举报者');
    const reader = await t.register('读者');
    const a = t.as(sharer), b = t.as(reader);
    const share = (await a('/v1/rule-shares', {content: userText, expiry: {kind: 'days', days: 90}})).data;
    await b(`/v1/rule-shares/${share.code}/import`, {version: '1.0.0'});
    await a('/v1/rule-shares', {content: nextVersion('2.0.0'), expiry: {kind: 'never'}});

    assert.equal((await t.admin('shares', undefined, {Cookie: ''})).status, 401);
    const list = await t.admin('shares');
    assert.equal(list.data.total, 2);
    const row = list.data.rows.find(r => r.code === share.code);
    assert.deepEqual([row.ownerName, row.ownerPhone, row.importCount, row.status], ['被举报者', sharer.phone, 1, 'active']);
    assert.equal((await t.admin(`shares?q=${encodeURIComponent(share.code.toLowerCase())}`)).data.total, 1);
    assert.equal((await t.admin(`shares?q=${sharer.phone}`)).data.total, 2);
    const detail = await t.admin(`shares/detail?code=${share.code}`);
    assert.equal(detail.data.content, (await b(`/v1/rule-shares/${share.code}`)).data.content);
    assert.deepEqual(detail.data.history.map(h => h.version), ['1.0.0']);
    assert.equal(detail.data.importers, 1);

    const takeDown = {code: share.code, reason: '内容不当'};
    assert.equal((await t.admin('shares/take-down', takeDown, {'X-CSRF-Token': 'bad'})).status, 403);
    assert.equal((await t.admin('shares/take-down', takeDown, {'Sec-Fetch-Site': 'cross-site'})).status, 403);
    assert.equal((await t.admin('shares/take-down', takeDown, {Origin: 'https://evil.example'})).status, 403);
    assert.equal((await t.admin('shares/take-down', takeDown, {Cookie: ''})).status, 401);
    assert.equal((await t.admin('shares/take-down', {code: share.code, reason: ' '})).status, 400);
    // 操作日志写入失败时整体回滚，分享保持有效。
    t.service.db.exec("CREATE TRIGGER fail_audit BEFORE INSERT ON admin_audit WHEN NEW.action='take-down-rule-share' BEGIN SELECT RAISE(ABORT,'audit down'); END");
    assert.equal((await t.admin('shares/take-down', takeDown)).status, 500);
    assert.equal((await b(`/v1/rule-shares/${share.code}`)).status, 200);
    t.service.db.exec('DROP TRIGGER fail_audit');

    const done = await t.admin('shares/take-down', takeDown);
    assert.equal(done.status, 200);
    assert.equal(done.data.status, 'taken_down');
    assert.deepEqual(t.service.db.prepare("SELECT actor,target,note FROM admin_audit WHERE action='take-down-rule-share'").all().map(r => ({...r})), [{actor: 'owner', target: share.code, note: '内容不当'}]);
    assert.equal((await t.admin('shares/take-down', takeDown)).status, 409);
    const blocked = await b(`/v1/rule-shares/${share.code}`);
    assert.deepEqual([blocked.status, blocked.data.code], [410, 'E_SHARE_TAKEN_DOWN']);
    const mine = (await a('/v1/rule-shares')).data.rows.find(r => r.code === share.code);
    assert.deepEqual([mine.status, mine.takedownReason], ['taken_down', '内容不当']);
    assert.equal((await a(`/v1/rule-shares/${share.code}/expiry`, {expiry: {kind: 'never'}})).status, 409);
    assert.equal((await a(`/v1/rule-shares/${share.code}/versions`, {content: nextVersion('1.0.1')})).status, 409);
    assert.throws(() => t.service.db.prepare("UPDATE shared_rule_packages SET status='active',taken_down_at=NULL WHERE code=?").run(share.code.replace(/-/g, '')), /已下架/);
    assert.equal((await t.admin('shares?status=taken_down')).data.total, 1);
    const events = (await t.admin(`shares/detail?code=${share.code}`)).data.events;
    assert.deepEqual(events.map(e => [e.action, e.actor, e.reason]), [['create', 'owner', ''], ['take_down', 'owner', '内容不当']]);

    // 后台页面：独立脚本，无内联脚本或样式。
    const page = await (await fetch(`${t.base}/admin/`)).text();
    assert.match(page, /<script src="\/admin\/rule-shares\.js" defer><\/script>/);
    assert.match(page, /data-view="rule-shares"/);
    const script = await fetch(`${t.base}/admin/rule-shares.js`);
    assert.equal(script.status, 200);
    const source = await script.text();
    for (const pattern of [/\son[a-z]+="/, /\sstyle="/, /eval\(/, /new Function/]) assert.ok(!pattern.test(source), `admin-rule-shares.js 不得包含 ${pattern}`);
  } finally { await t.close(); }
});
