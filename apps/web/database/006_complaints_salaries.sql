CREATE TABLE complaints (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 user_id uuid NOT NULL REFERENCES users ON DELETE CASCADE,
 subject text NOT NULL CHECK(length(subject) BETWEEN 1 AND 120),
 message text NOT NULL CHECK(length(message) BETWEEN 1 AND 2000),
 status text NOT NULL DEFAULT 'review' CHECK(status IN ('review','resolved','rejected')),
 response text,
 reviewer uuid REFERENCES users,
 created_at timestamptz NOT NULL DEFAULT now(),
 reviewed_at timestamptz
);
CREATE INDEX complaints_user_created ON complaints(user_id,created_at DESC);
CREATE INDEX complaints_status_created ON complaints(status,created_at DESC);

CREATE TABLE salary_records (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 user_id uuid NOT NULL REFERENCES users ON DELETE CASCADE,
 period date NOT NULL CHECK(period = date_trunc('month',period)::date),
 amount numeric(12,2) NOT NULL CHECK(amount >= 0),
 currency text NOT NULL DEFAULT 'SAR' CHECK(currency = 'SAR'),
 note text NOT NULL DEFAULT '' CHECK(length(note) <= 500),
 created_by uuid REFERENCES users,
 created_at timestamptz NOT NULL DEFAULT now(),
 updated_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE(user_id,period)
);
CREATE INDEX salary_records_user_period ON salary_records(user_id,period DESC);
