import {test} from 'node:test';
import assert from 'node:assert/strict';
import {mkdtempSync, rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createHash} from 'node:crypto';
import {createService} from '../src/server.mjs';
import {issueCodes, redeemCode} from '../src/membership.mjs';
import {packageFile, contentHash} from '../tool/salary-ledger-fixtures.mjs';
import {listMigrationReports, migrationReport, legacyAccounts, setFrameworkSettings, frameworkSettings} from '../src/rule-migration.mjs';

const HEADERS = {'X-TTM-App-Version': '0.2.37', 'X-TTM-Schema': '52'};
const stamp = '2026-11-01T00:00:00.000Z';
const PKG = 'fixture.ledger.obligations';

async function harness() {
  const directory = mkdtempSync(join(tmpdir(), 'ttm-rule-migration-'));
  const service = createService({directory});
  await new Promise(resolve => service.server.listen(0, '127.0.0.1', resolve));
  const base = `http://127.0.0.1:${service.server.address().port}`;
  const call = async (path, method = 'GET', data, token, headers = HEADERS) => {
    const response = await fetch(base + path, {method,
      headers: {'Content-Type': 'application/json', 'X-TTM-Protocol': '2026-12-06', 'X-TTM-Platform': 'windows', 'X-TTM-Client-Now': String(Date.now()),
    'X-TTM-Server-Seen': String(Date.now()), ...headers, ...(token ? {Authorization: `Bearer ${token}`} : {})},
      body: data ? JSON.stringify(data) : undefined});
    return {status: response.status, body: await response.json()};
  };
  return {service, call, close: async () => { await service.close(); rmSync(directory, {recursive: true, force: true}); }};
}

const row = {
  pkg: () => ({package_id: PKG, version: '1.0.0', content_hash: contentHash(PKG), source: 'authored', share_code: null, content: packageFile(PKG), hidden: 0, created_at: stamp, updated_at: stamp}),
  institution: (id, mode = 'legacy') => ({id, name: id, calc_mode: mode, created_at: stamp, updated_at: stamp}),
  student: (id, inst, grade) => ({id, name: id, institution_id: inst, grade_level: grade, custom_hourly_rate: null, created_at: stamp, updated_at: stamp}),
  grade: (inst, level, label) => ({institution_id: inst, grade_level: level, hourly_rate: 0, grade_label: label}),
  session: (id, cls, utc, minutes, extra = {}) => ({id, class_id: cls, scheduled_at: utc, actual_start: utc, actual_end: null, status: 'completed',
    duration_minutes: minutes, lesson_type: 'regular', notes: '', completion_snapshot: '{}', trial_kind: null, institution_id: null, pricing_order_key: null,
    occurrence_timezone: null, occurrence_local_date: null, linked_schedule_id: null, occurrence_key: null, created_at: stamp, updated_at: stamp, ...extra}),
};
const keyOf = (table, r) => JSON.stringify(table === 'user_rule_packages' ? [r.package_id, r.version]
  : table === 'salary_institution_grade_rates' ? [r.institution_id, r.grade_level] : [r.id]);

test('migration switch: compare-and-set, one open operation per account, idempotent commit, seeded obligations and reports', async () => {
  const h = await harness();
  try {
    const a = await h.call('/v1/register', 'POST', {phone: '13849549222', realName: '迁移用户', password: 'test-password-one'});
    const token = a.body.token, userId = a.body.userId;
    redeemCode(h.service.db, userId, issueCodes(h.service.db, {days: 30})[0].code, Date.now());
    const boot = (await h.call('/v2/sync/bootstrap', 'POST', {revision: 0}, token)).body;
    assert.ok(boot.columns.student_institution_events, '结构 52 声明学生移动记录表');
    const versions = new Map();
    const records = items => items.map(([table, r]) => {
      const key = keyOf(table, r);
      return {table, key, baseVersion: versions.get(`${table}:${key}`) ?? 0, row: r};
    });
    const remember = receipt => { for (const r of receipt.records) versions.set(`${r.table}:${r.key}`, r.version); };
    let n = 0;
    const push = async items => {
      const response = await h.call('/v2/sync/push', 'POST', {generation: boot.generation, operationId: `push${String(++n).padStart(14, '0')}`, records: records(items)}, token);
      assert.equal(response.status, 200, JSON.stringify(response.body));
      remember(response.body);
      return response.body;
    };
    // 旧算法资料：试听转化奖励只记在备注里。
    const trialNotes = '某同学｜转化→stu2｜奖励待:2';
    await push([['user_rule_packages', row.pkg()], ['salary_institutions', row.institution('inst-a')],
      ['salary_institution_grade_rates', row.grade('inst-a', 'senior_1', '高一')], ['salary_institution_grade_rates', row.grade('inst-a', 'senior_2', '高二')],
      ['tutoring_classes', row.student('pool', 'inst-a', 'senior_1')], ['tutoring_classes', row.student('stu2', 'inst-a', 'senior_2')],
      ['tutoring_sessions', row.session('trial1', 'pool', '2026-11-02T02:00:00.000Z', 40, {lesson_type: 'trial', notes: trialNotes})],
      ['tutoring_sessions', row.session('reg1', 'stu2', '2026-11-05T02:00:00.000Z', 60)]]);
    await push([['salary_institutions', {...row.institution('inst-seed'), user_visible: 0}]]);
    assert.deepEqual(legacyAccounts(h.service.db).map(r => [r.realName, r.account, r.institutions.map(i => [i.id, i.name, i.status])]),
      [['迁移用户', 'not_migrated', [['inst-a', 'inst-a', 'not_migrated']]]], '逐个列出旧算法机构；隐藏且未迁移的种子机构不列');

    const status = await h.call('/v2/rule-migration/status', 'GET', undefined, token);
    assert.deepEqual([status.status, status.body.supported, status.body.stateVersion, status.body.state, status.body.initialEffectiveDate],
      [200, true, 0, null, '2026-11-01']);

    // 两台电脑：先开始的那台占用操作，另一台被拒绝；同一幂等键重试拿到同一操作。
    const beginA = await h.call('/v2/rule-migration/begin', 'POST', {idempotencyKey: 'device-a-key-000001', device: '电脑A', stateVersion: 0}, token);
    assert.equal(beginA.status, 200);
    const operationId = beginA.body.operation.operationId;
    assert.match(operationId, /^mig-/);
    const beginB = await h.call('/v2/rule-migration/begin', 'POST', {idempotencyKey: 'device-b-key-000001', device: '电脑B', stateVersion: 0}, token);
    assert.deepEqual([beginB.status, beginB.body.code], [409, 'E_MIGRATION_BUSY']);
    const again = await h.call('/v2/rule-migration/begin', 'POST', {idempotencyKey: 'device-a-key-000001', device: '电脑A', stateVersion: 0}, token);
    assert.equal(again.body.operation.operationId, operationId);

    // 迁移前快照：摘要不符拒绝；上传后换设备可以取回。
    const blob = Buffer.from('encrypted-snapshot-bytes');
    const hash = createHash('sha256').update(blob).digest('hex');
    assert.equal((await h.call('/v2/rule-migration/backup', 'POST', {operationId, keyId: 'a'.repeat(32), contentHash: '0'.repeat(64), data: blob.toString('base64')}, token)).status, 400);
    const uploaded = await h.call('/v2/rule-migration/backup', 'POST', {operationId, keyId: 'a'.repeat(32), contentHash: hash, data: blob.toString('base64')}, token);
    assert.equal(uploaded.status, 200);
    const downloaded = await h.call(`/v2/rule-migration/backup?operationId=${operationId}`, 'GET', undefined, token);
    assert.deepEqual([downloaded.body.data, downloaded.body.keyId], [blob.toString('base64'), 'a'.repeat(32)]);

    // 切换：机构改为规则模式、修订与生效事件、试听转化结构化、账号状态与权益种子（2026-11-01 的修订与学生资料快照）。
    const revision = {id: 'r1', institution_id: 'inst-a', package_id: PKG, version: '1.0.0', package_source: 'user', content_hash: contentHash(PKG),
      params_snapshot: '{}', reason: '迁移助手：首次切换', created_at: stamp};
    const events = ['session', 'obligation', 'period'].map(stage => ({id: `e-${stage}`, institution_id: 'inst-a', stage, kind: 'apply', revision_id: 'r1',
      effective_from: '2026-11-01', effective_timezone: 'Asia/Shanghai', supersedes_event_id: null, reason: '迁移助手：首次切换', created_at: stamp}));
    const seedContext = {grade: {key: 'senior_1', label: '高一'}, student: {}};
    const stateRow = {id: 'account', scope_type: 'account', scope_id: '', status: 'active', effective_path: 'initial', effective_from: '2026-11-01',
      migration_operation_id: operationId, operation_kind: 'switch', server_revision: null, updated_at: stamp,
      details: JSON.stringify({obligationSeeds: [{id: 'signup_reward:conv:trial1', source_event_id: 'conv:trial1', revision_id: 'r1', pricing_context: seedContext}]})};
    const commitBody = {operationId, generation: boot.generation, records: records([
      ['salary_institutions', row.institution('inst-a', 'rules')], ['institution_rule_revisions', revision],
      ...events.map(e => ['institution_rule_effective_events', e]),
      ['tutoring_sessions', row.session('trial1', 'pool', '2026-11-02T02:00:00.000Z', 40, {lesson_type: 'trial', notes: trialNotes, institution_id: 'inst-a',
        completion_snapshot: JSON.stringify({conversion: {toClassId: 'stu2', at: '2026-11-02T03:00:00.000Z', localDate: '2026-11-02', timezone: 'Asia/Shanghai'}})})],
      ['rule_migration_state', stateRow],
      ['rule_migration_backup', {id: 'b1', migration_operation_id: operationId, entity_type: 'salary_record', entity_id: 'rec-reg1', institution_id: 'inst-a',
        payload: '{"calculated_amount":95}', created_at: stamp}],
    ])};
    const wrongOp = await h.call('/v2/rule-migration/commit', 'POST', {...commitBody, records: commitBody.records.map(r => r.table === 'rule_migration_state'
      ? {...r, row: {...r.row, migration_operation_id: 'mig-other-operation-01'}} : r)}, token);
    assert.equal(wrongOp.status, 400);
    const committed = await h.call('/v2/rule-migration/commit', 'POST', commitBody, token);
    assert.equal(committed.status, 200, JSON.stringify(committed.body));
    assert.equal(committed.body.salary.status, 'confirmed');
    const confirmedState = committed.body.records.find(r => r.table === 'rule_migration_state').row;
    assert.equal(confirmedState.server_revision, committed.body.revision);

    const stored = table => h.service.db.prepare('SELECT payload FROM sync_records WHERE user_id=? AND table_name=? AND payload IS NOT NULL').all(userId, table).map(r => JSON.parse(r.payload));
    const obligations = stored('salary_obligations');
    assert.equal(obligations.length, 1);
    // 学生当前是高二，权益按种子中 2026-11-01 的快照（高一）与修订 r1 计价（D38、D42）。
    assert.deepEqual([obligations[0].id, obligations[0].revision_id, JSON.parse(obligations[0].pricing_context).grade.key],
      ['signup_reward:conv:trial1', 'r1', 'senior_1']);
    const ledgerCount = stored('salary_ledger_entries').length;
    assert.ok(stored('salary_ledger_entries').some(e => e.source_type === 'obligation'), '下一节正式课兑现了迁移来的奖励');

    // 断线重试：同一操作、同一内容返回同一回执，不重复记账；内容不同拒绝。
    const replay = await h.call('/v2/rule-migration/commit', 'POST', commitBody, token);
    assert.deepEqual([replay.status, replay.body.replayed, replay.body.revision], [200, true, committed.body.revision]);
    assert.equal(stored('salary_ledger_entries').length, ledgerCount);
    const changed = await h.call('/v2/rule-migration/commit', 'POST', {...commitBody, records: commitBody.records.slice(1)}, token);
    assert.deepEqual([changed.status, changed.body.code], [409, 'E_MIGRATION_DIGEST']);

    // 另一台电脑之后再开始：状态版本已变，不能静默覆盖；拉取能看到带迁移操作 ID 的变更组。
    const late = await h.call('/v2/rule-migration/begin', 'POST', {idempotencyKey: 'device-b-key-000002', device: '电脑B', stateVersion: 0}, token);
    assert.deepEqual([late.status, late.body.code], [409, 'E_MIGRATION_STALE']);
    const pulled = await h.call('/v2/sync/pull', 'POST', {generation: boot.generation, cursor: 0}, token);
    assert.ok(pulled.body.changes.some(c => c.migrationOperationId === operationId && c.records.some(r => r.table === 'rule_migration_state')));
    const after = await h.call('/v2/rule-migration/status', 'GET', undefined, token);
    assert.deepEqual([after.body.state.status, after.body.state.migration_operation_id, after.body.lastOperation.status], ['active', operationId, 'committed']);

    // 迁移报告：同一编号重传不重复保存；疑似手机号拒绝。
    const report = {id: 'report-000000000001', operationId, result: 'consistent', appVersion: '0.2.37', ruleLanguage: 1,
      summary: {lessonCount: 1, totalYuan: '95.00', institutions: [{institutionId: 'inst-a', package: {id: PKG, version: '1.0.0'}}]}};
    assert.deepEqual((await h.call('/v2/rule-migration/reports', 'POST', report, token)).body, {id: report.id, duplicate: false});
    assert.deepEqual((await h.call('/v2/rule-migration/reports', 'POST', report, token)).body, {id: report.id, duplicate: true});
    const personal = await h.call('/v2/rule-migration/reports', 'POST', {...report, id: 'report-000000000002', summary: {note: '13849549222'}}, token);
    assert.equal(personal.status, 400);
    const listed = listMigrationReports(h.service.db, {});
    assert.deepEqual([listed.total, listed.rows[0].result, listed.rows[0].summary.lessonCount], [1, 'consistent', 1]);
    assert.equal(migrationReport(h.service.db, report.id).migration_operation_id, operationId);
    assert.deepEqual(legacyAccounts(h.service.db), [], '账号已全部切换');

    // 会员只读账号不能开始迁移。
    h.service.db.prepare('UPDATE memberships SET expires=0 WHERE user_id=?').run(userId);
    const readOnly = await h.call('/v2/rule-migration/begin', 'POST', {idempotencyKey: 'device-c-key-000001', stateVersion: 1}, token);
    assert.equal(readOnly.status, 403);
  } finally {
    await h.close();
  }
});

test('admin: migration reports page, compatibility end date and release force/minimum fields', async () => {
  const h = await harness();
  try {
    const {createAdministrator} = await import('../src/admin-web.mjs');
    await createAdministrator(h.service.db, 'owner', 'long-admin-password');
    let cookie = '', csrf = '';
    const admin = async (path, body) => {
      const res = await h.call(path, body ? 'POST' : 'GET', body, undefined, {Cookie: cookie, ...(csrf ? {'X-CSRF-Token': csrf} : {})});
      return res;
    };
    const login = await fetch(`http://127.0.0.1:${h.service.server.address().port}/admin/api/login`, {method: 'POST',
      headers: {'Content-Type': 'application/json'}, body: JSON.stringify({username: 'owner', password: 'long-admin-password'})});
    cookie = login.headers.get('set-cookie').split(';')[0];
    csrf = (await login.json()).csrf;
    assert.deepEqual((await admin('/admin/api/migration-reports')).body, {rows: [], total: 0});
    assert.deepEqual((await admin('/admin/api/legacy-accounts')).body.settings, {compatibilityEndsOn: null});
    assert.deepEqual((await admin('/admin/api/rule-framework-settings', {compatibilityEndsOn: '2027-02-01'})).body, {compatibilityEndsOn: '2027-02-01'});
    assert.equal((await admin('/admin/api/rule-framework-settings', {compatibilityEndsOn: '2027/02/01'})).status, 400);
    h.service.db.prepare(`INSERT INTO app_releases(build,version,envelope,status,created,published) VALUES(40,'0.2.37','{}','draft',0,NULL)`).run();
    const policy = await admin('/admin/api/updates/policy', {build: 40, forceInstall: true, minimumSyncVersion: '0.2.37'});
    assert.deepEqual(policy.body, {build: 40, forceInstall: true, minimumSyncVersion: '0.2.37'});
    assert.equal((await admin('/admin/api/updates/policy', {build: 40, forceInstall: true, minimumSyncVersion: 'abc'})).status, 400);
    const audit = h.service.db.prepare("SELECT action,note FROM admin_audit WHERE action IN ('set-compatibility-end','/admin/api/updates/policy') ORDER BY created").all();
    assert.deepEqual(audit.map(a => a.action), ['set-compatibility-end', '/admin/api/updates/policy']);
    assert.match(audit[1].note, /强制安装=是；最低可同步版本=0\.2\.37/);
  } finally {
    await h.close();
  }
});

test('release records supply the minimum sync version; compatibility end date is an admin setting', async () => {
  const h = await harness();
  try {
    const a = await h.call('/v1/register', 'POST', {phone: '13849549333', realName: '版本用户', password: 'test-password-one'});
    redeemCode(h.service.db, a.body.userId, issueCodes(h.service.db, {days: 30})[0].code, Date.now());
    const boot = (await h.call('/v2/sync/bootstrap', 'POST', {revision: 0}, a.body.token)).body;
    const push = headers => h.call('/v2/sync/push', 'POST', {generation: boot.generation, operationId: `push-${Math.random().toString(16).slice(2).padEnd(16, '0')}`,
      records: [{table: 'salary_institutions', key: '["inst-x"]', baseVersion: 0, row: row.institution('inst-x')}]}, a.body.token, headers);
    // 没有任何发布记录设置最低版本时关闭。
    assert.equal((await h.call('/v2/rule-migration/status', 'GET', undefined, a.body.token, {})).status, 200);
    h.service.db.prepare(`INSERT INTO app_releases(build,version,envelope,status,created,published,force_install,minimum_sync_version)
      VALUES(39,'0.2.38','{}','published',0,0,1,'0.2.38')`).run();
    const old = await push(HEADERS);
    assert.deepEqual([old.status, old.body.message], [426, '请更新软件后再保存到云端']);
    assert.equal((await push({})).status, 426, '不带版本请求头的推送被拒绝（D37）');
    assert.equal((await h.call('/v2/sync/bootstrap', 'POST', {revision: 0}, a.body.token)).status, 426, '低版本不能重新连接（D40）');
    assert.equal((await h.call('/v2/sync/pull', 'POST', {generation: boot.generation, cursor: 0}, a.body.token, {})).status, 200, '拉取不受影响');
    assert.equal((await h.call('/v1/snapshot', 'GET', undefined, a.body.token, {})).status, 200, '安卓端读取快照不受影响');
    assert.equal((await push({'X-TTM-App-Version': '0.2.38', 'X-TTM-Schema': '52'})).status, 200);
    h.service.db.prepare("UPDATE app_releases SET status='withdrawn' WHERE build=39").run();
    assert.equal((await push(HEADERS)).status, 200, '撤下后恢复');

    assert.throws(() => setFrameworkSettings(h.service.db, {compatibilityEndsOn: '2026-10-01'}, 'admin', 1), /不能早于/);
    assert.deepEqual(setFrameworkSettings(h.service.db, {compatibilityEndsOn: '2027-02-01'}, 'admin', 1), {compatibilityEndsOn: '2027-02-01'});
    assert.equal((await h.call('/v2/rule-migration/status', 'GET', undefined, a.body.token)).body.compatibilityEndsOn, '2027-02-01');
    assert.deepEqual(setFrameworkSettings(h.service.db, {compatibilityEndsOn: null}, 'admin', 1), frameworkSettings(h.service.db));
  } finally {
    await h.close();
  }
});
