import {test} from 'node:test';
import assert from 'node:assert/strict';
import {generateKeyPairSync} from 'node:crypto';
import {existsSync, readFileSync} from 'node:fs';
import {join} from 'node:path';
import {handleEngineText, requestEngine} from '../src/salary-engine.mjs';
import {createRuleSigner, createRuleVerifier, prepareOfficialRelease, ruleKeyId, ruleSignatureStatement, verifyOfficialPackage} from '../src/rule-signing.mjs';
import {gateSamplesDir, referenceFile, sha256, sharedRequests} from '../tool/salary-engine-shared.mjs';
import {matchSubset} from './engine-match.mjs';

const requests = sharedRequests();
const reference = JSON.parse(readFileSync(referenceFile, 'utf8'));
const outsideRepo = '仓库外（例如 Docker 镜像）没有 rule-packs，跳过';
const gateCases = requests ? Object.entries(requests).filter(([, item]) => item.gate) : [];
const officialText = requests ? readFileSync(join(gateSamplesDir, 'official-grade-hourly.ttmrule'), 'utf8') : null;
const signatureFixture = new URL('../../app_flutter/test/fixtures/rule-signature-test.json', import.meta.url);

const problemCodes = result => [...new Set((result.problems ?? result.errors ?? []).map(p => p.code))].sort();
function failedChecks(result) {
  const checks = result.checks ?? result.gates?.find(g => g.gate === 'semantic')?.checks ?? [];
  return checks.filter(c => c.status === 'failed').map(c => c.id).sort();
}
const newSigner = () => createRuleSigner(generateKeyPairSync('ed25519').privateKey.export({type: 'pkcs8', format: 'pem'}));

test('gate cases: Node verdicts match the shared expectations and the Dart VM byte for byte', {skip: !requests && outsideRepo}, () => {
  assert.ok(gateCases.length >= 40);
  for (const [key, {text, gate: c}] of gateCases) {
    const responseText = handleEngineText(text);
    assert.equal(sha256(responseText), reference.responses[key]?.response, `${key}：与 Dart VM 结果不一致`);
    const response = JSON.parse(responseText);
    if (c.expectError) {
      assert.equal(response.ok, false, key);
      assert.equal(response.error.code, c.expectError, `${key}：${response.error.aiText}`);
      continue;
    }
    assert.equal(response.ok, true, `${key}：${JSON.stringify(response.error)}`);
    const result = requestEngine(text).result;
    if (c.expect) {
      const mismatches = [];
      matchSubset(c.expect, result, '$', mismatches);
      assert.deepEqual(mismatches, [], `${key}\n${result.aiText ?? ''}`);
    }
    if (c.expectCodes) assert.deepEqual(problemCodes(result), c.expectCodes, `${key}：${result.aiText}`);
    if (c.expectFailedChecks) assert.deepEqual(failedChecks(result), c.expectFailedChecks, key);
    for (const fragment of c.expectContains ?? []) assert.ok(responseText.includes(fragment), `${key}：缺少「${fragment}」`);
  }
});

test('every sample package gets the same gate report, translation and canonical form in Node and Dart', {skip: !requests && outsideRepo}, () => {
  const keys = Object.keys(requests).filter(key => key.startsWith('gates/') && !key.startsWith('gates/gate.cases.json'));
  assert.equal(keys.length, 18);
  for (const key of keys) {
    assert.equal(sha256(handleEngineText(requests[key].text)), reference.responses[key].response, key);
  }
  const report = requestEngine(requests['gates/gate-samples/gate-grade-hourly.ttmrule#gate'].request).result;
  assert.equal(report.accepted, true, report.aiText);
  assert.deepEqual(report.gates.map(g => [g.gate, g.status]), [['format', 'passed'], ['tests', 'passed'], ['translation', 'passed']]);
  assert.match(report.gates[2].text, /超过 60 小时的部分每小时加 8 元；超过 100 小时的部分每小时再加 12 元/);
  const sample = requestEngine(requests['gates/example-grade-hourly.ttmrule#gate'].request).result;
  assert.equal(sample.accepted, false);
  assert.ok(sample.problems.every(p => /^规则包错误（E_[A-Z_]+）/.test(p.aiText)), '每个问题都带错误码与中文说明');
});

test('resource limits are reported by the format gate in Node as in Dart', {skip: !requests && outsideRepo}, () => {
  for (const [key, code] of [['gates#E_LIMIT_DEPTH', 'E_LIMIT_DEPTH'], ['gates#E_LIMIT_NODES', 'E_LIMIT_NODES'], ['gates#E_LIMIT_SIZE', 'E_LIMIT_SIZE']]) {
    const result = requestEngine(requests[key].request).result;
    assert.equal(result.accepted, false, key);
    assert.ok(problemCodes(result).includes(code), `${key}：${result.aiText}`);
    assert.equal(sha256(handleEngineText(requests[key].text)), reference.responses[key].response, key);
  }
});

test('signing: official release passes the gates, is canonical and verifies; tampering is detected', {skip: !requests && outsideRepo}, () => {
  const signer = newSigner();
  assert.match(signer.keyId, /^ed25519:[0-9a-f]{16}$/);
  assert.equal(ruleKeyId(signer.publicKey), signer.keyId);
  const release = prepareOfficialRelease(officialText, signer);
  assert.equal(release.id, 'official.sample.grade-hourly');
  assert.equal(release.content_hash, sha256(Buffer.from(release.content, 'utf8')));
  assert.equal(release.signing_key_id, signer.keyId);
  assert.equal(release.report.accepted, true);
  const verifier = createRuleVerifier({trustedKeys: [{publicKey: signer.publicKey, status: 'active'}]});
  const row = {content: release.content, contentHash: release.content_hash, packageId: release.id, version: release.version, signatures: [{keyId: release.signing_key_id, signature: release.signature}]};
  assert.deepEqual(verifyOfficialPackage(row, verifier), {keyId: signer.keyId, status: 'active'});

  const tampered = release.content.replace('"default":50', '"default":60');
  assert.notEqual(tampered, release.content);
  assert.throws(() => verifyOfficialPackage({...row, content: tampered}, verifier), e => e.code === 'E_INTEGRITY');
  const rehashed = {...row, content: tampered, contentHash: sha256(Buffer.from(tampered, 'utf8'))};
  assert.throws(() => verifyOfficialPackage(rehashed, verifier), e => e.code === 'E_SIGNATURE' && /签名无效/.test(e.message));
  const pretty = JSON.stringify(JSON.parse(release.content), null, 2);
  assert.throws(() => verifyOfficialPackage({...row, content: pretty, contentHash: sha256(Buffer.from(pretty, 'utf8'))}, verifier), e => e.code === 'E_INTEGRITY' && /规范化/.test(e.message));
  assert.throws(() => verifier.verify({...row, version: '1.0.1'}), e => e.code === 'E_SIGNATURE');
  assert.throws(() => verifier.verify({...row, signatures: []}), e => e.code === 'E_SIGNATURE');
});

test('signing: rotation keeps old releases verifiable, revocation rejects them, unknown keys are untrusted', {skip: !requests && outsideRepo}, () => {
  const old = newSigner();
  const current = newSigner();
  const stranger = newSigner();
  const {result} = requestEngine({op: 'canonical', package: officialText});
  const statement = {packageId: result.id, version: result.version, contentHash: result.contentHash};
  const byOld = old.sign(statement);
  const verifier = createRuleVerifier({trustedKeys: [{publicKey: current.publicKey, status: 'active'}, {publicKey: old.publicKey, keyId: old.keyId, status: 'retired'}]});
  assert.deepEqual(verifier.verify({...statement, signatures: [byOld]}), {keyId: old.keyId, status: 'retired'});
  const revoked = verifier.withRevocations([old.keyId]);
  assert.throws(() => revoked.verify({...statement, signatures: [byOld]}), e => e.code === 'E_SIGNATURE' && e.message.includes('已撤销'));
  assert.deepEqual(revoked.verify({...statement, signatures: [byOld, current.sign(statement)]}), {keyId: current.keyId, status: 'active'}, '撤销后由新密钥重新签名即可');
  assert.throws(() => verifier.verify({...statement, signatures: [stranger.sign(statement)]}), e => e.message.includes('不在受信任列表中'));
  const forged = {keyId: current.keyId, signature: stranger.sign(statement).signature};
  assert.throws(() => verifier.verify({...statement, signatures: [forged]}), e => e.message.includes('签名无效'));
  assert.throws(() => createRuleVerifier({trustedKeys: [{publicKey: current.publicKey, keyId: old.keyId}]}), e => e.code === 'E_SIGNATURE_KEY');
});

test('signing: statement is fixed ASCII JSON and only official packages are signed', () => {
  const statement = ruleSignatureStatement({packageId: 'official.a', version: '1.2.3', contentHash: 'a'.repeat(64), keyId: 'ed25519:0123456789abcdef'});
  assert.equal(statement, `{"alg":"ed25519","contentHash":"${'a'.repeat(64)}","format":"ttm-rule-signature-v1","keyId":"ed25519:0123456789abcdef","packageId":"official.a","version":"1.2.3"}`);
  assert.throws(() => ruleSignatureStatement({packageId: 'user.a', version: '1.2.3', contentHash: 'a'.repeat(64), keyId: 'ed25519:0123456789abcdef'}), e => e.code === 'E_SIGNATURE');
  assert.throws(() => newSigner().sign({packageId: 'official.a', version: '1.0', contentHash: 'a'.repeat(64)}), e => e.code === 'E_SIGNATURE');
});

test('signing: releases that fail the gates are not signed', {skip: !requests && outsideRepo}, () => {
  const userText = readFileSync(join(gateSamplesDir, 'gate-grade-hourly.ttmrule'), 'utf8');
  assert.throws(() => prepareOfficialRelease(userText, newSigner()), e => e.code === 'E_GATE' && e.report.problems.some(p => p.code === 'E_IDENTITY'));
});

test('signing: the Dart client fixture verifies identically in Node', {skip: !existsSync(signatureFixture) && '仓库外没有 app_flutter 测试样例，跳过'}, () => {
  const fixture = JSON.parse(readFileSync(signatureFixture, 'utf8'));
  const verifier = createRuleVerifier({trustedKeys: fixture.trustedKeys, revokedKeyIds: fixture.revokedKeyIds});
  const row = {...fixture.package};
  const attempt = name => { try { return verifyOfficialPackage({...row, signatures: [fixture.signatures[name]]}, verifier).status; } catch (e) { return e.code; } };
  assert.deepEqual(['active', 'retired', 'revoked', 'untrusted'].map(attempt), ['active', 'retired', 'E_SIGNATURE', 'E_SIGNATURE']);
  assert.throws(() => verifyOfficialPackage({...row, content: `${row.content} `, signatures: [fixture.signatures.active]}, verifier), e => e.code === 'E_INTEGRITY');
});
