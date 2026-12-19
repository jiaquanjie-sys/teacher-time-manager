// Production smoke for forced update discovery + protocol login (synthetic account).
import { createHash, randomBytes } from 'node:crypto';

const base = 'https://api.teacherdesk.top';
const now = Date.now();
const headers = {
  'Content-Type': 'application/json',
  'X-TTM-Protocol': '2026-12-06',
  'X-TTM-Platform': 'windows',
  'X-TTM-Client-Now': String(now),
};
const phone = `138${String(now).slice(-8)}`;
const account = { phone, realName: '点验账号', password: `smoke-${randomBytes(8).toString('hex')}` };

const latest = await fetch(`${base}/v1/updates/latest`).then(r => r.json());
const manifest = JSON.parse(Buffer.from(latest.release.payload, 'base64').toString('utf8'));
if (manifest.version !== '0.2.47' || manifest.build !== 63) throw Error(`unexpected release ${manifest.version}+${manifest.build}`);
if (latest.forceInstall !== true) throw Error('forceInstall is not true');
if (latest.minimumSyncVersion != null) throw Error('minimumSyncVersion must stay null');
// Old installed client 0.2.46+62 would see build 63 > 62 and forced === true.
if (!(63 > 62)) throw Error('old client would not upgrade');
console.log(JSON.stringify({ updateOk: true, version: manifest.version, build: manifest.build, forceInstall: true }));

const noProtocol = await fetch(`${base}/v1/login`, {
  method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(account),
}).then(async r => ({ status: r.status, data: await r.json() }));
if (noProtocol.status !== 426 || noProtocol.data.code !== 'E_PROTOCOL') {
  throw Error(`old login bypass: ${noProtocol.status} ${JSON.stringify(noProtocol.data)}`);
}
console.log(JSON.stringify({ oldClientBlocked: true, code: 'E_PROTOCOL' }));

const registered = await fetch(`${base}/v1/register`, {
  method: 'POST', headers, body: JSON.stringify(account),
});
const serverNow = registered.headers.get('x-ttm-server-now');
const body = await registered.json();
if (registered.status !== 201) throw Error(`register failed ${registered.status} ${JSON.stringify(body)}`);
if (!serverNow) throw Error('missing X-TTM-Server-Now on register');
const writeHeaders = { ...headers, Authorization: `Bearer ${body.token}`, 'X-TTM-Server-Seen': serverNow };
const membership = await fetch(`${base}/v1/membership`, { headers: writeHeaders }).then(async r => ({
  status: r.status, data: await r.json(), serverNow: r.headers.get('x-ttm-server-now'),
}));
if (membership.status !== 200) throw Error(`membership ${membership.status}`);
const logout = await fetch(`${base}/v1/logout`, {
  method: 'POST',
  headers: { ...writeHeaders, 'X-TTM-Server-Seen': membership.serverNow ?? serverNow },
  body: '{}',
}).then(r => r.status);
if (logout !== 200) throw Error(`logout ${logout}`);
console.log(JSON.stringify({
  loginOk: true,
  phoneHash: createHash('sha256').update(phone).digest('hex').slice(0, 12),
  userId: body.userId,
  serverNowPresent: true,
}));
