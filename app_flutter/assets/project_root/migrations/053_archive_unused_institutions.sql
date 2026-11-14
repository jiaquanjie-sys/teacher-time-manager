-- Explicit removal may hide an unused institution while retaining historical pricing.
-- Assigning a student to a hidden institution still reveals it via existing triggers.
DROP TRIGGER IF EXISTS visible_institution_update;
CREATE TRIGGER visible_institution_update
AFTER UPDATE OF user_visible ON salary_institutions
WHEN NEW.user_visible = 0 AND EXISTS (
  SELECT 1 FROM tutoring_classes c
  WHERE COALESCE(NULLIF(c.institution_id, ''), 'inst-default') = NEW.id
)
BEGIN
  UPDATE salary_institutions SET user_visible = 1 WHERE id = NEW.id;
END;
