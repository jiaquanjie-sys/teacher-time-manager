-- 046：文小星改为兼职/全职切换型（不强制全职）
-- parttime_fulltime：关全职=兼职年级时薪(+超课时)；开全职=全职薪资计算

UPDATE salary_institutions
SET salary_rule_kind = 'parttime_fulltime'
WHERE id = 'inst-default'
   OR salary_rule_kind = 'fulltime';
