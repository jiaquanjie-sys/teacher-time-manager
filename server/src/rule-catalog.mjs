import {createHash, randomBytes} from 'node:crypto';
import {institutionNameKey} from './rule-catalog-store.mjs';
import {ensureReviewInstitutions} from './reviews.mjs';
import {createRuleVerifier, prepareOfficialReleaseAsync} from './rule-signing.mjs';

// 官方机构与官方规则包：后台管理（草稿 → 发布 → 下架、补签、必须更新分配）与客户端目录。
// 规则包只在服务器引擎中检查与试算；金额由规则包决定，这里不计算、不改写任何金额。
const fail = (message, status = 400, code) => Object.assign(new Error(message), {status, code});
const sha256 = text => createHash('sha256').update(text, 'utf8').digest('hex');
export const maxRulePackageBytes = 256 * 1024;
const packageIdPattern = /^official(\.[A-Za-z0-9][A-Za-z0-9_-]*)+$/;
const versionPattern = /^(0|[1-9]\d{0,8})\.(0|[1-9]\d{0,8})\.(0|[1-9]\d{0,8})$/;
const institutionIdPattern = /^[a-z][a-z0-9-]{1,39}$/;
const keyIdPattern = /^ed25519:[0-9a-f]{16}$/;
const trialStages = ['session', 'sessions', 'period', 'periodFor', 'obligations', 'month'];
const revisionTables = ['institution_rule_revisions', 'salary_group_rule_revisions'];
export const catalogFormat = 'ttm-rule-catalog-v1';

export function compareVersions(a, b) {
  const x = a.split('.').map(Number), y = b.split('.').map(Number);
  for (let i = 0; i < 3; i++) if (x[i] !== y[i]) return x[i] < y[i] ? -1 : 1;
  return 0;
}
// 必须更新的生效月按服务器时间（北京时间）的分配月份确定（D16）。
export const assignmentMonth = ms => new Date(ms + 8 * 3600000).toISOString().slice(0, 7);

function text(value, label, max) {
  if (typeof value !== 'string') throw fail(`请填写${label}`);
  const cleaned = value.normalize('NFKC').trim().replace(/\s+/g, ' ');
  if (!cleaned || cleaned.length > max) throw fail(`${label}需1至${max}字`);
  return cleaned;
}
const reason = (value, label = '原因') => text(value, label, 200);
const packageKey = input => {
  if (typeof input?.id !== 'string' || !packageIdPattern.test(input.id) || typeof input.version !== 'string' || !versionPattern.test(input.version)) throw fail('规则包 ID 或版本号无效');
  return {id: input.id, version: input.version};
};
const target = ({id, version}) => `${id}@${version}`;
const packageName = content => { try { const value = JSON.parse(content); return typeof value?.name === 'string' ? value.name : ''; } catch { return ''; } };

export function createRuleCatalog({db, clock = Date.now, engine, signer = null, signerError = null}) {
  const transaction = action => {
    db.exec('BEGIN IMMEDIATE');
    try { const result = action(); db.exec('COMMIT'); return result; }
    catch (error) { db.exec('ROLLBACK'); throw error; }
  };
  const request = payload => {
    if (!engine) throw fail('计薪引擎未启用', 503, 'E_ENGINE');
    return engine.request(payload);
  };
  const revokedKeyIds = () => db.prepare('SELECT key_id FROM rule_signing_key_revocations ORDER BY revoked_at,key_id').all().map(r => r.key_id);
  const packageRow = ({id, version}) => db.prepare('SELECT * FROM rule_packages WHERE id=? AND version=?').get(id, version);
  const requireRow = key => packageRow(key) ?? (() => { throw fail('规则包版本不存在', 404); })();
  function allSignatures(row) {
    return [{keyId: row.signing_key_id, signature: row.signature},
      ...db.prepare('SELECT key_id keyId,signature FROM rule_package_signatures WHERE package_id=? AND version=? ORDER BY created,key_id').all(row.id, row.version)];
  }
  const validSignatures = (row, revoked = new Set(revokedKeyIds())) => allSignatures(row).filter(s => !revoked.has(s.keyId));
  function previousVersion(id, version) {
    const rows = db.prepare("SELECT version,content FROM rule_packages WHERE id=? AND status<>'draft'").all(id).filter(r => r.version !== version);
    rows.sort((a, b) => compareVersions(b.version, a.version));
    return rows[0] ?? null;
  }
  function usableSigner() {
    if (!signer) throw fail(signerError ?? '服务器尚未配置规则签名密钥（TTM_RULE_SIGNING_KEY_FILE），不能发布或补签官方规则包。生产密钥需由部署人员离线生成并配置，见 server/README-admin.md「规则签名密钥」', 409, 'E_SIGNING_KEY_MISSING');
    if (db.prepare('SELECT 1 FROM rule_signing_key_revocations WHERE key_id=?').get(signer.keyId)) throw fail(`当前配置的签名密钥 ${signer.keyId} 已作废，请更换密钥后再发布或补签`, 409, 'E_SIGNING_KEY_REVOKED');
    return signer;
  }
  const selfVerifier = () => createRuleVerifier({trustedKeys: [{publicKey: signer.publicKey, status: 'active'}]});

  // 引用了某个官方规则包（任意版本）的账号：逐条同步记录、整包快照（未启用逐条同步的账号）与已有分配。
  function referencingAccounts(packageId) {
    const tables = revisionTables.map(t => `SELECT 1 FROM json_each(s.payload,'$.tables.${t}') e WHERE json_extract(e.value,'$.package_id')=?1`).join(' UNION ALL ');
    return db.prepare(`SELECT user_id FROM sync_records WHERE table_name IN ('${revisionTables.join("','")}') AND payload IS NOT NULL AND json_extract(payload,'$.package_id')=?1
      UNION SELECT user_id FROM account_rule_assignments WHERE package_id=?1
      UNION SELECT s.user_id FROM snapshots s WHERE NOT EXISTS(SELECT 1 FROM sync_accounts a WHERE a.user_id=s.user_id) AND instr(s.payload,?2)>0 AND EXISTS(${tables})`)
      .all(packageId, JSON.stringify(packageId)).map(r => r.user_id);
  }
  // 某账号引用过的官方规则包 ID（任意版本）。
  function accountPackageIds(userId) {
    const snapshot = revisionTables.map(t => `SELECT json_extract(e.value,'$.package_id') p FROM snapshots s,json_each(s.payload,'$.tables.${t}') e WHERE s.user_id=?1 AND NOT EXISTS(SELECT 1 FROM sync_accounts a WHERE a.user_id=s.user_id)`).join(' UNION ');
    return new Set(db.prepare(`SELECT json_extract(payload,'$.package_id') p FROM sync_records WHERE user_id=?1 AND table_name IN ('${revisionTables.join("','")}') AND payload IS NOT NULL
      UNION SELECT package_id FROM account_rule_assignments WHERE user_id=?1 UNION ${snapshot}`).all(userId).map(r => r.p));
  }
  // 使用状态只按账号已同步到服务器的框架资料判断：每个机构 / 计薪组取最新一条官方规则修订，
  // 机构 calc_mode 为 rules、机构 / 计薪组与账号的 rule_migration_state 都不是回退或暂留旧算法，才算「正在使用」。
  const inactiveStates = new Set(['rolled_back', 'partial_rollback', 'legacy_retained']);
  function accountUsage(userId) {
    const {tables} = frameworkRows(userId, [...revisionTables, 'salary_institutions', 'rule_migration_state']);
    const states = new Map(tables.rule_migration_state.map(s => [`${s.scope_type}:${s.scope_id ?? ''}`, s.status]));
    const calcMode = new Map(tables.salary_institutions.map(i => [i.id, i.calc_mode ?? 'legacy']));
    const level = new Map();
    const mark = (key, value) => level.set(key, Math.max(level.get(key) ?? 0, value));
    const latest = new Map();
    for (const [table, scope, field] of [['institution_rule_revisions', 'institution', 'institution_id'], ['salary_group_rule_revisions', 'group', 'group_id']]) {
      for (const row of tables[table]) {
        if (row.package_source !== 'official') continue;
        mark(`${row.package_id}@${row.version}`, 1);
        const owner = `${scope}:${row[field]}`;
        const previous = latest.get(owner)?.row;
        if (!previous || String(row.created_at).localeCompare(String(previous.created_at)) > 0 || (row.created_at === previous.created_at && String(row.id) > String(previous.id))) latest.set(owner, {row, owner, scope, id: row[field]});
      }
    }
    const accountActive = states.get('account:') !== 'rolled_back';
    for (const {row, owner, scope, id} of latest.values()) {
      const active = accountActive && !inactiveStates.has(states.get(owner)) && (scope === 'group' || calcMode.get(id) === 'rules');
      mark(`${row.package_id}@${row.version}`, active ? 3 : 2);
    }
    return level;
  }
  function usageCounts() {
    const accounts = db.prepare(`SELECT DISTINCT user_id FROM sync_records WHERE table_name IN ('${revisionTables.join("','")}') AND payload IS NOT NULL AND json_extract(payload,'$.package_source')='official'
      UNION SELECT s.user_id FROM snapshots s WHERE NOT EXISTS(SELECT 1 FROM sync_accounts a WHERE a.user_id=s.user_id) AND instr(s.payload,'"official.')>0`).all().map(r => r.user_id);
    const counts = new Map();
    for (const userId of accounts) {
      for (const [key, value] of accountUsage(userId)) {
        const item = counts.get(key) ?? {active: 0, inactive: 0, total: 0};
        item.total++;
        if (value === 3) item.active++; else if (value === 2) item.inactive++;
        counts.set(key, item);
      }
    }
    return counts;
  }
  const insertAssignment = (userId, row, month, now) => Number(db.prepare('INSERT OR IGNORE INTO account_rule_assignments(user_id,package_id,version,effective_month,assigned_at) VALUES(?,?,?,?,?)').run(userId, row.id, row.version, month, now).changes);
  // 必须更新自动分配：账号在发布后第一次读取目录、规则包或分配时，为它引用过的规则包写入一次生效月
  // （当时的北京时间月份），之后不再改变；同一账号的其他设备读到同一行。
  function ensureAccountAssignments(userId) {
    const pending = db.prepare(`SELECT p.id,p.version FROM rule_packages p WHERE p.status='published' AND p.update_policy='required'
      AND NOT EXISTS(SELECT 1 FROM account_rule_assignments a WHERE a.user_id=? AND a.package_id=p.id AND a.version=p.version)`).all(userId);
    if (!pending.length) return 0;
    const referenced = accountPackageIds(userId);
    const due = pending.filter(row => referenced.has(row.id));
    if (!due.length) return 0;
    return transaction(() => {
      const now = clock();
      return due.reduce((sum, row) => sum + insertAssignment(userId, row, assignmentMonth(now), now), 0);
    });
  }
  // 后台手动分配（覆盖自动分配的时机）：为当前已引用该规则包、尚未分配的账号写入本月；已有分配不变。
  function assignRequired(row, now) {
    const effectiveMonth = assignmentMonth(now);
    let assigned = 0;
    for (const userId of referencingAccounts(row.id)) assigned += insertAssignment(userId, row, effectiveMonth, now);
    return {assigned, effectiveMonth};
  }
  function frameworkRows(userId, tables) {
    const result = Object.fromEntries(tables.map(t => [t, []]));
    if (db.prepare('SELECT 1 FROM sync_accounts WHERE user_id=?1 UNION ALL SELECT 1 FROM sync_records WHERE user_id=?1 LIMIT 1').get(userId)) {
      for (const r of db.prepare(`SELECT table_name,payload FROM sync_records WHERE user_id=? AND payload IS NOT NULL AND table_name IN (${tables.map(() => '?').join(',')}) ORDER BY table_name,record_key`).all(userId, ...tables)) result[r.table_name].push(JSON.parse(r.payload));
      return {source: 'record-sync', tables: result};
    }
    const snapshot = db.prepare('SELECT payload FROM snapshots WHERE user_id=?').get(userId);
    if (!snapshot) return {source: 'none', tables: result};
    const pack = JSON.parse(snapshot.payload);
    for (const t of tables) if (Array.isArray(pack.tables?.[t])) result[t] = pack.tables[t];
    return {source: 'snapshot', tables: result};
  }
  const event = (row, action, note, actor, now) => db.prepare('INSERT INTO rule_package_events(package_id,version,action,reason,actor,created) VALUES(?,?,?,?,?,?)').run(row.id, row.version, action, note, actor, now);
  function saveCheck(id, version, report, now) {
    db.prepare('INSERT INTO rule_package_checks VALUES(?,?,?,?,?) ON CONFLICT(package_id,version) DO UPDATE SET accepted=excluded.accepted,report=excluded.report,checked_at=excluded.checked_at')
      .run(id, version, report.accepted ? 1 : 0, JSON.stringify(report), now);
  }
  async function gate(content, previous) {
    const response = await request({op: 'gate', package: content, input: {mode: 'official', channel: 'admin', ...(previous ? {previous: previous.content} : {})}});
    if (!response.ok) throw fail(response.error.aiText ?? response.error.message, 400, response.error.code);
    return response.result;
  }
  function packageSummary(row, extra = {}) {
    return {
      id: row.id, version: row.version, officialInstitutionId: row.official_institution_id, name: packageName(row.content),
      language: row.language, contentHash: row.content_hash, updatePolicy: row.update_policy, status: row.status,
      publishedAt: row.published_at, retiredAt: row.retired_at, ...extra,
    };
  }

  return {
    signingStatus() {
      const revoked = revokedKeyIds();
      return {
        configured: !!signer, keyId: signer?.keyId ?? null, publicKey: signer?.publicKey ?? null,
        revoked: !!signer && revoked.includes(signer.keyId), error: signer ? null : signerError,
        revocations: db.prepare('SELECT key_id keyId,reason,revoked_at revokedAt,revoked_by revokedBy FROM rule_signing_key_revocations ORDER BY revoked_at DESC').all(),
      };
    },

    listInstitutions() {
      return db.prepare(`SELECT o.id,o.name,o.status,o.show_in_reviews showInReviews,o.created,o.updated,
        (SELECT json_group_array(name_key) FROM official_institution_aliases a WHERE a.official_institution_id=o.id) aliases,
        (SELECT count(*) FROM rule_packages p WHERE p.official_institution_id=o.id AND p.status='published') published,
        (SELECT count(*) FROM rule_packages p WHERE p.official_institution_id=o.id) packages
        FROM official_institutions o ORDER BY o.name`).all().map(r => ({...r, showInReviews: !!r.showInReviews, aliases: JSON.parse(r.aliases)}));
    },
    createInstitution(input, {actor, audit, alive}) {
      const name = text(input.name, '机构名称', 80);
      const id = input.id == null || input.id === '' ? `inst-${randomBytes(4).toString('hex')}` : input.id;
      if (typeof id !== 'string' || !institutionIdPattern.test(id)) throw fail('机构 ID 需2至40位小写字母、数字或连字符，以字母开头');
      if (typeof (input.showInReviews ?? false) !== 'boolean') throw fail('评价目录设置无效');
      return transaction(() => {
        alive();
        this.assertNameFree(name, null);
        if (db.prepare('SELECT 1 FROM official_institutions WHERE id=?').get(id)) throw fail('机构 ID 已存在', 409);
        const now = clock();
        db.prepare("INSERT INTO official_institutions(id,name,status,show_in_reviews,created,updated) VALUES(?,?,'active',?,?,?)").run(id, name, input.showInReviews ? 1 : 0, now, now);
        ensureReviewInstitutions(db);
        audit('create-official-institution', id, `${name}${input.showInReviews ? '；进入评价目录' : ''}`);
        return {id, name};
      });
    },
    assertNameFree(name, selfId) {
      const key = institutionNameKey(name);
      const other = db.prepare('SELECT id,name FROM official_institutions').all().find(o => o.id !== selfId && institutionNameKey(o.name) === key);
      if (other) throw fail(`已有同名官方机构「${other.name}」`, 409);
      const alias = db.prepare('SELECT o.name FROM official_institution_aliases a JOIN official_institutions o ON o.id=a.official_institution_id WHERE a.name_key=? AND o.id<>?').get(key, selfId ?? '');
      if (alias) throw fail(`该名称是官方机构「${alias.name}」的曾用名或别名，不能用于其他机构`, 409);
    },
    updateInstitution(input, {audit, alive}) {
      if (typeof input.id !== 'string') throw fail('机构不存在', 404);
      const note = reason(input.note, '操作原因');
      return transaction(() => {
        alive();
        const row = db.prepare('SELECT * FROM official_institutions WHERE id=?').get(input.id);
        if (!row) throw fail('机构不存在', 404);
        const changes = [];
        const now = clock();
        let name = row.name, status = row.status, show = row.show_in_reviews;
        if (input.name != null) {
          name = text(input.name, '机构名称', 80);
          if (name !== row.name) {
            this.assertNameFree(name, row.id);
            db.prepare('INSERT OR IGNORE INTO official_institution_aliases VALUES(?,?,?)').run(institutionNameKey(row.name), row.id, now);
            changes.push(`改名「${row.name}」→「${name}」`);
          }
        }
        if (input.status != null) {
          if (!['active', 'retired'].includes(input.status)) throw fail('机构状态无效');
          if (input.status !== row.status) { status = input.status; changes.push(status === 'active' ? '启用' : '停用'); }
        }
        if (input.showInReviews != null) {
          if (typeof input.showInReviews !== 'boolean') throw fail('评价目录设置无效');
          if (Number(input.showInReviews) !== row.show_in_reviews) { show = input.showInReviews ? 1 : 0; changes.push(show ? '进入评价目录' : '移出评价目录'); }
        }
        if (!changes.length) throw fail('没有需要保存的修改');
        db.prepare('UPDATE official_institutions SET name=?,status=?,show_in_reviews=?,updated=? WHERE id=?').run(name, status, show, now, row.id);
        ensureReviewInstitutions(db);
        audit('update-official-institution', row.id, `${changes.join('；')}；${note}`);
        return {id: row.id, name, status, showInReviews: !!show};
      });
    },

    listPackages() {
      const usage = usageCounts();
      return db.prepare(`SELECT p.*,o.name institution,c.accepted,c.checked_at,
        (SELECT count(*) FROM rule_package_signatures s WHERE s.package_id=p.id AND s.version=p.version) extraSignatures,
        (SELECT count(*) FROM account_rule_assignments a WHERE a.package_id=p.id AND a.version=p.version) assignments
        FROM rule_packages p LEFT JOIN official_institutions o ON o.id=p.official_institution_id LEFT JOIN rule_package_checks c ON c.package_id=p.id AND c.version=p.version
        ORDER BY o.name,p.id,p.created`).all().map(row => packageSummary(row, {
        institution: row.institution, notes: row.notes, created: row.created, signingKeyId: row.signing_key_id || null,
        checked: row.accepted == null ? null : {accepted: !!row.accepted, at: row.checked_at},
        signatures: row.status === 'draft' ? 0 : 1 + row.extraSignatures, assignments: row.assignments,
        usage: usage.get(`${row.id}@${row.version}`) ?? {active: 0, inactive: 0, total: 0},
      })).sort((a, b) => (a.institution ?? '').localeCompare(b.institution ?? '') || a.id.localeCompare(b.id) || compareVersions(b.version, a.version));
    },
    getPackage(input) {
      const row = requireRow(packageKey(input));
      const check = db.prepare('SELECT accepted,report,checked_at FROM rule_package_checks WHERE package_id=? AND version=?').get(row.id, row.version);
      const revoked = new Set(revokedKeyIds());
      return {
        ...packageSummary(row), notes: row.notes, content: row.content, created: row.created,
        usage: usageCounts().get(`${row.id}@${row.version}`) ?? {active: 0, inactive: 0, total: 0},
        check: check ? {accepted: !!check.accepted, at: check.checked_at, report: JSON.parse(check.report)} : null,
        signatures: row.status === 'draft' ? [] : allSignatures(row).map(s => ({...s, revoked: revoked.has(s.keyId)})),
        events: db.prepare('SELECT action,reason,actor,created FROM rule_package_events WHERE package_id=? AND version=? ORDER BY id').all(row.id, row.version),
        assignments: db.prepare('SELECT a.user_id userId,a.effective_month effectiveMonth,a.assigned_at assignedAt,p.real_name realName,p.phone FROM account_rule_assignments a LEFT JOIN account_profiles p ON p.user_id=a.user_id WHERE a.package_id=? AND a.version=? ORDER BY a.assigned_at LIMIT 200').all(row.id, row.version),
      };
    },
    // 保存草稿：用服务端引擎做格式与静态检查、测试与覆盖、中文回译（官方模式另含平台语义测试集与版本规则）。
    // pendingInstitution 只由投稿审核在服务器内部传入（后台请求体无法设置）：投稿建议的机构采纳时才新建，
    // 草稿暂不挂机构；这样的草稿在挂上机构之前不能发布（见 publish）。
    async saveDraft(input, {audit, alive, pendingInstitution = false}) {
      if (typeof input.text !== 'string' || !input.text.trim()) throw fail('请上传或粘贴规则包 JSON');
      if (Buffer.byteLength(input.text, 'utf8') > maxRulePackageBytes) throw fail('规则包不能超过 256 KB', 413);
      const pending = pendingInstitution && (input.officialInstitutionId == null || input.officialInstitutionId === '');
      const institution = pending ? null : db.prepare('SELECT * FROM official_institutions WHERE id=?').get(input.officialInstitutionId ?? '');
      if (!pending && !institution) throw fail('请选择官方机构');
      if (!pending && institution.status !== 'active') throw fail('该官方机构已停用，不能新增规则包');
      const notes = input.notes == null || input.notes === '' ? '' : text(input.notes, '版本说明', 2000);
      // 版本规则需要上一版本：先按 JSON 读出 id 与版本，引擎的结论仍以把关结果为准。
      let declared = null;
      try { declared = JSON.parse(input.text); } catch {}
      const previous = typeof declared?.id === 'string' ? previousVersion(declared.id, declared.version) : null;
      const report = await gate(input.text, previous);
      const key = report.package ? {id: report.package.id, version: report.package.version} : null;
      if (!key) return {saved: false, report, message: '规则包无法加载，未保存。请按检查结果修改后重新提交'};
      if (!packageIdPattern.test(key.id)) return {saved: false, report, message: '官方规则包的 id 必须以 official. 开头，未保存'};
      return transaction(() => {
        alive();
        const now = clock();
        const existing = packageRow(key);
        if (existing && existing.status !== 'draft') throw fail('该版本已发布，内容不能修改；请提高版本号后保存为新版本', 409);
        db.prepare(`INSERT INTO rule_packages(id,version,official_institution_id,language,content,content_hash,signature,signing_key_id,status,update_policy,notes,created)
          VALUES(?,?,?,?,?,?,'','','draft','optional',?,?) ON CONFLICT(id,version) DO UPDATE SET official_institution_id=excluded.official_institution_id,
          language=excluded.language,content=excluded.content,content_hash=excluded.content_hash,notes=excluded.notes`)
          .run(key.id, key.version, institution?.id ?? null, report.package.language, input.text, report.package.contentHash, notes, now);
        saveCheck(key.id, key.version, report, now);
        const replaced = input.replace && (input.replace.id !== key.id || input.replace.version !== key.version) ? packageRow(packageKey(input.replace)) : null;
        if (replaced?.status === 'draft') db.prepare("DELETE FROM rule_packages WHERE id=? AND version=? AND status='draft'").run(replaced.id, replaced.version);
        audit('save-rule-draft', target(key), report.accepted ? '三道检查通过' : `检查未通过（${report.problems.length} 个问题）`);
        return {saved: true, ...key, accepted: report.accepted, report};
      });
    },
    deleteDraft(input, {audit, alive}) {
      const key = packageKey(input);
      return transaction(() => {
        alive();
        const row = requireRow(key);
        if (row.status !== 'draft') throw fail('已发布或已下架的版本不能删除', 409);
        db.prepare("DELETE FROM rule_packages WHERE id=? AND version=? AND status='draft'").run(key.id, key.version);
        audit('delete-rule-draft', target(key), '');
        return {ok: true};
      });
    },
    // 发布：重新跑完官方模式把关（含语义测试集与版本规则）→ 规范化 → 签名 → 自检验签 → 同一事务写入、分配、审计。
    async publish(input, {actor, audit, alive}) {
      const key = packageKey(input);
      if (!['optional', 'required'].includes(input.updatePolicy)) throw fail('请选择更新策略：可选更新或必须更新');
      const note = input.note == null || input.note === '' ? '' : reason(input.note, '发布说明');
      const keyForSigning = usableSigner();
      const draft = requireRow(key);
      if (draft.status !== 'draft') throw fail('该版本已发布，不能重复发布', 409);
      const institutionActive = row => db.prepare('SELECT status FROM official_institutions WHERE id=?').get(row.official_institution_id)?.status === 'active';
      // 草稿已有机构时先快速检查；以事务内的检查为准（投稿采纳可在事务开头的 alive() 中新建机构并挂到草稿上）。
      if (draft.official_institution_id != null && !institutionActive(draft)) throw fail('所属官方机构已停用，不能发布', 409);
      let release;
      try {
        release = await prepareOfficialReleaseAsync(request, draft.content, keyForSigning, {previous: previousVersion(key.id, key.version)?.content});
      } catch (error) {
        if (error.code !== 'E_GATE') throw error;
        transaction(() => { if (packageRow(key)?.status === 'draft') saveCheck(key.id, key.version, error.report, clock()); });
        throw fail(`规则包未通过发布检查，未发布：\n${error.message}`, 422, 'E_GATE');
      }
      if (release.id !== key.id || release.version !== key.version) throw fail('规则包内容中的 id 或版本与草稿不一致', 409);
      selfVerifier().verify({packageId: release.id, version: release.version, contentHash: release.content_hash, signatures: [{keyId: release.signing_key_id, signature: release.signature}]});
      return transaction(() => {
        alive();
        const current = packageRow(key);
        if (current?.status !== 'draft' || current.content !== draft.content) throw fail('草稿在检查期间被修改或已发布，请刷新后重新发布', 409);
        if (!institutionActive(current)) throw fail(current.official_institution_id == null ? '该草稿还没有所属的官方机构，不能发布' : '所属官方机构已停用，不能发布', 409);
        const now = clock();
        db.prepare(`UPDATE rule_packages SET content=?,content_hash=?,language=?,signature=?,signing_key_id=?,update_policy=?,status='published',published_at=? WHERE id=? AND version=? AND status='draft'`)
          .run(release.content, release.content_hash, release.language, release.signature, release.signing_key_id, input.updatePolicy, now, key.id, key.version);
        saveCheck(key.id, key.version, release.report, now);
        event(key, 'publish', `${input.updatePolicy}${note ? `；${note}` : ''}`, actor, now);
        audit('publish-rule-package', target(key), [input.updatePolicy === 'required' ? '必须更新（账号首次读取时自动分配生效月）' : '可选更新',
          `摘要 ${release.content_hash.slice(0, 12)}`, `密钥 ${release.signing_key_id}`, ...(note ? [note] : [])].join('；'));
        return {...key, contentHash: release.content_hash, signingKeyId: release.signing_key_id, updatePolicy: input.updatePolicy};
      });
    },
    // 必须更新的手动分配（可选）：不等账号首次读取，立即为已引用的账号写入本月；已有分配的生效月不变。
    assign(input, {actor, audit, alive}) {
      const key = packageKey(input);
      return transaction(() => {
        alive();
        const row = requireRow(key);
        if (row.status !== 'published' || row.update_policy !== 'required') throw fail('只有已发布的「必须更新」版本可以分配', 409);
        const now = clock();
        const result = assignRequired(row, now);
        event(row, 'assign', `手动分配 ${result.assigned} 个账号，生效月 ${result.effectiveMonth}`, actor, now);
        audit('assign-rule-package', target(key), `手动分配 ${result.assigned} 个账号，生效月 ${result.effectiveMonth}`);
        return result;
      });
    },
    retire(input, {actor, audit, alive}) {
      const key = packageKey(input);
      const note = reason(input.reason, '下架原因');
      return transaction(() => {
        alive();
        const row = requireRow(key);
        if (row.status !== 'published') throw fail(row.status === 'retired' ? '该版本已下架' : '草稿不需要下架，可直接删除', 409);
        const now = clock();
        db.prepare("UPDATE rule_packages SET status='retired',retired_at=? WHERE id=? AND version=? AND status='published'").run(now, key.id, key.version);
        event(row, 'retire', note, actor, now);
        audit('retire-rule-package', target(key), note);
        return {...key, status: 'retired', retiredAt: now};
      });
    },
    // D46：用当前密钥为已发布版本追加签名；内容、摘要与原签名不变。
    resign(input, {actor, audit, alive}) {
      const key = packageKey(input);
      const keyForSigning = usableSigner();
      return transaction(() => {
        alive();
        const row = requireRow(key);
        return this.appendSignature(row, keyForSigning, actor, audit);
      });
    },
    appendSignature(row, keyForSigning, actor, audit) {
      if (row.status === 'draft') throw fail('草稿没有签名，发布时自动签名', 409);
      if (allSignatures(row).some(s => s.keyId === keyForSigning.keyId)) throw fail(`${target(row)} 已有密钥 ${keyForSigning.keyId} 的签名`, 409);
      if (sha256(row.content) !== row.content_hash) throw fail(`${target(row)} 的内容与摘要不符，拒绝补签`, 500, 'E_INTEGRITY');
      const {keyId, signature} = keyForSigning.sign({packageId: row.id, version: row.version, contentHash: row.content_hash});
      selfVerifier().verify({packageId: row.id, version: row.version, contentHash: row.content_hash, signatures: [{keyId, signature}]});
      const now = clock();
      db.prepare('INSERT INTO rule_package_signatures VALUES(?,?,?,?,?,?)').run(row.id, row.version, keyId, signature, now, actor);
      event(row, 'resign', keyId, actor, now);
      audit('resign-rule-package', target(row), `追加密钥 ${keyId} 的签名`);
      return {id: row.id, version: row.version, keyId};
    },
    // 为所有已没有有效签名（签过的密钥全部作废）的已发布、已下架版本补签。
    resignAll({actor, audit, alive}) {
      const keyForSigning = usableSigner();
      return transaction(() => {
        alive();
        const revoked = new Set(revokedKeyIds());
        const rows = db.prepare("SELECT * FROM rule_packages WHERE status<>'draft' ORDER BY id,version").all().filter(row => !validSignatures(row, revoked).length);
        return {resigned: rows.map(row => this.appendSignature(row, keyForSigning, actor, audit))};
      });
    },
    revokeKey(input, {actor, audit, alive}) {
      if (typeof input.keyId !== 'string' || !keyIdPattern.test(input.keyId)) throw fail('密钥 ID 格式应为 ed25519:<16 位十六进制>');
      const note = reason(input.reason, '作废原因');
      return transaction(() => {
        alive();
        if (db.prepare('SELECT 1 FROM rule_signing_key_revocations WHERE key_id=?').get(input.keyId)) throw fail('该密钥已作废', 409);
        db.prepare('INSERT INTO rule_signing_key_revocations VALUES(?,?,?,?)').run(input.keyId, note, clock(), actor);
        const affected = db.prepare("SELECT * FROM rule_packages WHERE status<>'draft'").all().filter(row => !validSignatures(row).length).length;
        audit('revoke-rule-signing-key', input.keyId, `${note}；${affected} 个版本需要补签`);
        return {keyId: input.keyId, unsigned: affected};
      });
    },

    // 试算器：任意阶段，返回引擎原始明细（每节课、期间、合计）。
    async trial(input) {
      if (!trialStages.includes(input.stage)) throw fail(`试算阶段无效，可选：${trialStages.join('、')}`);
      if (!input.input || typeof input.input !== 'object' || Array.isArray(input.input)) throw fail('请填写试算输入 JSON 对象');
      if (input.params != null && (typeof input.params !== 'object' || Array.isArray(input.params))) throw fail('参数必须是 JSON 对象');
      let content;
      if (typeof input.text === 'string' && input.text.trim()) {
        if (Buffer.byteLength(input.text, 'utf8') > maxRulePackageBytes) throw fail('规则包不能超过 256 KB', 413);
        content = input.text;
      } else content = requireRow(packageKey(input)).content;
      const response = await request({op: 'trial', package: content, params: input.params ?? null, input: {stage: input.stage, input: input.input}});
      return response;
    },

    // 客户端目录（需登录）：官方机构 + 已发布（未下架）版本摘要 + 全部有效签名 + 作废名单。
    // 读取即触发该账号的必须更新自动分配。
    catalog(userId = null) {
      if (userId) ensureAccountAssignments(userId);
      const revoked = revokedKeyIds();
      const revokedSet = new Set(revoked);
      return {
        format: catalogFormat,
        institutions: db.prepare('SELECT id,name,status,show_in_reviews FROM official_institutions ORDER BY name').all()
          .map(r => ({id: r.id, name: r.name, status: r.status, showInReviews: !!r.show_in_reviews})),
        packages: db.prepare("SELECT * FROM rule_packages WHERE status='published' ORDER BY id,published_at").all()
          .map(row => packageSummary(row, {size: Buffer.byteLength(row.content, 'utf8'), signatures: validSignatures(row, revokedSet)}))
          .map(({status, retiredAt, ...rest}) => rest),
        revokedKeyIds: revoked,
      };
    },
    // 按版本号下载：已下架版本仍可获取（只是不在目录中）；草稿不公开。
    packageVersion(id, version, userId = null) {
      if (!packageIdPattern.test(id) || !versionPattern.test(version)) throw fail('规则包版本不存在', 404);
      const row = packageRow({id, version});
      if (!row || row.status === 'draft') throw fail('规则包版本不存在', 404);
      if (userId) ensureAccountAssignments(userId);
      return {...packageSummary(row, {content: row.content, signatures: validSignatures(row)}), revokedKeyIds: revokedKeyIds()};
    },
    ensureAccountAssignments,
    accountAssignments(userId) {
      ensureAccountAssignments(userId);
      return db.prepare('SELECT a.package_id packageId,a.version,a.effective_month effectiveMonth,a.assigned_at assignedAt,p.update_policy updatePolicy,p.status FROM account_rule_assignments a JOIN rule_packages p ON p.id=a.package_id AND p.version=a.version WHERE a.user_id=? ORDER BY a.assigned_at,a.package_id')
        .all(userId);
    },

    // 只读：账号已同步到服务器的框架资料（逐条同步记录优先，否则读整包快照）。
    resolveAccount(query) {
      const value = typeof query === 'string' ? query.trim() : '';
      if (!value || value.length > 254) throw fail('请输入账号 ID、手机号或邮箱');
      const row = db.prepare(`SELECT u.id,u.email,p.real_name realName,p.phone FROM users u LEFT JOIN account_profiles p ON p.user_id=u.id
        WHERE u.id=?1 OR u.email=?1 OR p.phone=?1 LIMIT 2`).all(value);
      if (row.length !== 1) throw fail(row.length ? '匹配到多个账号，请改用账号 ID' : '账号不存在', 404);
      const {email, ...account} = row[0];
      return {...account, email: email.endsWith('@phone.invalid') ? null : email};
    },
    frameworkRows,
    accountGroups(query) {
      const account = this.resolveAccount(query);
      const {source, tables} = this.frameworkRows(account.id, ['salary_calculation_groups', 'salary_group_membership_events', 'salary_group_rule_revisions', 'salary_group_rule_effective_events', 'salary_institutions']);
      const by = (rows, field, id) => rows.filter(r => r[field] === id).sort((a, b) => String(a.effective_from ?? a.created_at).localeCompare(String(b.effective_from ?? b.created_at)));
      const institutions = tables.salary_institutions.map(r => ({id: r.id, name: r.name, calculationGroupId: r.calculation_group_id ?? null, calcMode: r.calc_mode ?? 'legacy', officialInstitutionId: r.official_institution_id ?? null}));
      return {
        account, source, institutions,
        groups: tables.salary_calculation_groups.map(group => ({
          ...group,
          members: by(tables.salary_group_membership_events, 'group_id', group.id),
          revisions: by(tables.salary_group_rule_revisions, 'group_id', group.id),
          events: by(tables.salary_group_rule_effective_events, 'group_id', group.id),
          currentInstitutions: institutions.filter(i => i.calculationGroupId === group.id),
        })),
      };
    },
    // 账本追踪：按来源（源事件）聚合原记录、冲销与调整；可按来源 ID、规则修订、结果哈希、明细 ID 检索。
    accountLedger(query, filter = '') {
      const account = this.resolveAccount(query);
      const {source, tables} = this.frameworkRows(account.id, ['salary_ledger_entries', 'salary_period_records', 'institution_rule_revisions', 'salary_group_rule_revisions']);
      const needle = typeof filter === 'string' ? filter.trim().slice(0, 128) : '';
      const matches = row => !needle || ['id', 'source_id', 'revision_id', 'calculation_hash', 'output_hash', 'scope_id', 'period_key', 'line_id', 'reverses_entry_id'].some(f => String(row[f] ?? '').includes(needle));
      const entries = [...tables.salary_ledger_entries].sort((a, b) => String(a.created_at).localeCompare(String(b.created_at)) || String(a.id).localeCompare(String(b.id)));
      const reversedBy = new Map(entries.filter(e => e.reverses_entry_id).map(e => [e.reverses_entry_id, e.id]));
      const chains = new Map();
      for (const entry of entries) {
        const chainKey = `${entry.source_type}:${entry.source_id}`;
        if (!chains.has(chainKey)) chains.set(chainKey, {sourceType: entry.source_type, sourceId: entry.source_id, entries: []});
        chains.get(chainKey).entries.push({...entry, reversed_by: reversedBy.get(entry.id) ?? null});
      }
      const selected = [...chains.values()].filter(chain => chain.entries.some(matches))
        .map(chain => ({...chain, netFen: chain.entries.reduce((sum, e) => sum + Number(e.amount_fen ?? 0), 0)}));
      const revisions = Object.fromEntries([...tables.institution_rule_revisions, ...tables.salary_group_rule_revisions]
        .map(r => [r.id, {packageId: r.package_id, version: r.version, packageSource: r.package_source, contentHash: r.content_hash, scope: r.group_id ? `group:${r.group_id}` : `institution:${r.institution_id}`}]));
      const periods = tables.salary_period_records.filter(matches).sort((a, b) => String(a.period_start).localeCompare(String(b.period_start)) || String(a.line_id).localeCompare(String(b.line_id)));
      const limit = 200;
      return {account, source, chains: selected.slice(0, limit), periodRecords: periods.slice(0, limit), revisions, truncated: selected.length > limit || periods.length > limit, total: {chains: selected.length, periodRecords: periods.length}};
    },
  };
}
