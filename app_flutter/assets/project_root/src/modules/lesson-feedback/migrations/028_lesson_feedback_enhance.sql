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
