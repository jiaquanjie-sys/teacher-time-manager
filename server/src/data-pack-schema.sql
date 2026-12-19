CREATE TABLE IF NOT EXISTS schema_version (
  version INTEGER PRIMARY KEY
);

CREATE TABLE IF NOT EXISTS semesters (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  start_date TEXT NOT NULL,
  end_date TEXT NOT NULL,
  total_teaching_weeks INTEGER NOT NULL,
  week1_start_date TEXT NOT NULL,
  is_active INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS user_preferences (
  id TEXT PRIMARY KEY,
  wake_time TEXT DEFAULT '06:30',
  sleep_time TEXT DEFAULT '23:00',
  lunch_start TEXT DEFAULT '12:00',
  lunch_end TEXT DEFAULT '13:00',
  work_days TEXT DEFAULT '1,2,3,4,5',
  default_reminder_minutes INTEGER DEFAULT 30,
  enable_notifications INTEGER DEFAULT 1,
  enable_auto_scheduling INTEGER DEFAULT 0,
  timezone TEXT DEFAULT 'Asia/Shanghai'
);

CREATE TABLE IF NOT EXISTS courses (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  class_name TEXT NOT NULL DEFAULT '',
  location TEXT NOT NULL DEFAULT '',
  duration_minutes INTEGER NOT NULL DEFAULT 45,
  color TEXT DEFAULT '#3b82f6',
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS schedule_entries (
  id TEXT PRIMARY KEY,
  teaching_week INTEGER NOT NULL,
  course_id TEXT NOT NULL REFERENCES courses(id),
  day_of_week INTEGER NOT NULL,
  start_time TEXT NOT NULL,
  end_time TEXT NOT NULL,
  is_cancelled INTEGER NOT NULL DEFAULT 0,
  notes TEXT DEFAULT '',
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_schedule_entries_week_day
  ON schedule_entries (teaching_week, day_of_week);

CREATE TABLE IF NOT EXISTS tutoring_classes (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  subject TEXT NOT NULL DEFAULT '',
  student_count INTEGER NOT NULL DEFAULT 0,
  default_duration_minutes INTEGER NOT NULL DEFAULT 60,
  default_location TEXT NOT NULL DEFAULT '',
  is_active INTEGER NOT NULL DEFAULT 1,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS tutoring_schedules (
  id TEXT PRIMARY KEY,
  class_id TEXT NOT NULL REFERENCES tutoring_classes(id),
  day_of_week INTEGER NOT NULL,
  start_time TEXT NOT NULL,
  end_time TEXT NOT NULL,
  effective_from TEXT NOT NULL,
  effective_to TEXT,
  recurrence TEXT NOT NULL DEFAULT 'weekly',
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_tutoring_schedules_class_id
  ON tutoring_schedules (class_id);

CREATE INDEX IF NOT EXISTS idx_tutoring_schedules_class_day
  ON tutoring_schedules (class_id, day_of_week);

CREATE TABLE IF NOT EXISTS tutoring_sessions (
  id TEXT PRIMARY KEY,
  class_id TEXT REFERENCES tutoring_classes(id),
  scheduled_at TEXT NOT NULL,
  actual_start TEXT,
  actual_end TEXT,
  status TEXT NOT NULL DEFAULT 'scheduled',
  duration_minutes INTEGER,
  notes TEXT NOT NULL DEFAULT '',
  linked_schedule_id TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS salary_rules (
  id TEXT PRIMARY KEY,
  class_id TEXT NOT NULL DEFAULT '',
  type TEXT NOT NULL,
  unit_price REAL NOT NULL DEFAULT 0,
  tiers_json TEXT NOT NULL DEFAULT '[]',
  monthly_fixed REAL NOT NULL DEFAULT 0,
  monthly_session_threshold INTEGER NOT NULL DEFAULT 0,
  currency TEXT NOT NULL DEFAULT 'CNY',
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS salary_records (
  id TEXT PRIMARY KEY,
  session_id TEXT NOT NULL UNIQUE REFERENCES tutoring_sessions(id),
  calculated_amount REAL NOT NULL,
  adjusted_amount REAL,
  adjustment_reason TEXT,
  is_settled INTEGER NOT NULL DEFAULT 0,
  settled_at TEXT,
  created_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_tutoring_sessions_class_id
  ON tutoring_sessions (class_id);

CREATE INDEX IF NOT EXISTS idx_tutoring_sessions_scheduled_at
  ON tutoring_sessions (scheduled_at);

CREATE INDEX IF NOT EXISTS idx_salary_rules_class_id
  ON salary_rules (class_id);

CREATE INDEX IF NOT EXISTS idx_salary_records_session_id
  ON salary_records (session_id);

CREATE TABLE IF NOT EXISTS study_projects (
  id TEXT PRIMARY KEY,
  title TEXT NOT NULL,
  category TEXT NOT NULL DEFAULT 'other',
  description TEXT NOT NULL DEFAULT '',
  deadline TEXT,
  estimated_total_minutes INTEGER NOT NULL,
  spent_minutes INTEGER NOT NULL DEFAULT 0,
  priority TEXT NOT NULL DEFAULT 'medium',
  status TEXT NOT NULL DEFAULT 'active',
  linked_course_id TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS study_tasks (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES study_projects(id),
  title TEXT NOT NULL,
  estimated_minutes INTEGER NOT NULL,
  spent_minutes INTEGER NOT NULL DEFAULT 0,
  is_done INTEGER NOT NULL DEFAULT 0,
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_study_tasks_project_id
  ON study_tasks (project_id);

CREATE TABLE IF NOT EXISTS study_sessions (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES study_projects(id),
  task_id TEXT,
  scheduled_start TEXT,
  scheduled_end TEXT,
  actual_start TEXT,
  actual_end TEXT,
  duration_minutes INTEGER,
  status TEXT NOT NULL DEFAULT 'planned',
  source TEXT NOT NULL DEFAULT 'manual',
  notes TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_study_sessions_project_id
  ON study_sessions (project_id);

CREATE INDEX IF NOT EXISTS idx_study_sessions_scheduled_start
  ON study_sessions (scheduled_start);

CREATE TABLE IF NOT EXISTS fitness_goals (
  id TEXT PRIMARY KEY,
  activity_type TEXT NOT NULL,
  target_sessions_per_week INTEGER NOT NULL DEFAULT 3,
  target_minutes_per_session INTEGER NOT NULL DEFAULT 45,
  preferred_days TEXT NOT NULL DEFAULT '1,2,3,4,5',
  preferred_time_start TEXT NOT NULL DEFAULT '06:30',
  preferred_time_end TEXT NOT NULL DEFAULT '08:00',
  scheduling_mode TEXT NOT NULL DEFAULT 'flexible',
  is_active INTEGER NOT NULL DEFAULT 1,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS fitness_plans (
  id TEXT PRIMARY KEY,
  goal_id TEXT NOT NULL REFERENCES fitness_goals(id),
  scheduled_at TEXT NOT NULL,
  duration_minutes INTEGER NOT NULL,
  source TEXT NOT NULL DEFAULT 'manual',
  is_locked INTEGER NOT NULL DEFAULT 0,
  status TEXT NOT NULL DEFAULT 'planned',
  notes TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_fitness_plans_goal_id
  ON fitness_plans (goal_id);

CREATE INDEX IF NOT EXISTS idx_fitness_plans_scheduled_at
  ON fitness_plans (scheduled_at);

CREATE TABLE IF NOT EXISTS fitness_logs (
  id TEXT PRIMARY KEY,
  plan_id TEXT,
  activity_type TEXT NOT NULL,
  started_at TEXT NOT NULL,
  ended_at TEXT NOT NULL,
  duration_minutes INTEGER NOT NULL,
  intensity TEXT NOT NULL DEFAULT 'medium',
  notes TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_fitness_logs_plan_id
  ON fitness_logs (plan_id);

CREATE TABLE IF NOT EXISTS import_batches (
  id TEXT PRIMARY KEY,
  source TEXT NOT NULL,
  raw_content TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'parsing',
  created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS import_items (
  id TEXT PRIMARY KEY,
  batch_id TEXT NOT NULL REFERENCES import_batches(id),
  raw_line TEXT NOT NULL,
  parsed_title TEXT NOT NULL DEFAULT '',
  parsed_deadline TEXT,
  parsed_duration_minutes INTEGER,
  parsed_type TEXT NOT NULL DEFAULT 'unknown',
  parsed_priority TEXT NOT NULL DEFAULT 'medium',
  parsed_category TEXT NOT NULL DEFAULT 'other',
  confidence REAL NOT NULL DEFAULT 0,
  user_confirmed INTEGER NOT NULL DEFAULT 0,
  target_module TEXT,
  target_entity_id TEXT,
  created_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_import_items_batch_id
  ON import_items (batch_id);

CREATE TABLE IF NOT EXISTS notification_rules (
  id TEXT PRIMARY KEY,
  event_type TEXT NOT NULL,
  lead_minutes INTEGER NOT NULL DEFAULT 30,
  enabled INTEGER NOT NULL DEFAULT 1,
  channel TEXT NOT NULL DEFAULT 'system',
  scope_filter TEXT NOT NULL DEFAULT '{}'
);

CREATE TABLE IF NOT EXISTS notification_jobs (
  id TEXT PRIMARY KEY,
  rule_id TEXT,
  event_type TEXT NOT NULL,
  fire_at TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'pending',
  payload TEXT NOT NULL,
  sent_at TEXT,
  created_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_notification_jobs_status_fire_at
  ON notification_jobs (status, fire_at);

-- N-012 / N-051 去重：同一 eventType + fireAt + sourceEntityId 仅一条
CREATE UNIQUE INDEX IF NOT EXISTS idx_notification_jobs_dedup
  ON notification_jobs (event_type, fire_at, json_extract(payload, '$.sourceEntityId'));

INSERT OR IGNORE INTO notification_rules
  (id, event_type, lead_minutes, enabled, channel, scope_filter)
VALUES
  ('rule-class-before', 'class_before', 30, 1, 'system', '{}');

CREATE TABLE IF NOT EXISTS schedule_plans (
  id TEXT PRIMARY KEY,
  scope TEXT NOT NULL,
  start_date TEXT NOT NULL,
  end_date TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'draft',
  blocks_json TEXT NOT NULL DEFAULT '[]',
  unscheduled_json TEXT NOT NULL DEFAULT '[]',
  options_json TEXT NOT NULL DEFAULT '{}',
  generated_at TEXT NOT NULL,
  applied_at TEXT,
  version INTEGER NOT NULL DEFAULT 1
);

CREATE INDEX IF NOT EXISTS idx_schedule_plans_status
  ON schedule_plans (status);

CREATE INDEX IF NOT EXISTS idx_schedule_plans_date_range
  ON schedule_plans (start_date, end_date);

-- M03: 年级档位课时费 + 课型（正式/试听）+ occurrence 匹配键

ALTER TABLE tutoring_classes ADD COLUMN grade_level TEXT NOT NULL DEFAULT 'senior_1';

ALTER TABLE tutoring_sessions ADD COLUMN lesson_type TEXT NOT NULL DEFAULT 'regular';
ALTER TABLE tutoring_sessions ADD COLUMN occurrence_key TEXT;

CREATE INDEX IF NOT EXISTS idx_tutoring_sessions_occurrence_key
  ON tutoring_sessions (occurrence_key);

CREATE UNIQUE INDEX IF NOT EXISTS idx_tutoring_sessions_occurrence_completed
  ON tutoring_sessions (occurrence_key)
  WHERE status = 'completed' AND occurrence_key IS NOT NULL AND occurrence_key != '';

-- T-056: 班级自定义单价（元/小时）；NULL 时使用 grade_level 预设
ALTER TABLE tutoring_classes ADD COLUMN custom_hourly_rate REAL;

-- M03：机构薪资体系（年级时薪、超课时奖励）

CREATE TABLE IF NOT EXISTS salary_institutions (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  teacher_name TEXT NOT NULL DEFAULT '',
  is_default INTEGER NOT NULL DEFAULT 0,
  overtime_bonus_enabled INTEGER NOT NULL DEFAULT 0,
  overtime_bonus_per_hour REAL NOT NULL DEFAULT 0,
  overtime_bonus_scope TEXT NOT NULL DEFAULT 'excess_only'
    CHECK (overtime_bonus_scope IN ('excess_only', 'all_hours')),
  monthly_hour_quota REAL,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS salary_institution_grade_rates (
  institution_id TEXT NOT NULL,
  grade_level TEXT NOT NULL,
  hourly_rate REAL NOT NULL,
  PRIMARY KEY (institution_id, grade_level),
  FOREIGN KEY (institution_id) REFERENCES salary_institutions(id) ON DELETE CASCADE
);

ALTER TABLE tutoring_classes ADD COLUMN institution_id TEXT
  REFERENCES salary_institutions(id);

-- 默认机构：承接原硬编码年级单价
INSERT OR IGNORE INTO salary_institutions (
  id, name, teacher_name, is_default,
  overtime_bonus_enabled, overtime_bonus_per_hour, overtime_bonus_scope,
  monthly_hour_quota, created_at, updated_at
) VALUES (
  'inst-default', '系统默认', '', 1,
  0, 0, 'excess_only',
  NULL, '0', '0'
);

INSERT OR IGNORE INTO salary_institution_grade_rates (institution_id, grade_level, hourly_rate) VALUES
  ('inst-default', 'junior_high', 80),
  ('inst-default', 'senior_1', 90),
  ('inst-default', 'senior_2', 95),
  ('inst-default', 'senior_3', 100);

UPDATE tutoring_classes
SET institution_id = 'inst-default'
WHERE institution_id IS NULL AND custom_hourly_rate IS NULL;

-- M03：机构薪资 — 各年级试听课单价（40 分钟整节）

ALTER TABLE salary_institution_grade_rates ADD COLUMN trial_rate REAL;

UPDATE salary_institution_grade_rates
SET trial_rate = ROUND(hourly_rate / 3.0, 2)
WHERE trial_rate IS NULL;

-- M03：机构年级档位支持自定义名称与排序

ALTER TABLE salary_institution_grade_rates ADD COLUMN grade_label TEXT;
ALTER TABLE salary_institution_grade_rates ADD COLUMN sort_order INTEGER NOT NULL DEFAULT 0;

UPDATE salary_institution_grade_rates
SET grade_label = CASE grade_level
  WHEN 'junior_high' THEN '初中'
  WHEN 'senior_1' THEN '高一'
  WHEN 'senior_2' THEN '高二'
  WHEN 'senior_3' THEN '高三'
  ELSE grade_level
END
WHERE grade_label IS NULL OR grade_label = '';

UPDATE salary_institution_grade_rates
SET sort_order = CASE grade_level
  WHEN 'junior_high' THEN 1
  WHEN 'senior_1' THEN 2
  WHEN 'senior_2' THEN 3
  WHEN 'senior_3' THEN 4
  ELSE sort_order
END
WHERE sort_order = 0;

ALTER TABLE tutoring_classes ADD COLUMN province TEXT NOT NULL DEFAULT '';
ALTER TABLE tutoring_classes ADD COLUMN city TEXT NOT NULL DEFAULT '';
ALTER TABLE tutoring_classes ADD COLUMN textbook_version_preset TEXT NOT NULL DEFAULT '';
ALTER TABLE tutoring_classes ADD COLUMN textbook_version_custom TEXT NOT NULL DEFAULT '';
ALTER TABLE tutoring_classes ADD COLUMN academic_performance TEXT NOT NULL DEFAULT '';
ALTER TABLE tutoring_classes ADD COLUMN school_progress TEXT NOT NULL DEFAULT '';

CREATE TABLE IF NOT EXISTS custom_tasks (
  id TEXT PRIMARY KEY,
  type_label TEXT NOT NULL DEFAULT '',
  title TEXT NOT NULL,
  color TEXT NOT NULL DEFAULT '#22c55e',
  scheduled_at TEXT NOT NULL,
  duration_minutes INTEGER NOT NULL DEFAULT 60,
  status TEXT NOT NULL DEFAULT 'planned',
  notes TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_custom_tasks_scheduled_at
  ON custom_tasks (scheduled_at);

-- 各年级试听转化奖励课时（按该年级正式课 hourly_rate 计薪）
ALTER TABLE salary_institution_grade_rates ADD COLUMN conversion_reward_hours REAL NOT NULL DEFAULT 0;

-- 机构升年级计划：每年一条，记录日期与是否执行
CREATE TABLE IF NOT EXISTS institution_grade_promotions (
  id TEXT PRIMARY KEY,
  institution_id TEXT NOT NULL REFERENCES salary_institutions(id) ON DELETE CASCADE,
  academic_year INTEGER NOT NULL,
  promotion_date TEXT NOT NULL,
  enabled INTEGER NOT NULL DEFAULT 1,
  applied_at TEXT,
  affected_class_count INTEGER NOT NULL DEFAULT 0,
  notes TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  UNIQUE (institution_id, academic_year)
);

-- 班级年级历史：升年级后用于按 session 日期回溯计价档位
CREATE TABLE IF NOT EXISTS tutoring_class_grade_history (
  id TEXT PRIMARY KEY,
  class_id TEXT NOT NULL REFERENCES tutoring_classes(id) ON DELETE CASCADE,
  grade_level TEXT NOT NULL,
  effective_from TEXT NOT NULL,
  effective_to TEXT,
  source TEXT NOT NULL DEFAULT 'manual',
  created_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_class_grade_history_class
  ON tutoring_class_grade_history (class_id, effective_from);

-- 升年级执行快照：撤销时原样恢复，不按档位逻辑推算
CREATE TABLE IF NOT EXISTS institution_grade_promotion_effects (
  id TEXT PRIMARY KEY,
  promotion_id TEXT NOT NULL,
  class_id TEXT NOT NULL,
  previous_grade_level TEXT NOT NULL,
  new_grade_level TEXT NOT NULL,
  previous_history_id TEXT,
  promotion_history_id TEXT NOT NULL,
  created_at TEXT NOT NULL,
  UNIQUE (promotion_id, class_id)
);

CREATE INDEX IF NOT EXISTS idx_promotion_effects_promotion
  ON institution_grade_promotion_effects (promotion_id);

-- 升年级：撤销标记、学生勾选范围
ALTER TABLE institution_grade_promotions ADD COLUMN revoked_at TEXT;

CREATE TABLE IF NOT EXISTS institution_grade_promotion_targets (
  promotion_id TEXT NOT NULL,
  class_id TEXT NOT NULL,
  PRIMARY KEY (promotion_id, class_id)
);

CREATE TABLE IF NOT EXISTS tutoring_schedule_dates (
  schedule_id TEXT NOT NULL,
  occurrence_date TEXT NOT NULL,
  PRIMARY KEY (schedule_id, occurrence_date)
);

CREATE INDEX IF NOT EXISTS idx_tutoring_schedule_dates_date
  ON tutoring_schedule_dates (occurrence_date);

ALTER TABLE user_preferences ADD COLUMN clock_source TEXT NOT NULL DEFAULT 'local';
ALTER TABLE user_preferences ADD COLUMN network_clock_offset_ms INTEGER NOT NULL DEFAULT 0;
ALTER TABLE user_preferences ADD COLUMN network_clock_synced_at TEXT;

CREATE TABLE IF NOT EXISTS public_calendar_holidays (
  date_key TEXT PRIMARY KEY,
  year INTEGER NOT NULL,
  name TEXT,
  kind TEXT NOT NULL CHECK (kind IN ('holiday', 'workday')),
  source TEXT NOT NULL DEFAULT 'timor.tech',
  fetched_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_public_calendar_holidays_year
  ON public_calendar_holidays (year);

-- 移除升年级相关表与年级历史表
DROP TABLE IF EXISTS institution_grade_promotion_targets;
DROP TABLE IF EXISTS institution_grade_promotion_effects;
DROP TABLE IF EXISTS institution_grade_promotions;
DROP TABLE IF EXISTS tutoring_class_grade_history;

-- 记课完成时冻结学生卡片展示信息（年级、省市、教材等），不随后续编辑班级而变。
ALTER TABLE tutoring_sessions ADD COLUMN completion_snapshot TEXT;

UPDATE tutoring_sessions
SET completion_snapshot = (
  SELECT json_object(
    'gradeLevel', c.grade_level,
    'className', c.name,
    'subject', c.subject,
    'province', c.province,
    'city', c.city,
    'textbookVersionPreset', c.textbook_version_preset,
    'textbookVersionCustom', c.textbook_version_custom,
    'academicPerformance', c.academic_performance,
    'schoolProgress', c.school_progress
  )
  FROM tutoring_classes c
  WHERE c.id = tutoring_sessions.class_id
)
WHERE status = 'completed'
  AND completion_snapshot IS NULL;

-- 已删除（is_active=0）的正式学生不再占用姓名，释放后可复用。
UPDATE tutoring_classes
SET name = name || '·已删除·' || substr(id, 1, 8),
    updated_at = CAST((strftime('%s', 'now') * 1000) AS TEXT)
WHERE is_active = 0
  AND instr(name, '·已删除·') = 0
  AND NOT (subject = '试听' AND name LIKE '试听课·%');

-- 学校节次作息（JSON）：可在设置页手动调整，供教务课表导入解析使用
ALTER TABLE user_preferences ADD COLUMN school_period_timetable_json TEXT NOT NULL DEFAULT '';

CREATE TABLE IF NOT EXISTS lesson_feedback_templates (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  kind TEXT NOT NULL DEFAULT 'custom',
  structure_json TEXT NOT NULL DEFAULT '{}',
  body_template TEXT NOT NULL DEFAULT '',
  is_builtin INTEGER NOT NULL DEFAULT 0,
  is_active INTEGER NOT NULL DEFAULT 1,
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS lesson_feedback_vocab (
  id TEXT PRIMARY KEY,
  group_key TEXT NOT NULL DEFAULT 'custom',
  label TEXT NOT NULL,
  sort_order INTEGER NOT NULL DEFAULT 0,
  is_active INTEGER NOT NULL DEFAULT 1,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS lesson_feedback_records (
  id TEXT PRIMARY KEY,
  session_id TEXT NOT NULL UNIQUE,
  class_id TEXT,
  student_name TEXT NOT NULL DEFAULT '',
  template_id TEXT,
  field_values_json TEXT NOT NULL DEFAULT '{}',
  selected_vocab_ids_json TEXT NOT NULL DEFAULT '[]',
  generated_text TEXT NOT NULL DEFAULT '',
  teacher_signature TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_lesson_feedback_records_class
  ON lesson_feedback_records (class_id);

CREATE INDEX IF NOT EXISTS idx_lesson_feedback_vocab_group
  ON lesson_feedback_vocab (group_key, sort_order);

-- 内置模板占位：structure_json / body_template 后续可再讨论定稿
INSERT OR IGNORE INTO lesson_feedback_templates (
  id, name, kind, structure_json, body_template, is_builtin, is_active, sort_order, created_at, updated_at
) VALUES (
  'tpl-builtin-regular',
  '正式课（占位）',
  'regular',
  '{"version":1,"slots":[{"key":"topic","label":"知识点/章节","type":"text","required":false},{"key":"mastery","label":"掌握程度","type":"choice","options":["一般","良好","优秀"]},{"key":"homework","label":"作业","type":"text"},{"key":"nextLesson","label":"下节预告","type":"text"}],"vocabGroups":["performance","attitude","suggestion"],"note":"固定结构与填写项后续讨论；此处仅占位"}',
  '{studentName}家长您好：\n今天学习了{topic}。\n课堂表现：{vocab}。\n掌握情况：{mastery}。\n作业：{homework}。\n下节预告：{nextLesson}。\n{signature}\n{date}',
  1, 1, 10, '0', '0'
);

INSERT OR IGNORE INTO lesson_feedback_templates (
  id, name, kind, structure_json, body_template, is_builtin, is_active, sort_order, created_at, updated_at
) VALUES (
  'tpl-builtin-trial',
  '试听课（占位）',
  'trial',
  '{"version":1,"slots":[{"key":"topic","label":"试听内容","type":"text"},{"key":"mastery","label":"适应情况","type":"choice","options":["一般","良好","优秀"]},{"key":"homework","label":"建议","type":"text"},{"key":"nextLesson","label":"后续安排","type":"text"}],"vocabGroups":["performance","attitude","suggestion"],"note":"试听模板占位，后续可改"}',
  '{studentName}家长您好：\n本次试听学习了{topic}。\n表现：{vocab}。\n适应情况：{mastery}。\n建议：{homework}。\n后续：{nextLesson}。\n{signature}\n{date}',
  1, 1, 20, '0', '0'
);

INSERT OR IGNORE INTO lesson_feedback_vocab (id, group_key, label, sort_order, is_active, created_at, updated_at) VALUES
  ('vocab-p1', 'performance', '认真听讲', 10, 1, '0', '0'),
  ('vocab-p2', 'performance', '积极回答', 20, 1, '0', '0'),
  ('vocab-p3', 'performance', '思路清晰', 30, 1, '0', '0'),
  ('vocab-p4', 'performance', '计算细心', 40, 1, '0', '0'),
  ('vocab-p5', 'performance', '需提醒专注', 50, 1, '0', '0'),
  ('vocab-a1', 'attitude', '主动提问', 10, 1, '0', '0'),
  ('vocab-a2', 'attitude', '完成练习较快', 20, 1, '0', '0'),
  ('vocab-a3', 'attitude', '有畏难情绪', 30, 1, '0', '0'),
  ('vocab-s1', 'suggestion', '多复习错题', 10, 1, '0', '0'),
  ('vocab-s2', 'suggestion', '加强口算', 20, 1, '0', '0'),
  ('vocab-s3', 'suggestion', '预习下一章', 30, 1, '0', '0');

-- 028：课后反馈增强（停用试听模板、更新正式课结构、扩展表现/态度/建议词库）
UPDATE lesson_feedback_templates
SET is_active = 0,
    name = '试听课（已停用）',
    updated_at = '0'
WHERE id = 'tpl-builtin-trial';

UPDATE lesson_feedback_templates
SET name = '正式课',
    structure_json = '{"version":2,"slots":[{"key":"topic","label":"知识点/章节","type":"text","required":false},{"key":"masteryScore","label":"掌握程度(1-10)","type":"choice","options":["1","2","3","4","5","6","7","8","9","10"],"required":true},{"key":"masteryPhrase","label":"掌握度话术","type":"textarea","required":false},{"key":"homework","label":"作业","type":"text"},{"key":"nextLesson","label":"下节预告","type":"text"}],"vocabGroups":["performance","attitude","suggestion"],"note":"知识点与下节预告支持：按教材选 / 自定义专题 / 手动填写"}',
    body_template = '{studentName}家长您好：\n今天学习了{topic}。\n课堂表现：{performance}。\n学习态度：{attitude}。\n掌握情况：{mastery}。\n作业：{homework}。\n下节预告：{nextLesson}。\n建议：{suggestion}。\n{signature}\n{date}',
    updated_at = '0'
WHERE id = 'tpl-builtin-regular';

INSERT OR IGNORE INTO lesson_feedback_vocab (id, group_key, label, sort_order, is_active, created_at, updated_at) VALUES
  ('vocab-p6', 'performance', '专注度高，跟课紧凑', 60, 1, '0', '0'),
  ('vocab-p7', 'performance', '善于总结规律与方法', 70, 1, '0', '0'),
  ('vocab-p8', 'performance', '能独立分析题目条件', 80, 1, '0', '0'),
  ('vocab-p9', 'performance', '课堂练习完成质量高', 90, 1, '0', '0'),
  ('vocab-p10', 'performance', '乐于互助讲解同伴', 100, 1, '0', '0'),
  ('vocab-p11', 'performance', '实验/操作规范认真', 110, 1, '0', '0'),
  ('vocab-p12', 'performance', '能及时订正并反思错误', 120, 1, '0', '0'),
  ('vocab-p13', 'performance', '提问具有针对性', 130, 1, '0', '0'),
  ('vocab-p14', 'performance', '书写工整，卷面清晰', 140, 1, '0', '0'),
  ('vocab-p15', 'performance', '时间分配合理', 150, 1, '0', '0'),
  ('vocab-p16', 'performance', '能迁移旧知解决新题', 160, 1, '0', '0'),
  ('vocab-p17', 'performance', '遇到难题能坚持思考', 170, 1, '0', '0'),
  ('vocab-p18', 'performance', '互动回应迅速准确', 180, 1, '0', '0'),
  ('vocab-p19', 'performance', '能抓住老师强调的重点', 190, 1, '0', '0'),
  ('vocab-p20', 'performance', '课堂生成问题质量高', 200, 1, '0', '0');

INSERT OR IGNORE INTO lesson_feedback_vocab (id, group_key, label, sort_order, is_active, created_at, updated_at) VALUES
  ('vocab-a4', 'attitude', '学习主动性强', 40, 1, '0', '0'),
  ('vocab-a5', 'attitude', '态度端正，配合度高', 50, 1, '0', '0'),
  ('vocab-a6', 'attitude', '勇于尝试，不怕出错', 60, 1, '0', '0'),
  ('vocab-a7', 'attitude', '有钻研精神', 70, 1, '0', '0'),
  ('vocab-a8', 'attitude', '按时完成练习与订正', 80, 1, '0', '0'),
  ('vocab-a9', 'attitude', '能接受批评并改进', 90, 1, '0', '0'),
  ('vocab-a10', 'attitude', '目标意识较明确', 100, 1, '0', '0'),
  ('vocab-a11', 'attitude', '抗挫能力有提升', 110, 1, '0', '0'),
  ('vocab-a12', 'attitude', '准备充分，预习到位', 120, 1, '0', '0'),
  ('vocab-a13', 'attitude', '尊重课堂规则', 130, 1, '0', '0'),
  ('vocab-a14', 'attitude', '愿意投入额外练习时间', 140, 1, '0', '0'),
  ('vocab-a15', 'attitude', '情绪稳定，学习状态好', 150, 1, '0', '0'),
  ('vocab-a16', 'attitude', '能自我监控学习过程', 160, 1, '0', '0'),
  ('vocab-a17', 'attitude', '对薄弱点不回避', 170, 1, '0', '0'),
  ('vocab-a18', 'attitude', '乐于请教、沟通顺畅', 180, 1, '0', '0');

INSERT OR IGNORE INTO lesson_feedback_vocab (id, group_key, label, sort_order, is_active, created_at, updated_at) VALUES
  ('vocab-s4', 'suggestion', '每天固定 20 分钟专项练', 40, 1, '0', '0'),
  ('vocab-s5', 'suggestion', '把思路讲给家长听一遍', 50, 1, '0', '0'),
  ('vocab-s6', 'suggestion', '整理本章知识框架图', 60, 1, '0', '0'),
  ('vocab-s7', 'suggestion', '限时训练提升解题速度', 70, 1, '0', '0'),
  ('vocab-s8', 'suggestion', '回看课本例题与旁注', 80, 1, '0', '0'),
  ('vocab-s9', 'suggestion', '针对易错点做变式三道', 90, 1, '0', '0'),
  ('vocab-s10', 'suggestion', '建立错因标签（审题/计算/概念）', 100, 1, '0', '0'),
  ('vocab-s11', 'suggestion', '结合教辅巩固本节重点', 110, 1, '0', '0'),
  ('vocab-s12', 'suggestion', '与老师约定下周抽查要点', 120, 1, '0', '0'),
  ('vocab-s13', 'suggestion', '减少连续刷难题，先稳基础', 130, 1, '0', '0');

ALTER TABLE tutoring_classes ADD COLUMN block_fill_color TEXT;
ALTER TABLE tutoring_classes ADD COLUMN block_accent_color TEXT;

ALTER TABLE courses ADD COLUMN block_fill_color TEXT;
ALTER TABLE courses ADD COLUMN block_accent_color TEXT;

ALTER TABLE user_preferences ADD COLUMN completed_block_fill_color TEXT;
ALTER TABLE user_preferences ADD COLUMN completed_block_accent_color TEXT;
ALTER TABLE tutoring_classes ADD COLUMN prev_block_fill_color TEXT;
ALTER TABLE tutoring_classes ADD COLUMN prev_block_accent_color TEXT;
ALTER TABLE courses ADD COLUMN prev_block_fill_color TEXT;
ALTER TABLE courses ADD COLUMN prev_block_accent_color TEXT;
ALTER TABLE custom_tasks ADD COLUMN prev_color TEXT;

ALTER TABLE user_preferences ADD COLUMN appearance_style TEXT NOT NULL DEFAULT 'default';
ALTER TABLE user_preferences ADD COLUMN appearance_skin_json TEXT NOT NULL DEFAULT '';

ALTER TABLE user_preferences ADD COLUMN llm_settings_json TEXT NOT NULL DEFAULT '';

ALTER TABLE salary_institutions
ADD COLUMN complex_salary_rule_json TEXT NOT NULL DEFAULT '';

-- 为机构年级配置添加"计费归并 key"字段
-- billing_grade_level 为空时表示使用自身 grade_level 计费
-- 版本号由 Flutter MigrationRunner 写入 schema_version，SQL 内不要再 INSERT。
ALTER TABLE salary_institution_grade_rates
  ADD COLUMN billing_grade_level TEXT NOT NULL DEFAULT '';

ALTER TABLE user_preferences ADD COLUMN home_toolbar_order TEXT NOT NULL DEFAULT '';

ALTER TABLE salary_institutions ADD COLUMN lesson_duration_presets TEXT NOT NULL DEFAULT '40,45,60,80,90,120';

-- 038：课表备课状态 + 试听星/备课书独立显示开关
ALTER TABLE user_preferences ADD COLUMN show_trial_star INTEGER NOT NULL DEFAULT 1;
ALTER TABLE user_preferences ADD COLUMN show_lesson_prep INTEGER NOT NULL DEFAULT 1;

CREATE TABLE IF NOT EXISTS lesson_prep (
  prep_key TEXT PRIMARY KEY NOT NULL,
  prep_done INTEGER NOT NULL DEFAULT 0,
  updated_at TEXT NOT NULL
);

-- 039：首页周视图课表显示起止小时（默认 8–23）
ALTER TABLE user_preferences ADD COLUMN agenda_grid_start_hour INTEGER NOT NULL DEFAULT 8;
ALTER TABLE user_preferences ADD COLUMN agenda_grid_end_hour INTEGER NOT NULL DEFAULT 23;

-- 040：周视图表头节假日贴图开关与 A/B 方案
ALTER TABLE user_preferences ADD COLUMN show_holiday_sticker INTEGER NOT NULL DEFAULT 1;
ALTER TABLE user_preferences ADD COLUMN holiday_sticker_style TEXT NOT NULL DEFAULT 'a';

-- 041：删除已取消的节假日贴图 B 方案偏好
ALTER TABLE user_preferences DROP COLUMN holiday_sticker_style;

-- 042：节假日日历每日检查与最近同步时间
ALTER TABLE user_preferences ADD COLUMN holiday_calendar_checked_date TEXT;
ALTER TABLE user_preferences ADD COLUMN holiday_calendar_synced_at TEXT;

-- 043：首页右侧栏折叠状态
ALTER TABLE user_preferences ADD COLUMN home_sidebar_collapsed INTEGER NOT NULL DEFAULT 0;

-- 044：睿学教育 — 按学生累计课时加价 + 试听新签/扩科一口价；试听类型可改

ALTER TABLE salary_institutions ADD COLUMN student_hour_bonus_rule_json TEXT;

ALTER TABLE tutoring_sessions ADD COLUMN trial_kind TEXT
  CHECK (trial_kind IS NULL OR trial_kind IN ('new_sign', 'expand'));

INSERT OR IGNORE INTO salary_institutions (
  id, name, teacher_name, is_default,
  overtime_bonus_enabled, overtime_bonus_per_hour, overtime_bonus_scope,
  monthly_hour_quota, complex_salary_rule_json, lesson_duration_presets,
  student_hour_bonus_rule_json, created_at, updated_at
) VALUES (
  'inst-ruixue',
  '睿学教育',
  '',
  0,
  0,
  0,
  'excess_only',
  NULL,
  '',
  '',
  '{"enabled":true,"tiers":[{"afterHours":20,"addPerHour":15},{"afterHours":40,"addPerHour":5}],"trialFlat":{"newSignConverted":80,"newSignUnconverted":30,"expandConverted":50,"expandUnconverted":30}}',
  datetime('now'),
  datetime('now')
);

-- 045：机构薪资主规则类型（一机构一种，互不覆盖）
-- grade_hourly | fulltime | student_hour_bonus

ALTER TABLE salary_institutions ADD COLUMN salary_rule_kind TEXT NOT NULL DEFAULT 'grade_hourly';

UPDATE salary_institutions
SET salary_rule_kind = 'student_hour_bonus'
WHERE id = 'inst-ruixue';

UPDATE salary_institutions
SET salary_rule_kind = 'fulltime'
WHERE id = 'inst-default';

-- 046：文小星改为兼职/全职切换型（不强制全职）
-- parttime_fulltime：关全职=兼职年级时薪(+超课时)；开全职=全职薪资计算

UPDATE salary_institutions
SET salary_rule_kind = 'parttime_fulltime'
WHERE id = 'inst-default'
   OR salary_rule_kind = 'fulltime';

CREATE TABLE IF NOT EXISTS institution_staff_reviews (
  id TEXT PRIMARY KEY,
  institution_id TEXT NOT NULL REFERENCES salary_institutions(id) ON DELETE CASCADE,
  staff_name TEXT NOT NULL CHECK(length(trim(staff_name)) BETWEEN 1 AND 80),
  role TEXT NOT NULL CHECK(role IN ('consultant','head_teacher')),
  rating INTEGER NOT NULL CHECK(rating BETWEEN 1 AND 5),
  comment TEXT NOT NULL CHECK(length(comment) <= 2000),
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_staff_reviews_institution ON institution_staff_reviews(institution_id, updated_at);

-- 内置机构固定名称；保留已有薪资配置和关联课程。
INSERT OR IGNORE INTO salary_institutions(id,name,is_default,salary_rule_kind,created_at,updated_at)
VALUES('inst-default','文小星',1,'parttime_fulltime',datetime('now'),datetime('now'));
INSERT OR IGNORE INTO salary_institutions(id,name,is_default,salary_rule_kind,student_hour_bonus_rule_json,created_at,updated_at)
VALUES('inst-ruixue','睿学',0,'student_hour_bonus','{"enabled":true,"tiers":[{"afterHours":20,"addPerHour":15},{"afterHours":40,"addPerHour":5}],"trialFlat":{"newSignConverted":80,"newSignUnconverted":30,"expandConverted":50,"expandUnconverted":30}}',datetime('now'),datetime('now'));
UPDATE salary_institutions SET name='文小星' WHERE id='inst-default';
UPDATE salary_institutions SET name='睿学' WHERE id='inst-ruixue';

ALTER TABLE user_preferences ADD COLUMN agenda_shortcuts_json TEXT NOT NULL DEFAULT '';
CREATE TABLE IF NOT EXISTS school_agenda_overrides (
  id TEXT PRIMARY KEY,
  source_key TEXT UNIQUE,
  source_start TEXT,
  target_start TEXT NOT NULL,
  duration_minutes INTEGER NOT NULL CHECK(duration_minutes > 0),
  payload_json TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS school_agenda_overrides_target ON school_agenda_overrides(target_start);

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

-- 计薪规则框架：待确认调整建议随账号同步；规则模式课次冻结本地开始时间。只新增表和列。
-- 调整建议由服务器复算写入（客户端推送的行服务器不保存），其他设备据此显示「需确认调整」。
CREATE TABLE IF NOT EXISTS salary_adjustment_suggestions (
  id TEXT PRIMARY KEY,
  source_type TEXT NOT NULL CHECK(source_type IN ('session', 'obligation', 'period')),
  source_id TEXT NOT NULL,
  scope_id TEXT NOT NULL DEFAULT '',
  period_key TEXT,
  line_id TEXT NOT NULL,
  entry_id TEXT,
  current_fen INTEGER NOT NULL DEFAULT 0,
  expected_fen INTEGER NOT NULL DEFAULT 0,
  reason TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'open' CHECK(status IN ('open', 'applied', 'superseded')),
  server_revision INTEGER,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_salary_adjustment_suggestions_source ON salary_adjustment_suggestions(source_type, source_id, status);

-- 记课时按冻结时区写入的本地开始时间（HH:mm），之后时区数据变化也不改变历史课次。
ALTER TABLE tutoring_sessions ADD COLUMN occurrence_local_time TEXT;

-- 学生移动记录（D56）：学生换机构写入只能追加的事件，含逐课改动，供历史查看与回退精确撤销。只新增表。
-- 不对学生、机构、课次声明外键（与迁移 050 的历史表相同）；只能追加，salary_write_guard.maintenance=1 时放行
-- （数据包导入、资料清理、逐条同步应用服务器记录）。
CREATE TABLE IF NOT EXISTS student_institution_events (
  id TEXT PRIMARY KEY,
  operation_id TEXT NOT NULL,
  kind TEXT NOT NULL DEFAULT 'move' CHECK(kind IN ('move', 'reverse')),
  reverses_event_id TEXT REFERENCES student_institution_events(id),
  student_id TEXT NOT NULL,
  from_institution_id TEXT,
  to_institution_id TEXT NOT NULL,
  from_grade_level TEXT NOT NULL,
  to_grade_level TEXT NOT NULL,
  effective_from TEXT NOT NULL,
  effective_timezone TEXT NOT NULL DEFAULT 'Asia/Shanghai',
  mode TEXT NOT NULL CHECK(mode IN ('framework', 'legacy')),
  session_changes TEXT NOT NULL DEFAULT '[]',
  kept_session_ids TEXT NOT NULL DEFAULT '[]',
  include_settled INTEGER NOT NULL DEFAULT 0 CHECK(include_settled IN (0, 1)),
  reason TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL,
  CHECK((kind = 'reverse') = (reverses_event_id IS NOT NULL))
);
CREATE INDEX IF NOT EXISTS idx_student_institution_events_student ON student_institution_events(student_id, effective_from);
CREATE INDEX IF NOT EXISTS idx_student_institution_events_operation ON student_institution_events(operation_id);
CREATE UNIQUE INDEX IF NOT EXISTS idx_student_institution_events_reverses ON student_institution_events(reverses_event_id) WHERE reverses_event_id IS NOT NULL;

CREATE TRIGGER IF NOT EXISTS guard_student_institution_events_update
BEFORE UPDATE ON student_institution_events
WHEN COALESCE((SELECT maintenance FROM salary_write_guard WHERE id = 1), 0) = 0
  AND json_array(OLD.id, OLD.operation_id, OLD.kind, OLD.reverses_event_id, OLD.student_id, OLD.from_institution_id,
    OLD.to_institution_id, OLD.from_grade_level, OLD.to_grade_level, OLD.effective_from, OLD.effective_timezone, OLD.mode,
    OLD.session_changes, OLD.kept_session_ids, OLD.include_settled, OLD.reason, OLD.created_at)
   IS NOT json_array(NEW.id, NEW.operation_id, NEW.kind, NEW.reverses_event_id, NEW.student_id, NEW.from_institution_id,
    NEW.to_institution_id, NEW.from_grade_level, NEW.to_grade_level, NEW.effective_from, NEW.effective_timezone, NEW.mode,
    NEW.session_changes, NEW.kept_session_ids, NEW.include_settled, NEW.reason, NEW.created_at)
BEGIN
  SELECT RAISE(ABORT, '学生移动记录只能追加，不能修改');
END;
CREATE TRIGGER IF NOT EXISTS guard_student_institution_events_delete
BEFORE DELETE ON student_institution_events
WHEN COALESCE((SELECT maintenance FROM salary_write_guard WHERE id = 1), 0) = 0
BEGIN
  SELECT RAISE(ABORT, '学生移动记录只能追加，不能删除');
END;

-- 试听是独立课次，可以没有班级。正式课仍必须关联学生。
-- 试听必须带机构，避免未归属课次进入同步。
CREATE TRIGGER IF NOT EXISTS tutoring_sessions_class_required_insert
BEFORE INSERT ON tutoring_sessions
WHEN COALESCE(NEW.lesson_type, 'regular') <> 'trial'
  AND (NEW.class_id IS NULL OR TRIM(NEW.class_id) = '')
BEGIN
  SELECT RAISE(ABORT, '正式课必须关联学生');
END;

CREATE TRIGGER IF NOT EXISTS tutoring_sessions_class_required_update
BEFORE UPDATE OF class_id, lesson_type ON tutoring_sessions
WHEN COALESCE(NEW.lesson_type, 'regular') <> 'trial'
  AND (NEW.class_id IS NULL OR TRIM(NEW.class_id) = '')
BEGIN
  SELECT RAISE(ABORT, '正式课必须关联学生');
END;

CREATE TRIGGER IF NOT EXISTS tutoring_sessions_trial_institution_insert
BEFORE INSERT ON tutoring_sessions
WHEN NEW.lesson_type = 'trial'
  AND (NEW.institution_id IS NULL OR TRIM(NEW.institution_id) = '')
  AND (
    NEW.class_id IS NULL OR TRIM(NEW.class_id) = ''
    OR NOT EXISTS (
      SELECT 1 FROM tutoring_classes c
      WHERE c.id = NEW.class_id
        AND c.institution_id IS NOT NULL AND TRIM(c.institution_id) <> ''
    )
  )
BEGIN
  SELECT RAISE(ABORT, '试听必须选择机构');
END;

ALTER TABLE salary_institutions ADD COLUMN public_code TEXT;
ALTER TABLE salary_institutions ADD COLUMN deletion_state TEXT;
ALTER TABLE user_preferences ADD COLUMN custom_completed_fill_color TEXT;
ALTER TABLE user_preferences ADD COLUMN custom_completed_accent_color TEXT;
ALTER TABLE custom_tasks ADD COLUMN salary_amount REAL;
ALTER TABLE salary_records ADD COLUMN amount_source TEXT NOT NULL DEFAULT '';

CREATE TABLE IF NOT EXISTS trial_lessons (
  id TEXT PRIMARY KEY,
  student_name TEXT NOT NULL,
  grade_level TEXT NOT NULL,
  scheduled_at TEXT NOT NULL,
  institution_id TEXT,
  session_id TEXT,
  notes TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_trial_lessons_session
  ON trial_lessons(session_id)
  WHERE session_id IS NOT NULL AND TRIM(session_id) <> '';

CREATE TABLE IF NOT EXISTS salary_rewards (
  id TEXT PRIMARY KEY,
  institution_id TEXT,
  student_name TEXT NOT NULL,
  amount REAL NOT NULL,
  hours REAL NOT NULL,
  source_session_id TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_salary_rewards_source_session
  ON salary_rewards(source_session_id)
  WHERE source_session_id IS NOT NULL AND TRIM(source_session_id) <> '';

CREATE TRIGGER IF NOT EXISTS tutoring_sessions_trial_institution_update
BEFORE UPDATE OF institution_id, lesson_type, class_id ON tutoring_sessions
WHEN NEW.lesson_type = 'trial'
  AND (NEW.institution_id IS NULL OR TRIM(NEW.institution_id) = '')
  AND (
    NEW.class_id IS NULL OR TRIM(NEW.class_id) = ''
    OR NOT EXISTS (
      SELECT 1 FROM tutoring_classes c
      WHERE c.id = NEW.class_id
        AND c.institution_id IS NOT NULL AND TRIM(c.institution_id) <> ''
    )
  )
BEGIN
  SELECT RAISE(ABORT, '试听必须选择机构');
END;
