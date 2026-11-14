import {randomUUID} from 'node:crypto';
import {institutionNameKey} from './rule-catalog-store.mjs';
import {createRuleCatalog} from './rule-catalog.mjs';

// 规则包投稿（方案第八节第一部分「投稿」、第十四节「投稿审核」，D3、D47、D48）。
// 投稿只保存规则包本身（引擎投稿模式把关通过后的规范化文本），不接收参数、课时和学生资料。
// 采纳时由管理员用新的官方 id 生成官方草稿，再走官方规则包原有的检查、签名与发布流程（rule-catalog.mjs）；
// 投稿内容与投稿者本机的规则包都不改变。
const fail = (message, status = 400, code) => Object.assign(new Error(message), {status, code});
const DAY = 86400000;
export const maxSubmissionBytes = 256 * 1024;
export const submissionStatuses = ['submitted', 'in_review', 'rejected', 'accepted', 'withdrawn'];
const openStatuses = ['submitted', 'in_review'];
export const defaultSubmissionLimits = Object.freeze({
  pending: 3,      // 同时待处理（已提交、审核中）的投稿
  perDay: 5,       // 24 小时内新投稿
  total: 50,       // 账号累计投稿
  attempts: 10,    // 每 15 分钟提交投稿（含未通过检查的提交，限制引擎负载）
  reads: 120,      // 每 15 分钟查看我的投稿 / 标记已读
});
const officialIdPattern = /^official(\.[A-Za-z0-9][A-Za-z0-9_-]*)+$/;
const versionPattern = /^(0|[1-9]\d{0,8})\.(0|[1-9]\d{0,8})\.(0|[1-9]\d{0,8})$/;
const idPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const trialStages = ['session', 'sessions', 'period', 'periodFor', 'obligations', 'month'];

// 机构名称与官方机构管理一致用 NFKC；规则包名称、说明保留用户写的全角标点，用 NFC。
function line(value, label, max, form = 'NFC') {
  if (typeof value !== 'string') throw fail(`请填写${label}`);
  const cleaned = value.normalize(form).trim().replace(/\s+/g, ' ');
  if (!cleaned || cleaned.length > max) throw fail(`${label}需1至${max}字`);
  return cleaned;
}
function paragraph(value, label, max) {
  if (typeof value !== 'string') throw fail(`请填写${label}`);
  const cleaned = value.normalize('NFC').replace(/\r\n?/g, '\n').trim();
  if (!cleaned || cleaned.length > max) throw fail(`${label}需1至${max}字`);
  if (/[\u0000-\u0008\u000b-\u001f\u007f]/.test(cleaned)) throw fail(`${label}含有不可见的控制字符`);
  return cleaned;
}
const allowedKeys = (input, keys) => {
  const extra = Object.keys(input).filter(k => !keys.includes(k));
  if (extra.length) throw fail(`投稿只包含规则包本身、说明和对应机构，不接受参数、课时或学生资料（多余字段：${extra.join('、')}）`, 400, 'E_SUBMISSION_FIELDS');
};

// 把规范化规则包顶层的 id / source / version / name 换成官方身份，其余成员按原文逐字保留
// （不经过 JSON.parse 再序列化，避免改变超出双精度的十进制数字）。结果再交给引擎检查与规范化。
export function rewriteOfficialIdentity(text, {id, version, name}) {
  const bad = () => fail('规则包内容不是 JSON 对象，无法转换为官方规则包', 422, 'E_REWRITE');
  const n = text.length;
  let i = 0;
  const space = () => { while (i < n && ' \t\r\n'.includes(text[i])) i++; };
  const string = () => {
    if (text[i] !== '"') throw bad();
    for (i++; i < n; i++) {
      if (text[i] === '\\') { i++; continue; }
      if (text[i] === '"') { i++; return; }
    }
    throw bad();
  };
  const value = () => {
    if (text[i] === '"') return string();
    if (text[i] === '{' || text[i] === '[') {
      let depth = 0;
      while (i < n) {
        const c = text[i];
        if (c === '"') { string(); continue; }
        if (c === '{' || c === '[') depth++;
        else if (c === '}' || c === ']') { depth--; if (!depth) { i++; return; } }
        i++;
      }
      throw bad();
    }
    const start = i;
    while (i < n && !',}] \t\r\n'.includes(text[i])) i++;
    if (i === start) throw bad();
  };
  const members = [];
  space();
  if (text[i++] !== '{') throw bad();
  space();
  if (text[i] === '}') i++;
  else for (;;) {
    space();
    const keyStart = i;
    string();
    const key = JSON.parse(text.slice(keyStart, i));
    space();
    if (text[i++] !== ':') throw bad();
    space();
    const valueStart = i;
    value();
    members.push([key, text.slice(valueStart, i)]);
    space();
    if (text[i] === ',') { i++; continue; }
    if (text[i++] === '}') break;
    throw bad();
  }
  space();
  if (i !== n) throw bad();
  const replaced = new Map(members);
  replaced.set('id', JSON.stringify(id));
  replaced.set('source', JSON.stringify('official'));
  if (version != null) replaced.set('version', JSON.stringify(version));
  if (name != null) replaced.set('name', JSON.stringify(name));
  return `{${[...replaced].map(([k, v]) => `${JSON.stringify(k)}:${v}`).join(',')}}`;
}

const submissionsTable = name => `
    CREATE TABLE IF NOT EXISTS ${name}(
      id TEXT PRIMARY KEY,
      user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      package_id TEXT NOT NULL,
      version TEXT NOT NULL,
      name TEXT NOT NULL,
      content TEXT NOT NULL,
      content_hash TEXT NOT NULL CHECK(length(content_hash) = 64),
      computation_digest TEXT NOT NULL DEFAULT '',
      description TEXT NOT NULL,
      official_institution_id TEXT REFERENCES official_institutions(id),
      proposed_institution TEXT,
      status TEXT NOT NULL DEFAULT 'submitted' CHECK(status IN ('submitted','in_review','rejected','accepted','withdrawn')),
      reject_reason TEXT,
      reviewer TEXT,
      official_package_id TEXT,
      official_version TEXT,
      report TEXT NOT NULL,
      checked_at INTEGER NOT NULL,
      created INTEGER NOT NULL,
      updated INTEGER NOT NULL,
      decided_at INTEGER,
      seen_at INTEGER,
      CHECK((official_institution_id IS NULL) <> (proposed_institution IS NULL)),
      CHECK(status <> 'rejected' OR length(reject_reason) > 0),
      CHECK(status <> 'accepted' OR official_package_id IS NOT NULL));`;
const eventsTable = name => `
    CREATE TABLE IF NOT EXISTS ${name}(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      submission_id TEXT NOT NULL REFERENCES rule_submissions(id) ON DELETE CASCADE,
      action TEXT NOT NULL CHECK(action IN ('submit','review','recheck','prepare','accept','reject','withdraw')),
      actor TEXT NOT NULL,
      note TEXT NOT NULL DEFAULT '',
      created INTEGER NOT NULL);`;

// 早期版本的两张表没有「撤回」：状态与动作的 CHECK 只能重建表来放宽（行、编号原样复制）。
function upgradeWithdrawn(db) {
  const old = db.prepare("SELECT sql FROM sqlite_master WHERE type='table' AND name='rule_submissions'").get();
  if (!old || old.sql.includes("'withdrawn'")) return;
  const foreignKeys = db.prepare('PRAGMA foreign_keys').get().foreign_keys;
  db.exec('PRAGMA foreign_keys=OFF');
  try {
    db.exec('BEGIN IMMEDIATE');
    try {
      db.exec(submissionsTable('rule_submissions_upgrade') + eventsTable('rule_submission_events_upgrade'));
      db.exec(`INSERT INTO rule_submissions_upgrade SELECT * FROM rule_submissions;
        INSERT INTO rule_submission_events_upgrade SELECT * FROM rule_submission_events;
        DROP TABLE rule_submission_events;
        DROP TABLE rule_submissions;
        ALTER TABLE rule_submissions_upgrade RENAME TO rule_submissions;
        ALTER TABLE rule_submission_events_upgrade RENAME TO rule_submission_events;`);
      if (db.prepare('PRAGMA foreign_key_check').all().length) throw new Error('投稿表升级后外键检查未通过');
      db.exec('COMMIT');
    } catch (error) { db.exec('ROLLBACK'); throw error; }
  } finally {
    if (foreignKeys) db.exec('PRAGMA foreign_keys=ON');
  }
}

// 依赖 installRuleCatalog（official_institutions）先执行。
export function installRuleSubmissions(db) {
  upgradeWithdrawn(db);
  db.exec(submissionsTable('rule_submissions') + `
    CREATE INDEX IF NOT EXISTS rule_submissions_user ON rule_submissions(user_id,created);
    CREATE INDEX IF NOT EXISTS rule_submissions_status ON rule_submissions(status,created);
    CREATE INDEX IF NOT EXISTS rule_submissions_official ON rule_submissions(official_package_id);
    CREATE TRIGGER IF NOT EXISTS rule_submissions_content_fixed
    BEFORE UPDATE ON rule_submissions
    WHEN json_array(NEW.user_id,NEW.package_id,NEW.version,NEW.name,NEW.content,NEW.content_hash,NEW.computation_digest,NEW.description,NEW.official_institution_id,NEW.proposed_institution,NEW.created)
      IS NOT json_array(OLD.user_id,OLD.package_id,OLD.version,OLD.name,OLD.content,OLD.content_hash,OLD.computation_digest,OLD.description,OLD.official_institution_id,OLD.proposed_institution,OLD.created)
    BEGIN
      SELECT RAISE(ABORT,'投稿内容不可修改，请重新投稿');
    END;
    CREATE TRIGGER IF NOT EXISTS rule_submissions_decided_final
    BEFORE UPDATE ON rule_submissions
    WHEN OLD.status IN ('rejected','accepted','withdrawn') AND json_array(NEW.status,NEW.reject_reason,NEW.reviewer,NEW.official_package_id,NEW.official_version,NEW.report,NEW.checked_at,NEW.decided_at)
      IS NOT json_array(OLD.status,OLD.reject_reason,OLD.reviewer,OLD.official_package_id,OLD.official_version,OLD.report,OLD.checked_at,OLD.decided_at)
    BEGIN
      SELECT RAISE(ABORT,'已结案的投稿不能再修改');
    END;` + eventsTable('rule_submission_events') + `
    CREATE INDEX IF NOT EXISTS rule_submission_events_submission ON rule_submission_events(submission_id,id);
    CREATE TRIGGER IF NOT EXISTS rule_submission_events_append_only
    BEFORE UPDATE ON rule_submission_events
    BEGIN
      SELECT RAISE(ABORT,'投稿操作记录只能追加');
    END;`);
}

// catalog：createRuleCatalog 的实例（官方草稿、发布、试算都复用它）；rate(key, max)：server.mjs 的按账号限流。
export function createRuleSubmissions({db, clock = Date.now, engine, catalog, rate = () => {}, limits = {}}) {
  const limit = {...defaultSubmissionLimits, ...limits};
  const transaction = action => {
    db.exec('BEGIN IMMEDIATE');
    try { const result = action(); db.exec('COMMIT'); return result; }
    catch (error) { db.exec('ROLLBACK'); throw error; }
  };
  const engineRequest = payload => {
    if (!engine) throw fail('计薪引擎未启用', 503, 'E_ENGINE');
    return engine.request(payload);
  };
  // 采纳时新建建议的官方机构：用原有的新建机构函数，但它自己的事务改为保存点，嵌在发布事务里一起提交或回滚。
  const nested = 'rule_submission_institution';
  const institutions = createRuleCatalog({clock, db: {
    prepare: sql => db.prepare(sql),
    exec: sql => db.exec(sql === 'BEGIN IMMEDIATE' ? `SAVEPOINT ${nested}` : sql === 'COMMIT' ? `RELEASE ${nested}` : sql === 'ROLLBACK' ? `ROLLBACK TO ${nested}; RELEASE ${nested}` : sql),
  }});
  const event = (id, action, actor, note, now) =>
    db.prepare('INSERT INTO rule_submission_events(submission_id,action,actor,note,created) VALUES(?,?,?,?,?)').run(id, action, actor, note, now);
  const row = id => (typeof id === 'string' && idPattern.test(id) ? db.prepare('SELECT * FROM rule_submissions WHERE id=?').get(id) : null)
    ?? (() => { throw fail('投稿不存在', 404, 'E_SUBMISSION_NOT_FOUND'); })();
  const requireStatus = (sub, statuses, action) => {
    if (!statuses.includes(sub.status)) throw fail(`该投稿${statusText[sub.status]}，不能${action}`, 409, 'E_SUBMISSION_STATE');
  };
  const statusText = {submitted: '已提交、待审核', in_review: '正在审核', rejected: '已驳回', accepted: '已采纳', withdrawn: '已由投稿者撤回'};
  // 挂在投稿上、仍是草稿的官方版本随驳回 / 撤回删除，避免之后被单独发布。
  const removeDraft = sub => sub.official_package_id && db.prepare("DELETE FROM rule_packages WHERE id=? AND version=? AND status='draft'").run(sub.official_package_id, sub.official_version).changes
    ? `已删除官方草稿 ${sub.official_package_id}@${sub.official_version}` : '';
  const institutionName = id => id ? db.prepare('SELECT name FROM official_institutions WHERE id=?').get(id)?.name ?? id : null;

  // 投稿模式把关（与官方模式相同的平台语义测试集，必须提供 semanticParams；D47）。
  async function gate(content) {
    const response = await engineRequest({op: 'gate', package: content, input: {mode: 'submission', channel: 'share'}});
    if (!response.ok) throw fail(response.error.aiText ?? response.error.message, 400, response.error.code);
    return response.result;
  }
  async function checked(content) {
    if (typeof content !== 'string' || !content.trim()) throw fail('请提供要投稿的规则包内容');
    if (Buffer.byteLength(content, 'utf8') > maxSubmissionBytes) throw fail('规则包不能超过 256 KB', 413, 'E_SIZE');
    const report = await gate(content);
    if (!report.accepted) {
      const impersonation = report.problems.some(p => p.code === 'E_IMPERSONATION');
      throw Object.assign(fail(impersonation ? '官方规则包只能由管理员发布，不能作为投稿提交；请投稿你自己的规则包' : report.aiText, 422, impersonation ? 'E_IMPERSONATION' : 'E_GATE'), {report});
    }
    const canonical = await engineRequest({op: 'canonical', package: content});
    if (!canonical.ok) throw fail(canonical.error.aiText ?? canonical.error.message, 400, canonical.error.code);
    return {...canonical.result, report};
  }
  function submitLimits(userId, now) {
    const own = db.prepare('SELECT status,created FROM rule_submissions WHERE user_id=?').all(userId);
    if (own.length >= limit.total) throw fail(`每个账号最多投稿 ${limit.total} 次`, 429, 'E_SUBMISSION_LIMIT');
    if (own.filter(r => openStatuses.includes(r.status)).length >= limit.pending) throw fail(`每个账号同时最多有 ${limit.pending} 份待审核的投稿，请等审核结果出来后再投稿`, 429, 'E_SUBMISSION_LIMIT');
    if (own.filter(r => r.created > now - DAY).length >= limit.perDay) throw fail(`24 小时内最多投稿 ${limit.perDay} 次，请稍后再试`, 429, 'E_SUBMISSION_RATE');
  }
  function target(input) {
    const hasOfficial = input.officialInstitutionId != null && input.officialInstitutionId !== '';
    const hasProposal = input.proposedInstitution != null && input.proposedInstitution !== '';
    if (hasOfficial === hasProposal) throw fail('请选择对应的官方机构，或填写建议新增的机构名称（二选一）');
    if (hasOfficial) {
      const institution = typeof input.officialInstitutionId === 'string' && db.prepare('SELECT id,status FROM official_institutions WHERE id=?').get(input.officialInstitutionId);
      if (!institution) throw fail('对应的官方机构不存在', 400);
      if (institution.status !== 'active') throw fail('该官方机构已停用，不能投稿到该机构', 400);
      return {officialInstitutionId: institution.id, proposedInstitution: null};
    }
    const name = line(input.proposedInstitution, '建议新增的机构名称', 80, 'NFKC');
    const key = institutionNameKey(name);
    const existing = db.prepare('SELECT name FROM official_institutions').all().find(o => institutionNameKey(o.name) === key)
      ?? db.prepare('SELECT o.name FROM official_institution_aliases a JOIN official_institutions o ON o.id=a.official_institution_id WHERE a.name_key=?').get(key);
    if (existing) throw fail(`已有官方机构「${existing.name}」，请直接选择该机构`, 400);
    return {officialInstitutionId: null, proposedInstitution: name};
  }
  const mineSummary = r => ({
    id: r.id, packageId: r.package_id, version: r.version, name: r.name, contentHash: r.content_hash,
    status: r.status, description: r.description,
    institution: r.official_institution_id ? {id: r.official_institution_id, name: institutionName(r.official_institution_id)} : null,
    proposedInstitution: r.proposed_institution ?? null,
    ...(r.status === 'rejected' ? {rejectReason: r.reject_reason} : {}),
    ...(r.status === 'accepted' ? {officialPackage: {id: r.official_package_id, version: r.official_version}} : {}),
    created: r.created, updated: r.updated, decidedAt: r.decided_at ?? null,
    unseen: r.decided_at != null && (r.seen_at == null || r.seen_at < r.decided_at),
  });
  function adminSummary(r) {
    return {
      ...mineSummary(r), userId: r.user_id, submitterName: r.real_name ?? '', submitterPhone: r.phone ?? '',
      reviewer: r.reviewer ?? null, rejectReason: r.reject_reason ?? null,
      officialDraft: r.official_package_id ? {id: r.official_package_id, version: r.official_version} : null,
      checkedAt: r.checked_at,
    };
  }
  const adminRow = id => {
    const sub = row(id);
    return {...sub, ...db.prepare('SELECT real_name,phone FROM account_profiles WHERE user_id=?').get(sub.user_id)};
  };

  // 官方草稿挂到投稿上：新官方 id 不能已被其他规则包或其他投稿占用（只能是本投稿自己的草稿）。
  function assertPreparable(subId, id, version) {
    const sub = row(subId);
    requireStatus(sub, ['in_review'], '生成官方草稿');
    const used = db.prepare('SELECT version,status FROM rule_packages WHERE id=?').all(id);
    if (used.length && (sub.official_package_id !== id || used.some(r => r.status !== 'draft')))
      throw fail(`官方规则包 ID ${id} 已被使用；投稿采纳必须使用新的官方 ID`, 409, 'E_SUBMISSION_ID_TAKEN');
    const other = db.prepare("SELECT id FROM rule_submissions WHERE official_package_id=? AND id<>? AND status IN ('submitted','in_review','accepted')").get(id, subId);
    if (other) throw fail(`官方规则包 ID ${id} 已用于另一份投稿`, 409, 'E_SUBMISSION_ID_TAKEN');
    return sub;
  }
  function assertAcceptable(subId) {
    const sub = row(subId);
    requireStatus(sub, ['in_review'], '采纳');
    if (!sub.official_package_id) throw fail('请先生成官方草稿并通过检查', 409, 'E_SUBMISSION_NO_DRAFT');
    return sub;
  }
  function markAccepted(sub, ctx, how, now) {
    const changed = db.prepare("UPDATE rule_submissions SET status='accepted',reviewer=?,decided_at=?,updated=? WHERE id=? AND status='in_review'").run(ctx.actor, now, now, sub.id).changes;
    if (!changed) throw fail('投稿状态已变化，请刷新后重试', 409, 'E_SUBMISSION_STATE');
    const note = `采纳为官方规则包 ${sub.official_package_id}@${sub.official_version}；${how}`;
    event(sub.id, 'accept', ctx.actor, note, now);
    ctx.audit('accept-rule-submission', sub.id, note);
  }

  return {
    // ------------------------------------------------------------ 投稿者
    async submit(userId, input) {
      allowedKeys(input, ['content', 'description', 'officialInstitutionId', 'proposedInstitution']);
      rate(`rule-submission:${userId}`, limit.attempts);
      const description = paragraph(input.description, '投稿说明', 2000);
      target(input);
      submitLimits(userId, clock());
      const checkedPackage = await checked(input.content);
      return transaction(() => {
        const now = clock();
        const where = target(input);
        submitLimits(userId, now);
        const same = db.prepare("SELECT status FROM rule_submissions WHERE user_id=? AND content_hash=? AND status IN ('submitted','in_review','accepted')").get(userId, checkedPackage.contentHash);
        if (same) throw fail(same.status === 'accepted' ? '这份规则包已被采纳为官方规则包，无需重复投稿' : '这份规则包已经投稿、正在等待审核', 409, 'E_SUBMISSION_DUPLICATE');
        const id = randomUUID();
        const report = checkedPackage.report;
        db.prepare(`INSERT INTO rule_submissions(id,user_id,package_id,version,name,content,content_hash,computation_digest,description,official_institution_id,proposed_institution,status,report,checked_at,created,updated)
          VALUES(?,?,?,?,?,?,?,?,?,?,?,'submitted',?,?,?,?)`).run(id, userId, checkedPackage.id, checkedPackage.version, report.package?.name ?? '', checkedPackage.canonical, checkedPackage.contentHash,
          report.package?.computationDigest ?? '', description, where.officialInstitutionId, where.proposedInstitution, JSON.stringify(report), now, now, now);
        event(id, 'submit', 'submitter', '', now);
        return mineSummary(row(id));
      });
    },
    mine(userId) {
      rate(`rule-submission-read:${userId}`, limit.reads);
      return {
        format: 'ttm-rule-submissions-v1',
        rows: db.prepare('SELECT * FROM rule_submissions WHERE user_id=? ORDER BY created DESC').all(userId).map(mineSummary),
        institutions: db.prepare("SELECT id,name FROM official_institutions WHERE status='active' ORDER BY name").all().map(r => ({id: r.id, name: r.name})),
        limits: {pending: limit.pending, perDay: limit.perDay, total: limit.total},
      };
    },
    // 投稿者在客户端看到审核结果后标记已读（结果通知只在软件内显示）。
    markSeen(userId, id, input) {
      allowedKeys(input, []);
      rate(`rule-submission-read:${userId}`, limit.reads);
      return transaction(() => {
        const sub = row(id);
        if (sub.user_id !== userId) throw fail('投稿不存在', 404, 'E_SUBMISSION_NOT_FOUND');
        if (sub.decided_at != null && (sub.seen_at == null || sub.seen_at < sub.decided_at)) db.prepare('UPDATE rule_submissions SET seen_at=? WHERE id=?').run(clock(), sub.id);
        return mineSummary(row(id));
      });
    },
    // 投稿者撤回：只能撤回待审核或审核中的投稿；结案后不能再改，腾出同时待处理的名额。
    // 管理员同时在发布时，发布事务会核对投稿仍在审核中，先提交的一方生效。
    withdraw(userId, id, input) {
      allowedKeys(input, []);
      rate(`rule-submission-read:${userId}`, limit.reads);
      return transaction(() => {
        const sub = row(id);
        if (sub.user_id !== userId) throw fail('投稿不存在', 404, 'E_SUBMISSION_NOT_FOUND');
        requireStatus(sub, openStatuses, '撤回');
        const now = clock();
        const removed = removeDraft(sub);
        db.prepare("UPDATE rule_submissions SET status='withdrawn',decided_at=?,seen_at=?,updated=? WHERE id=?").run(now, now, now, sub.id);
        event(sub.id, 'withdraw', 'submitter', removed, now);
        return mineSummary(row(id));
      });
    },

    // ------------------------------------------------------------ 后台
    adminList({q = '', status = '', page = 1} = {}) {
      const query = String(q ?? '').slice(0, 100).trim();
      const filter = status === 'open' ? openStatuses : submissionStatuses.includes(status) ? [status] : submissionStatuses;
      const where = `WHERE s.status IN (${filter.map(() => '?').join(',')}) AND (?='' OR s.id=? OR instr(s.package_id,?)>0 OR instr(s.name,?)>0 OR instr(coalesce(p.phone,''),?)>0 OR instr(coalesce(p.real_name,''),?)>0 OR s.user_id=? OR s.official_package_id=?)`;
      const args = [...filter, query, query, query, query, query, query, query, query];
      const offset = (Math.max(1, Math.min(100000, Math.floor(Number(page) || 1))) - 1) * 50;
      return {
        total: db.prepare(`SELECT count(*) n FROM rule_submissions s LEFT JOIN account_profiles p ON p.user_id=s.user_id ${where}`).get(...args).n,
        rows: db.prepare(`SELECT s.*,p.real_name,p.phone FROM rule_submissions s LEFT JOIN account_profiles p ON p.user_id=s.user_id ${where} ORDER BY s.created DESC LIMIT 50 OFFSET ?`).all(...args, offset).map(adminSummary),
      };
    },
    adminDetail(id) {
      const sub = adminRow(id);
      let official = null;
      if (sub.official_package_id) {
        try { official = catalog.getPackage({id: sub.official_package_id, version: sub.official_version}); }
        catch (error) { if (error.status !== 404) throw error; official = {missing: true, id: sub.official_package_id, version: sub.official_version}; }
      }
      return {
        ...adminSummary(sub), content: sub.content, computationDigest: sub.computation_digest,
        report: JSON.parse(sub.report), official,
        events: db.prepare('SELECT action,actor,note,created FROM rule_submission_events WHERE submission_id=? ORDER BY id').all(sub.id),
      };
    },
    // 开始审核：先用当前引擎重新执行投稿模式把关，再把状态改为审核中。
    async startReview(input, ctx) {
      const before = row(input.id);
      requireStatus(before, ['submitted'], '开始审核');
      const report = await gate(before.content);
      return transaction(() => {
        ctx.alive();
        const sub = row(input.id);
        requireStatus(sub, ['submitted'], '开始审核');
        const now = clock();
        db.prepare("UPDATE rule_submissions SET status='in_review',reviewer=?,report=?,checked_at=?,updated=? WHERE id=?").run(ctx.actor, JSON.stringify(report), now, now, sub.id);
        const note = report.accepted ? '投稿模式检查通过' : `投稿模式检查未通过（${report.problems.length} 个问题）`;
        event(sub.id, 'review', ctx.actor, note, now);
        ctx.audit('review-rule-submission', sub.id, `${sub.package_id}@${sub.version}；${note}`);
        return {...adminSummary(adminRow(sub.id)), report};
      });
    },
    async recheck(input, ctx) {
      requireStatus(row(input.id), openStatuses, '重新检查');
      const report = await gate(row(input.id).content);
      return transaction(() => {
        ctx.alive();
        const sub = row(input.id);
        requireStatus(sub, openStatuses, '重新检查');
        const now = clock();
        db.prepare('UPDATE rule_submissions SET report=?,checked_at=?,updated=? WHERE id=?').run(JSON.stringify(report), now, now, sub.id);
        const note = report.accepted ? '投稿模式检查通过' : `投稿模式检查未通过（${report.problems.length} 个问题）`;
        event(sub.id, 'recheck', ctx.actor, note, now);
        ctx.audit('recheck-rule-submission', sub.id, note);
        return {report};
      });
    },
    // 试算器：用投稿内容按任意阶段试算（复用官方试算器，不写库）。
    trial(input) {
      if (!trialStages.includes(input.stage)) throw fail(`试算阶段无效，可选：${trialStages.join('、')}`);
      return catalog.trial({text: row(input.id).content, stage: input.stage, input: input.input, params: input.params ?? null});
    },
    // 生成官方草稿：换成新的官方 id（source 改为 official，可改版本号与名称）后交给「规则包」的保存草稿流程
    // （官方模式检查、草稿与操作日志同一事务）；草稿保存的同一事务内把草稿挂到投稿上。
    async prepare(input, ctx) {
      const sub = row(input.id);
      requireStatus(sub, ['in_review'], '生成官方草稿');
      if (typeof input.packageId !== 'string' || input.packageId.length > 128 || !officialIdPattern.test(input.packageId)) throw fail('官方规则包 ID 必须以 official. 开头，例如 official.机构.规则名（字母、数字、下划线、连字符）');
      const version = input.version == null || input.version === '' ? sub.version : input.version;
      if (typeof version !== 'string' || !versionPattern.test(version)) throw fail('版本号格式应为 主.次.修，例如 1.0.0');
      const name = input.name == null || input.name === '' ? null : line(input.name, '规则包名称', 100);
      const notes = input.notes == null || input.notes === '' ? '' : line(input.notes, '版本说明', 2000);
      // 不选已有机构：只有投稿建议了新机构时允许，草稿暂不挂机构，采纳时勾选新建（同一事务）。
      const pending = input.officialInstitutionId == null || input.officialInstitutionId === '';
      if (pending && !sub.proposed_institution) throw fail('请选择官方机构');
      assertPreparable(sub.id, input.packageId, version);
      const text = rewriteOfficialIdentity(sub.content, {id: input.packageId, version, name});
      const replace = sub.official_package_id && (sub.official_package_id !== input.packageId || sub.official_version !== version)
        ? {id: sub.official_package_id, version: sub.official_version} : undefined;
      const result = await catalog.saveDraft({officialInstitutionId: pending ? null : input.officialInstitutionId, text, notes: notes || `来自投稿 ${sub.id}`, ...(replace ? {replace} : {})}, {
        ...ctx,
        pendingInstitution: pending,
        alive: () => { ctx.alive(); assertPreparable(sub.id, input.packageId, version); },
        audit: (action, auditTarget, note) => {
          ctx.audit(action, auditTarget, note);
          if (action !== 'save-rule-draft') return;
          const now = clock();
          db.prepare('UPDATE rule_submissions SET official_package_id=?,official_version=?,updated=? WHERE id=?').run(input.packageId, version, now, sub.id);
          const summary = `官方草稿 ${input.packageId}@${version}${pending ? `（所属机构待采纳时新建：「${sub.proposed_institution}」）` : ''}；${note}`;
          event(sub.id, 'prepare', ctx.actor, summary, now);
          ctx.audit('prepare-rule-submission', sub.id, summary);
        },
      });
      return {...result, submission: adminSummary(adminRow(sub.id))};
    },
    // 采纳：发布挂在投稿上的官方草稿（官方规则包原有发布流程：重新检查、规范化、签名、自检验签），
    // 发布与投稿状态、操作日志在同一事务提交。草稿已在「规则包」页单独发布时，只记录采纳。
    // 草稿暂无机构（投稿建议了新机构）时必须勾选 createInstitution：在发布事务开头用原有的新建机构函数
    // 建立机构并挂到草稿上，与发布、采纳、操作日志一起提交或一起回滚。
    async accept(input, ctx) {
      const sub = assertAcceptable(input.id);
      const draft = db.prepare('SELECT status,official_institution_id FROM rule_packages WHERE id=? AND version=?').get(sub.official_package_id, sub.official_version);
      if (!draft) throw fail('挂在投稿上的官方草稿已不存在（可能在「规则包」页删除或改了版本号），请重新生成官方草稿', 409, 'E_SUBMISSION_NO_DRAFT');
      if (draft.status === 'retired') throw fail('该官方规则包版本已下架，不能用于采纳', 409, 'E_SUBMISSION_STATE');
      if (input.createInstitution != null && typeof input.createInstitution !== 'boolean') throw fail('「同时新建建议的官方机构」设置无效');
      const pendingInstitution = draft.status === 'draft' && draft.official_institution_id == null;
      if (input.createInstitution && !pendingInstitution) throw fail('该官方草稿已属于官方机构，不需要新建机构；如需改为新机构，请重新生成官方草稿并选择「建议新增的机构」');
      if (pendingInstitution && !input.createInstitution)
        throw fail(`投稿建议新增的官方机构「${sub.proposed_institution}」还不存在：请勾选「同时新建建议的官方机构」后采纳，或先在「官方机构」页新增该机构，再重新生成官方草稿并选择它`, 409, 'E_SUBMISSION_NO_INSTITUTION');
      let newInstitution = null;
      if (pendingInstitution) {
        const name = input.institutionName == null || input.institutionName === '' ? sub.proposed_institution : input.institutionName;
        newInstitution = {name, ...(input.institutionId ? {id: input.institutionId} : {}), showInReviews: input.showInReviews ?? false};
        // 发布要先花时间做检查与签名：名称、ID 明显冲突时提前说明；事务内由新建机构函数再次检查。
        institutions.assertNameFree(line(name, '机构名称', 80, 'NFKC'), null);
        if (typeof newInstitution.showInReviews !== 'boolean') throw fail('评价目录设置无效');
        if (newInstitution.id && (typeof newInstitution.id !== 'string' || !/^[a-z][a-z0-9-]{1,39}$/.test(newInstitution.id))) throw fail('机构 ID 需2至40位小写字母、数字或连字符，以字母开头');
        if (newInstitution.id && db.prepare('SELECT 1 FROM official_institutions WHERE id=?').get(newInstitution.id)) throw fail('机构 ID 已存在', 409);
      }
      if (draft.status === 'published') {
        return transaction(() => {
          ctx.alive();
          const current = assertAcceptable(sub.id);
          markAccepted(current, ctx, '该版本已在「规则包」页发布', clock());
          return {submission: adminSummary(adminRow(sub.id))};
        });
      }
      let created = null;
      const published = await catalog.publish({id: sub.official_package_id, version: sub.official_version, updatePolicy: input.updatePolicy, note: input.note}, {
        ...ctx,
        alive: () => {
          ctx.alive();
          const current = assertAcceptable(sub.id);
          if (current.official_package_id !== sub.official_package_id || current.official_version !== sub.official_version) throw fail('投稿挂的官方草稿已变化，请刷新后重试', 409, 'E_SUBMISSION_STATE');
          const owner = db.prepare("SELECT official_institution_id FROM rule_packages WHERE id=? AND version=? AND status='draft'").get(sub.official_package_id, sub.official_version);
          if (!newInstitution || created || owner?.official_institution_id != null) return;
          created = institutions.createInstitution(newInstitution, {actor: ctx.actor, audit: ctx.audit, alive: ctx.alive});
          db.prepare("UPDATE rule_packages SET official_institution_id=? WHERE id=? AND version=? AND status='draft'").run(created.id, sub.official_package_id, sub.official_version);
        },
        audit: (action, auditTarget, note) => {
          ctx.audit(action, auditTarget, note);
          if (action !== 'publish-rule-package') return;
          const how = input.updatePolicy === 'required' ? '必须更新' : '可选更新';
          markAccepted(row(sub.id), ctx, created ? `${how}；新建官方机构「${created.name}」（${created.id}）` : how, clock());
        },
      });
      return {...published, submission: adminSummary(adminRow(sub.id))};
    },
    // 驳回：原因投稿者可见；挂在投稿上、仍是草稿的官方版本一并删除。
    reject(input, ctx) {
      const reason = paragraph(input.reason, '驳回原因', 500);
      return transaction(() => {
        ctx.alive();
        const sub = row(input.id);
        requireStatus(sub, openStatuses, '驳回');
        const now = clock();
        const removed = removeDraft(sub);
        const note = removed ? `${reason}；${removed}` : reason;
        db.prepare("UPDATE rule_submissions SET status='rejected',reject_reason=?,reviewer=?,decided_at=?,updated=? WHERE id=?").run(reason, ctx.actor, now, now, sub.id);
        event(sub.id, 'reject', ctx.actor, note, now);
        ctx.audit('reject-rule-submission', sub.id, note);
        return adminSummary(adminRow(sub.id));
      });
    },
  };
}

// 客户端接口（server.mjs 在登录校验与通用限流之后调用）；返回 undefined 表示不是本模块的路径。
// body(maximum)：带登录复核的请求体读取（server.mjs 的 authenticatedBody）。
export function createRuleSubmissionRoutes(submissions) {
  return async ({path, method, userId, body}) => {
    const match = /^\/v1\/rule-submissions(?:\/([^/]{1,64})\/(seen|withdraw))?$/.exec(path);
    if (!match) return undefined;
    const [, id, action] = match;
    if (!id && method === 'GET') return {status: 200, body: submissions.mine(userId)};
    if (!id && method === 'POST') return {status: 201, body: await submissions.submit(userId, await body(1024 * 1024))};
    if (id && action === 'seen' && method === 'POST') return {status: 200, body: submissions.markSeen(userId, id, await body(4096))};
    if (id && action === 'withdraw' && method === 'POST') return {status: 200, body: submissions.withdraw(userId, id, await body(4096))};
    throw fail('接口不存在', 404);
  };
}

// 后台接口 /admin/api/rules/submissions*（admin-web.mjs 在规则路由之前调用；登录、CSRF、来源检查由 admin-web.mjs 完成）。
export function createRuleSubmissionAdminRoutes(submissions) {
  const reads = {
    'submissions': url => submissions.adminList({q: url.searchParams.get('q') ?? '', status: url.searchParams.get('status') ?? '', page: url.searchParams.get('page')}),
    'submissions/detail': url => submissions.adminDetail(url.searchParams.get('id')),
  };
  const writes = {
    'submissions/review': (input, ctx) => submissions.startReview(input, ctx),
    'submissions/recheck': (input, ctx) => submissions.recheck(input, ctx),
    'submissions/trial': input => submissions.trial(input),
    'submissions/prepare': (input, ctx) => submissions.prepare(input, ctx),
    'submissions/accept': (input, ctx) => submissions.accept(input, ctx),
    'submissions/reject': (input, ctx) => submissions.reject(input, ctx),
  };
  return async ({path, method, url, body, ctx}) => {
    if (path !== '/admin/api/rules/submissions' && !path.startsWith('/admin/api/rules/submissions/')) return undefined;
    if (!submissions) throw fail('投稿审核未启用', 404);
    const name = path.slice('/admin/api/rules/'.length);
    if (method === 'GET' && reads[name]) return reads[name](url);
    if (method === 'POST' && writes[name]) return writes[name](await body(), ctx);
    throw fail('接口不存在', 404);
  };
}
