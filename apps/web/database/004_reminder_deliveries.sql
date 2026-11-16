CREATE TABLE attendance_reminder_deliveries (
 user_id uuid NOT NULL REFERENCES users ON DELETE CASCADE,
 work_day date NOT NULL, kind text NOT NULL CHECK(kind IN ('in','out')),
 token text NOT NULL, claimed_at timestamptz NOT NULL DEFAULT now(), sent_at timestamptz,
 PRIMARY KEY(user_id,work_day,kind,token)
);
