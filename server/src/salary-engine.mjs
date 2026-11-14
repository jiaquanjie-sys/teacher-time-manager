import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';
import {Worker} from 'node:worker_threads';

// 计薪规则引擎：由 packages/salary_rules 经 `dart compile js` 生成的 vendor/salary-rules.js，
// 与客户端是同一份 Dart 源码。重新生成见 tool/build-salary-engine.mjs。
const artifactUrl = new URL('./vendor/salary-rules.js', import.meta.url);
let manifest = null;
export const engineManifest = () => manifest ??= JSON.parse(readFileSync(new URL('./vendor/salary-rules.manifest.json', import.meta.url), 'utf8'));
export const calculationOps = Object.freeze(['session', 'sessions', 'period', 'periodFor', 'obligations']);
const fail = (message, status, code) => Object.assign(new Error(message), {status, code});

// 无损解析引擎 JSON：不能被 JS 数字精确表示的十进制保留为 JSON.rawJSON，原样写回。
export const parseEngineJson = text => JSON.parse(text, (key, value, context) =>
  typeof value === 'number' && String(value) !== context.source ? JSON.rawJSON(context.source) : value);

// 在独立的 vm 上下文中执行编译产物，不污染服务器全局对象。
export function loadEngineCode(code) {
  const context = vm.createContext({});
  vm.runInContext('globalThis.self = globalThis', context);
  vm.runInContext(code, context, {filename: 'salary-rules.js'});
  const handle = context.salaryRulesHandleJsonRequest;
  if (typeof handle !== 'function') throw new Error('计薪引擎产物没有导出 salaryRulesHandleJsonRequest');
  return text => handle(text);
}

let handler = null;
function engine() {
  if (handler) return handler;
  const expected = engineManifest();
  const bytes = readFileSync(artifactUrl);
  if (createHash('sha256').update(bytes).digest('hex') !== expected.artifact.sha256) {
    throw new Error('计薪引擎产物与 salary-rules.manifest.json 不一致，请重新运行 tool/build-salary-engine.mjs');
  }
  const loaded = loadEngineCode(bytes.toString('utf8'));
  const info = parseEngineJson(loaded('{"op":"engineInfo"}')).result;
  if (info.engine !== expected.engine || info.version !== expected.version || info.language !== expected.language) {
    throw new Error(`计薪引擎版本 ${info.engine}@${info.version} 与清单 ${expected.engineId} 不一致`);
  }
  return handler = loaded;
}

// 请求可以是对象或 JSON 文本；对象里的精确数字请用 JSON.rawJSON 或字符串传入。
export const encodeEngineRequest = request => typeof request === 'string' ? request : JSON.stringify(request);

// JSON 进、JSON 出（规范化 JSON 文本）。资源上限与步数预算由引擎执行，调用方只能调低 options.stepBudget。
export const handleEngineText = text => engine()(text);

// 返回 `{ok: true, result}` 或 `{ok: false, error: {code, message, path, via, aiText}}`。
export const requestEngine = request => parseEngineJson(handleEngineText(encodeEngineRequest(request)));

export function engineInfo() {
  const {result} = requestEngine({op: 'engineInfo'});
  const {artifact, sources} = engineManifest();
  return {...result, engineId: `${result.engine}@${result.version}`, artifactSha256: artifact.sha256, sourceSha256: sources.sha256};
}

export const checkPackage = rulePackage => requestEngine({op: 'check', package: rulePackage});
export const runPackageTests = rulePackage => requestEngine({op: 'runTests', package: rulePackage});

function calculationRequest(op, {package: rulePackage, params = null, input = null, options} = {}) {
  if (!calculationOps.includes(op)) throw fail(`不支持的计算阶段「${op}」`, 400, 'E_REQUEST');
  return {op, package: rulePackage, params, input, ...(options ? {options} : {})};
}

export const calculate = (op, request) => requestEngine(calculationRequest(op, request));

// 在工作线程中排队执行，避免长计算阻塞 HTTP 事件循环。
// 每次只派发一个请求，超时即终止线程并以 503 / E_TIMEOUT 拒绝，下一个请求重新启动线程。
export function createEngineWorker({timeoutMs = 10000, maxQueue = 32} = {}) {
  let worker = null;
  let current = null;
  let nextId = 0;
  const queue = [];
  const settle = (job, error, text) => { clearTimeout(job.timer); current = null; error ? job.reject(error) : job.resolve(parseEngineJson(text)); dispatch(); };
  const discard = error => { const job = current; worker?.terminate(); worker = null; if (job) settle(job, error); };
  function spawn() {
    const instance = worker = new Worker(new URL('./salary-engine-worker.mjs', import.meta.url));
    instance.unref();
    instance.on('message', ({id, text, error}) => { if (worker === instance && current?.id === id) settle(current, error ? new Error(error) : null, text); });
    instance.on('error', error => { if (worker === instance) discard(error); });
    instance.on('exit', () => { if (worker === instance) discard(fail('计薪引擎线程意外退出', 503, 'E_ENGINE_EXIT')); });
  }
  function dispatch() {
    if (current || !queue.length) return;
    current = queue.shift();
    if (!worker) spawn();
    current.timer = setTimeout(() => discard(fail('计薪计算超时，请稍后重试', 503, 'E_TIMEOUT')), current.timeoutMs);
    worker.postMessage({id: current.id, text: current.text});
  }
  return {
    request(request, options = {}) {
      if (queue.length >= maxQueue) return Promise.reject(fail('计薪计算繁忙，请稍后重试', 503, 'E_BUSY'));
      let text;
      try { text = encodeEngineRequest(request); } catch (error) { return Promise.reject(error); }
      return new Promise((resolve, reject) => { queue.push({id: ++nextId, text, timeoutMs: options.timeoutMs ?? timeoutMs, resolve, reject}); dispatch(); });
    },
    calculate(op, request, options) {
      try { return this.request(calculationRequest(op, request), options); } catch (error) { return Promise.reject(error); }
    },
    async close() {
      const pending = [...(current ? [current] : []), ...queue.splice(0)];
      const stopping = worker?.terminate();
      worker = null; current = null;
      for (const job of pending) { clearTimeout(job.timer); job.reject(fail('计薪引擎已关闭', 503, 'E_ENGINE_EXIT')); }
      await stopping;
    },
  };
}

// 按账号限流计算接口：固定窗口内累计成本不超过 max（例如一次批量复算可按课次数计成本）。
// 超限抛出 429 / E_RATE_LIMIT，`retryAfter` 为秒数；被拒绝的请求不占用额度。
export function createCalculationLimiter({max = 120, windowMs = 60000, clock = Date.now, maxKeys = 10000} = {}) {
  const windows = new Map();
  const current = (account, now) => { const item = windows.get(account); return item && item.until > now ? item : null; };
  return {
    take(account, cost = 1) {
      if (typeof account !== 'string' || !account) throw new TypeError('限流需要账号 ID');
      if (!Number.isSafeInteger(cost) || cost < 1 || cost > max) throw fail(`单次计算成本须为 1～${max}`, 400, 'E_RATE_COST');
      const now = clock();
      if (windows.size >= maxKeys) for (const [key, value] of windows) if (value.until <= now) windows.delete(key);
      const item = current(account, now) ?? {used: 0, until: now + windowMs};
      if (item.used + cost > max) throw Object.assign(fail('计算请求过于频繁，请稍后重试', 429, 'E_RATE_LIMIT'), {retryAfter: Math.ceil((item.until - now) / 1000)});
      item.used += cost;
      windows.set(account, item);
      return max - item.used;
    },
    remaining(account) { return max - (current(account, clock())?.used ?? 0); },
    get size() { return windows.size; },
  };
}
