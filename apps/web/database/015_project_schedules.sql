ALTER TABLE projects
  ADD COLUMN start_time time NOT NULL DEFAULT time '06:00',
  ADD COLUMN end_time time NOT NULL DEFAULT time '15:00',
  ADD CONSTRAINT project_schedule_order CHECK (start_time < end_time);
