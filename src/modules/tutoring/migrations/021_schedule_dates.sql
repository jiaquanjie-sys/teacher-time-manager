CREATE TABLE IF NOT EXISTS tutoring_schedule_dates (
  schedule_id TEXT NOT NULL,
  occurrence_date TEXT NOT NULL,
  PRIMARY KEY (schedule_id, occurrence_date)
);

CREATE INDEX IF NOT EXISTS idx_tutoring_schedule_dates_date
  ON tutoring_schedule_dates (occurrence_date);
