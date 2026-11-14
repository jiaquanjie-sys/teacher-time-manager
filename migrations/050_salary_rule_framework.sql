-- 计薪规则框架（规则包）数据结构：只新增表和列，旧计薪逻辑不读取这些结构。
-- 不可变记录由触发器保护。数据包导入、资料清理和同步写入在同一事务内临时打开 maintenance。
CREATE TABLE IF NOT EXISTS salary_write_guard (
  id INTEGER PRIMARY KEY CHECK(id = 1),
  maintenance INTEGER NOT NULL DEFAULT 0 CHECK(maintenance IN (0, 1))
);
INSERT OR IGNORE INTO salary_write_guard(id, maintenance) VALUES (1, 0);

ALTER TABLE salary_institutions ADD COLUMN official_institution_id TEXT;
ALTER TABLE salary_institutions ADD COLUMN calculation_group_id TEXT;
ALTER TABLE salary_institutions ADD COLUMN calc_mode TEXT NOT NULL DEFAULT 'legacy' CHECK(calc_mode IN ('legacy', 'rules'));
ALTER TABLE salary_institutions ADD COLUMN user_visible INTEGER NOT NULL DEFAULT 1 CHECK(user_visible IN (0, 1));

ALTER TABLE tutoring_sessions ADD COLUMN institution_id TEXT;
ALTER TABLE tutoring_sessions ADD COLUMN pricing_order_key TEXT;
ALTER TABLE tutoring_sessions ADD COLUMN occurrence_timezone TEXT;
ALTER TABLE tutoring_sessions ADD COLUMN occurrence_local_date TEXT;
CREATE INDEX IF NOT EXISTS idx_tutoring_sessions_institution_date ON tutoring_sessions(institution_id, occurrence_local_date);
CREATE UNIQUE INDEX IF NOT EXISTS idx_tutoring_sessions_pricing_order ON tutoring_sessions(pricing_order_key) WHERE pricing_order_key IS NOT NULL;

CREATE TABLE IF NOT EXISTS user_rule_packages (
  package_id TEXT NOT NULL,
  version TEXT NOT NULL,
  content_hash TEXT NOT NULL,
  source TEXT NOT NULL CHECK(source IN ('authored', 'file', 'share')),
  share_code TEXT,
  content TEXT NOT NULL,
  hidden INTEGER NOT NULL DEFAULT 0 CHECK(hidden IN (0, 1)),
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  PRIMARY KEY(package_id, version)
);

CREATE TABLE IF NOT EXISTS salary_calculation_groups (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL CHECK(length(trim(name)) BETWEEN 1 AND 80),
  official_institution_id TEXT,
  archived INTEGER NOT NULL DEFAULT 0 CHECK(archived IN (0, 1)),
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS institution_rule_revisions (
  id TEXT PRIMARY KEY,
  institution_id TEXT NOT NULL,
  package_id TEXT NOT NULL,
  version TEXT NOT NULL,
  package_source TEXT NOT NULL CHECK(package_source IN ('official', 'user')),
  content_hash TEXT NOT NULL,
  params_snapshot TEXT NOT NULL DEFAULT '{}',
  reason TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_institution_rule_revisions_institution ON institution_rule_revisions(institution_id, created_at);

CREATE TABLE IF NOT EXISTS institution_rule_effective_events (
  id TEXT PRIMARY KEY,
  institution_id TEXT NOT NULL,
  stage TEXT NOT NULL CHECK(stage IN ('session', 'obligation', 'period')),
  kind TEXT NOT NULL DEFAULT 'apply' CHECK(kind IN ('apply', 'stop')),
  revision_id TEXT REFERENCES institution_rule_revisions(id),
  effective_from TEXT NOT NULL,
  effective_timezone TEXT NOT NULL DEFAULT 'Asia/Shanghai',
  supersedes_event_id TEXT REFERENCES institution_rule_effective_events(id),
  reason TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL,
  CHECK((kind = 'apply') = (revision_id IS NOT NULL))
);
CREATE INDEX IF NOT EXISTS idx_institution_rule_events_lookup ON institution_rule_effective_events(institution_id, stage, effective_from);
CREATE UNIQUE INDEX IF NOT EXISTS idx_institution_rule_events_supersedes ON institution_rule_effective_events(supersedes_event_id) WHERE supersedes_event_id IS NOT NULL;

CREATE TABLE IF NOT EXISTS salary_group_rule_revisions (
  id TEXT PRIMARY KEY,
  group_id TEXT NOT NULL REFERENCES salary_calculation_groups(id),
  package_id TEXT NOT NULL,
  version TEXT NOT NULL,
  package_source TEXT NOT NULL CHECK(package_source IN ('official', 'user')),
  content_hash TEXT NOT NULL,
  params_snapshot TEXT NOT NULL DEFAULT '{}',
  reason TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_group_rule_revisions_group ON salary_group_rule_revisions(group_id, created_at);

CREATE TABLE IF NOT EXISTS salary_group_rule_effective_events (
  id TEXT PRIMARY KEY,
  group_id TEXT NOT NULL REFERENCES salary_calculation_groups(id),
  stage TEXT NOT NULL CHECK(stage IN ('session', 'obligation', 'period')),
  kind TEXT NOT NULL DEFAULT 'apply' CHECK(kind IN ('apply', 'stop')),
  revision_id TEXT REFERENCES salary_group_rule_revisions(id),
  effective_from TEXT NOT NULL,
  effective_timezone TEXT NOT NULL DEFAULT 'Asia/Shanghai',
  supersedes_event_id TEXT REFERENCES salary_group_rule_effective_events(id),
  reason TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL,
  CHECK((kind = 'apply') = (revision_id IS NOT NULL))
);
CREATE INDEX IF NOT EXISTS idx_group_rule_events_lookup ON salary_group_rule_effective_events(group_id, stage, effective_from);
CREATE UNIQUE INDEX IF NOT EXISTS idx_group_rule_events_supersedes ON salary_group_rule_effective_events(supersedes_event_id) WHERE supersedes_event_id IS NOT NULL;

CREATE TABLE IF NOT EXISTS salary_group_membership_events (
  id TEXT PRIMARY KEY,
  group_id TEXT NOT NULL REFERENCES salary_calculation_groups(id),
  institution_id TEXT NOT NULL,
  action TEXT NOT NULL CHECK(action IN ('join', 'leave')),
  effective_from TEXT NOT NULL,
  effective_timezone TEXT NOT NULL DEFAULT 'Asia/Shanghai',
  supersedes_event_id TEXT REFERENCES salary_group_membership_events(id),
  reason TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_group_membership_institution ON salary_group_membership_events(institution_id, effective_from);
CREATE INDEX IF NOT EXISTS idx_group_membership_group ON salary_group_membership_events(group_id, effective_from);
CREATE UNIQUE INDEX IF NOT EXISTS idx_group_membership_supersedes ON salary_group_membership_events(supersedes_event_id) WHERE supersedes_event_id IS NOT NULL;

-- 延迟权益：pricing_context 是创建时冻结的学生、年级与机构计价资料（D42），origin 计价只读它。
CREATE TABLE IF NOT EXISTS salary_obligations (
  id TEXT PRIMARY KEY,
  template_id TEXT NOT NULL,
  source_event_id TEXT NOT NULL,
  student_id TEXT NOT NULL,
  institution_id TEXT NOT NULL,
  revision_id TEXT NOT NULL,
  pricing_version TEXT NOT NULL CHECK(pricing_version IN ('origin', 'current')),
  pricing_context TEXT NOT NULL,
  unit TEXT NOT NULL CHECK(unit IN ('hours', 'money')),
  total_value TEXT NOT NULL,
  remaining TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'active' CHECK(status IN ('active', 'fulfilled', 'cancelled', 'expired')),
  expires_at TEXT,
  snapshot TEXT NOT NULL,
  created_order_key TEXT NOT NULL,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  UNIQUE(template_id, source_event_id)
);
CREATE INDEX IF NOT EXISTS idx_salary_obligations_student ON salary_obligations(student_id, status);
CREATE INDEX IF NOT EXISTS idx_salary_obligations_institution ON salary_obligations(institution_id, status);

CREATE TABLE IF NOT EXISTS salary_obligation_events (
  id TEXT PRIMARY KEY,
  obligation_id TEXT NOT NULL REFERENCES salary_obligations(id),
  event_type TEXT NOT NULL CHECK(event_type IN ('created', 'redeemed', 'cancelled', 'expired', 'retained', 'reversed', 'revoked')),
  trigger_event_id TEXT,
  session_id TEXT,
  installment INTEGER,
  units TEXT,
  pricing_revision_id TEXT,
  pricing_context TEXT,
  order_key TEXT NOT NULL,
  reason TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_salary_obligation_events_obligation ON salary_obligation_events(obligation_id, order_key);

-- 薪资账本：服务器确认后写入。已确认记录只能从 confirmed 改为 settled，纠错只能追加冲销或调整。
CREATE TABLE IF NOT EXISTS salary_ledger_entries (
  id TEXT PRIMARY KEY,
  source_type TEXT NOT NULL CHECK(source_type IN ('session', 'obligation', 'period', 'adjustment', 'migration')),
  source_id TEXT NOT NULL,
  calculation_scope TEXT NOT NULL DEFAULT 'institution' CHECK(calculation_scope IN ('institution', 'group')),
  scope_id TEXT NOT NULL,
  period_key TEXT,
  line_id TEXT NOT NULL,
  entry_kind TEXT NOT NULL DEFAULT 'normal' CHECK(entry_kind IN ('normal', 'deduction', 'reversal', 'adjustment')),
  amount_fen INTEGER NOT NULL,
  revision_id TEXT,
  status TEXT NOT NULL DEFAULT 'confirmed' CHECK(status IN ('confirmed', 'settled')),
  reverses_entry_id TEXT REFERENCES salary_ledger_entries(id),
  reason TEXT NOT NULL DEFAULT '',
  calculation_hash TEXT NOT NULL DEFAULT '',
  output_hash TEXT NOT NULL DEFAULT '',
  server_revision INTEGER,
  confirmed_at TEXT NOT NULL,
  settled_at TEXT,
  created_at TEXT NOT NULL,
  CHECK((status = 'settled') = (settled_at IS NOT NULL)),
  CHECK(entry_kind <> 'reversal' OR reverses_entry_id IS NOT NULL),
  CHECK(amount_fen >= 0 OR entry_kind <> 'normal'),
  CHECK(entry_kind = 'normal' OR length(trim(reason)) > 0)
);
CREATE INDEX IF NOT EXISTS idx_salary_ledger_source ON salary_ledger_entries(source_type, source_id);
CREATE INDEX IF NOT EXISTS idx_salary_ledger_scope ON salary_ledger_entries(calculation_scope, scope_id, period_key);
CREATE UNIQUE INDEX IF NOT EXISTS idx_salary_ledger_reverses ON salary_ledger_entries(reverses_entry_id) WHERE reverses_entry_id IS NOT NULL;

-- 期间结算记录以 line_id 关联，显示名称只用于展示。每个作用域、期间与 line_id 只能有一条已锁定或已结算记录。
CREATE TABLE IF NOT EXISTS salary_period_records (
  id TEXT PRIMARY KEY,
  calculation_scope TEXT NOT NULL CHECK(calculation_scope IN ('institution', 'group')),
  scope_id TEXT NOT NULL,
  period_type TEXT NOT NULL CHECK(period_type IN ('calendar_week', 'calendar_month', 'calendar_quarter', 'fixed_cycle', 'rolling_days')),
  period_key TEXT NOT NULL,
  period_start TEXT NOT NULL,
  period_end TEXT NOT NULL,
  period_timezone TEXT NOT NULL,
  line_id TEXT NOT NULL,
  line_label TEXT NOT NULL DEFAULT '',
  settlement TEXT NOT NULL CHECK(settlement IN ('realtime', 'lock_on_settle', 'lock_on_period_end')),
  amount_fen INTEGER NOT NULL,
  revision_id TEXT,
  status TEXT NOT NULL CHECK(status IN ('preview', 'void', 'locked', 'settled')),
  snapshot TEXT NOT NULL DEFAULT '{}',
  calculation_hash TEXT NOT NULL DEFAULT '',
  locked_at TEXT,
  settled_at TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  CHECK((status = 'settled') = (settled_at IS NOT NULL)),
  CHECK(status NOT IN ('locked', 'settled') OR locked_at IS NOT NULL)
);
CREATE UNIQUE INDEX IF NOT EXISTS idx_salary_period_records_line ON salary_period_records(calculation_scope, scope_id, period_key, line_id) WHERE status IN ('locked', 'settled');

-- 自定义字段 ID 固定为「规则包ID:字段key:schemaVersion」（D34），不同命名空间的同名字段互不复用。
CREATE TABLE IF NOT EXISTS custom_field_definitions (
  id TEXT PRIMARY KEY,
  package_id TEXT NOT NULL,
  field_key TEXT NOT NULL,
  schema_version INTEGER NOT NULL CHECK(schema_version >= 1),
  owner_type TEXT NOT NULL CHECK(owner_type IN ('student', 'lesson', 'institution', 'period')),
  value_type TEXT NOT NULL,
  label TEXT NOT NULL DEFAULT '',
  declaration TEXT NOT NULL DEFAULT '{}',
  status TEXT NOT NULL DEFAULT 'active' CHECK(status IN ('active', 'retired')),
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  UNIQUE(package_id, field_key, schema_version),
  CHECK(id = package_id || ':' || field_key || ':' || schema_version)
);

CREATE TABLE IF NOT EXISTS custom_field_values (
  definition_id TEXT NOT NULL REFERENCES custom_field_definitions(id),
  owner_type TEXT NOT NULL CHECK(owner_type IN ('student', 'lesson', 'institution', 'period')),
  owner_id TEXT NOT NULL,
  value TEXT,
  updated_at TEXT NOT NULL,
  PRIMARY KEY(definition_id, owner_type, owner_id)
);
CREATE INDEX IF NOT EXISTS idx_custom_field_values_owner ON custom_field_values(owner_type, owner_id);

-- 迁移状态：scope_type=account 的一行记录账号级操作，其余行记录各机构或计薪组的状态与 D26 生效路径。
CREATE TABLE IF NOT EXISTS rule_migration_state (
  id TEXT PRIMARY KEY,
  scope_type TEXT NOT NULL CHECK(scope_type IN ('account', 'institution', 'group')),
  scope_id TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'not_migrated' CHECK(status IN ('not_migrated', 'in_progress', 'legacy_retained', 'active', 'rolled_back', 'partial_rollback')),
  effective_path TEXT CHECK(effective_path IN ('initial', 'deferred_binding', 'forced')),
  effective_from TEXT,
  migration_operation_id TEXT,
  operation_kind TEXT CHECK(operation_kind IN ('switch', 'rollback', 'rebind', 'forced_switch')),
  server_revision INTEGER,
  details TEXT NOT NULL DEFAULT '{}',
  updated_at TEXT NOT NULL,
  UNIQUE(scope_type, scope_id),
  CHECK((scope_type = 'account') = (scope_id = ''))
);

CREATE TABLE IF NOT EXISTS rule_migration_backup (
  id TEXT PRIMARY KEY,
  migration_operation_id TEXT NOT NULL,
  entity_type TEXT NOT NULL CHECK(entity_type IN ('salary_record', 'session', 'institution', 'grade_rate', 'obligation', 'period', 'ledger_entry')),
  entity_id TEXT NOT NULL,
  institution_id TEXT,
  payload TEXT NOT NULL,
  created_at TEXT NOT NULL,
  UNIQUE(migration_operation_id, entity_type, entity_id)
);

CREATE TRIGGER IF NOT EXISTS guard_user_rule_packages_update
BEFORE UPDATE ON user_rule_packages
WHEN COALESCE((SELECT maintenance FROM salary_write_guard WHERE id = 1), 0) = 0
  AND json_array(OLD.package_id, OLD.version, OLD.content_hash, OLD.source, OLD.share_code, OLD.content, OLD.created_at)
   IS NOT json_array(NEW.package_id, NEW.version, NEW.content_hash, NEW.source, NEW.share_code, NEW.content, NEW.created_at)
BEGIN
  SELECT RAISE(ABORT, '规则包版本内容不可修改，请发布新版本');
END;
CREATE TRIGGER IF NOT EXISTS guard_user_rule_packages_delete
BEFORE DELETE ON user_rule_packages
WHEN COALESCE((SELECT maintenance FROM salary_write_guard WHERE id = 1), 0) = 0
BEGIN
  SELECT RAISE(ABORT, '规则包版本不可删除，只能隐藏');
END;

CREATE TRIGGER IF NOT EXISTS guard_salary_calculation_groups_delete
BEFORE DELETE ON salary_calculation_groups
WHEN COALESCE((SELECT maintenance FROM salary_write_guard WHERE id = 1), 0) = 0
BEGIN
  SELECT RAISE(ABORT, '计薪组保留历史，不能删除，只能停用');
END;

CREATE TRIGGER IF NOT EXISTS guard_institution_rule_revisions_update
BEFORE UPDATE ON institution_rule_revisions
WHEN COALESCE((SELECT maintenance FROM salary_write_guard WHERE id = 1), 0) = 0
  AND json_array(OLD.id, OLD.institution_id, OLD.package_id, OLD.version, OLD.package_source, OLD.content_hash, OLD.params_snapshot, OLD.reason, OLD.created_at)
   IS NOT json_array(NEW.id, NEW.institution_id, NEW.package_id, NEW.version, NEW.package_source, NEW.content_hash, NEW.params_snapshot, NEW.reason, NEW.created_at)
BEGIN
  SELECT RAISE(ABORT, '规则修订不可修改，请新增修订');
END;
CREATE TRIGGER IF NOT EXISTS guard_institution_rule_revisions_delete
BEFORE DELETE ON institution_rule_revisions
WHEN COALESCE((SELECT maintenance FROM salary_write_guard WHERE id = 1), 0) = 0
BEGIN
  SELECT RAISE(ABORT, '规则修订不可删除');
END;

CREATE TRIGGER IF NOT EXISTS guard_institution_rule_events_update
BEFORE UPDATE ON institution_rule_effective_events
WHEN COALESCE((SELECT maintenance FROM salary_write_guard WHERE id = 1), 0) = 0
  AND json_array(OLD.id, OLD.institution_id, OLD.stage, OLD.kind, OLD.revision_id, OLD.effective_from, OLD.effective_timezone, OLD.supersedes_event_id, OLD.reason, OLD.created_at)
   IS NOT json_array(NEW.id, NEW.institution_id, NEW.stage, NEW.kind, NEW.revision_id, NEW.effective_from, NEW.effective_timezone, NEW.supersedes_event_id, NEW.reason, NEW.created_at)
BEGIN
  SELECT RAISE(ABORT, '生效事件只能追加，不能修改');
END;
CREATE TRIGGER IF NOT EXISTS guard_institution_rule_events_delete
BEFORE DELETE ON institution_rule_effective_events
WHEN COALESCE((SELECT maintenance FROM salary_write_guard WHERE id = 1), 0) = 0
BEGIN
  SELECT RAISE(ABORT, '生效事件只能追加，不能删除');
END;

CREATE TRIGGER IF NOT EXISTS guard_group_rule_revisions_update
BEFORE UPDATE ON salary_group_rule_revisions
WHEN COALESCE((SELECT maintenance FROM salary_write_guard WHERE id = 1), 0) = 0
  AND json_array(OLD.id, OLD.group_id, OLD.package_id, OLD.version, OLD.package_source, OLD.content_hash, OLD.params_snapshot, OLD.reason, OLD.created_at)
   IS NOT json_array(NEW.id, NEW.group_id, NEW.package_id, NEW.version, NEW.package_source, NEW.content_hash, NEW.params_snapshot, NEW.reason, NEW.created_at)
BEGIN
  SELECT RAISE(ABORT, '规则修订不可修改，请新增修订');
END;
CREATE TRIGGER IF NOT EXISTS guard_group_rule_revisions_delete
BEFORE DELETE ON salary_group_rule_revisions
WHEN COALESCE((SELECT maintenance FROM salary_write_guard WHERE id = 1), 0) = 0
BEGIN
  SELECT RAISE(ABORT, '规则修订不可删除');
END;

CREATE TRIGGER IF NOT EXISTS guard_group_rule_events_update
BEFORE UPDATE ON salary_group_rule_effective_events
WHEN COALESCE((SELECT maintenance FROM salary_write_guard WHERE id = 1), 0) = 0
  AND json_array(OLD.id, OLD.group_id, OLD.stage, OLD.kind, OLD.revision_id, OLD.effective_from, OLD.effective_timezone, OLD.supersedes_event_id, OLD.reason, OLD.created_at)
   IS NOT json_array(NEW.id, NEW.group_id, NEW.stage, NEW.kind, NEW.revision_id, NEW.effective_from, NEW.effective_timezone, NEW.supersedes_event_id, NEW.reason, NEW.created_at)
BEGIN
  SELECT RAISE(ABORT, '生效事件只能追加，不能修改');
END;
CREATE TRIGGER IF NOT EXISTS guard_group_rule_events_delete
BEFORE DELETE ON salary_group_rule_effective_events
WHEN COALESCE((SELECT maintenance FROM salary_write_guard WHERE id = 1), 0) = 0
BEGIN
  SELECT RAISE(ABORT, '生效事件只能追加，不能删除');
END;

CREATE TRIGGER IF NOT EXISTS guard_group_membership_events_update
BEFORE UPDATE ON salary_group_membership_events
WHEN COALESCE((SELECT maintenance FROM salary_write_guard WHERE id = 1), 0) = 0
  AND json_array(OLD.id, OLD.group_id, OLD.institution_id, OLD.action, OLD.effective_from, OLD.effective_timezone, OLD.supersedes_event_id, OLD.reason, OLD.created_at)
   IS NOT json_array(NEW.id, NEW.group_id, NEW.institution_id, NEW.action, NEW.effective_from, NEW.effective_timezone, NEW.supersedes_event_id, NEW.reason, NEW.created_at)
BEGIN
  SELECT RAISE(ABORT, '计薪组成员历史只能追加，不能修改');
END;
CREATE TRIGGER IF NOT EXISTS guard_group_membership_events_delete
BEFORE DELETE ON salary_group_membership_events
WHEN COALESCE((SELECT maintenance FROM salary_write_guard WHERE id = 1), 0) = 0
BEGIN
  SELECT RAISE(ABORT, '计薪组成员历史只能追加，不能删除');
END;

CREATE TRIGGER IF NOT EXISTS guard_salary_obligations_update
BEFORE UPDATE ON salary_obligations
WHEN COALESCE((SELECT maintenance FROM salary_write_guard WHERE id = 1), 0) = 0
  AND json_array(OLD.id, OLD.template_id, OLD.source_event_id, OLD.student_id, OLD.institution_id, OLD.revision_id, OLD.pricing_version, OLD.pricing_context, OLD.unit, OLD.total_value, OLD.expires_at, OLD.created_order_key, OLD.created_at)
   IS NOT json_array(NEW.id, NEW.template_id, NEW.source_event_id, NEW.student_id, NEW.institution_id, NEW.revision_id, NEW.pricing_version, NEW.pricing_context, NEW.unit, NEW.total_value, NEW.expires_at, NEW.created_order_key, NEW.created_at)
BEGIN
  SELECT RAISE(ABORT, '延迟权益的来源与计价快照不可修改，请追加状态事件');
END;
CREATE TRIGGER IF NOT EXISTS guard_salary_obligations_delete
BEFORE DELETE ON salary_obligations
WHEN COALESCE((SELECT maintenance FROM salary_write_guard WHERE id = 1), 0) = 0
BEGIN
  SELECT RAISE(ABORT, '延迟权益不可删除，请追加取消事件');
END;

CREATE TRIGGER IF NOT EXISTS guard_salary_obligation_events_update
BEFORE UPDATE ON salary_obligation_events
WHEN COALESCE((SELECT maintenance FROM salary_write_guard WHERE id = 1), 0) = 0
  AND json_array(OLD.id, OLD.obligation_id, OLD.event_type, OLD.trigger_event_id, OLD.session_id, OLD.installment, OLD.units, OLD.pricing_revision_id, OLD.pricing_context, OLD.order_key, OLD.reason, OLD.created_at)
   IS NOT json_array(NEW.id, NEW.obligation_id, NEW.event_type, NEW.trigger_event_id, NEW.session_id, NEW.installment, NEW.units, NEW.pricing_revision_id, NEW.pricing_context, NEW.order_key, NEW.reason, NEW.created_at)
BEGIN
  SELECT RAISE(ABORT, '权益事件只能追加，不能修改');
END;
CREATE TRIGGER IF NOT EXISTS guard_salary_obligation_events_delete
BEFORE DELETE ON salary_obligation_events
WHEN COALESCE((SELECT maintenance FROM salary_write_guard WHERE id = 1), 0) = 0
BEGIN
  SELECT RAISE(ABORT, '权益事件只能追加，不能删除');
END;

CREATE TRIGGER IF NOT EXISTS guard_salary_ledger_entries_update
BEFORE UPDATE ON salary_ledger_entries
WHEN COALESCE((SELECT maintenance FROM salary_write_guard WHERE id = 1), 0) = 0
  AND (json_array(OLD.id, OLD.source_type, OLD.source_id, OLD.calculation_scope, OLD.scope_id, OLD.period_key, OLD.line_id, OLD.entry_kind, OLD.amount_fen, OLD.revision_id, OLD.reverses_entry_id, OLD.reason, OLD.calculation_hash, OLD.output_hash, OLD.server_revision, OLD.confirmed_at, OLD.created_at)
        IS NOT json_array(NEW.id, NEW.source_type, NEW.source_id, NEW.calculation_scope, NEW.scope_id, NEW.period_key, NEW.line_id, NEW.entry_kind, NEW.amount_fen, NEW.revision_id, NEW.reverses_entry_id, NEW.reason, NEW.calculation_hash, NEW.output_hash, NEW.server_revision, NEW.confirmed_at, NEW.created_at)
    OR (OLD.status = 'settled' AND json_array(NEW.status, NEW.settled_at) IS NOT json_array(OLD.status, OLD.settled_at)))
BEGIN
  SELECT RAISE(ABORT, '已确认的薪资账本不可修改，请追加冲销或调整记录');
END;
CREATE TRIGGER IF NOT EXISTS guard_salary_ledger_entries_delete
BEFORE DELETE ON salary_ledger_entries
WHEN COALESCE((SELECT maintenance FROM salary_write_guard WHERE id = 1), 0) = 0
BEGIN
  SELECT RAISE(ABORT, '已确认的薪资账本不可删除，请追加冲销记录');
END;

CREATE TRIGGER IF NOT EXISTS guard_salary_period_records_update
BEFORE UPDATE ON salary_period_records
WHEN COALESCE((SELECT maintenance FROM salary_write_guard WHERE id = 1), 0) = 0
  AND OLD.status IN ('locked', 'settled')
  AND (json_array(OLD.id, OLD.calculation_scope, OLD.scope_id, OLD.period_type, OLD.period_key, OLD.period_start, OLD.period_end, OLD.period_timezone, OLD.line_id, OLD.line_label, OLD.settlement, OLD.amount_fen, OLD.revision_id, OLD.snapshot, OLD.calculation_hash, OLD.locked_at, OLD.created_at)
        IS NOT json_array(NEW.id, NEW.calculation_scope, NEW.scope_id, NEW.period_type, NEW.period_key, NEW.period_start, NEW.period_end, NEW.period_timezone, NEW.line_id, NEW.line_label, NEW.settlement, NEW.amount_fen, NEW.revision_id, NEW.snapshot, NEW.calculation_hash, NEW.locked_at, NEW.created_at)
    OR NEW.status NOT IN ('locked', 'settled')
    OR (OLD.status = 'settled' AND json_array(NEW.status, NEW.settled_at) IS NOT json_array(OLD.status, OLD.settled_at)))
BEGIN
  SELECT RAISE(ABORT, '已锁定的期间金额不可修改，请追加调整记录');
END;
CREATE TRIGGER IF NOT EXISTS guard_salary_period_records_delete
BEFORE DELETE ON salary_period_records
WHEN COALESCE((SELECT maintenance FROM salary_write_guard WHERE id = 1), 0) = 0
  AND OLD.status IN ('locked', 'settled')
BEGIN
  SELECT RAISE(ABORT, '已锁定的期间金额不可删除，请追加调整记录');
END;

CREATE TRIGGER IF NOT EXISTS guard_custom_field_definitions_update
BEFORE UPDATE ON custom_field_definitions
WHEN COALESCE((SELECT maintenance FROM salary_write_guard WHERE id = 1), 0) = 0
  AND json_array(OLD.id, OLD.package_id, OLD.field_key, OLD.schema_version, OLD.owner_type, OLD.value_type, OLD.created_at)
   IS NOT json_array(NEW.id, NEW.package_id, NEW.field_key, NEW.schema_version, NEW.owner_type, NEW.value_type, NEW.created_at)
BEGIN
  SELECT RAISE(ABORT, '自定义字段的身份与类型不可修改，请声明新的 schemaVersion 并显式迁移');
END;
CREATE TRIGGER IF NOT EXISTS guard_custom_field_definitions_delete
BEFORE DELETE ON custom_field_definitions
WHEN COALESCE((SELECT maintenance FROM salary_write_guard WHERE id = 1), 0) = 0
BEGIN
  SELECT RAISE(ABORT, '自定义字段定义不可删除，只能停用');
END;
CREATE TRIGGER IF NOT EXISTS guard_custom_field_values_owner_insert
BEFORE INSERT ON custom_field_values
WHEN EXISTS (SELECT 1 FROM custom_field_definitions d WHERE d.id = NEW.definition_id AND d.owner_type <> NEW.owner_type)
BEGIN
  SELECT RAISE(ABORT, '自定义字段值的归属与字段定义不一致');
END;
CREATE TRIGGER IF NOT EXISTS guard_custom_field_values_owner_update
BEFORE UPDATE ON custom_field_values
WHEN EXISTS (SELECT 1 FROM custom_field_definitions d WHERE d.id = NEW.definition_id AND d.owner_type <> NEW.owner_type)
BEGIN
  SELECT RAISE(ABORT, '自定义字段值的归属与字段定义不一致');
END;

CREATE TRIGGER IF NOT EXISTS guard_rule_migration_backup_update
BEFORE UPDATE ON rule_migration_backup
WHEN COALESCE((SELECT maintenance FROM salary_write_guard WHERE id = 1), 0) = 0
  AND json_array(OLD.id, OLD.migration_operation_id, OLD.entity_type, OLD.entity_id, OLD.institution_id, OLD.payload, OLD.created_at)
   IS NOT json_array(NEW.id, NEW.migration_operation_id, NEW.entity_type, NEW.entity_id, NEW.institution_id, NEW.payload, NEW.created_at)
BEGIN
  SELECT RAISE(ABORT, '迁移备份不可修改');
END;
CREATE TRIGGER IF NOT EXISTS guard_rule_migration_backup_delete
BEFORE DELETE ON rule_migration_backup
WHEN COALESCE((SELECT maintenance FROM salary_write_guard WHERE id = 1), 0) = 0
BEGIN
  SELECT RAISE(ABORT, '迁移备份不可删除');
END;

-- D25：没有学生、课次、薪资或评价引用的内置种子机构默认隐藏。种子行仍保留，旧外键与旧数据包不受影响。
UPDATE salary_institutions SET user_visible = 0
WHERE id IN ('inst-default', 'inst-ruixue')
  AND NOT EXISTS (SELECT 1 FROM tutoring_classes c WHERE c.institution_id = salary_institutions.id)
  AND NOT EXISTS (SELECT 1 FROM tutoring_sessions s WHERE s.institution_id = salary_institutions.id)
  AND NOT EXISTS (SELECT 1 FROM institution_staff_reviews r WHERE r.institution_id = salary_institutions.id);

-- 被引用的机构一律可见：同步、导入或记课写入引用时自动取消隐藏。
CREATE TRIGGER IF NOT EXISTS visible_institution_class_insert
AFTER INSERT ON tutoring_classes
WHEN NEW.institution_id IS NOT NULL
BEGIN
  UPDATE salary_institutions SET user_visible = 1 WHERE id = NEW.institution_id AND user_visible = 0;
END;
CREATE TRIGGER IF NOT EXISTS visible_institution_class_update
AFTER UPDATE OF institution_id ON tutoring_classes
WHEN NEW.institution_id IS NOT NULL
BEGIN
  UPDATE salary_institutions SET user_visible = 1 WHERE id = NEW.institution_id AND user_visible = 0;
END;
CREATE TRIGGER IF NOT EXISTS visible_institution_session_insert
AFTER INSERT ON tutoring_sessions
WHEN NEW.institution_id IS NOT NULL
BEGIN
  UPDATE salary_institutions SET user_visible = 1 WHERE id = NEW.institution_id AND user_visible = 0;
END;
CREATE TRIGGER IF NOT EXISTS visible_institution_session_update
AFTER UPDATE OF institution_id ON tutoring_sessions
WHEN NEW.institution_id IS NOT NULL
BEGIN
  UPDATE salary_institutions SET user_visible = 1 WHERE id = NEW.institution_id AND user_visible = 0;
END;
CREATE TRIGGER IF NOT EXISTS visible_institution_review_insert
AFTER INSERT ON institution_staff_reviews
BEGIN
  UPDATE salary_institutions SET user_visible = 1 WHERE id = NEW.institution_id AND user_visible = 0;
END;
CREATE TRIGGER IF NOT EXISTS visible_institution_review_update
AFTER UPDATE OF institution_id ON institution_staff_reviews
BEGIN
  UPDATE salary_institutions SET user_visible = 1 WHERE id = NEW.institution_id AND user_visible = 0;
END;
CREATE TRIGGER IF NOT EXISTS visible_institution_insert
AFTER INSERT ON salary_institutions
WHEN NEW.user_visible = 0 AND (
  EXISTS (SELECT 1 FROM tutoring_classes c WHERE c.institution_id = NEW.id)
  OR EXISTS (SELECT 1 FROM tutoring_sessions s WHERE s.institution_id = NEW.id)
  OR EXISTS (SELECT 1 FROM institution_staff_reviews r WHERE r.institution_id = NEW.id))
BEGIN
  UPDATE salary_institutions SET user_visible = 1 WHERE id = NEW.id;
END;
CREATE TRIGGER IF NOT EXISTS visible_institution_update
AFTER UPDATE OF user_visible ON salary_institutions
WHEN NEW.user_visible = 0 AND (
  EXISTS (SELECT 1 FROM tutoring_classes c WHERE c.institution_id = NEW.id)
  OR EXISTS (SELECT 1 FROM tutoring_sessions s WHERE s.institution_id = NEW.id)
  OR EXISTS (SELECT 1 FROM institution_staff_reviews r WHERE r.institution_id = NEW.id))
BEGIN
  UPDATE salary_institutions SET user_visible = 1 WHERE id = NEW.id;
END;
