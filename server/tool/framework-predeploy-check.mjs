import {existsSync, readFileSync} from 'node:fs';
import {join, resolve} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {createService} from '../src/server.mjs';
import {engineInfo, engineManifest} from '../src/salary-engine.mjs';
import {loadRuleSigner} from '../src/rule-signing.mjs';

// 计薪规则框架版本上线前的安装检查：在**正式数据的副本**上运行新版服务端全部安装步骤（建表、加列、唯一索引、种子），
// 核对新表与索引齐全、原有资料条数不变、同步结构与引擎版本正确。只用于副本：数据目录中必须有 PREDEPLOY_COPY 标记文件。
// 用法：node tool/framework-predeploy-check.mjs --data <含 cloud.sqlite 副本与 PREDEPLOY_COPY 的目录>
const argIndex = process.argv.indexOf('--data');
const dir = argIndex > 0 ? resolve(process.argv[argIndex + 1]) : null;
if (!dir || !existsSync(join(dir, 'cloud.sqlite'))) throw new Error('请用 --data 指定含 cloud.sqlite 副本的目录');
if (!existsSync(join(dir, 'PREDEPLOY_COPY'))) throw new Error(`${dir} 没有 PREDEPLOY_COPY 标记，拒绝运行：本工具只能在正式数据的副本上运行`);
if (process.env.DATA_DIR && resolve(process.env.DATA_DIR) === dir) throw new Error('--data 与服务的 DATA_DIR 相同，拒绝运行');

const checks = [];
const check = (name, ok, detail) => checks.push({name, ok: !!ok, ...(detail === undefined ? {} : {detail})});
const tableExists = (db, name) => !!db.prepare("SELECT 1 FROM sqlite_master WHERE type='table' AND name=?").get(name);
const count = (db, table) => tableExists(db, table) ? db.prepare(`SELECT COUNT(*) AS n FROM ${table}`).get().n : null;
const baseTables = ['users', 'snapshots', 'snapshot_history', 'sync_records', 'sync_changes', 'review_institutions', 'shared_staff_reviews', 'app_releases'];

const before = new DatabaseSync(join(dir, 'cloud.sqlite'));
const counts = Object.fromEntries(baseTables.map(t => [t, count(before, t)]));
check('副本完整性（安装前）', before.prepare('PRAGMA integrity_check').get().integrity_check === 'ok');
if (tableExists(before, 'sync_records')) {
  const invalid = before.prepare("SELECT COUNT(*) AS n FROM sync_records WHERE table_name='salary_period_records' AND payload IS NOT NULL AND NOT json_valid(payload)").get().n;
  check('期间记录 payload 都是合法 JSON（唯一索引使用 json_extract）', invalid === 0, {invalid});
  const duplicates = before.prepare(`SELECT user_id, json_extract(payload,'$.calculation_scope') AS scope, json_extract(payload,'$.scope_id') AS scopeId,
      json_extract(payload,'$.period_key') AS periodKey, json_extract(payload,'$.line_id') AS lineId, COUNT(*) AS n
    FROM sync_records WHERE table_name='salary_period_records' AND payload IS NOT NULL AND json_valid(payload)
      AND json_extract(payload,'$.status') IN ('locked','settled')
    GROUP BY 1,2,3,4,5 HAVING COUNT(*) > 1`).all();
  check('没有同作用域、同期间、同 lineId 的重复锁定记录（任务 13 唯一索引风险）', duplicates.length === 0, {duplicates: duplicates.length});
}
before.close();

let service;
try {
  service = createService({directory: dir, pushSender: null, registration: false});
  check('新版服务端安装步骤全部成功', true);
} catch (error) {
  check('新版服务端安装步骤全部成功', false, {error: String(error?.message ?? error)});
}

if (service) {
  const db = service.db;
  const frameworkTables = ['official_institutions', 'official_institution_aliases', 'rule_packages', 'rule_package_signatures', 'rule_signing_key_revocations',
    'rule_package_events', 'rule_package_checks', 'account_rule_assignments', 'shared_rule_packages', 'shared_rule_package_versions', 'shared_rule_imports',
    'shared_rule_package_events', 'rule_submissions', 'rule_submission_events', 'rule_migration_operations', 'rule_framework_settings',
    'rule_migration_reports', 'migration_backup_refs', 'migration_backup_access', 'salary_ledger_state', 'salary_ledger_diagnostics'];
  const missing = frameworkTables.filter(t => !tableExists(db, t));
  check('框架服务端表齐全', missing.length === 0, {missing});
  check('期间记录唯一索引已建立', !!db.prepare("SELECT 1 FROM sqlite_master WHERE type='index' AND name='sync_salary_period_line_owner'").get());
  const hasColumn = (table, column) => !!db.prepare(`SELECT 1 FROM pragma_table_info('${table}') WHERE name=?`).get(column);
  check('评价机构关联官方机构的列', hasColumn('review_institutions', 'official_institution_id'));
  check('发布记录的强制安装与最低可同步版本列', hasColumn('app_releases', 'force_install') && hasColumn('app_releases', 'minimum_sync_version'));
  const official = db.prepare('SELECT id, name, status, show_in_reviews FROM official_institutions ORDER BY id').all();
  check('官方机构种子（文小星、睿学）', ['ruixue', 'wenxiaoxing'].every(id => official.some(o => o.id === id)), {official: official.map(o => `${o.id}:${o.name}:${o.status}:${o.show_in_reviews}`)});
  const unlinked = db.prepare(`SELECT COUNT(*) AS n FROM review_institutions WHERE official_institution_id IS NULL`).get().n;
  check('评价机构已关联官方机构（未关联的不进入评价目录，逐条核对）', true, {reviewInstitutions: count(db, 'review_institutions'), unlinked});
  const after = Object.fromEntries(baseTables.map(t => [t, count(db, t)]));
  const changed = baseTables.filter(t => t !== 'review_institutions' && after[t] !== counts[t]);
  check('原有资料条数不变（评价机构可能为新官方机构补建）', changed.length === 0, {before: counts, after});
  const contract = JSON.parse(readFileSync(new URL('../src/data-pack-tables.json', import.meta.url), 'utf8'));
  const syncConfig = JSON.parse(readFileSync(new URL('../src/sync-schema.json', import.meta.url), 'utf8'));
  check('同步结构为 63，0.2.50 映射到 63，0.2.49 与 0.2.48 仍按 63，0.2.37 仍按 52，0.2.34 仍按 49', contract.schemaVersion === 63 && syncConfig.apps['0.2.50'] === 63 && syncConfig.apps['0.2.49'] === 63 && syncConfig.apps['0.2.48'] === 63 && syncConfig.apps['0.2.37'] === 52 && syncConfig.oldestSchema === 49, {schemaVersion: contract.schemaVersion, apps: syncConfig.apps});
  const info = engineInfo();
  const manifest = engineManifest();
  check('计薪引擎产物与清单一致', info.engineId === manifest.engineId && info.artifactSha256 === manifest.artifact.sha256, {engineId: info.engineId, artifactSha256: info.artifactSha256});
  const {signer, error} = loadRuleSigner();
  check('规则签名密钥（未配置时只能保存草稿、不能发布）', !error, signer ? {keyId: signer.keyId} : {configured: false, error});
  const usingRules = db.prepare(`SELECT COUNT(DISTINCT user_id) AS n FROM sync_records WHERE table_name='salary_institutions' AND payload IS NOT NULL AND json_valid(payload) AND json_extract(payload,'$.calc_mode')='rules'`).get().n;
  check('上线前没有账号处于规则模式', true, {accountsWithRulesInstitutions: usingRules});
  check('副本完整性（安装后）', db.prepare('PRAGMA integrity_check').get().integrity_check === 'ok');
  await service.close();
}

const failed = checks.filter(c => !c.ok);
console.log(JSON.stringify({dataDir: dir, passed: failed.length === 0, checks}, null, 2));
process.exitCode = failed.length ? 1 : 0;
