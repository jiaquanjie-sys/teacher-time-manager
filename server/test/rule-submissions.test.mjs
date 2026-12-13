import {test} from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import {createHash, generateKeyPairSync, randomUUID} from 'node:crypto';
import {existsSync, mkdtempSync, readFileSync, rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {createService} from '../src/server.mjs';
import {createEngineWorker, requestEngine} from '../src/salary-engine.mjs';
import {createRuleVerifier, verifyOfficialPackage} from '../src/rule-signing.mjs';
import {deleteAccount} from '../src/delete-account.mjs';
import {installRuleSubmissions, createRuleSubmissions, createRuleSubmissionRoutes, createRuleSubmissionAdminRoutes, rewriteOfficialIdentity} from '../src/rule-submissions.mjs';

const userFile = new URL('../../rule-packs/gate-samples/gate-grade-hourly.ttmrule', import.meta.url);
const officialFile = new URL('../../rule-packs/gate-samples/official-grade-hourly.ttmrule', import.meta.url);
const noSamples = !existsSync(userFile) && '仓库外（例如 Docker 镜像）没有 rule-packs，跳过';
const userText = existsSync(userFile) ? readFileSync(userFile, 'utf8') : '';
const officialText = existsSync(officialFile) ? readFileSync(officialFile, 'utf8') : '';
const DAY = 86400000;
const withVersion = version => userText.replace('"version": "1.0.0"', `"version": "${version}"`);
const withoutSemanticParams = () => { const value = JSON.parse(userText); delete value.semanticParams; return JSON.stringify(value); };
const monthInput = {period: {key: '2026-11'}, timezone: 'Asia/Shanghai', students: {s1: {gradeKey: 'junior_high'}},
  lessons: [{id: 'n1', studentId: 's1', type: 'regular', minutes: 120, date: '2026-11-02', utc: '2026-11-02T02:00:00Z'},
    {id: 't1', studentId: 's1', type: 'trial', minutes: 40, date: '2026-11-08', utc: '2026-11-08T02:00:00Z'}]};
const sha256 = text => createHash('sha256').update(text).digest('hex');

// 服务器实例（数据库、官方目录、登录）+ 本模块。server.mjs 尚未接线，客户端接口用一个本地包装服务器转发：
// /v1/rule-submissions* 按 server.mjs 的会话规则校验登录后交给本模块的路由，其余请求交给原服务。
async function start({key = generateKeyPairSync('ed25519').privateKey.export({type: 'pkcs8', format: 'pem'}), limits} = {}) {
  const directory = mkdtempSync(join(tmpdir(), 'ttm-rule-submission-'));
  const clock = {now: Date.UTC(2026, 10, 15, 4)};
  const service = createService({directory, clock: () => clock.now, ...(key ? {ruleSigningKey: key} : {})});
  const db = service.db;
  installRuleSubmissions(db);
  const engine = createEngineWorker({timeoutMs: 60000, maxQueue: 8});
  const windows = new Map();
  const rate = (k, max) => {
    const item = windows.get(k);
    if (!item || item.until <= clock.now) { windows.set(k, {count: 1, until: clock.now + 15 * 60000}); return; }
    if (++item.count > max) throw Object.assign(new Error('请求过于频繁，请稍后重试'), {status: 429});
  };
  const submissions = createRuleSubmissions({db, clock: () => clock.now, engine, catalog: service.ruleCatalog, rate, limits});
  const routes = createRuleSubmissionRoutes(submissions);
  const wrapper = http.createServer(async (req, res) => {
    const path = new URL(req.url, 'http://localhost').pathname;
    if (!path.startsWith('/v1/rule-submissions')) return service.server.emit('request', req, res);
    const send = (status, value) => { res.writeHead(status, {'Content-Type': 'application/json; charset=utf-8'}); res.end(JSON.stringify(value)); };
    try {
      const auth = req.headers.authorization ?? '';
      const session = /^Bearer [a-f0-9]{64}$/.test(auth) && db.prepare('SELECT user_id FROM sessions WHERE token_hash=? AND expires>?').get(sha256(auth.slice(7)), clock.now);
      if (!session) throw Object.assign(new Error('请重新登录'), {status: 401});
      const body = async maximum => {
        let text = '';
        for await (const chunk of req) { text += chunk; if (text.length > maximum) throw Object.assign(new Error('请求内容过大'), {status: 413}); }
        return JSON.parse(text);
      };
      const result = await routes({path, method: req.method, userId: session.user_id, body});
      if (result === undefined) throw Object.assign(new Error('接口不存在'), {status: 404});
      send(result.status, result.body);
    } catch (error) {
      send(error.status ?? 500, {message: error.status ? error.message : '服务暂时不可用', ...(error.code ? {code: error.code} : {})});
    }
  });
  await new Promise(resolve => wrapper.listen(0, '127.0.0.1', resolve));
  const base = `http://127.0.0.1:${wrapper.address().port}`;
  async function call(path, body, token) {
    const res = await fetch(base + path, {method: body ? 'POST' : 'GET', headers: {'X-TTM-Protocol': '2026-12-06', 'X-TTM-Platform': 'windows', 'X-TTM-Client-Now':String(clock.now),'X-TTM-Server-Seen':String(clock.now),...(body ? {'Content-Type': 'application/json'} : {}), ...(token ? {Authorization: `Bearer ${token}`} : {})}, body: body ? JSON.stringify(body) : undefined});
    const text = await res.text();
    return {status: res.status, data: JSON.parse(text), text};
  }
  let phone = 13700000000 + Math.floor(Math.random() * 9e7);
  const register = async name => {
    const p = String(++phone);
    const user = (await call('/v1/register', {phone: p, realName: name, email: `${name}-${p}@example.com`, password: 'long-user-password'})).data;
    return {...user, phone: p, name, call: (path, body) => call(path, body, user.token)};
  };
  const audits = action => db.prepare('SELECT actor,target,note FROM admin_audit WHERE action=? ORDER BY created,rowid').all(action);
  const ctx = {actor: 'owner', alive: () => {}, audit: (action, target, note) => db.prepare('INSERT INTO admin_audit VALUES(?,?,?,?,?,?)').run(randomUUID(), 'owner', action, target, note ?? '', clock.now)};
  return {service, db, clock, submissions, register, call, audits, ctx, catalog: service.ruleCatalog,
    close: async () => { await new Promise(resolve => wrapper.close(resolve)); await engine.close(); await service.close(); rmSync(directory, {recursive: true, force: true}); }};
}

test('official identity rewrite keeps every other member byte for byte', () => {
  const text = '{"a":0.123456789012345678,"b":[1,{"id":"nested","s":"x\\"}"}],"id":"user.0123","name":"自制","version":"1.0.0","z":{"source":"user"},"source":"user"}';
  const out = rewriteOfficialIdentity(text, {id: 'official.inst.rule', version: '2.0.0', name: '官方名称'});
  assert.equal(out, '{"a":0.123456789012345678,"b":[1,{"id":"nested","s":"x\\"}"}],"id":"official.inst.rule","name":"官方名称","version":"2.0.0","z":{"source":"user"},"source":"official"}');
  // 没有 source 时补上；不改版本与名称时保持原值。
  assert.equal(rewriteOfficialIdentity(' {"id":"u","version":"1.0.0"} ', {id: 'official.x'}), '{"id":"official.x","version":"1.0.0","source":"official"}');
  for (const bad of ['[]', '{"id":"u"', '{"id":"u"} x', '{"id" "u"}', '', '{"a":}'])
    assert.throws(() => rewriteOfficialIdentity(bad, {id: 'official.x'}), e => e.status === 422 && e.code === 'E_REWRITE', bad);
});

test('route tables only claim their own paths', async () => {
  const fake = {mine: id => ({rows: [id]}), withdraw: (userId, id, input) => ({userId, id, input}), adminList: input => ({input}), adminDetail: id => ({id})};
  const client = createRuleSubmissionRoutes(fake);
  assert.deepEqual(await client({path: '/v1/rule-submissions/s1/withdraw', method: 'POST', userId: 'u1', body: async () => ({})}), {status: 200, body: {userId: 'u1', id: 's1', input: {}}});
  await assert.rejects(client({path: '/v1/rule-submissions/s1/withdraw', method: 'GET', userId: 'u1'}), e => e.status === 404);
  assert.equal(await client({path: '/v1/rule-shares', method: 'GET'}), undefined);
  assert.equal(await client({path: '/v1/rule-submissions-x', method: 'GET'}), undefined);
  assert.deepEqual(await client({path: '/v1/rule-submissions', method: 'GET', userId: 'u1'}), {status: 200, body: {rows: ['u1']}});
  assert.equal(await client({path: '/v1/rule-submissions/abc/delete', method: 'POST'}), undefined);
  await assert.rejects(client({path: '/v1/rule-submissions/abc/seen', method: 'GET'}), e => e.status === 404);
  const admin = createRuleSubmissionAdminRoutes(fake);
  const url = new URL('http://localhost/admin/api/rules/submissions?status=open&q=x&page=2');
  assert.equal(await admin({path: '/admin/api/rules/packages', method: 'GET', url}), undefined);
  assert.equal(await admin({path: '/admin/api/rules/submissionsx', method: 'GET', url}), undefined);
  assert.deepEqual(await admin({path: '/admin/api/rules/submissions', method: 'GET', url}), {input: {q: 'x', status: 'open', page: '2'}});
  await assert.rejects(admin({path: '/admin/api/rules/submissions/delete', method: 'POST', url, body: async () => ({})}), e => e.status === 404);
  await assert.rejects(admin({path: '/admin/api/rules/submissions/detail', method: 'POST', url, body: async () => ({})}), e => e.status === 404);
  await assert.rejects(createRuleSubmissionAdminRoutes(null)({path: '/admin/api/rules/submissions', method: 'GET', url}), e => e.status === 404);
});

test('submit, review, prepare an official draft under a new id, accept by publishing, notify the submitter', {skip: noSamples}, async () => {
  const t = await start();
  const {db, submissions, ctx, audits, catalog} = t;
  try {
    const author = await t.register('投稿者甲');
    const other = await t.register('投稿者乙');

    // 只接受规则包本身、说明与对应机构。
    const leaking = await author.call('/v1/rule-submissions', {content: userText, description: '说明', officialInstitutionId: 'wenxiaoxing', params: {grades: {}}});
    assert.equal(leaking.status, 400);
    assert.equal(leaking.data.code, 'E_SUBMISSION_FIELDS');
    assert.equal((await t.call('/v1/rule-submissions')).status, 401);
    const base = {content: userText, description: '我们机构按年级时薪计薪，\n超课时另加奖励。'};
    assert.equal((await author.call('/v1/rule-submissions', {...base})).status, 400, '必须选择机构或建议新机构');
    assert.equal((await author.call('/v1/rule-submissions', {...base, officialInstitutionId: 'wenxiaoxing', proposedInstitution: '新机构'})).status, 400);
    assert.equal((await author.call('/v1/rule-submissions', {...base, officialInstitutionId: 'missing'})).status, 400);
    assert.match((await author.call('/v1/rule-submissions', {...base, proposedInstitution: ' 睿学教育 '})).data.message, /已有官方机构「睿学」/);
    assert.equal((await author.call('/v1/rule-submissions', {...base, description: ' ', officialInstitutionId: 'wenxiaoxing'})).status, 400);

    // 投稿模式把关：冒充官方、缺少 semanticParams（D47）都不能投稿。
    const impersonation = await author.call('/v1/rule-submissions', {...base, content: officialText, officialInstitutionId: 'wenxiaoxing'});
    assert.equal(impersonation.status, 422);
    assert.equal(impersonation.data.code, 'E_IMPERSONATION');
    const noParams = await author.call('/v1/rule-submissions', {...base, content: withoutSemanticParams(), officialInstitutionId: 'wenxiaoxing'});
    assert.equal(noParams.status, 422);
    assert.equal(noParams.data.code, 'E_GATE');
    assert.match(noParams.data.message, /semanticParams/);
    assert.equal(db.prepare('SELECT count(*) n FROM rule_submissions').get().n, 0);

    const created = await author.call('/v1/rule-submissions', {...base, officialInstitutionId: 'wenxiaoxing'});
    assert.equal(created.status, 201, created.text);
    const sub = created.data;
    assert.deepEqual([sub.packageId, sub.version, sub.status, sub.institution, sub.proposedInstitution, sub.unseen], ['sample.gate.grade-hourly', '1.0.0', 'submitted', {id: 'wenxiaoxing', name: '文小星'}, null, false]);
    const canonical = requestEngine({op: 'canonical', package: userText}).result;
    const stored = db.prepare('SELECT * FROM rule_submissions WHERE id=?').get(sub.id);
    assert.equal(stored.content, canonical.canonical, '保存引擎规范化后的规则包本身');
    assert.equal(stored.content_hash, canonical.contentHash);
    assert.equal(stored.description, '我们机构按年级时薪计薪，\n超课时另加奖励。');
    assert.equal(JSON.parse(stored.report).accepted, true);
    assert.ok(JSON.parse(stored.report).gates.some(g => g.gate === 'semantic' && g.status === 'passed'), '投稿模式运行平台语义测试集');
    assert.equal((await author.call('/v1/rule-submissions', {...base, officialInstitutionId: 'ruixue'})).data.code, 'E_SUBMISSION_DUPLICATE');

    const mine = (await author.call('/v1/rule-submissions')).data;
    assert.equal(mine.format, 'ttm-rule-submissions-v1');
    assert.deepEqual(mine.rows.map(r => [r.id, r.status]), [[sub.id, 'submitted']]);
    assert.ok(mine.institutions.some(i => i.id === 'wenxiaoxing') && mine.institutions.some(i => i.id === 'ruixue'));
    assert.deepEqual((await other.call('/v1/rule-submissions')).data.rows, [], '只看到自己的投稿');
    assert.ok(!JSON.stringify(mine.rows).includes('"content"'), '列表不回传规则包全文');

    // 后台队列与详情：投稿者、对应机构、投稿模式检查结果与中文回译。
    const queue = submissions.adminList({status: 'open'});
    assert.equal(queue.total, 1);
    assert.deepEqual([queue.rows[0].submitterName, queue.rows[0].submitterPhone], ['投稿者甲', author.phone]);
    assert.equal(submissions.adminList({q: author.phone}).total, 1);
    assert.equal(submissions.adminList({status: 'accepted'}).total, 0);
    const detail = submissions.adminDetail(sub.id);
    assert.equal(detail.report.accepted, true);
    assert.match(detail.report.gates.find(g => g.gate === 'translation').text, /超过 60 小时的部分每小时加 8 元/);
    assert.equal(detail.content, canonical.canonical);
    assert.throws(() => submissions.adminDetail('nope'), e => e.status === 404);

    await assert.rejects(submissions.prepare({id: sub.id, packageId: 'official.submitted.grade-hourly', officialInstitutionId: 'wenxiaoxing'}, ctx), e => e.code === 'E_SUBMISSION_STATE', '未开始审核不能生成草稿');
    const reviewed = await submissions.startReview({id: sub.id}, ctx);
    assert.equal(reviewed.status, 'in_review');
    assert.equal(reviewed.reviewer, 'owner');
    assert.equal(reviewed.report.accepted, true);
    assert.deepEqual(audits('review-rule-submission').map(a => a.target), [sub.id]);
    await assert.rejects(submissions.startReview({id: sub.id}, ctx), e => e.status === 409);
    assert.equal((await author.call('/v1/rule-submissions')).data.rows[0].status, 'in_review');

    // 试算器（复用官方试算器，不写库）。
    const trial = await submissions.trial({id: sub.id, stage: 'month', input: monthInput});
    assert.equal(trial.ok, true);
    assert.equal(trial.result.summary.total, '190.00');
    assert.throws(() => submissions.trial({id: sub.id, stage: 'nope', input: {}}), e => e.status === 400);
    assert.equal((await submissions.recheck({id: sub.id}, ctx)).report.accepted, true);
    assert.equal(audits('recheck-rule-submission').length, 1);

    // 已有官方规则包占用的 id 不能用于采纳：必须是新的官方 id。
    await catalog.saveDraft({text: officialText, officialInstitutionId: 'wenxiaoxing'}, ctx);
    await catalog.publish({id: 'official.sample.grade-hourly', version: '1.0.0', updatePolicy: 'optional'}, ctx);
    await assert.rejects(submissions.prepare({id: sub.id, packageId: 'official.sample.grade-hourly', officialInstitutionId: 'wenxiaoxing'}, ctx), e => e.code === 'E_SUBMISSION_ID_TAKEN');
    await assert.rejects(submissions.prepare({id: sub.id, packageId: 'user.sample', officialInstitutionId: 'wenxiaoxing'}, ctx), e => e.status === 400);
    await assert.rejects(submissions.prepare({id: sub.id, packageId: 'official.submitted.grade-hourly', version: '1.0', officialInstitutionId: 'wenxiaoxing'}, ctx), e => e.status === 400);
    await assert.rejects(submissions.accept({id: sub.id, updatePolicy: 'optional'}, ctx), e => e.code === 'E_SUBMISSION_NO_DRAFT');

    const prepared = await submissions.prepare({id: sub.id, packageId: 'official.submitted.grade-hourly', officialInstitutionId: 'wenxiaoxing', name: '投稿：年级时薪'}, ctx);
    assert.equal(prepared.saved, true);
    assert.equal(prepared.accepted, true, prepared.report?.aiText);
    assert.deepEqual(prepared.report.gates.map(g => g.gate), ['format', 'tests', 'translation', 'semantic']);
    assert.deepEqual(prepared.submission.officialDraft, {id: 'official.submitted.grade-hourly', version: '1.0.0'});
    const draft = db.prepare("SELECT * FROM rule_packages WHERE id='official.submitted.grade-hourly'").get();
    assert.equal(draft.status, 'draft');
    assert.equal(draft.official_institution_id, 'wenxiaoxing');
    assert.deepEqual([JSON.parse(draft.content).id, JSON.parse(draft.content).source, JSON.parse(draft.content).name], ['official.submitted.grade-hourly', 'official', '投稿：年级时薪']);
    assert.match(draft.notes, new RegExp(`来自投稿 ${sub.id}`));
    assert.deepEqual(audits('save-rule-draft').map(a => a.target), ['official.sample.grade-hourly@1.0.0', 'official.submitted.grade-hourly@1.0.0']);
    assert.deepEqual(audits('prepare-rule-submission').map(a => a.target), [sub.id]);

    // 改版本号重新生成：替换原草稿，不留下多余版本。
    await submissions.prepare({id: sub.id, packageId: 'official.submitted.grade-hourly', version: '1.0.1', officialInstitutionId: 'wenxiaoxing'}, ctx);
    assert.deepEqual(db.prepare("SELECT version FROM rule_packages WHERE id='official.submitted.grade-hourly'").all().map(r => r.version), ['1.0.1']);
    assert.equal(db.prepare('SELECT official_version FROM rule_submissions WHERE id=?').get(sub.id).official_version, '1.0.1');

    // 另一份投稿不能挂到同一个官方 id。
    const second = (await other.call('/v1/rule-submissions', {content: withVersion('1.2.0'), description: '另一份', proposedInstitution: '某新机构'})).data;
    assert.equal(second.proposedInstitution, '某新机构');
    await submissions.startReview({id: second.id}, ctx);
    await assert.rejects(submissions.prepare({id: second.id, packageId: 'official.submitted.grade-hourly', officialInstitutionId: 'ruixue'}, ctx), e => e.code === 'E_SUBMISSION_ID_TAKEN');

    // 发布与采纳在同一事务：操作日志写入失败时整体回滚。
    db.exec("CREATE TRIGGER reject_accept_audit BEFORE INSERT ON admin_audit WHEN NEW.action='accept-rule-submission' BEGIN SELECT RAISE(ABORT,'test failure'); END");
    await assert.rejects(submissions.accept({id: sub.id, updatePolicy: 'optional'}, ctx), /test failure/);
    db.exec('DROP TRIGGER reject_accept_audit');
    assert.equal(db.prepare("SELECT status FROM rule_packages WHERE id='official.submitted.grade-hourly'").get().status, 'draft');
    assert.equal(db.prepare('SELECT status FROM rule_submissions WHERE id=?').get(sub.id).status, 'in_review');
    assert.equal(audits('publish-rule-package').length, 1, '只有前面那个官方包的发布日志');

    await assert.rejects(submissions.accept({id: sub.id, updatePolicy: 'sometimes'}, ctx), e => e.status === 400);
    const accepted = await submissions.accept({id: sub.id, updatePolicy: 'optional', note: '采纳投稿'}, ctx);
    assert.equal(accepted.submission.status, 'accepted');
    assert.deepEqual(accepted.submission.officialPackage, {id: 'official.submitted.grade-hourly', version: '1.0.1'});
    assert.deepEqual(audits('publish-rule-package').map(a => a.target), ['official.sample.grade-hourly@1.0.0', 'official.submitted.grade-hourly@1.0.1']);
    assert.deepEqual(audits('accept-rule-submission').map(a => [a.target, a.actor]), [[sub.id, 'owner']]);

    // 客户端目录中出现新的官方规则包，签名可验证；投稿内容（原用户包）不变。
    const published = catalog.packageVersion('official.submitted.grade-hourly', '1.0.1');
    assert.equal(published.status, 'published');
    const signing = catalog.signingStatus();
    const verifier = createRuleVerifier({trustedKeys: [{publicKey: signing.publicKey, status: 'active'}]});
    assert.equal(verifyOfficialPackage({content: published.content, contentHash: published.contentHash, packageId: 'official.submitted.grade-hourly', version: '1.0.1', signatures: published.signatures}, verifier).keyId, signing.keyId);
    assert.ok(catalog.catalog().packages.some(p => p.id === 'official.submitted.grade-hourly' && p.officialInstitutionId === 'wenxiaoxing'));
    const official = requestEngine({op: 'canonical', package: published.content}).result;
    assert.equal(official.source, 'official');
    assert.equal(official.computationDigest, JSON.parse(stored.report).package.computationDigest, '金额算法与投稿一致');
    const after = db.prepare('SELECT * FROM rule_submissions WHERE id=?').get(sub.id);
    assert.deepEqual([after.content, after.content_hash, after.package_id], [stored.content, stored.content_hash, 'sample.gate.grade-hourly']);

    // 已结案不能再改；内容任何时候都不能改。
    await assert.rejects(submissions.accept({id: sub.id, updatePolicy: 'optional'}, ctx), e => e.status === 409);
    assert.throws(() => submissions.reject({id: sub.id, reason: '晚了'}, ctx), e => e.status === 409);
    assert.throws(() => db.prepare("UPDATE rule_submissions SET status='rejected',reject_reason='x' WHERE id=?").run(sub.id), /已结案/);
    assert.throws(() => db.prepare("UPDATE rule_submissions SET content='{}' WHERE id=?").run(second.id), /不可修改/);
    assert.throws(() => db.prepare('UPDATE rule_submission_events SET note=?').run('x'), /只能追加/);

    // 通知投稿者：客户端看到结果与未读标记，标记已读后消失；别人不能代为标记。
    let row = (await author.call('/v1/rule-submissions')).data.rows[0];
    assert.deepEqual([row.status, row.unseen, row.officialPackage], ['accepted', true, {id: 'official.submitted.grade-hourly', version: '1.0.1'}]);
    assert.equal((await other.call(`/v1/rule-submissions/${sub.id}/seen`, {})).status, 404);
    assert.equal((await author.call(`/v1/rule-submissions/${sub.id}/seen`, {extra: 1})).status, 400);
    assert.equal((await author.call(`/v1/rule-submissions/${sub.id}/seen`, {})).data.unseen, false);
    row = (await author.call('/v1/rule-submissions')).data.rows[0];
    assert.equal(row.unseen, false);

    // 驳回：原因必填、投稿者可见；挂在投稿上的官方草稿一并删除。
    await submissions.prepare({id: second.id, packageId: 'official.second.grade-hourly', officialInstitutionId: 'ruixue'}, ctx);
    assert.equal(db.prepare("SELECT count(*) n FROM rule_packages WHERE id='official.second.grade-hourly'").get().n, 1);
    assert.throws(() => submissions.reject({id: second.id, reason: ' '}, ctx), e => e.status === 400);
    const rejected = submissions.reject({id: second.id, reason: '与已有官方规则重复'}, ctx);
    assert.equal(rejected.status, 'rejected');
    assert.equal(db.prepare("SELECT count(*) n FROM rule_packages WHERE id='official.second.grade-hourly'").get().n, 0);
    assert.match(audits('reject-rule-submission')[0].note, /与已有官方规则重复；已删除官方草稿 official\.second\.grade-hourly@1\.2\.0/);
    const otherRow = (await other.call('/v1/rule-submissions')).data.rows[0];
    assert.deepEqual([otherRow.status, otherRow.rejectReason, otherRow.unseen], ['rejected', '与已有官方规则重复', true]);

    // 全过程事件。
    assert.deepEqual(submissions.adminDetail(sub.id).events.map(e => [e.action, e.actor]),
      [['submit', 'submitter'], ['review', 'owner'], ['recheck', 'owner'], ['prepare', 'owner'], ['prepare', 'owner'], ['accept', 'owner']]);
    assert.deepEqual(submissions.adminDetail(second.id).events.map(e => e.action), ['submit', 'review', 'prepare', 'reject']);

    // 注销账号时投稿随账号删除，已发布的官方规则包不受影响。
    db.exec('BEGIN IMMEDIATE');
    deleteAccount(db, {id: author.userId, confirmation: author.phone});
    db.exec('COMMIT');
    assert.equal(db.prepare('SELECT count(*) n FROM rule_submissions WHERE user_id=?').get(author.userId).n, 0);
    assert.equal(db.prepare('SELECT count(*) n FROM rule_submission_events WHERE submission_id=?').get(sub.id).n, 0);
    assert.equal(catalog.packageVersion('official.submitted.grade-hourly', '1.0.1').contentHash, published.contentHash);
  } finally {
    await t.close();
  }
});

test('accept without a signing key fails clearly and leaves the submission in review', {skip: noSamples}, async () => {
  const saved = process.env.TTM_RULE_SIGNING_KEY_FILE;
  delete process.env.TTM_RULE_SIGNING_KEY_FILE;
  const t = await start({key: null});
  try {
    const author = await t.register('无密钥投稿者');
    const sub = (await author.call('/v1/rule-submissions', {content: userText, description: '说明', officialInstitutionId: 'ruixue'})).data;
    await t.submissions.startReview({id: sub.id}, t.ctx);
    const prepared = await t.submissions.prepare({id: sub.id, packageId: 'official.nokey.rule', officialInstitutionId: 'ruixue'}, t.ctx);
    assert.equal(prepared.accepted, true, '没有密钥也能生成草稿与检查');
    await assert.rejects(t.submissions.accept({id: sub.id, updatePolicy: 'optional'}, t.ctx),
      e => e.status === 409 && e.code === 'E_SIGNING_KEY_MISSING' && /TTM_RULE_SIGNING_KEY_FILE/.test(e.message));
    assert.equal(t.db.prepare('SELECT status FROM rule_submissions WHERE id=?').get(sub.id).status, 'in_review');
    assert.equal(t.db.prepare("SELECT status FROM rule_packages WHERE id='official.nokey.rule'").get().status, 'draft');
    assert.deepEqual(t.audits('accept-rule-submission'), []);
    assert.deepEqual(t.audits('publish-rule-package'), []);
  } finally {
    await t.close();
    if (saved != null) process.env.TTM_RULE_SIGNING_KEY_FILE = saved;
  }
});

test('per-account limits: pending, 24 hours, total and submit attempts', {skip: noSamples}, async () => {
  const t = await start({limits: {pending: 1, perDay: 2, total: 3, attempts: 4}});
  try {
    const author = await t.register('限额投稿者');
    const submit = version => author.call('/v1/rule-submissions', {content: withVersion(version), description: '说明', officialInstitutionId: 'wenxiaoxing'});
    const first = await submit('1.0.0');
    assert.equal(first.status, 201);
    const pending = await submit('1.1.0');
    assert.deepEqual([pending.status, pending.data.code], [429, 'E_SUBMISSION_LIMIT']);
    t.submissions.reject({id: first.data.id, reason: '请补充说明'}, t.ctx);
    const second = await submit('1.1.0');
    assert.equal(second.status, 201);
    t.submissions.reject({id: second.data.id, reason: '请补充说明'}, t.ctx);
    const daily = await submit('1.2.0');
    assert.deepEqual([daily.status, daily.data.code], [429, 'E_SUBMISSION_RATE']);
    t.clock.now += DAY + 1;
    t.db.prepare('UPDATE sessions SET expires=?').run(t.clock.now + DAY);
    const third = await submit('1.2.0');
    assert.equal(third.status, 201);
    t.submissions.reject({id: third.data.id, reason: '请补充说明'}, t.ctx);
    const total = await submit('1.3.0');
    assert.deepEqual([total.status, total.data.code], [429, 'E_SUBMISSION_LIMIT']);
    // 每 15 分钟的提交次数（含被拒绝的提交）单独限流，另一账号不受影响。
    assert.equal((await submit('1.3.0')).data.code, 'E_SUBMISSION_LIMIT');
    assert.equal((await submit('1.3.0')).data.code, 'E_SUBMISSION_LIMIT');
    const throttled = await submit('1.3.0');
    assert.equal(throttled.status, 429);
    assert.match(throttled.data.message, /过于频繁/);
    const another = await t.register('另一投稿者');
    assert.equal((await another.call('/v1/rule-submissions', {content: userText, description: '说明', officialInstitutionId: 'wenxiaoxing'})).status, 201);
  } finally {
    await t.close();
  }
});

test('withdraw: only open submissions, frees the pending slot, removes the linked draft, logged; admin can no longer act', {skip: noSamples}, async () => {
  const t = await start({limits: {pending: 2, perDay: 3}});
  const {db, submissions, ctx} = t;
  try {
    const author = await t.register('撤回投稿者');
    const stranger = await t.register('旁人');
    const submit = (version, extra = {}) => author.call('/v1/rule-submissions', {content: withVersion(version), description: '说明', officialInstitutionId: 'wenxiaoxing', ...extra});
    const a = (await submit('1.0.0')).data;
    const b = (await submit('1.1.0')).data;
    assert.equal((await submit('1.2.0')).data.code, 'E_SUBMISSION_LIMIT');

    await submissions.startReview({id: a.id}, ctx);
    await submissions.prepare({id: a.id, packageId: 'official.withdrawn.rule', officialInstitutionId: 'wenxiaoxing'}, ctx);
    assert.equal(db.prepare("SELECT count(*) n FROM rule_packages WHERE id='official.withdrawn.rule'").get().n, 1);

    assert.equal((await stranger.call(`/v1/rule-submissions/${a.id}/withdraw`, {})).status, 404, '只能撤回自己的投稿');
    assert.equal((await author.call(`/v1/rule-submissions/${a.id}/withdraw`, {reason: 'x'})).data.code, 'E_SUBMISSION_FIELDS');
    const withdrawn = await author.call(`/v1/rule-submissions/${a.id}/withdraw`, {});
    assert.equal(withdrawn.status, 200, withdrawn.text);
    assert.deepEqual([withdrawn.data.status, withdrawn.data.unseen], ['withdrawn', false]);
    assert.equal(db.prepare("SELECT count(*) n FROM rule_packages WHERE id='official.withdrawn.rule'").get().n, 0, '挂着的官方草稿一并删除，不能再被单独发布');
    const events = submissions.adminDetail(a.id).events;
    assert.deepEqual(events.map(e => [e.action, e.actor]), [['submit', 'submitter'], ['review', 'owner'], ['prepare', 'owner'], ['withdraw', 'submitter']]);
    assert.match(events.at(-1).note, /已删除官方草稿 official\.withdrawn\.rule@1\.0\.0/);

    // 结案：不能再撤回、审核、生成草稿、采纳或驳回；触发器禁止改状态。
    assert.equal((await author.call(`/v1/rule-submissions/${a.id}/withdraw`, {})).status, 409);
    await assert.rejects(submissions.startReview({id: a.id}, ctx), e => e.status === 409);
    await assert.rejects(submissions.prepare({id: a.id, packageId: 'official.withdrawn.rule', officialInstitutionId: 'wenxiaoxing'}, ctx), e => e.status === 409);
    await assert.rejects(submissions.accept({id: a.id, updatePolicy: 'optional'}, ctx), e => e.status === 409);
    assert.throws(() => submissions.reject({id: a.id, reason: '晚了'}, ctx), e => e.status === 409);
    assert.throws(() => db.prepare("UPDATE rule_submissions SET status='in_review' WHERE id=?").run(a.id), /已结案/);

    // 腾出待处理名额；撤回的内容可以重新投稿。
    const again = await submit('1.0.0');
    assert.equal(again.status, 201, again.text);
    assert.equal((await submit('1.2.0')).data.code, 'E_SUBMISSION_LIMIT');
    assert.equal(submissions.adminList({status: 'withdrawn'}).total, 1);
    assert.equal(submissions.adminList({status: 'open'}).total, 2);

    // 管理员生成草稿后、采纳前投稿者撤回：采纳被拒绝，没有任何发布。
    await submissions.startReview({id: b.id}, ctx);
    await submissions.prepare({id: b.id, packageId: 'official.raced.rule', officialInstitutionId: 'wenxiaoxing'}, ctx);
    assert.equal((await author.call(`/v1/rule-submissions/${b.id}/withdraw`, {})).status, 200);
    await assert.rejects(submissions.accept({id: b.id, updatePolicy: 'optional'}, ctx), e => e.code === 'E_SUBMISSION_STATE');
    assert.deepEqual(t.audits('publish-rule-package'), []);
    const rows = (await author.call('/v1/rule-submissions')).data.rows;
    assert.deepEqual(rows.map(r => r.status).sort(), ['submitted', 'withdrawn', 'withdrawn']);
    // 撤回的投稿仍计入 24 小时与累计次数（防止反复投稿、撤回）。
    assert.equal((await submit('1.3.0')).data.code, 'E_SUBMISSION_RATE');
  } finally {
    await t.close();
  }
});

test('accept creates the proposed official institution in the publish transaction, or refuses without the tick', {skip: noSamples}, async () => {
  const t = await start();
  const {db, submissions, ctx, audits, catalog} = t;
  try {
    const author = await t.register('新机构投稿者');
    const sub = (await author.call('/v1/rule-submissions', {content: userText, description: '新机构的规则', proposedInstitution: '新星教育'})).data;
    await submissions.startReview({id: sub.id}, ctx);
    await assert.rejects(submissions.prepare({id: sub.id, packageId: 'official.xinxing.rule', officialInstitutionId: 'missing'}, ctx), e => e.status === 400);

    // 不选已有机构：草稿暂不挂机构（只有投稿审核能这样保存）。
    const prepared = await submissions.prepare({id: sub.id, packageId: 'official.xinxing.rule', officialInstitutionId: ''}, ctx);
    assert.equal(prepared.accepted, true, prepared.report?.aiText);
    assert.equal(db.prepare("SELECT official_institution_id o FROM rule_packages WHERE id='official.xinxing.rule'").get().o, null);
    assert.match(audits('prepare-rule-submission').at(-1).note, /所属机构待采纳时新建：「新星教育」/);
    // 「规则包」页的普通保存仍然必须选择机构；没有机构的草稿不能从「规则包」页单独发布。
    await assert.rejects(catalog.saveDraft({text: officialText, officialInstitutionId: ''}, ctx), e => e.status === 400 && /请选择官方机构/.test(e.message));
    await assert.rejects(catalog.publish({id: 'official.xinxing.rule', version: '1.0.0', updatePolicy: 'optional'}, ctx), e => e.status === 409 && /还没有所属的官方机构/.test(e.message));
    assert.equal(db.prepare("SELECT status FROM rule_packages WHERE id='official.xinxing.rule'").get().status, 'draft');

    // 不勾选：拒绝采纳并说明。
    await assert.rejects(submissions.accept({id: sub.id, updatePolicy: 'optional'}, ctx),
      e => e.status === 409 && e.code === 'E_SUBMISSION_NO_INSTITUTION' && /新星教育/.test(e.message) && /勾选/.test(e.message));
    await assert.rejects(submissions.accept({id: sub.id, updatePolicy: 'optional', createInstitution: true, institutionId: 'Bad ID'}, ctx), e => e.status === 400);
    await assert.rejects(submissions.accept({id: sub.id, updatePolicy: 'optional', createInstitution: true, institutionName: '睿学'}, ctx), e => e.status === 409 && /同名/.test(e.message));

    // 同一事务：采纳日志写入失败时，新机构、草稿挂机构、发布全部回滚。
    db.exec("CREATE TRIGGER reject_accept_audit BEFORE INSERT ON admin_audit WHEN NEW.action='accept-rule-submission' BEGIN SELECT RAISE(ABORT,'test failure'); END");
    await assert.rejects(submissions.accept({id: sub.id, updatePolicy: 'optional', createInstitution: true, institutionId: 'xinxing'}, ctx), /test failure/);
    db.exec('DROP TRIGGER reject_accept_audit');
    assert.equal(db.prepare("SELECT count(*) n FROM official_institutions WHERE id='xinxing' OR name='新星教育'").get().n, 0);
    assert.deepEqual({...db.prepare("SELECT status,official_institution_id o FROM rule_packages WHERE id='official.xinxing.rule'").get()}, {status: 'draft', o: null});
    assert.deepEqual(audits('create-official-institution'), []);
    assert.equal(db.prepare('SELECT status FROM rule_submissions WHERE id=?').get(sub.id).status, 'in_review');

    const accepted = await submissions.accept({id: sub.id, updatePolicy: 'optional', createInstitution: true, institutionId: 'xinxing', showInReviews: false}, ctx);
    assert.equal(accepted.submission.status, 'accepted');
    assert.deepEqual({...db.prepare("SELECT id,name,status,show_in_reviews s FROM official_institutions WHERE id='xinxing'").get()}, {id: 'xinxing', name: '新星教育', status: 'active', s: 0});
    assert.deepEqual({...db.prepare("SELECT status,official_institution_id o FROM rule_packages WHERE id='official.xinxing.rule'").get()}, {status: 'published', o: 'xinxing'});
    assert.deepEqual(audits('create-official-institution').map(a => a.target), ['xinxing']);
    assert.match(audits('accept-rule-submission').at(-1).note, /新建官方机构「新星教育」（xinxing）/);
    const directory = catalog.catalog();
    assert.ok(directory.institutions.some(i => i.id === 'xinxing' && i.name === '新星教育'));
    assert.ok(directory.packages.some(p => p.id === 'official.xinxing.rule' && p.officialInstitutionId === 'xinxing'));

    // 草稿已有机构时不能再勾选新建。
    const other = (await author.call('/v1/rule-submissions', {content: withVersion('2.0.0'), description: '另一份', proposedInstitution: '远航教育'})).data;
    await submissions.startReview({id: other.id}, ctx);
    await submissions.prepare({id: other.id, packageId: 'official.yuanhang.rule', officialInstitutionId: 'ruixue'}, ctx);
    await assert.rejects(submissions.accept({id: other.id, updatePolicy: 'optional', createInstitution: true}, ctx), e => e.status === 400 && /不需要新建机构/.test(e.message));
    // 采纳前有人在「官方机构」页建了同名机构：事务内新建失败，整体回滚，没有发布。
    await submissions.prepare({id: other.id, packageId: 'official.yuanhang.rule', officialInstitutionId: ''}, ctx);
    const before = audits('publish-rule-package').length;
    const accepting = submissions.accept({id: other.id, updatePolicy: 'optional', createInstitution: true}, ctx);
    catalog.createInstitution({name: '远航教育', id: 'yuanhang'}, ctx);
    await assert.rejects(accepting, e => e.status === 409 && /同名/.test(e.message));
    assert.equal(audits('publish-rule-package').length, before);
    assert.equal(db.prepare("SELECT status FROM rule_packages WHERE id='official.yuanhang.rule'").get().status, 'draft');
    assert.equal(db.prepare('SELECT status FROM rule_submissions WHERE id=?').get(other.id).status, 'in_review');
  } finally {
    await t.close();
  }
});

test('tables from the first version are rebuilt to allow withdrawal without losing rows', () => {
  const db = new DatabaseSync(':memory:');
  db.exec(`PRAGMA foreign_keys=ON;
    CREATE TABLE users(id TEXT PRIMARY KEY);
    CREATE TABLE official_institutions(id TEXT PRIMARY KEY);
    CREATE TABLE rule_packages(id TEXT, version TEXT, status TEXT);
    CREATE TABLE rule_submissions(id TEXT PRIMARY KEY, user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE, package_id TEXT NOT NULL, version TEXT NOT NULL, name TEXT NOT NULL,
      content TEXT NOT NULL, content_hash TEXT NOT NULL CHECK(length(content_hash) = 64), computation_digest TEXT NOT NULL DEFAULT '', description TEXT NOT NULL,
      official_institution_id TEXT REFERENCES official_institutions(id), proposed_institution TEXT,
      status TEXT NOT NULL DEFAULT 'submitted' CHECK(status IN ('submitted','in_review','rejected','accepted')),
      reject_reason TEXT, reviewer TEXT, official_package_id TEXT, official_version TEXT, report TEXT NOT NULL, checked_at INTEGER NOT NULL,
      created INTEGER NOT NULL, updated INTEGER NOT NULL, decided_at INTEGER, seen_at INTEGER,
      CHECK((official_institution_id IS NULL) <> (proposed_institution IS NULL)), CHECK(status <> 'rejected' OR length(reject_reason) > 0),
      CHECK(status <> 'accepted' OR official_package_id IS NOT NULL));
    CREATE INDEX rule_submissions_user ON rule_submissions(user_id,created);
    CREATE TRIGGER rule_submissions_decided_final BEFORE UPDATE ON rule_submissions WHEN OLD.status IN ('rejected','accepted') BEGIN SELECT RAISE(ABORT,'已结案的投稿不能再修改'); END;
    CREATE TABLE rule_submission_events(id INTEGER PRIMARY KEY AUTOINCREMENT, submission_id TEXT NOT NULL REFERENCES rule_submissions(id) ON DELETE CASCADE,
      action TEXT NOT NULL CHECK(action IN ('submit','review','recheck','prepare','accept','reject')), actor TEXT NOT NULL, note TEXT NOT NULL DEFAULT '', created INTEGER NOT NULL);
    INSERT INTO users VALUES('u1'),('u2');
    INSERT INTO official_institutions VALUES('wenxiaoxing');`);
  const id = randomUUID();
  db.prepare(`INSERT INTO rule_submissions(id,user_id,package_id,version,name,content,content_hash,description,official_institution_id,status,report,checked_at,created,updated)
    VALUES(?,'u1','p','1.0.0','n','{}',?,'d','wenxiaoxing','in_review','{}',1,1,1)`).run(id, 'a'.repeat(64));
  db.prepare("INSERT INTO rule_submission_events(submission_id,action,actor,created) VALUES(?,'submit','submitter',1),(?,'review','owner',2)").run(id, id);

  installRuleSubmissions(db);
  assert.match(db.prepare("SELECT sql FROM sqlite_master WHERE name='rule_submissions'").get().sql, /'withdrawn'/);
  assert.equal(db.prepare('PRAGMA foreign_keys').get().foreign_keys, 1, '外键检查已恢复');
  assert.deepEqual({...db.prepare('SELECT id,status,content_hash FROM rule_submissions').get()}, {id, status: 'in_review', content_hash: 'a'.repeat(64)});
  assert.deepEqual(db.prepare('SELECT id,action FROM rule_submission_events ORDER BY id').all().map(r => [r.id, r.action]), [[1, 'submit'], [2, 'review']]);
  db.prepare("UPDATE rule_submissions SET status='withdrawn',decided_at=3,seen_at=3 WHERE id=?").run(id);
  db.prepare("INSERT INTO rule_submission_events(submission_id,action,actor,created) VALUES(?,'withdraw','submitter',3)").run(id);
  assert.equal(db.prepare('SELECT max(id) n FROM rule_submission_events').get().n, 3, '编号接着原来的继续');
  assert.throws(() => db.prepare("UPDATE rule_submissions SET status='in_review' WHERE id=?").run(id), /已结案/);
  assert.throws(() => db.prepare("UPDATE rule_submissions SET content='[]' WHERE id=?").run(id), /不可修改/);
  installRuleSubmissions(db);
  assert.equal(db.prepare('SELECT count(*) n FROM rule_submission_events').get().n, 3, '重复安装不变');
  db.prepare("DELETE FROM users WHERE id='u1'").run();
  assert.equal(db.prepare('SELECT count(*) n FROM rule_submissions').get().n, 0, '仍随账号级联删除');
  assert.equal(db.prepare('SELECT count(*) n FROM rule_submission_events').get().n, 0);
  db.close();
});

test('admin submissions page script is CSP compliant', () => {
  const script = readFileSync(new URL('../src/admin-rule-submissions.js', import.meta.url), 'utf8');
  assert.doesNotMatch(script, /\son[a-z]+\s*=\s*["'`]/i, '没有 on* 属性');
  assert.doesNotMatch(script, /style\s*=/i, '没有内联样式');
  assert.doesNotMatch(script, /\beval\s*\(|new Function/, '不执行动态代码');
  assert.match(script, /async function renderRuleSubmissions\(current,version\)/);
});
