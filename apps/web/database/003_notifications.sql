CREATE TABLE push_tokens (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid NOT NULL REFERENCES users ON DELETE CASCADE,
 token text NOT NULL UNIQUE, platform text NOT NULL CHECK(platform IN ('android','web')),
 created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX push_tokens_user ON push_tokens(user_id);

CREATE TABLE notifications (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), title text NOT NULL CHECK(length(title) BETWEEN 1 AND 120),
 body text NOT NULL CHECK(length(body) BETWEEN 1 AND 1000), image_url text,
 created_by uuid REFERENCES users, created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX notifications_created ON notifications(created_at DESC);

CREATE TABLE attendance_reminders (
 user_id uuid NOT NULL REFERENCES users ON DELETE CASCADE, work_day date NOT NULL,
 kind text NOT NULL CHECK(kind IN ('in','out')), created_at timestamptz NOT NULL DEFAULT now(),
 sent_at timestamptz,
 PRIMARY KEY(user_id,work_day,kind)
);
