CREATE TABLE IF NOT EXISTS institution_staff_reviews (
  id TEXT PRIMARY KEY,
  institution_id TEXT NOT NULL REFERENCES salary_institutions(id) ON DELETE CASCADE,
  staff_name TEXT NOT NULL CHECK(length(trim(staff_name)) BETWEEN 1 AND 80),
  role TEXT NOT NULL CHECK(role IN ('consultant','head_teacher')),
  rating INTEGER NOT NULL CHECK(rating BETWEEN 1 AND 5),
  comment TEXT NOT NULL CHECK(length(comment) <= 2000),
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_staff_reviews_institution ON institution_staff_reviews(institution_id, updated_at);
