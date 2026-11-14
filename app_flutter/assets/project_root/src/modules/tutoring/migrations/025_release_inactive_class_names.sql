-- 已删除（is_active=0）的正式学生不再占用姓名，释放后可复用。
UPDATE tutoring_classes
SET name = name || '·已删除·' || substr(id, 1, 8),
    updated_at = CAST((strftime('%s', 'now') * 1000) AS TEXT)
WHERE is_active = 0
  AND instr(name, '·已删除·') = 0
  AND NOT (subject = '试听' AND name LIKE '试听课·%');
