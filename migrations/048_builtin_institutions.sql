-- 内置机构固定名称；保留已有薪资配置和关联课程。
INSERT OR IGNORE INTO salary_institutions(id,name,is_default,salary_rule_kind,created_at,updated_at)
VALUES('inst-default','文小星',1,'parttime_fulltime',datetime('now'),datetime('now'));
INSERT OR IGNORE INTO salary_institutions(id,name,is_default,salary_rule_kind,student_hour_bonus_rule_json,created_at,updated_at)
VALUES('inst-ruixue','睿学',0,'student_hour_bonus','{"enabled":true,"tiers":[{"afterHours":20,"addPerHour":15},{"afterHours":40,"addPerHour":5}],"trialFlat":{"newSignConverted":80,"newSignUnconverted":30,"expandConverted":50,"expandUnconverted":30}}',datetime('now'),datetime('now'));
UPDATE salary_institutions SET name='文小星' WHERE id='inst-default';
UPDATE salary_institutions SET name='睿学' WHERE id='inst-ruixue';
