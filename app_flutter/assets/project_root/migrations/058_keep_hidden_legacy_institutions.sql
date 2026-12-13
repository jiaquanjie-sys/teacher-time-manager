-- Historical references and new students must not bring a hidden legacy
-- institution back onto the institution list. Rules-mode institutions can
-- still become visible when they are actually used.

DROP TRIGGER IF EXISTS visible_institution_class_insert;
CREATE TRIGGER visible_institution_class_insert
AFTER INSERT ON tutoring_classes
WHEN NEW.institution_id IS NOT NULL
 AND EXISTS (
   SELECT 1 FROM salary_institutions i
   WHERE i.id = NEW.institution_id AND i.user_visible = 0 AND i.calc_mode = 'rules'
 )
BEGIN
  UPDATE salary_institutions SET user_visible = 1
  WHERE id = NEW.institution_id AND user_visible = 0 AND calc_mode = 'rules';
END;

DROP TRIGGER IF EXISTS visible_institution_class_update;
CREATE TRIGGER visible_institution_class_update
AFTER UPDATE OF institution_id ON tutoring_classes
WHEN NEW.institution_id IS NOT NULL
 AND EXISTS (
   SELECT 1 FROM salary_institutions i
   WHERE i.id = NEW.institution_id AND i.user_visible = 0 AND i.calc_mode = 'rules'
 )
BEGIN
  UPDATE salary_institutions SET user_visible = 1
  WHERE id = NEW.institution_id AND user_visible = 0 AND calc_mode = 'rules';
END;

DROP TRIGGER IF EXISTS visible_institution_session_insert;
CREATE TRIGGER visible_institution_session_insert
AFTER INSERT ON tutoring_sessions
WHEN NEW.institution_id IS NOT NULL
 AND EXISTS (
   SELECT 1 FROM salary_institutions i
   WHERE i.id = NEW.institution_id AND i.user_visible = 0 AND i.calc_mode = 'rules'
 )
BEGIN
  UPDATE salary_institutions SET user_visible = 1
  WHERE id = NEW.institution_id AND user_visible = 0 AND calc_mode = 'rules';
END;

DROP TRIGGER IF EXISTS visible_institution_session_update;
CREATE TRIGGER visible_institution_session_update
AFTER UPDATE OF institution_id ON tutoring_sessions
WHEN NEW.institution_id IS NOT NULL
 AND EXISTS (
   SELECT 1 FROM salary_institutions i
   WHERE i.id = NEW.institution_id AND i.user_visible = 0 AND i.calc_mode = 'rules'
 )
BEGIN
  UPDATE salary_institutions SET user_visible = 1
  WHERE id = NEW.institution_id AND user_visible = 0 AND calc_mode = 'rules';
END;

DROP TRIGGER IF EXISTS visible_institution_review_insert;
CREATE TRIGGER visible_institution_review_insert
AFTER INSERT ON institution_staff_reviews
WHEN EXISTS (
  SELECT 1 FROM salary_institutions i
  WHERE i.id = NEW.institution_id AND i.user_visible = 0 AND i.calc_mode = 'rules'
)
BEGIN
  UPDATE salary_institutions SET user_visible = 1
  WHERE id = NEW.institution_id AND user_visible = 0 AND calc_mode = 'rules';
END;

DROP TRIGGER IF EXISTS visible_institution_review_update;
CREATE TRIGGER visible_institution_review_update
AFTER UPDATE OF institution_id ON institution_staff_reviews
WHEN EXISTS (
  SELECT 1 FROM salary_institutions i
  WHERE i.id = NEW.institution_id AND i.user_visible = 0 AND i.calc_mode = 'rules'
)
BEGIN
  UPDATE salary_institutions SET user_visible = 1
  WHERE id = NEW.institution_id AND user_visible = 0 AND calc_mode = 'rules';
END;

DROP TRIGGER IF EXISTS visible_institution_insert;
CREATE TRIGGER visible_institution_insert
AFTER INSERT ON salary_institutions
WHEN NEW.user_visible = 0 AND NEW.calc_mode = 'rules' AND (
  EXISTS (SELECT 1 FROM tutoring_classes c WHERE c.institution_id = NEW.id)
  OR EXISTS (SELECT 1 FROM tutoring_sessions s WHERE s.institution_id = NEW.id)
  OR EXISTS (SELECT 1 FROM institution_staff_reviews r WHERE r.institution_id = NEW.id))
BEGIN
  UPDATE salary_institutions SET user_visible = 1 WHERE id = NEW.id AND calc_mode = 'rules';
END;

-- Hiding a legacy institution stays hidden even if historical students still
-- point at it. Rules-mode institutions with active students remain visible.
DROP TRIGGER IF EXISTS visible_institution_update;
CREATE TRIGGER visible_institution_update
AFTER UPDATE OF user_visible ON salary_institutions
WHEN NEW.user_visible = 0 AND NEW.calc_mode = 'rules' AND EXISTS (
  SELECT 1 FROM tutoring_classes c
  WHERE c.is_active = 1 AND c.institution_id = NEW.id
)
BEGIN
  UPDATE salary_institutions SET user_visible = 1 WHERE id = NEW.id AND calc_mode = 'rules';
END;
