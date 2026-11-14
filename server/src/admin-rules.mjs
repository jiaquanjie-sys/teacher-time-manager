// 后台「官方规则」接口：/admin/api/rules/*。登录、CSRF 与来源校验由 admin-web.mjs 统一完成；
// 每个写操作在 rule-catalog.mjs / rule-sharing.mjs 的 BEGIN IMMEDIATE 事务内写操作日志。
const fail = (message, status = 400) => Object.assign(new Error(message), {status});

export function createRuleAdminRoutes(catalog, sharing = null) {
  const reads = {
    'institutions': () => ({rows: catalog.listInstitutions()}),
    'packages': () => ({rows: catalog.listPackages()}),
    'package': url => catalog.getPackage({id: url.searchParams.get('id'), version: url.searchParams.get('version')}),
    'signing': () => catalog.signingStatus(),
    'account-groups': url => catalog.accountGroups(url.searchParams.get('account')),
    'account-ledger': url => catalog.accountLedger(url.searchParams.get('account'), url.searchParams.get('q') ?? ''),
  };
  const writes = {
    'institutions': (input, ctx) => catalog.createInstitution(input, ctx),
    'institutions/update': (input, ctx) => catalog.updateInstitution(input, ctx),
    'packages/save': (input, ctx) => catalog.saveDraft(input, ctx),
    'packages/delete-draft': (input, ctx) => catalog.deleteDraft(input, ctx),
    'packages/publish': (input, ctx) => catalog.publish(input, ctx),
    'packages/assign': (input, ctx) => catalog.assign(input, ctx),
    'packages/retire': (input, ctx) => catalog.retire(input, ctx),
    'packages/resign': (input, ctx) => catalog.resign(input, ctx),
    'packages/resign-all': (input, ctx) => catalog.resignAll(ctx),
    'signing/revoke': (input, ctx) => catalog.revokeKey(input, ctx),
    'trial': input => catalog.trial(input),
  };
  const shareReads = {
    'shares': url => sharing.adminList({q: url.searchParams.get('q') ?? '', status: url.searchParams.get('status') ?? '', page: url.searchParams.get('page')}),
    'shares/detail': url => sharing.adminDetail(url.searchParams.get('code')),
  };
  const shareWrites = {
    'shares/take-down': (input, ctx) => sharing.takeDown(input, ctx),
  };
  // 返回 undefined 表示不是本模块的路径。
  return async ({path, method, url, body, ctx}) => {
    if (!path.startsWith('/admin/api/rules/')) return undefined;
    const name = path.slice('/admin/api/rules/'.length);
    if (shareReads[name] || shareWrites[name]) {
      if (!sharing) throw fail('分享管理未启用', 404);
      if (method === 'GET' && shareReads[name]) return shareReads[name](url);
      if (method === 'POST' && shareWrites[name]) return shareWrites[name](await body(), ctx);
      throw fail('接口不存在', 404);
    }
    if (!catalog) throw fail('官方规则管理未启用', 404);
    if (method === 'GET' && reads[name]) return reads[name](url);
    if (method === 'POST' && writes[name]) return writes[name](await body(), ctx);
    throw fail('接口不存在', 404);
  };
}
