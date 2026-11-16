ALTER TABLE notifications ADD COLUMN recipient_id uuid REFERENCES users ON DELETE CASCADE;
CREATE INDEX notifications_recipient_created ON notifications(recipient_id,created_at DESC);
CREATE TABLE leave_requests (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid NOT NULL REFERENCES users ON DELETE CASCADE,
 kind text NOT NULL CHECK(kind IN ('ordinary','sick')), start_day date NOT NULL, end_day date NOT NULL,
 reason text NOT NULL CHECK(length(reason) BETWEEN 1 AND 800), attachment_name text,
 attachment_type text, attachment_data text, status text NOT NULL DEFAULT 'review' CHECK(status IN ('review','approved','rejected')),
 response text, reviewer uuid REFERENCES users, created_at timestamptz NOT NULL DEFAULT now(), reviewed_at timestamptz,
 CHECK(end_day>=start_day), CHECK(kind<>'sick' OR attachment_data IS NOT NULL)
);
CREATE INDEX leave_requests_user_created ON leave_requests(user_id,created_at DESC);
CREATE INDEX leave_requests_review ON leave_requests(status,created_at DESC);
