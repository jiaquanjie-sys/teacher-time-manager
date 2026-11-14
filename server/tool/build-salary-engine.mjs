import {spawnSync} from 'node:child_process';
import {mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {loadEngineCode, parseEngineJson} from '../src/salary-engine.mjs';
import {engineSources, packageDir, referenceFile, sha256, sharedRequests, vendorDir} from './salary-engine-shared.mjs';

// 把 packages/salary_rules 编译为服务端使用的 JS 引擎，并生成 Dart VM 对照结果。
// 用法（在 server/ 下）：node tool/build-salary-engine.mjs [--dart <dart 可执行文件>]，也可用环境变量 DART。
// 编译结果与对照不一致时不写入任何文件。
const argIndex = process.argv.indexOf('--dart');
const dart = argIndex > 0 ? process.argv[argIndex + 1] : process.env.DART ?? 'dart';
const compileArgs = ['compile', 'js', '-O2', '--no-source-maps'];
const entry = 'bin/salary_rules_js.dart';

function run(args) {
  const shell = process.platform === 'win32' && /\.(bat|cmd)$/i.test(dart);
  const result = shell
    ? spawnSync(process.env.ComSpec ?? 'cmd.exe', ['/d', '/s', '/c', `"${[dart, ...args].map(a => `"${a}"`).join(' ')}"`], {cwd: packageDir, encoding: 'utf8', windowsVerbatimArguments: true})
    : spawnSync(dart, args, {cwd: packageDir, encoding: 'utf8'});
  if (result.status !== 0) throw new Error(`运行 ${dart} ${args.join(' ')} 失败：\n${result.error ?? ''}${result.stdout ?? ''}${result.stderr ?? ''}`);
  return `${result.stdout}${result.stderr}`;
}

const sources = engineSources();
if (!sources) throw new Error(`找不到 ${packageDir}，请在仓库内运行`);
const requests = sharedRequests();
const temp = mkdtempSync(join(tmpdir(), 'ttm-salary-engine-'));
try {
  const dartSdk = /Dart SDK version: (\S+)/.exec(run(['--version']))?.[1];
  if (!dartSdk) throw new Error('无法识别 Dart SDK 版本');
  run(['pub', 'get', '--offline']);
  const output = join(temp, 'salary-rules.js');
  run([...compileArgs, '-o', output, entry]);
  const requestsFile = join(temp, 'requests.json');
  writeFileSync(requestsFile, JSON.stringify(Object.fromEntries(Object.entries(requests).map(([key, item]) => [key, item.text]))));
  run(['run', 'tool/dump_responses.dart', requestsFile, join(temp, 'responses.json')]);
  const dartResponses = JSON.parse(readFileSync(join(temp, 'responses.json'), 'utf8'));

  const artifact = readFileSync(output);
  const handle = loadEngineCode(artifact.toString('utf8'));
  const differences = Object.entries(requests).filter(([key, item]) => handle(item.text) !== dartResponses[key]).map(([key]) => key);
  if (differences.length) throw new Error(`JS 产物与 Dart VM 结果不一致（${differences.length} 项），未写入任何文件：\n${differences.join('\n')}`);
  if (engineSources().sha256 !== sources.sha256) throw new Error('构建期间引擎源码发生变化，请重新运行');

  const info = parseEngineJson(handle('{"op":"engineInfo"}')).result;
  const engineId = `${info.engine}@${info.version}`;
  const manifest = {
    engine: info.engine, version: info.version, language: info.language, engineId, dartSdk,
    compile: `dart ${compileArgs.join(' ')} ${entry}`,
    artifact: {file: 'salary-rules.js', bytes: artifact.length, sha256: sha256(artifact)},
    sources,
  };
  const reference = {
    engineId, dartSdk, sourceSha256: sources.sha256,
    responses: Object.fromEntries(Object.keys(requests).sort().map(key => {
      const response = parseEngineJson(dartResponses[key]);
      return [key, {request: sha256(requests[key].text), response: sha256(dartResponses[key]), ok: response.ok, ...(response.ok ? {} : {error: response.error})}];
    })),
  };
  mkdirSync(vendorDir, {recursive: true});
  writeFileSync(join(vendorDir, 'salary-rules.js'), artifact);
  writeFileSync(join(vendorDir, 'salary-rules.manifest.json'), `${JSON.stringify(manifest, null, 2)}\n`);
  writeFileSync(referenceFile, `${JSON.stringify(reference, null, 2)}\n`);
  console.log(`已生成 ${engineId}（Dart ${dartSdk}），产物 ${artifact.length} 字节，SHA-256 ${manifest.artifact.sha256}`);
  console.log(`引擎源码 SHA-256 ${sources.sha256}（${sources.files.length} 个文件）`);
  console.log(`共享请求 ${Object.keys(requests).length} 个，JS 与 Dart VM 响应逐字节一致`);
} finally {
  rmSync(temp, {recursive: true, force: true});
}
