ALTER TABLE tutoring_classes ADD COLUMN province TEXT NOT NULL DEFAULT '';
ALTER TABLE tutoring_classes ADD COLUMN city TEXT NOT NULL DEFAULT '';
ALTER TABLE tutoring_classes ADD COLUMN textbook_version_preset TEXT NOT NULL DEFAULT '';
ALTER TABLE tutoring_classes ADD COLUMN textbook_version_custom TEXT NOT NULL DEFAULT '';
ALTER TABLE tutoring_classes ADD COLUMN academic_performance TEXT NOT NULL DEFAULT '';
ALTER TABLE tutoring_classes ADD COLUMN school_progress TEXT NOT NULL DEFAULT '';
