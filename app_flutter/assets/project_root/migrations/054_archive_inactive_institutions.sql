-- Inactive historical students and unaffiliated negotiated-price students do not
-- prevent hiding an old built-in institution. Historical ownership is retained.
DROP TRIGGER IF EXISTS visible_institution_update;
CREATE TRIGGER visible_institution_update
AFTER UPDATE OF user_visible ON salary_institutions
WHEN NEW.user_visible = 0 AND EXISTS (
  SELECT 1 FROM tutoring_classes c
  WHERE c.is_active = 1 AND (
    c.institution_id = NEW.id OR (
      (c.institution_id IS NULL OR c.institution_id = '')
      AND c.custom_hourly_rate IS NULL AND NEW.id = 'inst-default'
    )
  )
)
BEGIN
  UPDATE salary_institutions SET user_visible = 1 WHERE id = NEW.id;
END;
