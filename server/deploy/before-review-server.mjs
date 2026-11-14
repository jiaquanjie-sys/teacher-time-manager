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
  installMembership(db);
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
  function issue(id) {
    db.prepare('INSERT INTO user_activity(user_id,last_login) VALUES(?,?) ON CONFLICT(user_id) DO UPDATE SET last_login=excluded.last_login').run(id,clock());
    claimTrial(db,id,clock());
    db.prepare('DELETE FROM sessions WHERE expires<=?').run(clock());
    const token = randomBytes(32).toString('hex');
    db.prepare('INSERT INTO sessions VALUES(?,?,?)').run(hash(token), id, clock() + 24 * 60 * 60000);
    return { token, userId: id };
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
        const email = typeof input.email === 'string' ? input.email.trim().toLowerCase() : '';
        const password = typeof input.password === 'string' ? input.password : '';
        if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) || email.length > 254 || password.length < 10 || password.length > 128) throw new Failure(400, '请输入有效邮箱和10至128位密码');
        rate(`email:${email}`, 15);
        if (path === '/v1/register') {
          if (!registration) throw new Failure(403, '注册暂未开放');
          const salt = randomBytes(16).toString('hex');
          const encoded = (await passwordHash(password, salt)).toString('hex');
          const id = randomUUID();
          try { db.prepare('INSERT INTO users VALUES(?,?,?,?)').run(id,email,salt,encoded); }
          catch (e) { if (e.code === 'ERR_SQLITE_ERROR' && String(e.message).includes('UNIQUE')) throw new Failure(409, '该邮箱无法注册，请尝试登录'); throw e; }
          db.prepare('INSERT INTO user_activity(user_id,registered) VALUES(?,?)').run(id,clock());
          return send(201, issue(id));
        }
        const row = db.prepare('SELECT * FROM users WHERE email=?').get(email);
        const actual = await passwordHash(password, row?.salt ?? 'missing-account-salt');
        if (!row || !timingSafeEqual(actual, Buffer.from(row.password_hash,'hex'))) throw new Failure(401, '邮箱或密码错误');
        if (db.prepare('SELECT password_hash FROM users WHERE id=?').get(row.id)?.password_hash !== row.password_hash) throw new Failure(401, '密码已变更，请使用新密码登录');
        return send(200, issue(row.id));
      }
      const id = user(req);
      rate(`user:${id}`, 300);
      if(path==='/v1/review-institutions'&&req.method==='GET')return send(200,{rows:reviewCatalog(db)});
      if(path==='/v1/review-staff'&&req.method==='POST'){
        rate(`staff:${id}`,30);requireMembership(db,id,clock());
        const input=await body(req,4096);requireMembership(db,id,clock());
        return send(200,requestReviewStaff(db,id,input,clock()));
      }
      const social=/^\/v1\/reviews\/([^/]+)\/(likes|comments)$/.exec(path);
      if(path.startsWith('/v1/review-images/')&&req.method==='GET')return send(200,getReviewImage(db,id,path.split('/').pop()));
      if(path.startsWith('/v1/review-comments/')&&req.method==='DELETE')return send(200,removeReviewComment(db,id,path.split('/').pop()));
      if(social){
        const reviewId=social[1];
        if(social[2]==='likes'&&req.method==='POST'){rate(`like:${id}`,120);return send(200,likeReview(db,id,reviewId,(await body(req,1024)).liked));}
        if(social[2]==='comments'&&req.method==='GET'){const q=new URL(req.url,'http://localhost').searchParams;return send(200,listReviewComments(db,id,reviewId,Math.max(1,Math.min(100000,Math.floor(Number(q.get('page'))||1)))));}
        if(social[2]==='comments'&&req.method==='POST'){rate(`comment:${id}`,60);requireMembership(db,id,clock());const input=await body(req,8192);requireMembership(db,id,clock());return send(200,addReviewComment(db,id,reviewId,input,clock()));}
      }
      if(path==='/v1/reviews'&&req.method==='GET'){
        const query=new URL(req.url,'http://localhost').searchParams;
        const page=Math.max(1,Math.min(100000,Math.floor(Number(query.get('page'))||1)));
        return send(200,listSharedReviews(db,id,{institutionId:query.get('institutionId')??'',role:query.get('role'),page,staffId:query.get('staffId')||undefined,sort:query.get('sort')||'latest'}));
      }
      if(path==='/v1/reviews'&&req.method==='POST'){
        rate(`review:${id}`,30);
        requireMembership(db,id,clock());
        const input=await body(req,18*1024*1024);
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
        const input = await body(req, 4096);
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
      if (path === '/v1/snapshot' && req.method === 'PUT') {
        requireMembership(db, id, clock());
        const { revision, pack } = await body(req);
        if (!Number.isSafeInteger(revision) || revision < 0 || pack?.format !== 'teacher-time-manager-datapack' || pack.version !== 2 || !pack.tables || !pack.files) throw new Failure(400, '资料格式不正确');
        const payload = JSON.stringify(pack);
        db.exec('BEGIN IMMEDIATE');
        try {
          requireMembership(db, id, clock());
          const old = db.prepare('SELECT revision,payload FROM snapshots WHERE user_id=?').get(id);
          if ((old?.revision ?? 0) !== revision) throw new Failure(409, '其他设备已经保存了新资料。请导出本机资料，再退出并重新登录；不要覆盖云端资料。');
          if (old) db.prepare('INSERT OR REPLACE INTO snapshot_history VALUES(?,?,?)').run(id, old.revision, old.payload);
          db.prepare('INSERT INTO snapshots VALUES(?,?,?) ON CONFLICT(user_id) DO UPDATE SET revision=excluded.revision,payload=excluded.payload').run(id, revision + 1, payload);
          db.prepare('DELETE FROM snapshot_history WHERE user_id=? AND revision<?').run(id, revision - 4);
          db.prepare('INSERT INTO user_activity(user_id,snapshot_updated) VALUES(?,?) ON CONFLICT(user_id) DO UPDATE SET snapshot_updated=excluded.snapshot_updated').run(id,clock());
          db.exec('COMMIT');
        } catch (error) { db.exec('ROLLBACK'); throw error; }
        return send(200, { revision: revision + 1 });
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
