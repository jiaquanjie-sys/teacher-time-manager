// Server-side storage for the salary rule framework. Official institutions are
// identities only; published rule package versions never change in place.
export function installRuleCatalog(db) {
  db.exec(`
    CREATE TABLE IF NOT EXISTS official_institutions(
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL UNIQUE CHECK(length(trim(name)) BETWEEN 1 AND 80),
      status TEXT NOT NULL DEFAULT 'active' CHECK(status IN ('active','retired')),
      show_in_reviews INTEGER NOT NULL DEFAULT 1 CHECK(show_in_reviews IN (0,1)),
      created INTEGER NOT NULL,
      updated INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS rule_packages(
      id TEXT NOT NULL,
      version TEXT NOT NULL,
      official_institution_id TEXT REFERENCES official_institutions(id),
      language INTEGER NOT NULL CHECK(language >= 1),
      content TEXT NOT NULL,
      content_hash TEXT NOT NULL CHECK(length(content_hash) = 64),
      signature TEXT NOT NULL,
      signing_key_id TEXT NOT NULL,
      status TEXT NOT NULL DEFAULT 'draft' CHECK(status IN ('draft','published','retired')),
      update_policy TEXT NOT NULL DEFAULT 'optional' CHECK(update_policy IN ('optional','required')),
      notes TEXT NOT NULL DEFAULT '',
      created INTEGER NOT NULL,
      published_at INTEGER,
      retired_at INTEGER,
      PRIMARY KEY(id,version),
      CHECK(status = 'draft' OR published_at IS NOT NULL),
      CHECK((status = 'retired') = (retired_at IS NOT NULL)));
    CREATE INDEX IF NOT EXISTS rule_packages_catalog ON rule_packages(official_institution_id,status);
    CREATE TRIGGER IF NOT EXISTS rule_packages_published_immutable
    BEFORE UPDATE ON rule_packages
    WHEN OLD.status <> 'draft' AND (
      json_array(OLD.id,OLD.version,OLD.official_institution_id,OLD.language,OLD.content,OLD.content_hash,OLD.signature,OLD.signing_key_id,OLD.update_policy,OLD.created,OLD.published_at)
        IS NOT json_array(NEW.id,NEW.version,NEW.official_institution_id,NEW.language,NEW.content,NEW.content_hash,NEW.signature,NEW.signing_key_id,NEW.update_policy,NEW.created,NEW.published_at)
      OR (OLD.status = 'retired' AND json_array(NEW.status,NEW.retired_at) IS NOT json_array(OLD.status,OLD.retired_at))
      OR NEW.status = 'draft')
    BEGIN
      SELECT RAISE(ABORT,'已发布的规则包版本不可修改，请发布新版本');
    END;
    CREATE TRIGGER IF NOT EXISTS rule_packages_published_kept
    BEFORE DELETE ON rule_packages
    WHEN OLD.status <> 'draft'
    BEGIN
      SELECT RAISE(ABORT,'已发布的规则包版本不可删除，只能下架');
    END;
    CREATE TABLE IF NOT EXISTS shared_rule_packages(
      code TEXT PRIMARY KEY,
      owner_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      package_id TEXT NOT NULL,
      version TEXT NOT NULL,
      content TEXT NOT NULL,
      content_hash TEXT NOT NULL,
      status TEXT NOT NULL DEFAULT 'active' CHECK(status IN ('active','revoked')),
      expires_at INTEGER,
      import_count INTEGER NOT NULL DEFAULT 0 CHECK(import_count >= 0),
      created INTEGER NOT NULL,
      updated INTEGER NOT NULL);
    CREATE INDEX IF NOT EXISTS shared_rule_packages_owner ON shared_rule_packages(owner_id,created);
    CREATE TABLE IF NOT EXISTS rule_migration_reports(
      id TEXT PRIMARY KEY,
      user_id TEXT REFERENCES users(id) ON DELETE SET NULL,
      migration_operation_id TEXT,
      app_version TEXT NOT NULL,
      rule_language INTEGER NOT NULL,
      created INTEGER NOT NULL,
      result TEXT NOT NULL CHECK(result IN ('consistent','different','error','switched','rolled_back','partial_rollback')),
      summary TEXT NOT NULL DEFAULT '{}',
      details TEXT);
    CREATE INDEX IF NOT EXISTS rule_migration_reports_created ON rule_migration_reports(created);
    CREATE INDEX IF NOT EXISTS rule_migration_reports_user ON rule_migration_reports(user_id,created);
    CREATE TABLE IF NOT EXISTS account_rule_assignments(
      user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      package_id TEXT NOT NULL,
      version TEXT NOT NULL,
      effective_month TEXT NOT NULL CHECK(effective_month GLOB '[0-9][0-9][0-9][0-9]-[01][0-9]'),
      assigned_at INTEGER NOT NULL,
      PRIMARY KEY(user_id,package_id,version),
      FOREIGN KEY(package_id,version) REFERENCES rule_packages(id,version));
    CREATE TRIGGER IF NOT EXISTS account_rule_assignments_month_fixed
    BEFORE UPDATE OF effective_month ON account_rule_assignments
    WHEN NEW.effective_month IS NOT OLD.effective_month
    BEGIN
      SELECT RAISE(ABORT,'规则分配的生效月份由服务器确定后不可修改');
    END;
    CREATE TABLE IF NOT EXISTS migration_backup_refs(
      id TEXT PRIMARY KEY,
      user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      migration_operation_id TEXT NOT NULL,
      object_key TEXT NOT NULL UNIQUE,
      content_hash TEXT NOT NULL,
      key_id TEXT NOT NULL,
      expires_at INTEGER,
      created_at INTEGER NOT NULL);
    CREATE INDEX IF NOT EXISTS migration_backup_refs_user ON migration_backup_refs(user_id,created_at);
    CREATE TABLE IF NOT EXISTS migration_backup_access(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      ref_id TEXT NOT NULL REFERENCES migration_backup_refs(id) ON DELETE CASCADE,
      actor TEXT NOT NULL,
      action TEXT NOT NULL CHECK(action IN ('upload','download','delete')),
      created INTEGER NOT NULL);
    -- D46：密钥作废后的补充签名只追加；rule_packages 中的原签名不变。
    CREATE TABLE IF NOT EXISTS rule_package_signatures(
      package_id TEXT NOT NULL,
      version TEXT NOT NULL,
      key_id TEXT NOT NULL,
      signature TEXT NOT NULL,
      created INTEGER NOT NULL,
      created_by TEXT NOT NULL,
      PRIMARY KEY(package_id,version,key_id),
      FOREIGN KEY(package_id,version) REFERENCES rule_packages(id,version));
    CREATE TRIGGER IF NOT EXISTS rule_package_signatures_append_only
    BEFORE UPDATE ON rule_package_signatures
    BEGIN
      SELECT RAISE(ABORT,'规则包签名只能追加，不能修改');
    END;
    CREATE TRIGGER IF NOT EXISTS rule_package_signatures_kept
    BEFORE DELETE ON rule_package_signatures
    BEGIN
      SELECT RAISE(ABORT,'规则包签名只能追加，不能删除');
    END;
    CREATE TRIGGER IF NOT EXISTS rule_package_signatures_published_only
    BEFORE INSERT ON rule_package_signatures
    WHEN NOT EXISTS(SELECT 1 FROM rule_packages p WHERE p.id=NEW.package_id AND p.version=NEW.version AND p.status<>'draft')
    BEGIN
      SELECT RAISE(ABORT,'只能为已发布的规则包版本追加签名');
    END;
    -- 作废名单随官方目录下发，只增不减。
    CREATE TABLE IF NOT EXISTS rule_signing_key_revocations(
      key_id TEXT PRIMARY KEY CHECK(key_id GLOB 'ed25519:[0-9a-f]*' AND length(key_id) = 24),
      reason TEXT NOT NULL CHECK(length(trim(reason)) BETWEEN 1 AND 200),
      revoked_at INTEGER NOT NULL,
      revoked_by TEXT NOT NULL);
    CREATE TRIGGER IF NOT EXISTS rule_signing_key_revocations_kept
    BEFORE DELETE ON rule_signing_key_revocations
    BEGIN
      SELECT RAISE(ABORT,'密钥作废记录不能撤回');
    END;
    CREATE TRIGGER IF NOT EXISTS rule_signing_key_revocations_fixed
    BEFORE UPDATE ON rule_signing_key_revocations
    BEGIN
      SELECT RAISE(ABORT,'密钥作废记录不能修改');
    END;
    -- 发布、下架、补签等状态事件，只追加。
    CREATE TABLE IF NOT EXISTS rule_package_events(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      package_id TEXT NOT NULL,
      version TEXT NOT NULL,
      action TEXT NOT NULL CHECK(action IN ('publish','retire','resign','assign')),
      reason TEXT NOT NULL DEFAULT '',
      actor TEXT NOT NULL,
      created INTEGER NOT NULL,
      FOREIGN KEY(package_id,version) REFERENCES rule_packages(id,version));
    CREATE INDEX IF NOT EXISTS rule_package_events_package ON rule_package_events(package_id,version,id);
    CREATE TRIGGER IF NOT EXISTS rule_package_events_append_only
    BEFORE UPDATE ON rule_package_events
    BEGIN
      SELECT RAISE(ABORT,'规则包事件只能追加');
    END;
    CREATE TRIGGER IF NOT EXISTS rule_package_events_kept
    BEFORE DELETE ON rule_package_events
    BEGIN
      SELECT RAISE(ABORT,'规则包事件只能追加');
    END;
    -- 草稿最近一次三道检查的结果；发布时重新检查，以发布时的结果为准。
    CREATE TABLE IF NOT EXISTS rule_package_checks(
      package_id TEXT NOT NULL,
      version TEXT NOT NULL,
      accepted INTEGER NOT NULL CHECK(accepted IN (0,1)),
      report TEXT NOT NULL,
      checked_at INTEGER NOT NULL,
      PRIMARY KEY(package_id,version),
      FOREIGN KEY(package_id,version) REFERENCES rule_packages(id,version) ON DELETE CASCADE);
    -- 评价目录按名称映射官方机构：机构改名后旧名称仍指向同一机构。
    CREATE TABLE IF NOT EXISTS official_institution_aliases(
      name_key TEXT PRIMARY KEY,
      official_institution_id TEXT NOT NULL REFERENCES official_institutions(id),
      created INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS rule_catalog_schema(version INTEGER PRIMARY KEY);
  `);
  seedOfficialInstitutions(db);
}

export const institutionNameKey = name => String(name).normalize('NFKC').trim().replace(/\s+/g, ' ').toLocaleLowerCase('en-US');

// 现有评价目录只有文小星、睿学（旧名睿学教育）。首次安装时建成官方机构，之后由后台管理，不再重复补建。
const seedInstitutions = [
  {id: 'wenxiaoxing', name: '文小星', aliases: ['文小星']},
  {id: 'ruixue', name: '睿学', aliases: ['睿学', '睿学教育']},
];
function seedOfficialInstitutions(db) {
  if (db.prepare('SELECT 1 FROM rule_catalog_schema WHERE version=1').get()) return;
  db.exec('SAVEPOINT rule_catalog_seed');
  try {
    const now = Date.now();
    for (const seed of seedInstitutions) {
      let id = db.prepare('SELECT id FROM official_institutions WHERE name=?').get(seed.name)?.id;
      if (!id) {
        db.prepare("INSERT OR IGNORE INTO official_institutions(id,name,status,show_in_reviews,created,updated) VALUES(?,?,'active',1,?,?)").run(seed.id, seed.name, now, now);
        id = db.prepare('SELECT id FROM official_institutions WHERE id=? AND name=?').get(seed.id, seed.name)?.id;
      }
      if (!id) continue;
      for (const alias of seed.aliases) db.prepare('INSERT OR IGNORE INTO official_institution_aliases VALUES(?,?,?)').run(institutionNameKey(alias), id, now);
    }
    db.exec('INSERT INTO rule_catalog_schema VALUES(1); RELEASE rule_catalog_seed');
  } catch (error) { db.exec('ROLLBACK TO rule_catalog_seed; RELEASE rule_catalog_seed'); throw error; }
}
