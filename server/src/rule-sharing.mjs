import {randomBytes} from 'node:crypto';
import {membership} from './membership.mjs';

// 规则包在线分享（方案第八节第一部分、第九节第二部分，D4、D10、D12）。
// 只保存规则包本身（经引擎用户模式把关后的规范化文本）；不接收参数、课时和学生资料。
// 读取需要登录、不返回分享者身份；不提供公开搜索，只有知道分享码的人能读取。
const fail = (message, status = 400, code) => Object.assign(new Error(message), {status, code});
const DAY = 86400000;
export const maxSharedPackageBytes = 256 * 1024;
export const shareExpiryDays = [7, 30, 90];
export const defaultShareLimits = Object.freeze({
  activeShares: 20,      // 同时有效（未撤销、未过期、未下架）的分享码
  totalShares: 200,      // 账号累计创建的分享码（含已撤销）
  createsPerDay: 10,     // 24 小时内新建分享码
  versionsPerDay: 30,    // 24 小时内为已有分享码发布新版本
  publishAttempts: 30,   // 每 15 分钟提交发布或新版本（含未通过检查的提交，限制引擎负载）
  reads: 60,             // 每 15 分钟按分享码读取
  misses: 20,            // 每 15 分钟输入不存在的分享码（防止枚举）
  statusChecks: 60,      // 每 15 分钟批量查询已导入分享的状态
  statusCodes: 100,      // 单次批量查询的分享码数量
});

// 20 位 Crockford Base32（去掉 I、L、O、U），每位 5 比特，共 100 比特随机数。
const alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
const codeLength = 20;
const codePattern = /^[0-9A-HJKMNP-TV-Z]{20}$/;
export function generateShareCode() {
  const bytes = randomBytes(codeLength);
  let code = '';
  for (const b of bytes) code += alphabet[b & 31];
  return code;
}
export const formatShareCode = code => code.match(/.{5}/g).join('-');
// 用户输入：忽略空白与连字符、不区分大小写，O 视为 0，I / L 视为 1。
export function normalizeShareCode(input) {
  if (typeof input !== 'string' || input.length > 64) return null;
  const code = input.toUpperCase().replace(/[\s-]/g, '').replace(/O/g, '0').replace(/[IL]/g, '1');
  return codePattern.test(code) ? code : null;
}

const beijingDate = ms => new Date(ms + 8 * 3600000).toISOString().slice(0, 10);
// 有效期：7 / 30 / 90 天、指定日期（北京时间当天结束）或长期有效（null）。
export function shareExpiry(input, now) {
  if (input == null || typeof input !== 'object' || Array.isArray(input)) throw fail('请选择有效期：7 天、30 天、90 天、指定日期或长期有效');
  if (input.kind === 'never') return null;
  if (input.kind === 'days') {
    if (!shareExpiryDays.includes(input.days)) throw fail('有效天数只能选择 7、30 或 90 天');
    return now + input.days * DAY;
  }
  if (input.kind === 'date') {
    const match = typeof input.date === 'string' && /^(\d{4})-(\d{2})-(\d{2})$/.exec(input.date);
    const at = match ? Date.UTC(Number(match[1]), Number(match[2]) - 1, Number(match[3]) + 1) - 8 * 3600000 : NaN;
    if (!match || beijingDate(at - 1) !== input.date) throw fail('指定日期格式应为 YYYY-MM-DD');
    if (at <= now) throw fail('指定日期必须晚于今天');
    if (at > now + 3650 * DAY) throw fail('指定日期不能超过 10 年；需要更久请选择长期有效');
    return at;
  }
  throw fail('请选择有效期：7 天、30 天、90 天、指定日期或长期有效');
}

const allowedKeys = (input, keys) => {
  const extra = Object.keys(input).filter(k => !keys.includes(k));
  if (extra.length) throw fail(`分享只包含规则包本身，不接受参数、课时或学生资料（多余字段：${extra.join('、')}）`, 400, 'E_SHARE_FIELDS');
};
const packageInfo = content => {
  try {
    const value = JSON.parse(content);
    return {name: typeof value?.name === 'string' ? value.name : '', description: typeof value?.description === 'string' ? value.description : ''};
  } catch { return {name: '', description: ''}; }
};

export function installRuleSharing(db) {
  const columns = new Set(db.prepare('PRAGMA table_info(shared_rule_packages)').all().map(c => c.name));
  for (const [name, type] of [['revoked_at', 'INTEGER'], ['taken_down_at', 'INTEGER'], ['takedown_reason', 'TEXT'], ['taken_down_by', 'TEXT']]) {
    if (!columns.has(name)) db.exec(`ALTER TABLE shared_rule_packages ADD COLUMN ${name} ${type}`);
  }
  db.exec(`
    CREATE TABLE IF NOT EXISTS shared_rule_package_versions(
      code TEXT NOT NULL REFERENCES shared_rule_packages(code) ON DELETE CASCADE,
      version TEXT NOT NULL,
      package_id TEXT NOT NULL,
      content TEXT NOT NULL,
      content_hash TEXT NOT NULL CHECK(length(content_hash) = 64),
      created INTEGER NOT NULL,
      PRIMARY KEY(code,version));
    CREATE TRIGGER IF NOT EXISTS shared_rule_package_versions_fixed
    BEFORE UPDATE ON shared_rule_package_versions
    BEGIN
      SELECT RAISE(ABORT,'分享的规则包版本不可修改，请发布新版本');
    END;
    CREATE TABLE IF NOT EXISTS shared_rule_imports(
      code TEXT NOT NULL REFERENCES shared_rule_packages(code) ON DELETE CASCADE,
      user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      version TEXT NOT NULL,
      imported_at INTEGER NOT NULL,
      PRIMARY KEY(code,user_id,version));
    CREATE TABLE IF NOT EXISTS shared_rule_package_events(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      code TEXT NOT NULL REFERENCES shared_rule_packages(code) ON DELETE CASCADE,
      action TEXT NOT NULL CHECK(action IN ('create','new_version','expiry','revoke','take_down')),
      actor TEXT NOT NULL,
      reason TEXT NOT NULL DEFAULT '',
      version TEXT NOT NULL DEFAULT '',
      expires_at INTEGER,
      created INTEGER NOT NULL);
    CREATE INDEX IF NOT EXISTS shared_rule_package_events_code ON shared_rule_package_events(code,id);
    CREATE INDEX IF NOT EXISTS shared_rule_packages_created ON shared_rule_packages(created);
    CREATE TRIGGER IF NOT EXISTS shared_rule_package_events_append_only
    BEFORE UPDATE ON shared_rule_package_events
    BEGIN
      SELECT RAISE(ABORT,'分享操作记录只能追加');
    END;
    CREATE TRIGGER IF NOT EXISTS shared_rule_packages_taken_down_final
    BEFORE UPDATE ON shared_rule_packages
    WHEN OLD.taken_down_at IS NOT NULL AND json_array(NEW.status,NEW.taken_down_at,NEW.takedown_reason,NEW.content,NEW.version,NEW.expires_at) IS NOT json_array(OLD.status,OLD.taken_down_at,OLD.takedown_reason,OLD.content,OLD.version,OLD.expires_at)
    BEGIN
      SELECT RAISE(ABORT,'已下架的分享不能再修改');
    END;`);
}

export function shareState(row, now) {
  if (row.taken_down_at != null) return 'taken_down';
  if (row.status === 'revoked') return 'revoked';
  if (row.expires_at != null && row.expires_at <= now) return 'expired';
  return 'active';
}
const stateText = {active: '有效', expired: '已过期', revoked: '已撤销', taken_down: '已下架'};

// rate(key, max)：按账号的固定窗口限流（server.mjs 的 rate，超限抛 429）。
export function createRuleSharing({db, clock = Date.now, engine, rate, limits = {}}) {
  const limit = {...defaultShareLimits, ...limits};
  const transaction = action => {
    db.exec('BEGIN IMMEDIATE');
    try { const result = action(); db.exec('COMMIT'); return result; }
    catch (error) { db.exec('ROLLBACK'); throw error; }
  };
  const engineRequest = async payload => {
    if (!engine) throw fail('计薪引擎未启用', 503, 'E_ENGINE');
    return engine.request(payload);
  };
  const event = (code, action, actor, now, {reason = '', version = '', expiresAt = null} = {}) =>
    db.prepare('INSERT INTO shared_rule_package_events(code,action,actor,reason,version,expires_at,created) VALUES(?,?,?,?,?,?,?)').run(code, action, actor, reason, version, expiresAt, now);

  // 用户模式四道把关（与客户端导入相同的引擎与渠道）：冒充官方、格式、上限、测试与覆盖不通过的一律不能分享。
  async function checked(content, previous) {
    if (typeof content !== 'string') throw fail('请提供要分享的规则包内容');
    if (Buffer.byteLength(content, 'utf8') > maxSharedPackageBytes) throw fail('规则包不能超过 256 KB', 413, 'E_SIZE');
    if (!content.trim()) throw fail('请提供要分享的规则包内容');
    const gate = await engineRequest({op: 'gate', package: content, input: {mode: 'user', channel: 'share', ...(previous ? {previous} : {})}});
    if (!gate.ok) throw fail(gate.error.aiText ?? gate.error.message, 400, gate.error.code);
    const report = gate.result;
    if (!report.accepted) {
      const impersonation = report.problems.some(p => p.code === 'E_IMPERSONATION');
      throw Object.assign(fail(impersonation ? '官方规则包只能从服务器官方目录获取，不能作为分享发布' : report.aiText, 422, impersonation ? 'E_IMPERSONATION' : 'E_GATE'), {report});
    }
    const canonical = await engineRequest({op: 'canonical', package: content});
    if (!canonical.ok) throw fail(canonical.error.aiText ?? canonical.error.message, 400, canonical.error.code);
    const {id, version, language, canonical: text, contentHash} = canonical.result;
    return {id, version, language, content: text, contentHash};
  }

  const ownRow = (userId, rawCode) => {
    const code = normalizeShareCode(rawCode);
    const row = code && db.prepare('SELECT * FROM shared_rule_packages WHERE code=? AND owner_id=?').get(code, userId);
    if (!row) throw fail('分享码不存在', 404, 'E_SHARE_NOT_FOUND');
    return row;
  };
  const summary = (row, now) => {
    const info = packageInfo(row.content);
    return {
      code: formatShareCode(row.code), packageId: row.package_id, version: row.version, name: info.name,
      status: shareState(row, now), expiresAt: row.expires_at ?? null, importCount: row.import_count,
      created: row.created, updated: row.updated,
      versions: db.prepare('SELECT count(*) n FROM shared_rule_package_versions WHERE code=?').get(row.code).n,
      ...(row.taken_down_at != null ? {takenDownAt: row.taken_down_at, takedownReason: row.takedown_reason ?? ''} : {}),
    };
  };
  const unavailable = (row, now) => {
    const state = shareState(row, now);
    if (state === 'taken_down') return fail('该分享已被管理员下架，不能导入', 410, 'E_SHARE_TAKEN_DOWN');
    if (state === 'revoked') return fail('该分享码已被分享者撤销，不能导入', 410, 'E_SHARE_REVOKED');
    if (state === 'expired') return fail(`该分享码已于 ${beijingDate(row.expires_at - 1)} 到期，不能导入；请联系分享者延长有效期或重新分享`, 410, 'E_SHARE_EXPIRED');
    return null;
  };
  // 读取不存在的分享码单独计数，防止枚举。
  function readable(userId, rawCode) {
    rate(`rule-share-read:${userId}`, limit.reads);
    const code = normalizeShareCode(rawCode);
    const row = code && db.prepare('SELECT * FROM shared_rule_packages WHERE code=?').get(code);
    if (!row) {
      rate(`rule-share-miss:${userId}`, limit.misses);
      throw fail(code ? '分享码不存在，请核对后重新输入' : '分享码格式不正确：应为 20 位字母和数字（可带连字符）', 404, 'E_SHARE_NOT_FOUND');
    }
    return row;
  }

  function createLimits(userId, now) {
    const owned = db.prepare('SELECT * FROM shared_rule_packages WHERE owner_id=?').all(userId);
    if (owned.length >= limit.totalShares) throw fail(`每个账号最多创建 ${limit.totalShares} 个分享码`, 429, 'E_SHARE_LIMIT');
    if (owned.filter(r => shareState(r, now) === 'active').length >= limit.activeShares) throw fail(`每个账号同时最多保留 ${limit.activeShares} 个有效分享码，请先撤销不用的分享`, 429, 'E_SHARE_LIMIT');
    if (owned.filter(r => r.created > now - DAY).length >= limit.createsPerDay) throw fail(`24 小时内最多新建 ${limit.createsPerDay} 个分享码，请稍后再试`, 429, 'E_SHARE_RATE');
  }
  const versionLimit = (userId, now) => {
    const recent = db.prepare("SELECT count(*) n FROM shared_rule_package_events e JOIN shared_rule_packages p ON p.code=e.code WHERE p.owner_id=? AND e.action='new_version' AND e.created>?").get(userId, now - DAY).n;
    if (recent >= limit.versionsPerDay) throw fail(`24 小时内最多发布 ${limit.versionsPerDay} 次新版本，请稍后再试`, 429, 'E_SHARE_RATE');
  };

  return {
    // 发布分享：同一账号的有效分享数量、累计数量与 24 小时创建次数都有上限。
    async create(userId, input) {
      allowedKeys(input, ['content', 'expiry']);
      rate(`rule-share-publish:${userId}`, limit.publishAttempts);
      shareExpiry(input.expiry, clock());
      createLimits(userId, clock());
      const package_ = await checked(input.content, null);
      return transaction(() => {
        const now = clock();
        const expiresAt = shareExpiry(input.expiry, now);
        createLimits(userId, now);
        let code;
        do code = generateShareCode(); while (db.prepare('SELECT 1 FROM shared_rule_packages WHERE code=?').get(code));
        db.prepare(`INSERT INTO shared_rule_packages(code,owner_id,package_id,version,content,content_hash,status,expires_at,import_count,created,updated)
          VALUES(?,?,?,?,?,?,'active',?,0,?,?)`).run(code, userId, package_.id, package_.version, package_.content, package_.contentHash, expiresAt, now, now);
        db.prepare('INSERT INTO shared_rule_package_versions VALUES(?,?,?,?,?,?)').run(code, package_.version, package_.id, package_.content, package_.contentHash, now);
        event(code, 'create', 'owner', now, {version: package_.version, expiresAt});
        return summary(db.prepare('SELECT * FROM shared_rule_packages WHERE code=?').get(code), now);
      });
    },
    mine(userId) {
      const now = clock();
      return {rows: db.prepare('SELECT * FROM shared_rule_packages WHERE owner_id=? ORDER BY created DESC').all(userId).map(r => summary(r, now))};
    },
    // 修改有效期（延长，或改为长期有效）；已撤销、已下架的分享不能恢复。
    setExpiry(userId, rawCode, input) {
      allowedKeys(input, ['expiry']);
      return transaction(() => {
        const row = ownRow(userId, rawCode);
        const now = clock();
        const state = shareState(row, now);
        if (state === 'revoked' || state === 'taken_down') throw fail(`该分享${stateText[state]}，不能修改有效期`, 409, 'E_SHARE_CLOSED');
        const expiresAt = shareExpiry(input.expiry, now);
        db.prepare('UPDATE shared_rule_packages SET expires_at=?,updated=? WHERE code=?').run(expiresAt, now, row.code);
        event(row.code, 'expiry', 'owner', now, {expiresAt});
        return summary(db.prepare('SELECT * FROM shared_rule_packages WHERE code=?').get(row.code), now);
      });
    },
    revoke(userId, rawCode, input) {
      allowedKeys(input, []);
      return transaction(() => {
        const row = ownRow(userId, rawCode);
        const now = clock();
        const state = shareState(row, now);
        if (state === 'revoked' || state === 'taken_down') throw fail(`该分享${stateText[state]}`, 409, 'E_SHARE_CLOSED');
        db.prepare("UPDATE shared_rule_packages SET status='revoked',revoked_at=?,updated=? WHERE code=?").run(now, now, row.code);
        event(row.code, 'revoke', 'owner', now);
        return summary(db.prepare('SELECT * FROM shared_rule_packages WHERE code=?').get(row.code), now);
      });
    },
    // 新版本：同一规则包 ID、版本号更高并符合版本规则；同一分享码指向新版本，已导入的用户收到提示。
    async newVersion(userId, rawCode, input) {
      allowedKeys(input, ['content']);
      rate(`rule-share-publish:${userId}`, limit.publishAttempts);
      const before = ownRow(userId, rawCode);
      const closed = shareState(before, clock());
      if (closed === 'revoked' || closed === 'taken_down') throw fail(`该分享${stateText[closed]}，不能发布新版本`, 409, 'E_SHARE_CLOSED');
      versionLimit(userId, clock());
      const package_ = await checked(input.content, before.content);
      return transaction(() => {
        const row = ownRow(userId, rawCode);
        const now = clock();
        const state = shareState(row, now);
        if (state === 'revoked' || state === 'taken_down') throw fail(`该分享${stateText[state]}，不能发布新版本`, 409, 'E_SHARE_CLOSED');
        if (row.version !== before.version) throw fail('分享已被同时修改，请刷新后重试', 409, 'E_SHARE_CHANGED');
        versionLimit(userId, now);
        db.prepare('UPDATE shared_rule_packages SET version=?,content=?,content_hash=?,updated=? WHERE code=?').run(package_.version, package_.content, package_.contentHash, now, row.code);
        db.prepare('INSERT INTO shared_rule_package_versions VALUES(?,?,?,?,?,?)').run(row.code, package_.version, package_.id, package_.content, package_.contentHash, now);
        event(row.code, 'new_version', 'owner', now, {version: package_.version});
        return summary(db.prepare('SELECT * FROM shared_rule_packages WHERE code=?').get(row.code), now);
      });
    },
    // 按分享码读取：返回规则包内容与名称、说明、版本、有效期，不返回分享者身份。
    read(userId, rawCode) {
      const row = readable(userId, rawCode);
      const now = clock();
      const error = unavailable(row, now);
      if (error) throw error;
      const info = packageInfo(row.content);
      return {
        format: 'ttm-rule-share-v1', code: formatShareCode(row.code), packageId: row.package_id, version: row.version,
        name: info.name, description: info.description, expiresAt: row.expires_at ?? null, contentHash: row.content_hash,
        updated: row.updated, content: row.content, own: row.owner_id === userId,
        // D12：未开通会员可以导入和试算，但不能用于记课（由客户端按写入权限执行）。
        canRecord: membership(db, userId, now).active,
      };
    },
    // 导入确认：客户端通过四道把关并保存后调用；每个账号只计一次，分享者自己不计。
    confirmImport(userId, rawCode, input) {
      allowedKeys(input, ['version']);
      return transaction(() => {
        const row = readable(userId, rawCode);
        const now = clock();
        const error = unavailable(row, now);
        if (error) throw error;
        if (input.version !== row.version) throw fail(`该分享已更新到 ${row.version}，请重新读取后导入`, 409, 'E_SHARE_CHANGED');
        if (row.owner_id !== userId) {
          const first = !db.prepare('SELECT 1 FROM shared_rule_imports WHERE code=? AND user_id=?').get(row.code, userId);
          db.prepare('INSERT OR IGNORE INTO shared_rule_imports VALUES(?,?,?,?)').run(row.code, userId, row.version, now);
          if (first) db.prepare('UPDATE shared_rule_packages SET import_count=import_count+1 WHERE code=?').run(row.code);
        }
        return {code: formatShareCode(row.code), version: row.version};
      });
    },
    // 已导入分享的状态（新版本提示）：只返回状态与当前版本，不返回内容和分享者身份。
    status(userId, input) {
      allowedKeys(input, ['codes']);
      if (!Array.isArray(input.codes) || input.codes.length > limit.statusCodes) throw fail(`codes 须为不超过 ${limit.statusCodes} 个分享码的数组`);
      rate(`rule-share-status:${userId}`, limit.statusChecks);
      const now = clock();
      return {rows: input.codes.map(raw => {
        const code = normalizeShareCode(raw);
        const row = code && db.prepare('SELECT * FROM shared_rule_packages WHERE code=?').get(code);
        if (!row) return {code: String(raw), status: 'missing'};
        const state = shareState(row, now);
        return {code: formatShareCode(row.code), status: state, ...(state === 'active' ? {packageId: row.package_id, version: row.version, expiresAt: row.expires_at ?? null} : {})};
      })};
    },

    // ---------------------------------------------------------------- 后台
    adminList({q = '', status = '', page = 1} = {}) {
      const now = clock();
      const query = String(q).slice(0, 100).trim();
      const code = normalizeShareCode(query);
      const rows = db.prepare(`SELECT s.*,p.real_name realName,p.phone FROM shared_rule_packages s LEFT JOIN account_profiles p ON p.user_id=s.owner_id
        WHERE ?1='' OR s.code=?2 OR instr(s.package_id,?1)>0 OR instr(coalesce(p.phone,''),?1)>0 OR instr(coalesce(p.real_name,''),?1)>0 OR s.owner_id=?1
        ORDER BY s.created DESC`).all(query, code ?? '').filter(r => !status || shareState(r, now) === status);
      const offset = (Math.max(1, Math.floor(Number(page) || 1)) - 1) * 50;
      return {total: rows.length, rows: rows.slice(offset, offset + 50).map(r => ({...summary(r, now), ownerId: r.owner_id, ownerName: r.realName ?? '', ownerPhone: r.phone ?? ''}))};
    },
    adminDetail(rawCode) {
      const code = normalizeShareCode(rawCode ?? '');
      const row = code && db.prepare('SELECT s.*,p.real_name realName,p.phone FROM shared_rule_packages s LEFT JOIN account_profiles p ON p.user_id=s.owner_id WHERE s.code=?').get(code);
      if (!row) throw fail('分享码不存在', 404);
      return {
        ...summary(row, clock()), ownerId: row.owner_id, ownerName: row.realName ?? '', ownerPhone: row.phone ?? '',
        description: packageInfo(row.content).description, contentHash: row.content_hash, content: row.content,
        history: db.prepare('SELECT version,package_id packageId,content_hash contentHash,created FROM shared_rule_package_versions WHERE code=? ORDER BY created,version').all(code),
        events: db.prepare('SELECT action,actor,reason,version,expires_at expiresAt,created FROM shared_rule_package_events WHERE code=? ORDER BY id').all(code),
        importers: db.prepare('SELECT count(DISTINCT user_id) n FROM shared_rule_imports WHERE code=?').get(code).n,
      };
    },
    // 下架违规分享：原因必填；与操作日志在同一事务中写入，下架后分享码不能再读取或导入。
    takeDown(input, {actor, audit, alive}) {
      const code = normalizeShareCode(input.code ?? '');
      const reason = typeof input.reason === 'string' ? input.reason.normalize('NFKC').trim() : '';
      if (!reason || reason.length > 200) throw fail('请填写1至200字下架原因');
      return transaction(() => {
        alive();
        const row = code && db.prepare('SELECT * FROM shared_rule_packages WHERE code=?').get(code);
        if (!row) throw fail('分享码不存在', 404);
        if (row.taken_down_at != null) throw fail('该分享已下架', 409);
        const now = clock();
        db.prepare("UPDATE shared_rule_packages SET status='revoked',taken_down_at=?,takedown_reason=?,taken_down_by=?,updated=? WHERE code=?").run(now, reason, actor, now, code);
        event(code, 'take_down', actor, now, {reason});
        audit('take-down-rule-share', formatShareCode(code), reason);
        return summary(db.prepare('SELECT * FROM shared_rule_packages WHERE code=?').get(code), now);
      });
    },
  };
}
