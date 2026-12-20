import http from 'node:http';
import { DatabaseSync } from 'node:sqlite';
import { randomBytes, randomUUID, scrypt, timingSafeEqual, createHash } from 'node:crypto';
import { promisify } from 'node:util';
import { mkdirSync, readFileSync, existsSync } from 'node:fs';
import { installUpdates } from './updates.mjs';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { installMembership, membership, redeemCode, requireMembership, claimTrial, claimExpiryReminder } from './membership.mjs';
import { createAdminHandler } from './admin-web.mjs';
import {installSupportDiagnostics,createSupportDiagnostics} from './support-diagnostics.mjs';
import { installReviews,reviewCatalog,listSharedReviews,saveSharedReview,deleteSharedReview,requestReviewStaff,getReviewImage,likeReview,listReviewComments,addReviewComment,removeReviewComment } from './reviews.mjs';

import { installTransfers, requestTransfer, listTransfers, replaceSnapshot, validatePack } from './data-transfers.mjs';
import { installRecordSync, bootstrapSync, pullSync, pushSync, completeLesson, configureSalaryLedger, settleSalaryRecord, confirmSalaryAdjustment, salaryLedgerStatus, runDueSalaryWork } from './record-sync.mjs';
import { claimPayrollDevice, switchPayrollDevice } from './payroll-device.mjs';
import { createSyncSchema, compareVersions } from './sync-schema.mjs';
import { assertClockSkew, assertPlatform, assertProtocol, assertServerSeen, assertSessionPlatform, headerValue, ProtocolError } from './protocol-session.mjs';
import { allocateInstitutionCode, installInstitutionCodes } from './institution-codes.mjs';
import { advanceInstitutionDeletion, cancelInstitutionDeletion, installInstitutionDeletion, runDueInstitutionDeletions, startInstitutionDeletion } from './institution-deletion.mjs';
import { createRuleMigration } from './rule-migration.mjs';
import { installRuleCatalog } from './rule-catalog-store.mjs';
import { createRuleCatalog } from './rule-catalog.mjs';
import { installRuleSharing, createRuleSharing } from './rule-sharing.mjs';
import { installRuleSubmissions, createRuleSubmissions, createRuleSubmissionRoutes } from './rule-submissions.mjs';
import { createRuleSigner, loadRuleSigner } from './rule-signing.mjs';
import { createEngineWorker } from './salary-engine.mjs';
import { offlineLeaseIssuer } from './offline-lease.mjs';

import { installProfiles, accountProfile, phoneNumber, realName, emailAddress, findLogin } from './account-profiles.mjs';

import {installWallpapers,wallpaperCatalog,wallpaperImage,wallpaperThumbnail,rejectUserWallpapers} from './wallpapers.mjs';
import { createFcmSender, installMobilePush } from './mobile-push.mjs';
const derive = promisify(scrypt);
const hash = value => createHash('sha256').update(value).digest('hex');
function deviceHeader(req) {
  const value = headerValue(req.headers, 'x-ttm-device-id');
  const text = Array.isArray(value) ? value[0] : value;
  return typeof text === 'string' && /^[a-zA-Z0-9_-]{16,100}$/.test(text) ? text : null;
}
const MAX_BODY = 20 * 1024 * 1024;
class Failure extends Error { constructor(status, message) { super(message); this.status = status; } }

// ruleSigningKey：官方规则包签名私钥 PEM（测试用临时密钥）；不传时读取 TTM_RULE_SIGNING_KEY_FILE，未配置则不能发布。
// ruleShareLimits：覆盖 rule-sharing.mjs 的 defaultShareLimits（分享数量、频率与读取限流）。
// ruleSubmissionLimits：覆盖 rule-submissions.mjs 的 defaultSubmissionLimits（投稿数量与频率）。
export function createService({ directory = './data', registration = true, clock = Date.now, pushSender = createFcmSender(), updateKey, syncSchemaConfig, minSyncVersion = null, ruleSigningKey, ruleCatalogRate = { catalog: 600, packages: 1200 }, ruleShareLimits = {}, ruleSubmissionLimits = {} } = {}) {
  const schemas = createSyncSchema({ config: syncSchemaConfig, minimumVersion: minSyncVersion });
  mkdirSync(directory, { recursive: true });
  const db = new DatabaseSync(resolve(directory, 'cloud.sqlite'));
  db.exec(`PRAGMA journal_mode=WAL; PRAGMA foreign_keys=ON; PRAGMA busy_timeout=5000;
    CREATE TABLE IF NOT EXISTS users(id TEXT PRIMARY KEY, email TEXT UNIQUE NOT NULL, salt TEXT NOT NULL, password_hash TEXT NOT NULL);
    CREATE TABLE IF NOT EXISTS sessions(token_hash TEXT PRIMARY KEY, user_id TEXT NOT NULL REFERENCES users(id), expires INTEGER NOT NULL, platform TEXT, device_class TEXT, writer_id TEXT);
    CREATE TABLE IF NOT EXISTS snapshots(user_id TEXT PRIMARY KEY REFERENCES users(id), revision INTEGER NOT NULL, payload TEXT NOT NULL);
    CREATE TABLE IF NOT EXISTS snapshot_history(user_id TEXT NOT NULL REFERENCES users(id), revision INTEGER NOT NULL, payload TEXT NOT NULL, PRIMARY KEY(user_id,revision));`);
  const limits = new Map();
  installProfiles(db);
  installSupportDiagnostics(db);
  const supportDiagnostics=createSupportDiagnostics({db,clock,rate});
  installWallpapers(db);
  installMembership(db);
  installTransfers(db);
  installRecordSync(db);
  installInstitutionCodes(db);
  installInstitutionDeletion(db);
  configureSalaryLedger(db, { clock });
  const salarySweep = setInterval(() => {
    runDueSalaryWork(db, clock());
    runDueInstitutionDeletions(db, clock());
  }, 10 * 60000);
  salarySweep.unref();
  installRuleCatalog(db);
  installRuleSharing(db);
  installRuleSubmissions(db);
  const offlineLeases = offlineLeaseIssuer(directory,db,clock);
  installReviews(db);
  const mobilePush = installMobilePush(db, { sender: pushSender, clock });
  const publicKeyFile = new URL('./update-public-key.pem', import.meta.url);
  const updates = installUpdates(db, directory, updateKey ?? (existsSync(publicKeyFile) ? readFileSync(publicKeyFile,'utf8') : null));
  const ruleEngine = createEngineWorker({ timeoutMs: 60000, maxQueue: 8 });
  const { signer: ruleSigner, error: ruleSignerError } = ruleSigningKey == null ? loadRuleSigner() : { signer: createRuleSigner(ruleSigningKey), error: null };
  const ruleCatalog = createRuleCatalog({ db, clock, engine: ruleEngine, signer: ruleSigner, signerError: ruleSignerError });
  const ruleSharing = createRuleSharing({ db, clock, engine: ruleEngine, rate, limits: ruleShareLimits });
  const ruleMigration = createRuleMigration({ db, clock, directory });
  const ruleSubmissions = createRuleSubmissions({ db, clock, engine: ruleEngine, catalog: ruleCatalog, rate, limits: ruleSubmissionLimits });
  const ruleSubmissionRoutes = createRuleSubmissionRoutes(ruleSubmissions);
  const adminHandler = createAdminHandler(db, clock, updates, { ruleCatalog, ruleSharing, ruleSubmissions });
  // 最低可同步版本（D37、D40）：环境变量 MIN_SYNC_APP_VERSION 与已发布版本记录中的「最低可同步版本」取较高者；都未设置时关闭。
  const requireWritable = client => {
    schemas.requireWritable(client);
    const minimum = updates.minimumSyncVersion();
    if (minimum && (!client.app || compareVersions(client.app, minimum) < 0)) throw new Failure(426, '请更新软件后再保存到云端');
  };
  let authInFlight = 0;
  async function passwordHash(password, salt) {
    if (authInFlight >= 4) throw new Failure(503, '登录繁忙，请稍后重试');
    authInFlight++;
    try { return await derive(password, salt, 64); }
    finally { authInFlight--; }
  }
  function rate(key, max) {
    const now = clock();
    if (limits.size > 10000) for (const [k,v] of limits) if (v.until <= now) limits.delete(k);
    const item = limits.get(key);
    if (!item || item.until <= now) { limits.set(key, { count: 1, until: now + 15 * 60000 }); return; }
    if (++item.count > max) {
      const error = new Failure(429, '请求过于频繁，请稍后重试');
      error.retryAfter = Math.max(1, Math.ceil((item.until - now) / 1000));
      throw error;
    }
  }
  // Only trust the direct peer. The bundled proxy supplies the real IP, without accepting client supplied headers.
  const peerAddress = req => process.env.TRUST_PROXY === '1' ? req.headers['x-real-ip'] : req.socket.remoteAddress;
  async function body(req, maximum = MAX_BODY) {
    let size = 0; const chunks = [];
    for await (const chunk of req) {
      size += chunk.length;
      if (size > maximum) throw new Failure(413, '请求内容过大');
      chunks.push(chunk);
    }
    try { const value = JSON.parse(Buffer.concat(chunks).toString('utf8')); if (!value || Array.isArray(value) || typeof value !== 'object') throw 0; return value; }
    catch { throw new Failure(400, '无效的请求内容'); }
  }
  const sessionColumns = new Set(db.prepare('PRAGMA table_info(sessions)').all().map(column => column.name));
  if (!sessionColumns.has('platform')) db.exec('ALTER TABLE sessions ADD COLUMN platform TEXT');
  if (!sessionColumns.has('device_class')) db.exec('ALTER TABLE sessions ADD COLUMN device_class TEXT');
  if (!sessionColumns.has('writer_id')) db.exec('ALTER TABLE sessions ADD COLUMN writer_id TEXT');
  function clientNow(req) {
    const raw = headerValue(req.headers, 'x-ttm-client-now');
    const value = Number(raw);
    if (!Number.isSafeInteger(value)) throw new ProtocolError(400, '无法核对设备时间', 'E_CLOCK');
    return value;
  }
  function requireLoginClient(req) {
    assertProtocol(req.headers);
    const device = assertPlatform(req.headers);
    assertClockSkew(clientNow(req), clock());
    return device;
  }
  function requireSessionClient(req, row) {
    assertProtocol(req.headers);
    assertSessionPlatform({ platform: row.platform, deviceClass: row.device_class }, req.headers);
    if (req.method !== 'GET' && req.method !== 'HEAD') {
      const now = clock();
      assertClockSkew(clientNow(req), now);
      assertServerSeen(headerValue(req.headers, 'x-ttm-server-seen'), now);
    }
  }
  function session(req) {
    const auth = req.headers.authorization ?? '';
    if (!/^Bearer [a-f0-9]{64}$/.test(auth)) throw new Failure(401, '请重新登录');
    const tokenHash = hash(auth.slice(7));
    const row = db.prepare('SELECT user_id, platform, device_class, writer_id FROM sessions WHERE token_hash=? AND expires>?').get(tokenHash, clock());
    if (!row) throw new Failure(401, '登录已过期，请重新登录');
    if (!row.writer_id) {
      row.writer_id = randomUUID();
      db.prepare('UPDATE sessions SET writer_id=? WHERE token_hash=?').run(row.writer_id, tokenHash);
    }
    return row;
  }
  function user(req) {
    return session(req).user_id;
  }
  async function authenticatedBody(req, maximum = MAX_BODY) {
    const expected = user(req);
    const input = await body(req, maximum);
    if (user(req) !== expected) throw new Failure(401, '登录已失效，请重新登录');
    return input;
  }
  function issue(id, device) {
    db.prepare('INSERT INTO user_activity(user_id,last_login) VALUES(?,?) ON CONFLICT(user_id) DO UPDATE SET last_login=excluded.last_login').run(id,clock());
    claimTrial(db,id,clock());
    db.prepare('DELETE FROM sessions WHERE expires<=?').run(clock());
    if (device.deviceClass === 'pc') db.prepare("DELETE FROM sessions WHERE user_id=? AND device_class='pc'").run(id);
    const token = randomBytes(32).toString('hex');
    db.prepare('INSERT INTO sessions(token_hash,user_id,expires,platform,device_class,writer_id) VALUES(?,?,?,?,?,?)').run(hash(token), id, clock() + 24 * 60 * 60000, device.platform, device.deviceClass, randomUUID());
    return { token, userId: id, profile:accountProfile(db,id) };
  }
  const server = http.createServer(async (req, res) => {
    res.setHeader('Content-Type', 'application/json; charset=utf-8');
    res.setHeader('Cache-Control', 'no-store');
    res.setHeader('X-Content-Type-Options', 'nosniff');
    const send = (status, value, extraHeaders = {}) => {
      res.setHeader('X-TTM-Server-Now', String(clock()));
      for (const [name, header] of Object.entries(extraHeaders)) res.setHeader(name, header);
      res.writeHead(status);
      res.end(JSON.stringify(value));
    };
    try {
      const path = new URL(req.url, 'http://localhost').pathname;
      if (path === '/admin' || path.startsWith('/admin/')) return await adminHandler(req, res);
      if (path === '/health' && req.method === 'GET') return send(200, { ok: true });
      if (path === '/v1/updates/latest' && req.method === 'GET') return send(200, updates.latest());
      if (path.startsWith('/v1/updates/files/') && req.method === 'GET') return updates.serve(req,res,path.substring('/v1/updates/files/'.length));
      if (['/v1/register','/v1/login'].includes(path) && req.method === 'POST') {
        const device = requireLoginClient(req);
        rate(`ip:${peerAddress(req)}`, 30);
        const input = await body(req, 4096);
        const identifier = input.identifier ?? input.phone ?? input.email;
        const email = input.email ? emailAddress(input.email) : null;
        const password = typeof input.password === 'string' ? input.password : '';
        if (password.length < 10 || password.length > 128) throw new Failure(400, '请输入10至128位密码');
        if(typeof identifier!=='string'||identifier.length>254) throw new Failure(400,'请输入手机号、姓名或邮箱');
        rate(`identifier:${identifier.normalize('NFKC').trim().toLowerCase()}`, 15);
        if (path === '/v1/register') {
          if (!registration) throw new Failure(403, '注册暂未开放');
          const phone=phoneNumber(input.phone);
          const name=realName(input.realName);
          const salt = randomBytes(16).toString('hex');
          const encoded = (await passwordHash(password, salt)).toString('hex');
          const id = randomUUID();
          db.exec('BEGIN IMMEDIATE');
          try {
            db.prepare('INSERT INTO users VALUES(?,?,?,?)').run(id,email??`${id}@phone.invalid`,salt,encoded);
            db.prepare('INSERT INTO account_profiles VALUES(?,?,?)').run(id,phone,name);
            db.prepare('INSERT INTO user_activity(user_id,registered) VALUES(?,?)').run(id,clock());
            db.exec('COMMIT');
          } catch(e) {db.exec('ROLLBACK');if(String(e.message).includes('UNIQUE')) throw new Failure(409,'手机号或邮箱已被使用，请登录已有账号');throw e;}
          return send(201, issue(id, device));
        }
        const row = findLogin(db,identifier);
        if(row) rate(`account-login:${row.id}`,15);
        const actual = await passwordHash(password, row?.salt ?? 'missing-account-salt');
        if (!row || !timingSafeEqual(actual, Buffer.from(row.password_hash,'hex'))) throw new Failure(401, '账号或密码错误');
        if (db.prepare('SELECT password_hash FROM users WHERE id=?').get(row.id)?.password_hash !== row.password_hash) throw new Failure(401, '密码已变更，请使用新密码登录');
        return send(200, issue(row.id, device));
      }
      const currentSession = session(req);
      const id = currentSession.user_id;
      requireSessionClient(req, currentSession);
      if(path.startsWith('/v1/support/')){
        const result=await supportDiagnostics({path,method:req.method,id,
          grant:req.headers['x-ttm-support-token'],body:maximum=>authenticatedBody(req,maximum),
          verifyPassword:async password=>{
            const row=db.prepare('SELECT salt,password_hash FROM users WHERE id=?').get(id);
            if(!row)return false;
            const actual=await passwordHash(password,row.salt);
            if(user(req)!==id)return false;
            const current=db.prepare('SELECT password_hash FROM users WHERE id=?').get(id);
            return current?.password_hash===row.password_hash&&timingSafeEqual(actual,Buffer.from(row.password_hash,'hex'));
          }});
        return send(200,result);
      }
      const client = schemas.negotiate(req.headers);
      const view = schemas.view(client.schema);
      // Official rule catalog: signed content, login required, limited per account.
      if (path === '/v1/rule-catalog' && req.method === 'GET') {
        rate(`rule-catalog:${id}`, ruleCatalogRate.catalog);
        return send(200, ruleCatalog.catalog(id));
      }
      if (path.startsWith('/v1/rule-packages/') && req.method === 'GET') {
        rate(`rule-package:${id}`, ruleCatalogRate.packages);
        const match = /^\/v1\/rule-packages\/([^/]+)\/([^/]+)$/.exec(path);
        if (!match) throw new Failure(404, '规则包版本不存在');
        return send(200, ruleCatalog.packageVersion(match[1], match[2], id));
      }
      if (path === '/v1/mobile/state' && req.method === 'GET') {
        const row = db.prepare('SELECT revision FROM snapshots WHERE user_id=?').get(id);
        return send(200, { revision: row?.revision ?? 0, pushEnabled: mobilePush.enabled });
      }
      if (path === '/v1/mobile/push' && req.method === 'POST') {
        rate(`mobile-push:${id}`, 60);
        const input = await authenticatedBody(req, 8192);
        return send(200, mobilePush.register(id, hash(req.headers.authorization.slice(7)), input.token));
      }
      if (path === '/v1/mobile/push' && req.method === 'DELETE') {
        mobilePush.remove(id, hash(req.headers.authorization.slice(7)));
        return send(200, { ok: true });
      }
      rate(`user:${id}`, 300);
      if(path==='/v1/wallpapers' && req.method==='GET')return send(200,{rows:wallpaperCatalog(db)});
      if(/^\/v1\/wallpapers\/[a-f0-9]{64}\/thumbnail$/.test(path) && req.method==='GET')return send(200,await wallpaperThumbnail(db,path.split('/')[3]));
      if(path.startsWith('/v1/wallpapers/') && req.method==='GET')return send(200,wallpaperImage(db,path.slice('/v1/wallpapers/'.length)));
      if (path === '/v1/institution-codes' && req.method === 'POST') {
        const input = await authenticatedBody(req, 4096);
        return send(200, allocateInstitutionCode(db, id, input, clock()));
      }
      if (path === '/v1/institution-deletions' && req.method === 'POST') {
        const input = await authenticatedBody(req, 4096);
        return send(200, input?.action === 'cancel'
          ? cancelInstitutionDeletion(db, id, input, clock())
          : input?.action === 'advance'
            ? advanceInstitutionDeletion(db, id, input, clock())
            : startInstitutionDeletion(db, id, input, clock()));
      }
      if(path==='/v1/profile' && req.method==='GET') return send(200,accountProfile(db,id));
      if(path==='/v1/profile' && req.method==='PUT') {
        const input=await authenticatedBody(req,4096);
        const phone=phoneNumber(input.phone), name=realName(input.realName), email=emailAddress(input.email);
        const row=db.prepare('SELECT * FROM users WHERE id=?').get(id);
        if(typeof input.password!=='string'||input.password.length<10||input.password.length>128) throw new Failure(400,'请输入当前密码以保存账号资料');
        const actual=await passwordHash(input.password,row.salt);
        if(!timingSafeEqual(actual,Buffer.from(row.password_hash,'hex'))) throw new Failure(403,'当前密码错误');
        if(user(req)!==id || db.prepare('SELECT password_hash FROM users WHERE id=?').get(id)?.password_hash!==row.password_hash) throw new Failure(401,'账号已变更，请重新登录');
        db.exec('BEGIN IMMEDIATE');
        try {
          db.prepare('UPDATE users SET email=? WHERE id=?').run(email??`${id}@phone.invalid`,id);
          db.prepare('INSERT INTO account_profiles VALUES(?,?,?) ON CONFLICT(user_id) DO UPDATE SET phone=excluded.phone,real_name=excluded.real_name').run(id,phone,name);
          db.exec('COMMIT');
        }catch(e){db.exec('ROLLBACK');if(String(e.message).includes('UNIQUE'))throw new Failure(409,'手机号或邮箱已被其他账号使用');throw e;}
        return send(200,accountProfile(db,id));
      }
      if(path==='/v1/review-institutions'&&req.method==='GET')return send(200,{rows:reviewCatalog(db)});
      if(path==='/v1/review-staff'&&req.method==='POST'){
        rate(`staff:${id}`,30);requireMembership(db,id,clock());
        const input=await authenticatedBody(req,4096);requireMembership(db,id,clock());
        return send(200,requestReviewStaff(db,id,input,clock()));
      }
      const social=/^\/v1\/reviews\/([^/]+)\/(likes|comments)$/.exec(path);
      if(path.startsWith('/v1/review-images/')&&req.method==='GET')return send(200,getReviewImage(db,id,path.split('/').pop()));
      if(path.startsWith('/v1/review-comments/')&&req.method==='DELETE')return send(200,removeReviewComment(db,id,path.split('/').pop()));
      if(social){
        const reviewId=social[1];
        if(social[2]==='likes'&&req.method==='POST'){rate(`like:${id}`,120);return send(200,likeReview(db,id,reviewId,(await authenticatedBody(req,1024)).liked));}
        if(social[2]==='comments'&&req.method==='GET'){const q=new URL(req.url,'http://localhost').searchParams;return send(200,listReviewComments(db,id,reviewId,Math.max(1,Math.min(100000,Math.floor(Number(q.get('page'))||1)))));}
        if(social[2]==='comments'&&req.method==='POST'){rate(`comment:${id}`,60);requireMembership(db,id,clock());const input=await authenticatedBody(req,8192);requireMembership(db,id,clock());return send(200,addReviewComment(db,id,reviewId,input,clock()));}
      }
      if(path==='/v1/reviews'&&req.method==='GET'){
        const query=new URL(req.url,'http://localhost').searchParams;
        const page=Math.max(1,Math.min(100000,Math.floor(Number(query.get('page'))||1)));
        return send(200,listSharedReviews(db,id,{institutionId:query.get('institutionId')??'',role:query.get('role'),page,staffId:query.get('staffId')||undefined,sort:query.get('sort')||'latest'}));
      }
      if(path==='/v1/reviews'&&req.method==='POST'){
        rate(`review:${id}`,30);
        requireMembership(db,id,clock());
        const input=await authenticatedBody(req,18*1024*1024);
        requireMembership(db,id,clock());
        return send(200,saveSharedReview(db,id,input,clock()));
      }
      if(path.startsWith('/v1/reviews/')&&req.method==='DELETE')return send(200,deleteSharedReview(db,id,path.slice('/v1/reviews/'.length)));
      if (path === '/v1/membership' && req.method === 'GET') {
        return send(200, membership(db, id, clock()));
      }
      // Rule package submissions: owner only; content limited to the package itself.
      const submission = await ruleSubmissionRoutes({ path, method: req.method, userId: id, body: maximum => authenticatedBody(req, maximum) });
      if (submission !== undefined) return send(submission.status, submission.body);
      // Rule package sharing: login required, owner identity never returned to readers.
      const share = /^\/v1\/rule-shares(?:\/([^/]{1,64})(?:\/(expiry|revoke|versions|import))?)?$/.exec(path);
      if (share) {
        const [, encoded, action] = share;
        let code = encoded;
        try { code = encoded && decodeURIComponent(encoded); } catch {}
        if (!code && req.method === 'GET') return send(200, ruleSharing.mine(id));
        if (!code && req.method === 'POST') return send(201, await ruleSharing.create(id, await authenticatedBody(req, 1024 * 1024)));
        if (code === 'status' && !action && req.method === 'POST') return send(200, ruleSharing.status(id, await authenticatedBody(req, 8192)));
        if (code && !action && req.method === 'GET') return send(200, ruleSharing.read(id, code));
        if (code && action === 'expiry' && req.method === 'POST') return send(200, ruleSharing.setExpiry(id, code, await authenticatedBody(req, 4096)));
        if (code && action === 'revoke' && req.method === 'POST') return send(200, ruleSharing.revoke(id, code, await authenticatedBody(req, 4096)));
        if (code && action === 'versions' && req.method === 'POST') return send(200, await ruleSharing.newVersion(id, code, await authenticatedBody(req, 1024 * 1024)));
        if (code && action === 'import' && req.method === 'POST') return send(200, ruleSharing.confirmImport(id, code, await authenticatedBody(req, 4096)));
      }
      if (path === '/v1/rule-assignments' && req.method === 'GET') return send(200, { rows: ruleCatalog.accountAssignments(id) });
      if (path === '/v2/offline-lease' && req.method === 'POST') {
        const input=await authenticatedBody(req,4096);
        return send(200,offlineLeases.issue(id,input.device));
      }
      if (path === '/v1/membership/trial' && req.method === 'POST') return send(200,claimTrial(db,id,clock()));
      if (path === '/v1/membership/reminder' && req.method === 'POST') return send(200,claimExpiryReminder(db,id,clock()));
      if (path === '/v1/membership/redeem' && req.method === 'POST') {
        rate(`redeem:${id}`, 10);
        const input = await authenticatedBody(req, 4096);
        return send(200, redeemCode(db, id, input.code, clock()));
      }
      if (path === '/v1/logout' && req.method === 'POST') {
        db.prepare('DELETE FROM sessions WHERE token_hash=?').run(hash(req.headers.authorization.slice(7)));
        return send(200, { ok: true });
      }
      if (path === '/v1/snapshot' && req.method === 'GET') {
        const row = db.prepare('SELECT revision,payload FROM snapshots WHERE user_id=?').get(id);
        return send(200, row ? { revision: row.revision, pack: view.pack(JSON.parse(row.payload)) } : { revision: 0, pack: null });
      }
      if (path === '/v2/sync/bootstrap' && req.method === 'POST') {
        const input = await authenticatedBody(req,4096);
        // Installed 0.2.34 can overwrite its unsent edits when it reconnects
        // after a rejected push, so a client below the minimum must not reconnect.
        requireWritable(client);
        return send(200, bootstrapSync(db,id,input,view));
      }
      if (path === '/v2/sync/pull' && req.method === 'POST') {
        return send(200, pullSync(db,id,await authenticatedBody(req,4096),view));
      }
      if (path === '/v2/sync/push' && req.method === 'POST') {
        const input = await authenticatedBody(req);
        requireWritable(client);
        requireMembership(db,id,clock());
        rejectUserWallpapers({files:{},tables:{user_preferences:(input.records??[]).filter(r=>r.table==='user_preferences' && r.row).map(r=>r.row)}});
        return send(200,pushSync(db,id,input,clock(),view,currentSession.device_class,currentSession.writer_id,deviceHeader(req)));
      }
      if (path === '/v2/lessons/complete' && req.method === 'POST') {
        const input = await authenticatedBody(req);
        requireWritable(client);
        requireMembership(db,id,clock());
        return send(200, completeLesson(db,id,input,clock(),currentSession.device_class,view,currentSession.writer_id,deviceHeader(req)));
      }
      if (path === '/v2/salary/settle' && req.method === 'POST') {
        const input = await authenticatedBody(req,4096);
        requireWritable(client);
        requireMembership(db,id,clock());
        return send(200,settleSalaryRecord(db,id,input,clock()));
      }
      if (path === '/v2/salary/corrections/confirm' && req.method === 'POST') {
        const input = await authenticatedBody(req,4096);
        requireWritable(client);
        requireMembership(db,id,clock());
        return send(200,confirmSalaryAdjustment(db,id,input,clock()));
      }
      if (path === '/v2/salary/status' && req.method === 'GET') return send(200,salaryLedgerStatus(db,id));
      if (path === '/v2/payroll/device' && req.method === 'POST') {
        const input = await authenticatedBody(req, 4096);
        requireWritable(client);
        return send(200, claimPayrollDevice(db, id, input.deviceId, clock()));
      }
      if (path === '/v2/payroll/device/switch' && req.method === 'POST') {
        const input = await authenticatedBody(req, 4096);
        requireWritable(client);
        requireMembership(db, id, clock());
        return send(200, switchPayrollDevice(db, id, input.deviceId, input.cursor, clock()));
      }
      // 规则框架迁移助手（任务 11）。只读查询不要求会员；开始、上传快照与切换要求可写会员（会员只读账号不能切换）。
      if (path === '/v2/rule-migration/status' && req.method === 'GET') return send(200,ruleMigration.status(id));
      if (path === '/v2/rule-migration/begin' && req.method === 'POST') {
        const input = await authenticatedBody(req,4096);
        requireWritable(client);
        requireMembership(db,id,clock());
        return send(200,ruleMigration.begin(id,input));
      }
      if (path === '/v2/rule-migration/abandon' && req.method === 'POST') return send(200,ruleMigration.abandon(id,await authenticatedBody(req,4096)));
      if (path === '/v2/rule-migration/backup' && req.method === 'POST') {
        rate(`migration-backup:${id}`,20);
        const input = await authenticatedBody(req,24*1024*1024);
        requireWritable(client);
        requireMembership(db,id,clock());
        return send(200,ruleMigration.uploadBackup(id,input));
      }
      if (path === '/v2/rule-migration/backup' && req.method === 'GET') {
        rate(`migration-backup:${id}`,20);
        return send(200,ruleMigration.downloadBackup(id,new URL(req.url,'http://localhost').searchParams.get('operationId')));
      }
      if (path === '/v2/rule-migration/commit' && req.method === 'POST') {
        const input = await authenticatedBody(req);
        requireWritable(client);
        requireMembership(db,id,clock());
        return send(200,ruleMigration.commit(id,input,view));
      }
      if (path === '/v2/rule-migration/reports' && req.method === 'POST') {
        rate(`migration-report:${id}`,60);
        return send(200,ruleMigration.report(id,await authenticatedBody(req,5*1024*1024)));
      }
      if(path==='/v1/data-requests' && req.method==='GET') return send(200,{rows:listTransfers(db,id)});
      if(path==='/v1/data-requests' && req.method==='POST') {
        rate(`transfer:${id}`,20);
        return send(201,requestTransfer(db,id,await authenticatedBody(req,4096),clock()));
      }
      if(path==='/v1/data-download' && req.method==='GET') {
        const requestId=new URL(req.url,'http://localhost').searchParams.get('id');
        const row=db.prepare("SELECT payload FROM data_requests WHERE id=? AND user_id=? AND kind='export' AND status='approved'").get(requestId,id);
        if(!row?.payload) throw new Failure(403,'导出申请尚未批准或不存在');
        return send(200,{pack:view.pack(JSON.parse(row.payload)),profile:accountProfile(db,id)});
      }
      if(path==='/v1/legacy-migration' && req.method==='POST') {
        const input=await authenticatedBody(req,40*1024*1024);
        requireWritable(client);
        if(!/^[a-f0-9]{64}$/.test(input.source??'')) throw new Failure(400,'旧资料标识无效');
        let original;
        try { original=JSON.parse(input.originalJson); } catch { throw new Failure(400,'旧资料格式无效'); }
        rejectUserWallpapers(original);
        rejectUserWallpapers(input.pack);
        validatePack(original);
        db.exec('BEGIN IMMEDIATE');
        try {
          const receipt=db.prepare('SELECT * FROM legacy_migrations WHERE source=?').get(input.source);
          if(receipt) {
            if(receipt.user_id!==id) throw new Failure(409,'此单机资料已经迁移至其他账号');
          } else {
            if(db.prepare('SELECT 1 FROM legacy_migrations WHERE user_id=?').get(id)) throw new Failure(409,'此账号已完成首次单机迁移，新增资料请在设置中直接导入数据包');
            requireMembership(db,id,clock());
            const next=replaceSnapshot(db,id,input.revision,input.pack,clock(),view);
            db.prepare('INSERT INTO legacy_migrations VALUES(?,?,?,?,?)').run(input.source,id,next,clock(),input.originalJson);
          }
          const snapshot=db.prepare('SELECT * FROM snapshots WHERE user_id=?').get(id);
          const result={revision:snapshot.revision,pack:view.pack(JSON.parse(snapshot.payload)),source:input.source,alreadyMigrated:!!receipt,originalDigest:hash(db.prepare('SELECT original_payload FROM legacy_migrations WHERE source=?').get(input.source).original_payload)};
          db.exec('COMMIT');
          return send(200,result);
        } catch(error) { db.exec('ROLLBACK');throw error; }
      }
      if (path === '/v1/snapshot' && req.method === 'PUT') {
        requireMembership(db, id, clock());
        const { revision, pack } = await authenticatedBody(req);
        requireWritable(client);
        if (!Number.isSafeInteger(revision) || revision < 0 || pack?.format !== 'teacher-time-manager-datapack' || pack.version !== 2 || !pack.tables || !pack.files) throw new Failure(400, '资料格式不正确');
        rejectUserWallpapers(pack);
        db.exec('BEGIN IMMEDIATE');
        try {
          requireMembership(db,id,clock());
          const next=replaceSnapshot(db,id,revision,pack,clock(),view);
          const saved=JSON.parse(db.prepare('SELECT payload FROM snapshots WHERE user_id=?').get(id).payload);
          db.exec('COMMIT');
          return send(200,{revision:next,cleanup:saved.cleanup??{},...(saved.cleanup?{pack:view.pack(saved)}:{})});
        } catch(error) {db.exec('ROLLBACK');throw error;}
      }
      throw new Failure(404, '接口不存在');
    } catch (error) {
      if (!res.headersSent) send(error.status ?? 500, error.status ? { message: error.message, ...(typeof error.code === 'string' && /^E_[A-Z_]+$/.test(error.code) ? { code: error.code } : {}) } : { message: '服务暂时不可用' }, error.status === 429 && error.retryAfter ? { 'Retry-After': String(error.retryAfter) } : {});
    }
  });
  server.requestTimeout = 30000;
  server.headersTimeout = 15000;
  return { server, db, mobilePush, ruleCatalog, ruleMigration, close: async () => { clearInterval(salarySweep); await mobilePush.close(); await ruleEngine.close(); return new Promise(resolve => { server.close(() => { db.close(); resolve(); }); server.closeIdleConnections(); }); } };
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  const service = createService({ directory: process.env.DATA_DIR ?? './data', registration: process.env.REGISTRATION_OPEN !== 'false', minSyncVersion: process.env.MIN_SYNC_APP_VERSION || null });
  service.server.listen(Number(process.env.PORT ?? 8080), process.env.HOST ?? '127.0.0.1');
  for (const signal of ['SIGINT','SIGTERM']) process.on(signal, async () => { await service.close(); process.exit(0); });
}
