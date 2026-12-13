-- Fixed task pay. Null or 0 means the task has no salary.
-- Old rows stay null. The amount is not an hourly rate and is not sent to institution rules.
ALTER TABLE custom_tasks ADD COLUMN salary_amount REAL;
