import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {existsSync, readFileSync, readdirSync, statSync, writeFileSync} from 'node:fs';
import {dirname, join, relative, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';

// 计薪规则框架版本（0.2.37 / 结构 52）的服务端发布包：按**整个目录**打包 package.json、src/、test/、tool/，
// 不再像旧脚本那样按文件名列清单（旧清单会漏掉 rule-*.mjs、salary-*.mjs、sync-schema.*、admin-rule*.js、vendor/ 等新文件）。
// 打包前核对：必需文件齐全、src 内相对导入与后台静态资源都能找到、引擎产物与清单一致、没有私钥类文件混入 src/。
// 用法（在 server/ 下）：
//   node deploy/make-framework-release.mjs                 只检查并列出文件（不写任何文件）
//   node deploy/make-framework-release.mjs --out <x.tar>   检查通过后写出发布包与 <x.tar>.files.json（每个文件的 SHA-256）
const server = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const outIndex = process.argv.indexOf('--out');
const out = outIndex > 0 ? resolve(process.argv[outIndex + 1]) : null;
const roots = ['package.json', 'src', 'test', 'tool'];
const required = [
  'src/server.mjs', 'src/record-sync.mjs', 'src/offline-lease.mjs', 'src/sync-schema.mjs', 'src/sync-schema.json',
  'src/data-pack-tables.json', 'src/data-pack-schema.sql', 'src/data-pack-relations.json', 'src/data-transfers.mjs',
  'src/rule-catalog.mjs', 'src/rule-catalog-store.mjs', 'src/rule-signing.mjs', 'src/rule-sharing.mjs', 'src/rule-submissions.mjs',
  'src/rule-migration.mjs', 'src/salary-engine.mjs', 'src/salary-engine-worker.mjs', 'src/salary-ledger.mjs', 'src/salary-ledger-core.mjs',
  'src/admin-rules.mjs', 'src/admin-rules.js', 'src/admin-rule-shares.js', 'src/admin-rule-submissions.js', 'src/admin-web.mjs', 'src/admin-app.js',
  'src/admin.html', 'src/admin-style.css', 'src/updates.mjs', 'src/update-public-key.pem', 'src/reviews.mjs',
  'src/vendor/salary-rules.js', 'src/vendor/salary-rules.manifest.json',
  'tool/framework-predeploy-check.mjs', 'tool/salary-precheck.mjs', 'tool/salary-precheck-lib.mjs', 'tool/salary-precheck-legacy.mjs',
  'tool/salary-engine-shared.mjs', 'tool/salary-ledger-fixtures.mjs',
  'test/fixtures/salary-engine-dart-responses.json',
];

const sha256 = data => createHash('sha256').update(data).digest('hex');
const walk = rel => statSync(join(server, rel)).isDirectory()
  ? readdirSync(join(server, rel)).sort().flatMap(name => walk(`${rel}/${name}`)) : [rel];
const files = roots.flatMap(walk);
const problems = [];

for (const f of required) if (!files.includes(f)) problems.push(`缺少必需文件 ${f}`);
for (const f of files.filter(f => f.startsWith('src/') && /\.(mjs|js)$/.test(f))) {
  const text = readFileSync(join(server, f), 'utf8');
  const targets = [...text.matchAll(/(?:from\s+|import\(\s*)'(\.{1,2}\/[^']+)'/g), ...text.matchAll(/new URL\(\s*'(\.{1,2}\/[^']+)'\s*,\s*import\.meta\.url/g)].map(m => m[1]);
  for (const target of targets) {
    const path = relative(server, resolve(dirname(join(server, f)), target)).replaceAll('\\', '/');
    if (!path.endsWith('/') && !files.includes(path)) problems.push(`${f} 引用的 ${target} 不在发布包内`);
  }
}
const assets = [...readFileSync(join(server, 'src/admin-web.mjs'), 'utf8').matchAll(/\['([\w.-]+)',\s*'(?:text|application|image)\//g)].map(m => `src/${m[1]}`);
for (const a of assets) if (!files.includes(a)) problems.push(`后台静态资源 ${a} 不在发布包内`);
for (const f of files.filter(f => f.startsWith('src/'))) {
  if (/PRIVATE KEY/.test(readFileSync(join(server, f), 'latin1'))) problems.push(`${f} 含私钥内容，不能进入发布包`);
}
const manifest = JSON.parse(readFileSync(join(server, 'src/vendor/salary-rules.manifest.json'), 'utf8'));
if (sha256(readFileSync(join(server, 'src/vendor/salary-rules.js'))) !== manifest.artifact.sha256) problems.push('引擎产物与清单的 SHA-256 不一致，请重新运行 npm run build:salary-engine');
const pkg = JSON.parse(readFileSync(join(server, 'package.json'), 'utf8'));

const previousTar = join(server, 'deploy/teacher-time-sync-release.tar');
let added = [];
if (existsSync(previousTar)) {
  const listed = spawnSync('tar', ['-tf', previousTar], {encoding: 'utf8'});
  if (listed.status === 0) {
    const before = new Set(listed.stdout.split(/\r?\n/).filter(Boolean));
    added = files.filter(f => !before.has(f));
  }
}

console.log(`服务端文件 ${files.length} 个（${roots.join('、')}）；依赖 ${JSON.stringify(pkg.dependencies ?? {})}；引擎 ${manifest.engineId} ${manifest.artifact.sha256}`);
console.log(`相对上次发布包（2026-10-31 sync-redesign）新增 ${added.length} 个文件：\n  ${added.join('\n  ')}`);
if (problems.length) {
  console.error(`检查未通过：\n  ${problems.join('\n  ')}`);
  process.exit(1);
}
console.log('检查通过：必需文件、相对导入、后台静态资源、引擎产物均齐全');
if (!out) process.exit(0);

const tar = spawnSync('tar', ['-cf', out, '-C', server, ...roots], {encoding: 'utf8'});
if (tar.status !== 0) throw new Error(`tar 失败：${tar.stderr}`);
const listing = files.map(f => ({path: f, sha256: sha256(readFileSync(join(server, f)))}));
const tarSha = sha256(readFileSync(out));
writeFileSync(`${out}.files.json`, `${JSON.stringify({tarSha256: tarSha, engineId: manifest.engineId, files: listing}, null, 2)}\n`);
console.log(`已写出 ${out}（SHA-256 ${tarSha}）与文件清单 ${out}.files.json`);
