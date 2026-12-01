ALTER TABLE notification_announcements ADD COLUMN accepted_people integer CHECK (accepted_people BETWEEN 0 AND recipient_count);
