import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {handleEngineText, requestEngine} from '../src/salary-engine.mjs';
import {aiAuthoredRandom, buildCommand, docBlocks, referenceFile, sha256, sharedRequests} from '../tool/salary-engine-shared.mjs';

// 官方规则文档的 JSON 范例与任务 14 的 AI 制作样例在 Node 中的结论必须与 Dart 端相同（Dart：doc_examples_test、ai_authored_samples_test）。
const reference = JSON.parse(readFileSync(referenceFile, 'utf8'));
const requests = sharedRequests();
const blocks = docBlocks();
const outsideRepo = '仓库外（例如 Docker 镜像）没有 docs/salary-rules 与 rule-packs/samples，跳过';
const rebuild = `请在 server/ 下运行 ${buildCommand} 重新生成对照结果`;
const pick = prefix => Object.entries(requests ?? {}).filter(([key]) => key.startsWith(prefix));

function decimal(text) {
  const m = /^(-?)(\d+)(?:\.(\d+))?$/.exec(String(text));
  assert.ok(m, `不是十进制数：${text}`);
  const int = m[2].replace(/^0+(?=\d)/, '');
  const frac = (m[3] ?? '').replace(/0+$/, '');
  const zero = /^0+$/.test(int) && frac === '';
  return `${zero ? '' : m[1]}${int}${frac ? `.${frac}` : ''}`;
}

test('docs and AI-authored requests are in the Dart reference and give the same bytes in Node', {skip: !blocks && outsideRepo}, () => {
  const keys = [...pick('docs/'), ...pick('ai-authored/')].map(([key]) => key);
  const engineBlocks = blocks.filter(b => b.info.split(' ')[0] === 'json' && ['ttmrule', 'ttmrule-official', 'block'].includes(b.kind));
  assert.equal(pick('docs/').length, engineBlocks.length, '有文档代码块没有进入共享请求');
  assert.equal(pick('ai-authored/').length, 3 * 5);
  const missing = keys.filter(key => !reference.responses[key]);
  assert.deepEqual(missing, [], `Dart 对照结果中缺少这些请求，${rebuild}`);
  const stale = keys.filter(key => sha256(requests[key].text) !== reference.responses[key].request);
  assert.deepEqual(stale, [], `这些文档范例或样例已变化，${rebuild}`);
  const different = keys.filter(key => sha256(handleEngineText(requests[key].text)) !== reference.responses[key].response);
  assert.deepEqual(different, [], 'Node 与 Dart VM 结果不一致');
});

test('every rule package in the docs gets the verdict its label declares', {skip: !blocks && outsideRepo}, () => {
  let accepted = 0, rejected = 0, official = 0;
  for (const [key, {request, doc}] of pick('docs/').filter(([, item]) => item.doc.kind !== 'block')) {
    const {ok, result} = requestEngine(request);
    assert.equal(ok, true, key);
    if (doc.kind === 'ttmrule-official') {
      assert.equal(result.accepted, true, `${key}：${result.aiText}`);
      official++;
    } else if (doc.expectError) {
      assert.equal(result.accepted, false, key);
      assert.ok(result.problems.some(p => p.code === doc.expectError), `${key}：预期 ${doc.expectError}，${result.aiText}`);
      rejected++;
    } else {
      assert.equal(result.accepted, true, `${key}：${result.aiText}`);
      assert.equal(JSON.parse(request.package).id, 'user.draft', `${key}：文档中的用户规则包示例统一写 user.draft`);
      accepted++;
    }
  }
  assert.ok(accepted >= 4 && rejected >= 4, '文档中的正确与错误规则包示例数量不足');
  assert.equal(official, 3);
});

test('every small block example in the docs computes its expected result', {skip: !blocks && outsideRepo}, () => {
  const examples = pick('docs/').filter(([, item]) => item.doc.kind === 'block');
  assert.ok(examples.length >= 61);
  for (const [key, {request, doc: {example}}] of examples) {
    const response = requestEngine(request);
    if ('expectError' in example) {
      assert.equal(response.ok, false, `${key}：预期报错 ${example.expectError}`);
      assert.equal(response.error.code, example.expectError, key);
      continue;
    }
    assert.equal(response.ok, true, `${key}：${JSON.stringify(response.error)}`);
    const hit = response.result.lines.filter(l => l.lineId === 'example');
    assert.equal(hit.length, 1, `${key}：没有输出结果明细`);
    const want = typeof example.expect === 'boolean' ? (example.expect ? '1' : '0') : typeof example.expect === 'string' ? '1' : JSON.stringify(example.expect);
    assert.equal(decimal(hit[0].amount), decimal(want), `${key}：预期 ${want}，实际 ${hit[0].amount}`);
  }
});

test('AI-authored packages pass all four gates in user mode, their tests pass and pasting assigns a fresh id', {skip: !requests && outsideRepo}, () => {
  const names = [...new Set(pick('ai-authored/').map(([, item]) => item.aiAuthored))];
  assert.deepEqual(names, ['fixed-cycle-bonus.ttmrule', 'monthly-overtime.ttmrule', 'nth-lesson-reward.ttmrule']);
  for (const name of names) {
    for (const channel of ['authored', 'file']) {
      const {ok, result} = requestEngine(requests[`ai-authored/${name}#gate:${channel}`].request);
      assert.equal(ok, true);
      assert.equal(result.accepted, true, `${name}（${channel}）：${result.aiText}`);
      assert.deepEqual(Object.fromEntries(result.gates.map(g => [g.gate, g.status])), {format: 'passed', tests: 'passed', translation: 'passed', trial: 'passed'});
    }
    const tests = requestEngine(requests[`ai-authored/${name}#runTests`].request);
    assert.ok(tests.ok && tests.result.passed && tests.result.results.length > 0, name);
    const identity = requestEngine(requests[`ai-authored/${name}#identity`].request).result;
    assert.equal(identity.action, 'assigned');
    assert.equal(identity.packageId, `user.${aiAuthoredRandom}`);
  }
});
