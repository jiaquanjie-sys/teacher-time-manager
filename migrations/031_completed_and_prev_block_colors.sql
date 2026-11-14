ALTER TABLE user_preferences ADD COLUMN completed_block_fill_color TEXT;
ALTER TABLE user_preferences ADD COLUMN completed_block_accent_color TEXT;
ALTER TABLE tutoring_classes ADD COLUMN prev_block_fill_color TEXT;
ALTER TABLE tutoring_classes ADD COLUMN prev_block_accent_color TEXT;
ALTER TABLE courses ADD COLUMN prev_block_fill_color TEXT;
ALTER TABLE courses ADD COLUMN prev_block_accent_color TEXT;
ALTER TABLE custom_tasks ADD COLUMN prev_color TEXT;
