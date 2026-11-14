// 规则签名密钥离线生成工具。与软件更新签名、离线授权密钥必须是三把不同的密钥，本工具不进入发布包、不联网。
// 用法（在 server/ 下）：node deploy/generate-rule-signing-key.mjs [--out <目录>]
//   生成 Ed25519 私钥（PKCS#8 PEM，写到 <目录>/rule-signing-key.pem，权限 600），
//   并在终端输出：密钥 ID、32 字节公钥的 base64、以及写入客户端的代码片段。
// 私钥只写文件、绝不打印；请把私钥文件安全放到服务器（见 README-admin.md「规则签名密钥」）。
import {generateKeyPairSync, createHash} from 'node:crypto';
import {mkdirSync, writeFileSync, chmodSync} from 'node:fs';
import {join, resolve} from 'node:path';

const outIndex = process.argv.indexOf('--out');
const outDir = resolve(outIndex > 0 ? process.argv[outIndex + 1] : '.');
mkdirSync(outDir, {recursive: true});

const {publicKey, privateKey} = generateKeyPairSync('ed25519');
const privatePem = privateKey.export({type: 'pkcs8', format: 'pem'});
const raw = publicKey.export({format: 'der', type: 'spki'}).subarray(-32);
const publicKeyB64 = raw.toString('base64');
const keyId = `ed25519:${createHash('sha256').update(raw).digest('hex').slice(0, 16)}`;

const privatePath = join(outDir, 'rule-signing-key.pem');
writeFileSync(privatePath, privatePem, {mode: 0o600});
chmodSync(privatePath, 0o600);

console.log('密钥 ID：' + keyId);
console.log('公钥（base64，写入客户端）：' + publicKeyB64);
console.log('私钥文件：' + privatePath);
console.log('');
console.log('客户端写入 app_flutter/lib/domain/services/rule_package_trust.dart：');
console.log(`const trustedRuleSigningKeys = <RuleSigningKey>[`);
console.log(`  const RuleSigningKey(keyId: '${keyId}', publicKey: '${publicKeyB64}'),`);
console.log(`];`);
console.log('');
console.log('服务器放置（systemd 部署）：');
console.log('  scp ' + privatePath + ' root@47.95.156.46:/etc/teacher-time-cloud/rule-signing-key.pem');
console.log('  ssh root@47.95.156.46 "chown root:teacher-time-cloud /etc/teacher-time-cloud/rule-signing-key.pem && chmod 640 /etc/teacher-time-cloud/rule-signing-key.pem"');
