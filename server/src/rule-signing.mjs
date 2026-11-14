import {createHash, createPrivateKey, createPublicKey, sign, verify} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {requestEngine} from './salary-engine.mjs';

// 官方规则包的完整性：内容摘要 = SHA-256(规范化 JSON 的 UTF-8 字节)，签名 = Ed25519(签名声明)。
// 与软件更新、离线授权使用同一算法（node:crypto / 客户端 ed25519_edwards），但密钥各自独立。
// 生产私钥由部署人员离线生成并放在服务器上，代码不会自动生成；测试只用测试时临时生成的密钥。
export const ruleSignatureFormat = 'ttm-rule-signature-v1';
export const ruleSignatureAlgorithm = 'ed25519';

const fail = (message, code, status = 400) => Object.assign(new Error(message), {status, code});
const sha256 = data => createHash('sha256').update(data).digest('hex');
const officialIdPattern = /^official(\.[A-Za-z0-9][A-Za-z0-9_-]*)+$/;
const versionPattern = /^(0|[1-9]\d{0,8})\.(0|[1-9]\d{0,8})\.(0|[1-9]\d{0,8})$/;
const hashPattern = /^[0-9a-f]{64}$/;
const keyIdPattern = /^ed25519:[0-9a-f]{16}$/;

const rawPublicKey = key => createPublicKey(key).export({format: 'der', type: 'spki'}).subarray(-32);
const publicKeyFromRaw = raw => createPublicKey({key: {kty: 'OKP', crv: 'Ed25519', x: Buffer.from(raw).toString('base64url')}, format: 'jwk'});

// 密钥 ID 由公钥决定：ed25519: + SHA-256(32 字节公钥) 的前 16 位十六进制。
export function ruleKeyId(publicKey) {
  const raw = typeof publicKey === 'string' ? Buffer.from(publicKey, 'base64') : Buffer.from(publicKey);
  if (raw.length !== 32) throw fail('规则签名公钥必须是 32 字节 Ed25519 公钥', 'E_SIGNATURE_KEY');
  return `ed25519:${sha256(raw).slice(0, 16)}`;
}

// 签名声明只含 ASCII 字段、键按字母序写出，Dart 与 Node 拼出的字节完全相同。
export function ruleSignatureStatement({packageId, version, contentHash, keyId}) {
  if (typeof packageId !== 'string' || packageId.length > 128 || !officialIdPattern.test(packageId)) throw fail('只有 official. 开头的规则包才能签名', 'E_SIGNATURE');
  if (typeof version !== 'string' || !versionPattern.test(version)) throw fail('版本号必须是「主.次.修」三段式', 'E_SIGNATURE');
  if (typeof contentHash !== 'string' || !hashPattern.test(contentHash)) throw fail('内容摘要必须是 64 位小写十六进制 SHA-256', 'E_SIGNATURE');
  if (typeof keyId !== 'string' || !keyIdPattern.test(keyId)) throw fail('密钥 ID 格式不正确', 'E_SIGNATURE');
  return JSON.stringify({alg: ruleSignatureAlgorithm, contentHash, format: ruleSignatureFormat, keyId, packageId, version});
}

export function createRuleSigner(privateKeyPem) {
  const key = createPrivateKey(privateKeyPem);
  if (key.asymmetricKeyType !== 'ed25519') throw fail('规则签名私钥必须是 Ed25519', 'E_SIGNATURE_KEY');
  const raw = rawPublicKey(key);
  const keyId = ruleKeyId(raw);
  return {
    keyId,
    publicKey: raw.toString('base64'),
    sign({packageId, version, contentHash}) {
      const statement = ruleSignatureStatement({packageId, version, contentHash, keyId});
      return {keyId, signature: sign(null, Buffer.from(statement, 'utf8'), key).toString('base64')};
    },
  };
}

// trustedKeys: [{publicKey: 32 字节公钥的 base64, keyId?, status: 'active' | 'retired'}]。
// active 为当前签名密钥，retired 只用于验证已发布版本；revokedKeyIds 中的密钥签过的内容一律不认。
// 撤销只能增加：多个来源的撤销列表取并集。
export function createRuleVerifier({trustedKeys = [], revokedKeyIds = []} = {}) {
  const revoked = new Set(revokedKeyIds);
  const keys = new Map();
  for (const entry of trustedKeys) {
    const keyId = ruleKeyId(entry.publicKey);
    if (entry.keyId != null && entry.keyId !== keyId) throw fail(`受信任公钥的 ID 应为 ${keyId}，配置写的是 ${entry.keyId}`, 'E_SIGNATURE_KEY');
    if (!['active', 'retired'].includes(entry.status ?? 'active')) throw fail('受信任公钥的状态只能是 active 或 retired', 'E_SIGNATURE_KEY');
    keys.set(keyId, {key: publicKeyFromRaw(Buffer.from(entry.publicKey, 'base64')), status: entry.status ?? 'active'});
  }
  return {
    trusted: () => [...keys.entries()].map(([keyId, {status}]) => ({keyId, status, revoked: revoked.has(keyId)})),
    withRevocations: ids => createRuleVerifier({trustedKeys, revokedKeyIds: [...revoked, ...ids]}),
    // 任意一个未撤销的受信任密钥验证通过即可；返回所用密钥。
    verify({packageId, version, contentHash, signatures}) {
      if (!Array.isArray(signatures) || !signatures.length || signatures.length > 8) throw fail('官方规则包缺少签名', 'E_SIGNATURE');
      const reasons = [];
      for (const {keyId, signature} of signatures) {
        if (revoked.has(keyId)) { reasons.push(`密钥 ${keyId} 已撤销`); continue; }
        const trusted = keys.get(keyId);
        if (!trusted) { reasons.push(`密钥 ${keyId} 不在受信任列表中`); continue; }
        const statement = ruleSignatureStatement({packageId, version, contentHash, keyId});
        const bytes = typeof signature === 'string' ? Buffer.from(signature, 'base64') : null;
        if (bytes?.length === 64 && verify(null, Buffer.from(statement, 'utf8'), trusted.key, bytes)) return {keyId, status: trusted.status};
        reasons.push(`密钥 ${keyId} 的签名无效`);
      }
      throw fail(`官方规则包 ${packageId} ${version} 的签名验证失败：${reasons.join('；')}`, 'E_SIGNATURE');
    },
  };
}

// 内容必须是规范化文本本身：摘要按收到的字节计算，再用引擎确认它就是规范化结果、身份与声明一致。
export function verifyOfficialPackage({content, contentHash, packageId, version, signatures}, verifier) {
  if (typeof content !== 'string') throw fail('规则包内容缺失', 'E_INTEGRITY');
  if (sha256(Buffer.from(content, 'utf8')) !== contentHash) throw fail('规则包内容与摘要不符，内容可能被改动', 'E_INTEGRITY');
  const canonical = requestEngine({op: 'canonical', package: content});
  if (!canonical.ok) throw fail(canonical.error.aiText, canonical.error.code);
  if (canonical.result.canonical !== content) throw fail('规则包内容不是规范化文本，无法核对摘要', 'E_INTEGRITY');
  if (canonical.result.id !== packageId || canonical.result.version !== version) throw fail('规则包内容中的 id 或版本与签名声明不一致', 'E_INTEGRITY');
  return verifier.verify({packageId, version, contentHash, signatures});
}

// 签名私钥只从部署配置读取（PKCS#8 PEM 文件，默认由 TTM_RULE_SIGNING_KEY_FILE 指定）；未配置返回 signer: null。
// 错误信息不含密钥内容。
export function loadRuleSigner(file = process.env.TTM_RULE_SIGNING_KEY_FILE) {
  if (!file) return {signer: null, error: null};
  try { return {signer: createRuleSigner(readFileSync(file, 'utf8')), error: null}; }
  catch (error) { return {signer: null, error: `规则签名密钥无法使用（${error.code ?? 'E_SIGNATURE_KEY'}）：请检查 TTM_RULE_SIGNING_KEY_FILE 指向的 Ed25519 私钥文件`}; }
}

const officialGate = (text, previous) => ({op: 'gate', package: text, input: {mode: 'official', channel: 'admin', ...(previous == null ? {} : {previous})}});
function releaseFields(gate, canonical, signer) {
  if (!gate.ok) throw fail(gate.error.aiText, gate.error.code);
  if (!gate.result.accepted) throw Object.assign(fail(gate.result.aiText, 'E_GATE'), {report: gate.result});
  if (!canonical.ok) throw fail(canonical.error.aiText, canonical.error.code);
  const {result} = canonical;
  const {keyId, signature} = signer.sign({packageId: result.id, version: result.version, contentHash: result.contentHash});
  return {
    id: result.id, version: result.version, language: result.language,
    content: result.canonical, content_hash: result.contentHash,
    signature, signing_key_id: keyId, report: gate.result,
  };
}

// 后台发布前：按官方模式跑完把关（含用规则包 semanticParams 运行的平台语义测试集），
// 通过后生成可写入 rule_packages 的字段。
export function prepareOfficialRelease(text, signer) {
  const gate = requestEngine(officialGate(text));
  return releaseFields(gate, gate.ok && gate.result.accepted ? requestEngine({op: 'canonical', package: text}) : null, signer);
}

// 同上，但通过工作线程执行引擎（request 返回 Promise），并可带上一版本做版本规则检查。
export async function prepareOfficialReleaseAsync(request, text, signer, {previous} = {}) {
  const gate = await request(officialGate(text, previous));
  return releaseFields(gate, gate.ok && gate.result.accepted ? await request({op: 'canonical', package: text}) : null, signer);
}
