import http from 'node:http';
import { DatabaseSync } from 'node:sqlite';
import { randomBytes, randomUUID, scrypt, timingSafeEqual, createHash } from 'node:crypto';
import { promisify } from 'node:util';
import { mkdirSync } from 'node:fs';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { installMembership, membership, redeemCode, requireMembership, claimTrial, claimExpiryReminder } from './membership.mjs';
import { createAdminHandler } from './admin-web.mjs';
import { installReviews,reviewCatalog,listSharedReviews,saveSharedReview,deleteSharedReview,requestReviewStaff,getReviewImage,likeReview,listReviewComments,addReviewComment,removeReviewComment } from './reviews.mjs';

import { installTransfers, requestTransfer, listTransfers, replaceSnapshot, validatePack } from './data-transfers.mjs';

import { installProfiles, accountProfile, phoneNumber, realName, emailAddress, findLogin } from './account-profiles.mjs';

import {installWallpapers,wallpaperCatalog,wallpaperImage,rejectUserWallpapers} from './wallpapers.mjs';
const derive = promisify(scrypt);
const hash = value => createHash('sha256').update(value).digest('hex');
const MAX_BODY = 20 * 1024 * 1024;
class Failure extends Error { constructor(status, message) { super(message); this.status = status; } }

export function createService({ directory = './data', registration = true, clock = Date.now } = {}) {
  mkdirSync(directory, { recursive: true });
  const db = new DatabaseSync(resolve(directory, 'cloud.sqlite'));
  db.exec(`PRAGMA journal_mode=WAL; PRAGMA foreign_keys=ON; PRAGMA busy_timeout=5000;
    CREATE TABLE IF NOT EXISTS users(id TEXT PRIMARY KEY, email TEXT UNIQUE NOT NULL, salt TEXT NOT NULL, password_hash TEXT NOT NULL);
    CREATE TABLE IF NOT EXISTS sessions(token_hash TEXT PRIMARY KEY, user_id TEXT NOT NULL REFERENCES users(id), expires INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS snapshots(user_id TEXT PRIMARY KEY REFERENCES users(id), revision INTEGER NOT NULL, payload TEXT NOT NULL);
    CREATE TABLE IF NOT EXISTS snapshot_history(user_id TEXT NOT NULL REFERENCES users(id), revision INTEGER NOT NULL, payload TEXT NOT NULL, PRIMARY KEY(user_id,revision));`);
  const limits = new Map();
  installProfiles(db);
  installWallpapers(db);
  installMembership(db);
  installTransfers(db);
  installReviews(db);
  const adminHandler = createAdminHandler(db, clock);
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
    if (++item.count > max) throw new Failure(429, '请求过于频繁，请稍后重试');
  }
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
  function user(req) {
    const auth = req.headers.authorization ?? '';
    if (!/^Bearer [a-f0-9]{64}$/.test(auth)) throw new Failure(401, '请重新登录');
    const row = db.prepare('SELECT user_id FROM sessions WHERE token_hash=? AND expires>?').get(hash(auth.slice(7)), clock());
    if (!row) throw new Failure(401, '登录已过期，请重新登录');
    return row.user_id;
  }
  async function authenticatedBody(req, maximum = MAX_BODY) {
    const expected = user(req);
    const input = await body(req, maximum);
    if (user(req) !== expected) throw new Failure(401, '登录已失效，请重新登录');
    return input;
  }
  function issue(id) {
    db.prepare('INSERT INTO user_activity(user_id,last_login) VALUES(?,?) ON CONFLICT(user_id) DO UPDATE SET last_login=excluded.last_login').run(id,clock());
    claimTrial(db,id,clock());
    db.prepare('DELETE FROM sessions WHERE expires<=?').run(clock());
    const token = randomBytes(32).toString('hex');
    db.prepare('INSERT INTO sessions VALUES(?,?,?)').run(hash(token), id, clock() + 24 * 60 * 60000);
    return { token, userId: id, profile:accountProfile(db,id) };
  }
  const server = http.createServer(async (req, res) => {
    res.setHeader('Content-Type', 'application/json; charset=utf-8');
    res.setHeader('Cache-Control', 'no-store');
    res.setHeader('X-Content-Type-Options', 'nosniff');
    const send = (status, value) => { res.writeHead(status); res.end(JSON.stringify(value)); };
    try {
      const path = new URL(req.url, 'http://localhost').pathname;
      if (path === '/admin' || path.startsWith('/admin/')) return await adminHandler(req, res);
      if (path === '/health' && req.method === 'GET') return send(200, { ok: true });
      if (['/v1/register','/v1/login'].includes(path) && req.method === 'POST') {
        // Only trust the direct peer. The bundled proxy supplies the real IP, without accepting client supplied headers.
        const peer = process.env.TRUST_PROXY === '1' ? req.headers['x-real-ip'] : req.socket.remoteAddress;
        rate(`ip:${peer}`, 30);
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
          return send(201, issue(id));
        }
        const row = findLogin(db,identifier);
        if(row) rate(`account-login:${row.id}`,15);
        const actual = await passwordHash(password, row?.salt ?? 'missing-account-salt');
        if (!row || !timingSafeEqual(actual, Buffer.from(row.password_hash,'hex'))) throw new Failure(401, '账号或密码错误');
        if (db.prepare('SELECT password_hash FROM users WHERE id=?').get(row.id)?.password_hash !== row.password_hash) throw new Failure(401, '密码已变更，请使用新密码登录');
        return send(200, issue(row.id));
      }
      const id = user(req);
      rate(`user:${id}`, 300);
      if(path==='/v1/wallpapers' && req.method==='GET')return send(200,{rows:wallpaperCatalog(db)});
      if(path.startsWith('/v1/wallpapers/') && req.method==='GET')return send(200,wallpaperImage(db,path.slice('/v1/wallpapers/'.length)));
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
        return send(200, row ? { revision: row.revision, pack: JSON.parse(row.payload) } : { revision: 0, pack: null });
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
        return send(200,{pack:JSON.parse(row.payload),profile:accountProfile(db,id)});
      }
      if(path==='/v1/legacy-migration' && req.method==='POST') {
        const input=await authenticatedBody(req,40*1024*1024);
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
            const next=replaceSnapshot(db,id,input.revision,input.pack,clock());
            db.prepare('INSERT INTO legacy_migrations VALUES(?,?,?,?,?)').run(input.source,id,next,clock(),input.originalJson);
          }
          const snapshot=db.prepare('SELECT * FROM snapshots WHERE user_id=?').get(id);
          const result={revision:snapshot.revision,pack:JSON.parse(snapshot.payload),source:input.source,alreadyMigrated:!!receipt,originalDigest:hash(db.prepare('SELECT original_payload FROM legacy_migrations WHERE source=?').get(input.source).original_payload)};
          db.exec('COMMIT');
          return send(200,result);
        } catch(error) { db.exec('ROLLBACK');throw error; }
      }
      if (path === '/v1/snapshot' && req.method === 'PUT') {
        requireMembership(db, id, clock());
        const { revision, pack } = await authenticatedBody(req);
        if (!Number.isSafeInteger(revision) || revision < 0 || pack?.format !== 'teacher-time-manager-datapack' || pack.version !== 2 || !pack.tables || !pack.files) throw new Failure(400, '资料格式不正确');
        rejectUserWallpapers(pack);
        db.exec('BEGIN IMMEDIATE');
        try {
          requireMembership(db,id,clock());
          const next=replaceSnapshot(db,id,revision,pack,clock());
          const saved=JSON.parse(db.prepare('SELECT payload FROM snapshots WHERE user_id=?').get(id).payload);
          db.exec('COMMIT');
          return send(200,{revision:next,cleanup:saved.cleanup??{},...(saved.cleanup?{pack:saved}:{})});
        } catch(error) {db.exec('ROLLBACK');throw error;}
      }
      throw new Failure(404, '接口不存在');
    } catch (error) {
      if (!res.headersSent) send(error.status ?? 500, { message: error.status ? error.message : '服务暂时不可用' });
    }
  });
  server.requestTimeout = 30000;
  server.headersTimeout = 15000;
  return { server, db, close: () => new Promise(resolve => { server.close(() => { db.close(); resolve(); }); server.closeIdleConnections(); }) };
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  const service = createService({ directory: process.env.DATA_DIR ?? './data', registration: process.env.REGISTRATION_OPEN !== 'false' });
  service.server.listen(Number(process.env.PORT ?? 8080), process.env.HOST ?? '127.0.0.1');
  for (const signal of ['SIGINT','SIGTERM']) process.on(signal, async () => { await service.close(); process.exit(0); });
}
