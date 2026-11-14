// Isolated reproduction: no production endpoint or database is used.
import assert from 'node:assert/strict';
import http from 'node:http';
import { mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createService } from '../server/src/server.mjs';
const directory = mkdtempSync(join(tmpdir(), 'ttm-review-'));
const service = createService({ directory });
await new Promise(resolve => service.server.listen(0, '127.0.0.1', resolve));
const port = service.server.address().port;
try {
  const registered = await fetch(`http://127.0.0.1:${port}/v1/register`, {
    method: 'POST', body: JSON.stringify({ email: 'audit@example.com', password: 'audit-password-only' }),
  }).then(r => r.json());
  const payload = JSON.stringify({revision: 0, pack: {
    format: 'teacher-time-manager-datapack', version: 2, tables: {}, files: {},
  }});
  let received;
  const began = new Promise(resolve => service.server.once('request', resolve));
  const response = new Promise((resolve, reject) => {
    received = http.request({host: '127.0.0.1', port, path: '/v1/snapshot', method: 'PUT',
      headers: {Authorization: `Bearer ${registered.token}`, 'Content-Type': 'application/json'}}, res => {
      res.resume(); res.on('end', () => resolve(res.statusCode));
    }); received.on('error', reject);
  });
  received.write(payload.slice(0, 1));
  await began;
  service.db.prepare('DELETE FROM sessions WHERE user_id=?').run(registered.userId);
  received.end(payload.slice(1));
  const status = await response;
  assert.equal(status, 401, 'A revoked session must not commit its pending write');
  assert.equal(service.db.prepare('SELECT revision FROM snapshots WHERE user_id=?').get(registered.userId), undefined);
  console.log('VERIFIED: revoked in-flight session rejected (HTTP 401, no snapshot written)');
} finally { await service.close(); }
