import {generateKeyPairSync} from 'node:crypto';
import {readFileSync, writeFileSync} from 'node:fs';
import {requestEngine} from '../src/salary-engine.mjs';
import {createRuleSigner} from '../src/rule-signing.mjs';

// 生成 app_flutter/test/fixtures/rule-signature-test.json：Dart 客户端与 Node 服务端验证同一份签名。
// 每次运行都临时生成测试密钥，只写出公钥和签名；这些密钥只用于测试，绝不能作为生产密钥。
const signer = () => createRuleSigner(generateKeyPairSync('ed25519').privateKey.export({type: 'pkcs8', format: 'pem'}));
const [active, retired, revoked, untrusted] = [signer(), signer(), signer(), signer()];
const text = readFileSync(new URL('../../rule-packs/gate-samples/official-grade-hourly.ttmrule', import.meta.url), 'utf8');
const {result} = requestEngine({op: 'canonical', package: text});
const statement = {packageId: result.id, version: result.version, contentHash: result.contentHash};
const fixture = {
  note: '测试专用：密钥在生成本文件时临时创建，私钥未保存，不能用于生产',
  trustedKeys: [
    {keyId: active.keyId, publicKey: active.publicKey, status: 'active'},
    {keyId: retired.keyId, publicKey: retired.publicKey, status: 'retired'},
    {keyId: revoked.keyId, publicKey: revoked.publicKey, status: 'active'},
  ],
  revokedKeyIds: [revoked.keyId],
  package: {...statement, content: result.canonical},
  signatures: {
    active: active.sign(statement),
    retired: retired.sign(statement),
    revoked: revoked.sign(statement),
    untrusted: untrusted.sign(statement),
  },
};
writeFileSync(new URL('../../app_flutter/test/fixtures/rule-signature-test.json', import.meta.url), `${JSON.stringify(fixture, null, 2)}\n`);
console.log(`已写入测试签名样例：${statement.packageId} ${statement.version} ${statement.contentHash}`);
