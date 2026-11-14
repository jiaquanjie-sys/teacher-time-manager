import { readFileSync } from 'node:fs';
import { DatabaseSync } from 'node:sqlite';

const contract = JSON.parse(readFileSync(new URL('./data-pack-tables.json', import.meta.url)));
const defaults = JSON.parse(readFileSync(new URL('./sync-schema.json', import.meta.url)));
const probe = new DatabaseSync(':memory:');
probe.exec(readFileSync(new URL('./data-pack-schema.sql', import.meta.url), 'utf8'));
const primaryKeys = Object.fromEntries(contract.tables.map(t => [t,
  probe.prepare(`PRAGMA table_info("${t}")`).all().filter(c => c.pk).sort((a,b) => a.pk-b.pk).map(c => c.name)]));
probe.close();
const fail = (message, status=400) => Object.assign(new Error(message), {status});
const parse = v => typeof v === 'string' && /^\d{1,6}\.\d{1,6}\.\d{1,6}$/.test(v) ? v.split('.').map(Number) : null;
export function compareVersions(a, b) {
  const x = parse(a), y = parse(b);
  return x[0]-y[0] || x[1]-y[1] || x[2]-y[2];
}
// additions[v] lists the tables and columns first shipped in schema v; a view for
// schema s hides everything added after s. Only additive changes can be negotiated.
export function createSyncSchema({config = defaults, current = contract.schemaVersion, minimumVersion = null} = {}) {
  const oldest = config.oldestSchema;
  if (!Number.isInteger(oldest) || oldest > current || Object.keys(config.apps ?? {}).some(v => !parse(v))
      || (minimumVersion != null && !parse(minimumVersion))) throw new Error('同步结构配置无效');
  const apps = Object.entries(config.apps ?? {}).sort(([a],[b]) => compareVersions(a,b));
  const additions = Object.entries(config.additions ?? {}).map(([v,a]) => [Number(v),a]);
  if (apps.some(([,s]) => !Number.isInteger(s) || s < oldest || s > current)
      || additions.some(([v]) => !Number.isInteger(v) || v <= oldest || v > current)) throw new Error('同步结构配置无效');
  const views = new Map();
  function view(schema) {
    if (views.has(schema)) return views.get(schema);
    const tables = new Set(), columns = new Map();
    for (const [v,a] of additions) if (v > schema) {
      for (const t of a.tables ?? []) tables.add(t);
      for (const [t,cs] of Object.entries(a.columns ?? {})) columns.set(t, new Set([...(columns.get(t) ?? []), ...cs]));
    }
    const knows = table => !tables.has(table);
    const row = (table, value) => {
      const hidden = columns.get(table);
      return value && hidden ? Object.fromEntries(Object.entries(value).filter(([k]) => !hidden.has(k))) : value;
    };
    const visibleColumns = (table, names) => names.filter(c => !columns.get(table)?.has(c));
    const pack = value => {
      if (!value) return value;
      const out = {...value};
      if (tables.size || columns.size) {
        out.tables = Object.fromEntries(Object.entries(value.tables ?? {}).filter(([t]) => knows(t)).map(([t,rows]) => [t, rows.map(r => row(t,r))]));
        if (out.cleanup) out.cleanup = Object.fromEntries(Object.entries(out.cleanup).map(([kind,counts]) => [kind, Object.fromEntries(Object.entries(counts ?? {}).filter(([t]) => knows(t)))]));
      }
      // Clients refuse packs labelled with a newer schema than their own database.
      if (Number.isInteger(out.schemaVersion) && out.schemaVersion > schema) out.schemaVersion = schema;
      return out;
    };
    // An older client may still hold newer tables or columns locally (its database
    // was migrated by a newer release). Drop what this view hides instead of
    // rejecting; the server keeps its own values for them. Anything the server
    // does not know at all is left in place for validation to reject.
    const strip = value => {
      if (!value?.tables || typeof value.tables !== 'object' || Array.isArray(value.tables) || (!tables.size && !columns.size)) return value;
      return {...value, tables: Object.fromEntries(Object.entries(value.tables).filter(([t]) => knows(t))
        .map(([t,rows]) => [t, Array.isArray(rows) ? rows.map(r => r && typeof r === 'object' && !Array.isArray(r) ? row(t,r) : r) : rows]))};
    };
    // An older client's whole-pack write keeps the newer tables and columns it cannot see.
    const restore = (value, previous) => {
      if (!previous || (!tables.size && !columns.size)) return value;
      const out = {...value, tables: {...value.tables}};
      for (const t of tables) if (previous.tables?.[t]) out.tables[t] = previous.tables[t];
      for (const [t,hidden] of columns) {
        const keys = primaryKeys[t];
        if (tables.has(t) || !keys?.length || !Array.isArray(out.tables[t]) || !Array.isArray(previous.tables?.[t])) continue;
        const id = r => JSON.stringify(keys.map(k => r[k]));
        const old = new Map(previous.tables[t].map(r => [id(r), r]));
        out.tables[t] = out.tables[t].map(r => {
          const saved = r && typeof r === 'object' ? old.get(id(r)) : null;
          return saved ? {...Object.fromEntries(Object.entries(saved).filter(([k]) => hidden.has(k))), ...r} : r;
        });
      }
      if (Number.isInteger(previous.schemaVersion) && !(out.schemaVersion >= previous.schemaVersion)) out.schemaVersion = previous.schemaVersion;
      return out;
    };
    const result = {schema, knows, row, visibleColumns, pack, strip, restore};
    views.set(schema, result);
    return result;
  }
  // Missing or malformed headers mean the oldest supported schema, never the newest.
  function negotiate(headers) {
    const app = parse(headers['x-ttm-app-version']) ? headers['x-ttm-app-version'] : null;
    const raw = headers['x-ttm-schema'];
    const declared = typeof raw === 'string' && /^\d{1,6}$/.test(raw) ? Number(raw) : null;
    if (!app || declared == null) return {app: null, schema: oldest};
    const cap = apps.filter(([v]) => compareVersions(v, app) <= 0).at(-1)?.[1] ?? oldest;
    return {app, schema: Math.max(oldest, Math.min(declared, cap))};
  }
  function requireWritable(client) {
    if (minimumVersion && (!client.app || compareVersions(client.app, minimumVersion) < 0)) throw fail('请更新软件后再保存到云端', 426);
  }
  return {current, oldest, minimumVersion, negotiate, view, requireWritable};
}
export const syncSchema = createSyncSchema();
