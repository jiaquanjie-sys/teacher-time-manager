import {createHash} from 'node:crypto';
import {existsSync, readFileSync, readdirSync} from 'node:fs';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {parseEngineJson} from '../src/salary-engine.mjs';

// 构建脚本与一致性测试共用：引擎源码清单、共享请求清单。只在仓库内使用，不进 Docker 镜像。
export const repoRoot = fileURLToPath(new URL('../../', import.meta.url));
export const packageDir = join(repoRoot, 'packages', 'salary_rules');
export const samplesDir = join(repoRoot, 'rule-packs', 'samples');
export const gateSamplesDir = join(repoRoot, 'rule-packs', 'gate-samples');
export const officialDir = join(repoRoot, 'rule-packs', 'official');
export const aiAuthoredDir = join(samplesDir, 'ai-authored');
export const docsDir = join(repoRoot, 'docs', 'salary-rules');
export const vendorDir = fileURLToPath(new URL('../src/vendor/', import.meta.url));
export const referenceFile = fileURLToPath(new URL('../test/fixtures/salary-engine-dart-responses.json', import.meta.url));
export const buildCommand = 'node tool/build-salary-engine.mjs --dart <dart 可执行文件>';

export const sha256 = data => createHash('sha256').update(data).digest('hex');

function walk(base, dir = '') {
  return readdirSync(join(base, dir), {withFileTypes: true}).flatMap(entry => {
    const path = dir ? `${dir}/${entry.name}` : entry.name;
    return entry.isDirectory() ? walk(base, path) : [path];
  });
}

// 参与编译的引擎源码；换行统一为 LF 后计算，避免不同检出方式误报过期。
export function engineSources() {
  if (!existsSync(join(packageDir, 'pubspec.yaml'))) return null;
  const files = ['pubspec.yaml', 'bin/salary_rules_js.dart', ...walk(join(packageDir, 'lib')).filter(f => f.endsWith('.dart')).map(f => `lib/${f}`)].sort();
  const entries = files.map(path => ({path, sha256: sha256(readFileSync(join(packageDir, path), 'utf8').replace(/\r\n/g, '\n'))}));
  return {sha256: sha256(entries.map(e => `${e.path}\0${e.sha256}\n`).join('')), files: entries};
}

const pkg = body => `{"format":"ttm-salary-rule","language":1,"id":"server.limits","name":"上限测试","version":"1.0.0",${body}}`;
const regularOnly = amount => `"session":{"regular":{"lineId":"regular","line":"正式课","amount":${amount}}}`;
const nested = depth => { let expr = '1'; for (let i = 0; i < depth - 1; i++) expr = `{"-":[${expr}]}`; return expr; };
const lesson = {lesson: {type: 'regular', minutes: 60}};
const monthOf = (repeat, value) => pkg(`"monthly":[{"lineId":"m","line":"月","settlement":"realtime","amount":{"sum":[{"var":"month.lessons"},true,${value}]}}],"fixtures":{"many":{"repeat":${repeat},"lesson":{"type":"regular","minutes":60,"date":"2026-11-02"}}}`);
const monthInput = {period: {key: '2026-11'}, timezone: 'Asia/Shanghai', lessons: '@fixture:many'};

// 资源上限用例：Dart VM 与 Node 必须同样中止，错误逐字相同。
export function limitRequests() {
  const heavyValue = `{"+":[{"var":"item.lesson.hours"}${',1'.repeat(19)}]}`;
  return {
    'limits#E_LIMIT_SIZE': {op: 'session', package: pkg(`"description":"${'x'.repeat(256 * 1024)}"`), input: lesson},
    'limits#E_LIMIT_NODES': {op: 'session', package: pkg(regularOnly(`{"+":[${Array(5001).fill('1').join(',')}]}`)), input: lesson},
    'limits#E_LIMIT_DEPTH': {op: 'session', package: pkg(regularOnly(nested(33))), input: lesson},
    'limits#E_LIMIT_TIERS': {op: 'session', package: pkg(regularOnly(`{"tiered":[1,[${Array.from({length: 51}, (_, i) => `{"from":${i},"add":1}`).join(',')}],"all"]}`)), input: lesson},
    'limits#夹具超过 10000 节课': {op: 'period', package: monthOf(10001, '1'), input: monthInput},
    'limits#E_STEP_BUDGET 请求调低预算': {op: 'period', package: monthOf(2000, '{"var":"item.lesson.hours"}'), input: monthInput, options: {stepBudget: 1000}},
    'limits#E_STEP_BUDGET 默认预算': {op: 'period', package: monthOf(10000, heavyValue), input: monthInput},
    'limits#stepBudget 不得超过上限': {op: 'period', package: monthOf(1, '1'), input: monthInput, options: {stepBudget: 200001}},
  };
}

// 与 Dart test/gates_test.dart 的 resolveFiles 相同：{"@file": 文件名, "replace": [[原文, 新文], ...]} 换成文件文本。
export function resolveGateFiles(value) {
  if (Array.isArray(value)) return value.map(resolveGateFiles);
  if (value === null || typeof value !== 'object' || JSON.isRawJSON(value)) return value;
  if (typeof value['@file'] === 'string') {
    let text = readFileSync(join(gateSamplesDir, value['@file']), 'utf8');
    for (const [from, to] of value.replace ?? []) text = text.replaceAll(from, to);
    return text;
  }
  return Object.fromEntries(Object.entries(value).map(([k, v]) => [k, resolveGateFiles(v)]));
}

export const gateRequest = c => ({op: c.op, package: resolveGateFiles(c.package), ...('params' in c ? {params: c.params} : {}), ...('input' in c ? {input: resolveGateFiles(c.input)} : {})});

// 生成的把关用例：资源上限在第一道把关中报告。
export function gateLimitRequests() {
  return {
    'gates#E_LIMIT_DEPTH': {op: 'gate', package: pkg(regularOnly(nested(33))), input: {mode: 'user', channel: 'file'}},
    'gates#E_LIMIT_NODES': {op: 'gate', package: pkg(regularOnly(`{"+":[${Array(5001).fill('1').join(',')}]}`)), input: {mode: 'user', channel: 'file'}},
    'gates#E_LIMIT_SIZE': {op: 'gate', package: pkg(`"description":"${'x'.repeat(256 * 1024)}"`), input: {mode: 'user', channel: 'file'}},
  };
}

// 全部共享请求：每份规则包的内置 tests、每个 *.cases.json 用例（与 Dart samples_test 相同）、资源上限用例，
// 以及四道把关（gate-samples/gate.cases.json、每份规则包在用户模式下的完整把关报告、规范化结果）。
// 返回 `{key: {request, text, case?, gate?}}`；`text` 即同时交给 Dart VM 与 Node 的请求文本。
export function sharedRequests() {
  if (!existsSync(samplesDir)) return null;
  const files = readdirSync(samplesDir).sort();
  const read = name => readFileSync(join(samplesDir, name), 'utf8');
  const out = {};
  const add = (key, request, extra) => { out[key] = {request, text: JSON.stringify(request), ...extra}; };
  for (const name of files.filter(f => f.endsWith('.ttmrule'))) add(`${name}#runTests`, {op: 'runTests', package: read(name)});
  for (const name of files.filter(f => f.endsWith('.cases.json'))) {
    const suite = parseEngineJson(read(name));
    const packageText = read(suite.package);
    for (const c of suite.cases) {
      add(`${name}#${c.name}`, {op: c.op, package: packageText, params: c.params ?? suite.params ?? null, input: c.input ?? null, ...(c.options != null ? {options: c.options} : {})}, {case: c});
    }
  }
  for (const [key, request] of Object.entries(limitRequests())) add(key, request);
  const gateFiles = readdirSync(gateSamplesDir).sort();
  const packages = [...files.filter(f => f.endsWith('.ttmrule')).map(f => [f, read(f)]),
    ...gateFiles.filter(f => f.endsWith('.ttmrule')).map(f => [`gate-samples/${f}`, readFileSync(join(gateSamplesDir, f), 'utf8')])];
  for (const [name, text] of packages) {
    add(`gates/${name}#gate`, {op: 'gate', package: text, input: {mode: 'user', channel: 'file'}});
    add(`gates/${name}#canonical`, {op: 'canonical', package: text});
  }
  const gateSuite = parseEngineJson(readFileSync(join(gateSamplesDir, 'gate.cases.json'), 'utf8'));
  for (const c of gateSuite.cases) add(`gates/gate.cases.json#${c.name}`, gateRequest(c), {gate: c});
  for (const [key, request] of Object.entries(gateLimitRequests())) add(key, request);
  for (const [key, item] of Object.entries(officialRequests())) add(key, item.request, item.extra);
  for (const [key, item] of Object.entries(docRequests())) add(key, item.request, item.extra);
  for (const [key, item] of Object.entries(aiAuthoredRequests())) add(key, item.request, item.extra);
  return out;
}

// 与 Dart test/doc_examples_test.dart 的 docBlocks 相同：官方规则文档中的全部 Markdown 代码块（行首可有缩进）。
export function docBlocks() {
  if (!existsSync(docsDir)) return null;
  const blocks = [];
  for (const file of walk(docsDir).filter(f => f.endsWith('.md')).sort()) {
    const lines = readFileSync(join(docsDir, file), 'utf8').replace(/\r\n/g, '\n').split('\n');
    for (let i = 0; i < lines.length; i++) {
      const open = /^\s*```(.*)$/.exec(lines[i]);
      if (!open) continue;
      let j = i + 1;
      while (j < lines.length && !/^\s*```\s*$/.test(lines[j])) j++;
      const info = open[1].trim();
      const parts = info.split(' ');
      blocks.push({file, line: i + 1, info, kind: parts.length > 1 ? parts[1] : '', text: lines.slice(i + 1, j).join('\n')});
      i = j;
    }
  }
  return blocks;
}

const branchOfType = {regular: 'regular', trial: 'trial', conversion_reward: 'conversionReward'};

// 与 Dart runBlock 相同：在示例底座上组装一个积木小例子的计算请求，结果看明细「example」。
export function docBlockRequest(harness, example) {
  const {expect, expr} = example;
  const amount = typeof expect === 'boolean' ? {if: [expr, 1, 0]}
    : typeof expect === 'string' ? {case: [expr, expect, 1, 0]} : expr;
  const line = {lineId: 'example', line: '示例结果', kind: 'adjustment', reason: '示例', amount};
  const session = {...harness.session};
  const pkg = {format: 'ttm-salary-rule', language: 1, id: 'doc.block-example', name: '积木小例子', version: '1.0.0', source: 'user',
    parameters: harness.parameters, customFields: harness.customFields, definitions: harness.definitions, periodDefinition: harness.periodDefinition};
  let request;
  if (example.session != null) {
    const lesson = example.session.lesson;
    session[lesson.noShow === true ? 'noShow' : branchOfType[lesson.type]] = line;
    pkg.session = session;
    request = {op: 'session', package: pkg, input: example.session};
  } else {
    const input = {...example.period};
    input.timezone ??= 'Asia/Shanghai';
    pkg.session = session;
    pkg.period = {lines: [{...line, settlement: 'realtime'}]};
    request = {op: 'period', package: pkg, input};
  }
  if (example.params != null) request.params = example.params;
  return request;
}

// 官方规则文档（docs/salary-rules）中会经过引擎的代码块：完整规则包按标签走用户或官方模式把关，积木小例子在底座上计算。
// Schema 片段与 Schema 全文只做 JSON Schema 校验、不经过引擎，仍只由 Dart 测试覆盖。键以 docs/ 开头。
export function docRequests() {
  const blocks = docBlocks()?.filter(b => b.info.split(' ')[0] === 'json');
  if (!blocks) return {};
  const harnessBlock = blocks.find(b => b.kind === 'harness');
  const harness = harnessBlock ? parseEngineJson(harnessBlock.text) : {};
  const out = {};
  for (const b of blocks) {
    const key = `docs/${b.file}:${b.line}`;
    const parts = b.info.split(' ');
    if (b.kind === 'ttmrule') {
      const expectError = parts[2]?.startsWith('expect-error=') ? parts[2].slice('expect-error='.length) : null;
      out[`${key}#gate`] = {request: {op: 'gate', package: b.text, input: {mode: 'user', channel: 'file'}}, extra: {doc: {kind: b.kind, expectError}}};
    } else if (b.kind === 'ttmrule-official') {
      out[`${key}#gate`] = {request: {op: 'gate', package: b.text, input: {mode: 'official', channel: 'admin'}}, extra: {doc: {kind: b.kind}}};
    } else if (b.kind === 'block') {
      const example = parseEngineJson(b.text);
      out[`${key}#block`] = {request: docBlockRequest(harness, example), extra: {doc: {kind: b.kind, example}}};
    }
  }
  return out;
}

export const aiAuthoredTrial = {stage: 'session', input: {lesson: {type: 'regular', minutes: 60}, grade: {key: 'senior_1'}}};
export const aiAuthoredRandom = '0123456789abcdef0123456789abcdef';

// 任务 14 只凭文档制作的规则包（与 Dart test/ai_authored_samples_test.dart 相同）：两种用户渠道的完整把关（含试算）、
// 内置测试、规范化结果，以及粘贴时的导入身份。键以 ai-authored/ 开头。
export function aiAuthoredRequests() {
  if (!existsSync(aiAuthoredDir)) return {};
  const out = {};
  for (const name of readdirSync(aiAuthoredDir).filter(f => f.endsWith('.ttmrule')).sort()) {
    const text = readFileSync(join(aiAuthoredDir, name), 'utf8');
    for (const channel of ['authored', 'file']) {
      out[`ai-authored/${name}#gate:${channel}`] = {request: {op: 'gate', package: text, input: {mode: 'user', channel, trial: aiAuthoredTrial}}, extra: {aiAuthored: name}};
    }
    out[`ai-authored/${name}#runTests`] = {request: {op: 'runTests', package: text}, extra: {aiAuthored: name}};
    out[`ai-authored/${name}#canonical`] = {request: {op: 'canonical', package: text}, extra: {aiAuthored: name}};
    out[`ai-authored/${name}#identity`] = {request: {op: 'identity', package: text, input: {channel: 'authored', existing: [], random: aiAuthoredRandom}}, extra: {aiAuthored: name}};
  }
  return out;
}

// 官方规则包（任务 08）：每份包在官方模式下的完整把关、规范化结果与默认参数下的规则说明、各包的 *.cases.json 用例、
// 旧配置转换器的全部共享用例（legacy-convert.cases.json）。键以 official/ 开头。
export function officialRequests() {
  if (!existsSync(officialDir)) return {};
  const files = readdirSync(officialDir).sort();
  const read = name => readFileSync(join(officialDir, name), 'utf8');
  const out = {};
  for (const name of files.filter(f => f.endsWith('.ttmrule'))) {
    out[`official/${name}#gate`] = {request: {op: 'gate', package: read(name), input: {mode: 'official', channel: 'admin'}}, extra: {officialGate: name}};
    out[`official/${name}#canonical`] = {request: {op: 'canonical', package: read(name)}};
    out[`official/${name}#explain`] = {request: {op: 'explain', package: read(name)}};
  }
  for (const name of files.filter(f => f.endsWith('.cases.json') && f !== 'legacy-convert.cases.json')) {
    const suite = parseEngineJson(read(name));
    for (const c of suite.cases) {
      out[`official/${name}#${c.name}`] = {request: {op: c.op, package: read(suite.package), params: c.params ?? suite.params ?? null, input: c.input ?? null}, extra: {officialCase: c}};
    }
  }
  const convert = parseEngineJson(read('legacy-convert.cases.json'));
  for (const c of convert.cases) out[`official/legacy-convert.cases.json#${c.name}`] = {request: {op: 'legacyConvert', input: c.input}, extra: {convertCase: c}};
  return out;
}
