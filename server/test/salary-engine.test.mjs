import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {join} from 'node:path';
import {calculate, checkPackage, createCalculationLimiter, createEngineWorker, engineInfo, engineManifest, handleEngineText, parseEngineJson, requestEngine, runPackageTests} from '../src/salary-engine.mjs';
import {buildCommand, engineSources, limitRequests, packageDir, referenceFile, samplesDir, sha256, sharedRequests} from '../tool/salary-engine-shared.mjs';
import {matchSubset} from './engine-match.mjs';

const manifest = engineManifest();
const reference = JSON.parse(readFileSync(referenceFile, 'utf8'));
const sources = engineSources();
const requests = sharedRequests();
const outsideRepo = '仓库外（例如 Docker 镜像）没有 packages/salary_rules 与 rule-packs/samples，跳过';
const rebuild = `请在 server/ 下运行 ${buildCommand} 重新生成引擎产物`;
const pkg = body => `{"format":"ttm-salary-rule","language":1,"id":"server.test","name":"测试","version":"1.0.0",${body}}`;
const hourly = pkg('"parameters":[{"key":"rate","type":"money","default":90}],"session":{"regular":{"lineId":"regular","line":"正式课","amount":{"*":[{"param":"rate"},{"var":"lesson.hours"}]}}}');


test('artifact matches its manifest and reports the recorded engine version', () => {
  const artifact = readFileSync(new URL('../src/vendor/salary-rules.js', import.meta.url));
  assert.equal(sha256(artifact), manifest.artifact.sha256);
  assert.equal(artifact.length, manifest.artifact.bytes);
  const info = engineInfo();
  assert.deepEqual([info.engine, info.version, info.language, info.engineId], [manifest.engine, manifest.version, manifest.language, manifest.engineId]);
  assert.equal(info.engineId, 'salary_rules@1.0.0');
  assert.equal(reference.engineId, manifest.engineId);
  assert.equal(reference.sourceSha256, manifest.sources.sha256, `Dart 对照结果与引擎产物不是同一次构建，${rebuild}`);
});

test('artifact is fresh: built from the current packages/salary_rules sources', {skip: !sources && outsideRepo}, () => {
  const before = new Map(manifest.sources.files.map(f => [f.path, f.sha256]));
  const changed = [...new Set([...before.keys(), ...sources.files.map(f => f.path)])]
    .filter(path => before.get(path) !== sources.files.find(f => f.path === path)?.sha256);
  assert.equal(sources.sha256, manifest.sources.sha256, `引擎源码已变化（${changed.join('、')}），${rebuild}`);
  const version = /^version:\s*(\S+)/m.exec(readFileSync(join(packageDir, 'pubspec.yaml'), 'utf8'))?.[1];
  assert.equal(version, manifest.version, 'pubspec.yaml 版本与引擎产物不一致');
});

test('every shared request gives the same response bytes as the Dart VM', {skip: !requests && outsideRepo}, () => {
  assert.deepEqual(Object.keys(requests).sort(), Object.keys(reference.responses).sort(), `共享请求清单已变化，${rebuild}`);
  const stale = Object.keys(requests).filter(key => sha256(requests[key].text) !== reference.responses[key].request);
  assert.deepEqual(stale, [], `这些请求（规则包或用例）已变化，${rebuild}`);
  const different = Object.keys(requests).filter(key => sha256(handleEngineText(requests[key].text)) !== reference.responses[key].response);
  assert.deepEqual(different, [], 'Node 与 Dart VM 结果不一致');
  assert.equal(Object.keys(requests).filter(key => !/^(gates|official\/|docs\/|ai-authored\/)/.test(key)).length, 48);
});

test('sample cases: expected results and golden hashes shared with the Dart tests', {skip: !requests && outsideRepo}, () => {
  const golden = parseEngineJson(readFileSync(join(samplesDir, 'golden-hashes.json'), 'utf8'));
  assert.equal(golden.engine, manifest.engineId, 'golden-hashes.json 不属于当前引擎版本');
  const seen = new Set();
  let errors = 0;
  for (const [key, {request, case: c}] of Object.entries(requests)) {
    if (!c) continue;
    const response = requestEngine(request);
    if (c.expectError) {
      assert.equal(response.ok, false, `${key}：预期报错 ${c.expectError}`);
      assert.equal(response.error.code, c.expectError, `${key}：${response.error.aiText}`);
      if (c.expectErrorPath) assert.ok(response.error.path.startsWith(c.expectErrorPath), `${key}：${response.error.path}`);
      errors++;
      continue;
    }
    assert.equal(response.ok, true, `${key}：${JSON.stringify(response.error)}`);
    const mismatches = [];
    matchSubset(c.expect, response.result, '$', mismatches);
    assert.deepEqual(mismatches, [], key);
    if (response.result.calculationHash == null) continue;
    seen.add(key);
    assert.ok(golden.cases[key], `${key} 没有登记在 golden-hashes.json`);
    assert.equal(response.result.calculationHash, golden.cases[key].calculationHash, key);
    assert.equal(response.result.outputHash, golden.cases[key].outputHash, key);
  }
  assert.deepEqual(Object.keys(golden.cases).filter(key => !seen.has(key)), [], 'golden-hashes.json 有未覆盖的条目');
  assert.equal(seen.size, 26);
  assert.equal(errors, 6);
});

test('built-in tests of every sample package pass in Node', {skip: !requests && outsideRepo}, () => {
  const runs = Object.entries(requests).filter(([key, item]) => item.request.op === 'runTests' && !key.startsWith('ai-authored/'));
  assert.equal(runs.length, 6);
  for (const [key, {request}] of runs) {
    const {ok, result} = runPackageTests(request.package);
    assert.ok(ok && result.passed, `${key}：${JSON.stringify(result?.results?.filter(r => !r.passed))}`);
  }
});

test('failing requests return the same error code, path and Chinese text as Dart', () => {
  const failing = Object.entries(reference.responses).filter(([, r]) => !r.ok);
  assert.ok(failing.length >= 14);
  const generated = limitRequests();
  for (const [key, expected] of failing) {
    const request = requests?.[key]?.request ?? generated[key];
    if (!request) continue;
    assert.deepEqual(requestEngine(request).error, expected.error, key);
  }
});

test('resource limits and step budgets abort inside the JS engine', () => {
  const limits = limitRequests();
  const codeOf = key => requestEngine(limits[key]).error;
  assert.equal(codeOf('limits#E_LIMIT_SIZE').code, 'E_LIMIT_SIZE');
  assert.equal(codeOf('limits#E_LIMIT_NODES').code, 'E_LIMIT_NODES');
  assert.equal(codeOf('limits#E_LIMIT_DEPTH').code, 'E_LIMIT_DEPTH');
  assert.equal(codeOf('limits#E_LIMIT_TIERS').code, 'E_LIMIT_TIERS');
  assert.equal(codeOf('limits#夹具超过 10000 节课').path, '/fixtures/many/repeat');
  const lowered = codeOf('limits#E_STEP_BUDGET 请求调低预算');
  assert.equal(lowered.code, 'E_STEP_BUDGET');
  assert.match(lowered.aiText, /计算步数超过上限 1000/);
  const full = codeOf('limits#E_STEP_BUDGET 默认预算');
  assert.equal(full.code, 'E_STEP_BUDGET');
  assert.match(full.message, /计算步数超过上限 200000/);
  assert.equal(codeOf('limits#stepBudget 不得超过上限').path, '/options/stepBudget');
  const withinBudget = {...limits['limits#E_STEP_BUDGET 请求调低预算'], options: undefined};
  assert.equal(requestEngine(withinBudget).result.amounts.m, '2000.00');
});

test('wrapper: calculate, check, exact decimals and request validation', () => {
  const session = calculate('session', {package: hourly, params: {rate: JSON.rawJSON('95.15')}, input: {lesson: {type: 'regular', minutes: 90}}});
  assert.equal(session.ok, true);
  assert.equal(session.result.amounts.regular, '142.73');
  assert.match(session.result.calculationHash, /^[0-9a-f]{64}$/);
  assert.equal(calculate('session', {package: hourly, input: {lesson: {type: 'regular', minutes: 90}}}).result.amounts.regular, '135.00');
  assert.deepEqual(checkPackage(hourly).result.session, {regular: ['regular']});
  assert.throws(() => calculate('runTests', {package: hourly}), e => e.status === 400 && e.code === 'E_REQUEST');
  assert.equal(requestEngine('{"op":').ok, false);
  assert.equal(requestEngine({op: 'nope'}).error.code, 'E_REQUEST');
  const exact = parseEngineJson('{"a":0.1,"b":12345678901234567890,"c":1.50}');
  assert.equal(JSON.stringify(exact), '{"a":0.1,"b":12345678901234567890,"c":1.50}');
});

test('worker: same results off the main thread, timeout, queue limit and close', async () => {
  const worker = createEngineWorker({maxQueue: 1});
  try {
    const request = {op: 'session', package: hourly, input: {lesson: {type: 'regular', minutes: 90}}};
    assert.deepEqual(await worker.request(request), requestEngine(request));
    assert.deepEqual(await worker.calculate('session', {package: hourly, input: request.input}), requestEngine(request));
    await assert.rejects(worker.calculate('nope', {}), e => e.code === 'E_REQUEST');
    const first = worker.request(request);
    const second = worker.request(request);
    await assert.rejects(worker.request(request), e => e.status === 503 && e.code === 'E_BUSY');
    await Promise.all([first, second]);
    const heavy = limitRequests()['limits#E_STEP_BUDGET 默认预算'];
    await assert.rejects(worker.request(heavy, {timeoutMs: 1}), e => e.status === 503 && e.code === 'E_TIMEOUT');
    assert.equal((await worker.request(request)).result.amounts.regular, '135.00');
    const pending = assert.rejects(worker.request(heavy), e => e.code === 'E_ENGINE_EXIT');
    await worker.close();
    await pending;
  } finally { await worker.close(); }
});

test('per-account calculation limiter', () => {
  let now = 1000;
  const limiter = createCalculationLimiter({max: 5, windowMs: 60000, clock: () => now, maxKeys: 3});
  assert.equal(limiter.take('a'), 4);
  assert.equal(limiter.take('a', 3), 1);
  assert.throws(() => limiter.take('a', 2), e => e.status === 429 && e.code === 'E_RATE_LIMIT' && e.retryAfter === 60);
  assert.equal(limiter.remaining('a'), 1, '被拒绝的请求不占用额度');
  assert.equal(limiter.take('a'), 0);
  assert.equal(limiter.take('b', 5), 0, '账号之间互不影响');
  now += 30000;
  assert.throws(() => limiter.take('a'), e => e.retryAfter === 30);
  now += 30000;
  assert.equal(limiter.take('a'), 4, '窗口结束后重新计数');
  assert.throws(() => limiter.take('a', 6), e => e.status === 400 && e.code === 'E_RATE_COST');
  assert.throws(() => limiter.take('a', 0), e => e.code === 'E_RATE_COST');
  assert.throws(() => limiter.take(''), TypeError);
  limiter.take('c'); now += 60000; limiter.take('d');
  assert.equal(limiter.size, 1, '条目过多时清理过期账号');
});
