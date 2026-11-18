ALTER TABLE complaints ADD COLUMN attachment_name text;
ALTER TABLE complaints ADD COLUMN attachment_type text;
ALTER TABLE complaints ADD COLUMN attachment_data text;
ALTER TABLE complaints ADD CONSTRAINT complaint_attachment_type CHECK(attachment_type IS NULL OR attachment_type IN ('image/jpeg','image/png','image/webp'));
