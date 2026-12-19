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
