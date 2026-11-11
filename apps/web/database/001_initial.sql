CREATE TABLE users (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), employee_no text NOT NULL UNIQUE,
 name text NOT NULL, phone text NOT NULL UNIQUE CHECK (phone ~ '^\+[1-9][0-9]{7,14}$'),
 employee_type text NOT NULL CHECK (employee_type IN ('worker','supervisor','engineer','administrative')),
 role text NOT NULL CHECK (role IN ('employee','admin','owner')), active boolean NOT NULL DEFAULT true,
 password_hash text NOT NULL, change_required boolean NOT NULL DEFAULT true,
 locale text NOT NULL DEFAULT 'ar' CHECK(locale IN ('ar','en')),
 theme text NOT NULL DEFAULT 'system' CHECK(theme IN ('system','light','dark')),
 created_at timestamptz NOT NULL DEFAULT now(), last_login timestamptz
);
CREATE UNIQUE INDEX sole_owner ON users(role) WHERE role='owner';
CREATE TABLE devices (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid NOT NULL REFERENCES users,
 key_hash text NOT NULL, label text NOT NULL, platform text NOT NULL, version text NOT NULL DEFAULT '',
 linked_at timestamptz NOT NULL DEFAULT now(), unbound_at timestamptz, last_seen timestamptz, ip text
);
CREATE UNIQUE INDEX single_approved_device ON devices(user_id) WHERE unbound_at IS NULL;
CREATE TABLE sessions (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid NOT NULL REFERENCES users,
 device_id uuid NOT NULL REFERENCES devices, token_hash text NOT NULL UNIQUE,
 created_at timestamptz NOT NULL DEFAULT now(), expires_at timestamptz NOT NULL, revoked_at timestamptz
);
CREATE UNIQUE INDEX single_session ON sessions(user_id) WHERE revoked_at IS NULL;
CREATE TABLE login_limits (key text PRIMARY KEY, attempts integer NOT NULL, since timestamptz NOT NULL);
CREATE TABLE audit (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, actor uuid REFERENCES users,
 action text NOT NULL, subject text, detail jsonb NOT NULL DEFAULT '{}', created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX audit_time ON audit(created_at DESC);
CREATE FUNCTION reject_mutation() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN RAISE EXCEPTION 'immutable history'; END; $$;
CREATE TRIGGER immutable_audit BEFORE UPDATE OR DELETE ON audit FOR EACH ROW EXECUTE FUNCTION reject_mutation();

CREATE TABLE projects (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), code text NOT NULL UNIQUE, name text NOT NULL,
 region text NOT NULL, address text NOT NULL DEFAULT '', description text NOT NULL DEFAULT '',
 latitude double precision NOT NULL CHECK(latitude BETWEEN -90 AND 90),
 longitude double precision NOT NULL CHECK(longitude BETWEEN -180 AND 180),
 radius integer NOT NULL DEFAULT 100 CHECK(radius BETWEEN 1 AND 100000),
 active boolean NOT NULL DEFAULT true, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE policies (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, late_enabled boolean NOT NULL DEFAULT true,
 grace_enabled boolean NOT NULL DEFAULT true, grace_minutes integer NOT NULL DEFAULT 15 CHECK(grace_minutes BETWEEN 0 AND 540),
 max_accuracy integer NOT NULL DEFAULT 30 CHECK(max_accuracy BETWEEN 1 AND 1000),
 overtime text NOT NULL DEFAULT 'record' CHECK(overtime IN ('record','automatic','approval')),
 warnings boolean NOT NULL DEFAULT false, deductions boolean NOT NULL DEFAULT false,
 actor uuid REFERENCES users, reason text NOT NULL DEFAULT '', effective_at timestamptz NOT NULL DEFAULT now()
);
INSERT INTO policies DEFAULT VALUES;
CREATE TRIGGER immutable_policies BEFORE UPDATE OR DELETE ON policies FOR EACH ROW EXECUTE FUNCTION reject_mutation();
CREATE TABLE exceptions (
 user_id uuid NOT NULL REFERENCES users, work_day date NOT NULL, kind text NOT NULL CHECK(kind IN ('friday_work','leave')),
 reason text NOT NULL, actor uuid NOT NULL REFERENCES users, PRIMARY KEY(user_id, work_day)
);
CREATE TABLE events (
 id uuid PRIMARY KEY, user_id uuid NOT NULL REFERENCES users, device_id uuid NOT NULL REFERENCES devices,
 session_id uuid NOT NULL REFERENCES sessions, kind text NOT NULL CHECK(kind IN ('in','out')),
 offline boolean NOT NULL, client_at timestamptz NOT NULL, received_at timestamptz NOT NULL DEFAULT now(),
 latitude double precision NOT NULL, longitude double precision NOT NULL, accuracy double precision NOT NULL,
 project_id uuid REFERENCES projects, distance double precision, policy_id bigint NOT NULL REFERENCES policies,
 status text NOT NULL CHECK(status IN ('approved','rejected','review')), reason text NOT NULL DEFAULT '',
 evidence_hash text NOT NULL, reviewed_by uuid REFERENCES users, review_note text
);
CREATE INDEX event_review ON events(status, received_at);
CREATE TABLE attendance (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid NOT NULL REFERENCES users, work_day date NOT NULL,
 in_at timestamptz NOT NULL, out_at timestamptz, in_project uuid REFERENCES projects, out_project uuid REFERENCES projects,
 in_event uuid UNIQUE REFERENCES events, out_event uuid UNIQUE REFERENCES events,
 policy_id bigint NOT NULL REFERENCES policies, late_minutes integer NOT NULL DEFAULT 0,
 actual_minutes integer, net_minutes integer, overtime_minutes integer NOT NULL DEFAULT 0, corrected boolean NOT NULL DEFAULT false,
 UNIQUE(user_id, work_day), CHECK(out_at IS NULL OR out_at >= in_at)
);
CREATE UNIQUE INDEX single_open_record ON attendance(user_id) WHERE out_at IS NULL;
CREATE INDEX attendance_by_day ON attendance(work_day,in_project,out_project);
CREATE TABLE corrections (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid NOT NULL REFERENCES users,
 work_day date NOT NULL, requested_in timestamptz, requested_out timestamptz, reason text NOT NULL,
 status text NOT NULL DEFAULT 'review' CHECK(status IN ('review','approved','rejected')),
 response text, reviewer uuid REFERENCES users, created_at timestamptz NOT NULL DEFAULT now(), reviewed_at timestamptz,
 CHECK(requested_in IS NOT NULL OR requested_out IS NOT NULL)
);
CREATE TABLE adjustments (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid NOT NULL REFERENCES users, record_id uuid NOT NULL REFERENCES attendance,
 kind text NOT NULL CHECK(kind IN ('warning','deduction','overtime')), amount numeric(12,2) NOT NULL DEFAULT 0 CHECK(amount >= 0),
 reason text NOT NULL, status text NOT NULL CHECK(status IN ('review','approved','rejected')),
 actor uuid REFERENCES users, reviewer uuid REFERENCES users, created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX adjustments_record ON adjustments(record_id);
