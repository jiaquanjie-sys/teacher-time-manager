// 与 Dart 端 test/support.dart 的 matchSubset 相同：对象只比对写出的键，数组逐项且长度相同，标量按规范化文本比较。
const decimal = text => { const t = text.includes('.') ? text.replace(/0+$/, '').replace(/\.$/, '') : text; return t === '-0' ? '0' : t; };
const scalar = v => JSON.isRawJSON(v) ? decimal(JSON.stringify(v)) : typeof v === 'number' ? decimal(String(v)) : JSON.stringify(v);

export function matchSubset(expected, actual, at, out) {
  if (expected !== null && typeof expected === 'object' && !JSON.isRawJSON(expected) && !Array.isArray(expected)) {
    if (actual === null || typeof actual !== 'object' || Array.isArray(actual) || JSON.isRawJSON(actual)) return out.push(`${at}: 预期对象，实际 ${JSON.stringify(actual)}`);
    for (const key of Object.keys(expected)) {
      if (!Object.hasOwn(actual, key)) out.push(`${at}.${key}: 缺少该字段`);
      else matchSubset(expected[key], actual[key], `${at}.${key}`, out);
    }
    return;
  }
  if (Array.isArray(expected)) {
    if (!Array.isArray(actual) || actual.length !== expected.length) return out.push(`${at}: 预期 ${JSON.stringify(expected)}，实际 ${JSON.stringify(actual)}`);
    expected.forEach((item, i) => matchSubset(item, actual[i], `${at}[${i}]`, out));
    return;
  }
  if (scalar(expected) !== scalar(actual)) out.push(`${at}: 预期 ${scalar(expected)}，实际 ${scalar(actual)}`);
}
